const std = @import("std");

const Result = struct { p1: usize, p2: usize };

inline fn toIndex(b: u8) u8 {
    return switch (b) {
        'r' => 6,
        'o' => 1,
        'y' => 2,
        'g' => 3,
        'b' => 4,
        'v' => 5,
        else => unreachable,
    };
}

pub fn solve(raw_input: []const u8) Result {
    const input = std.mem.trimEnd(u8, raw_input, " \t\r\n");
    if (input.len == 0) return .{ .p1 = 0, .p2 = 0 };

    const V32 = @Vector(32, u8);
    const V32i = @Vector(32, i8);
    // LUT indexed by ((b >> 1) ^ b) & 0x0F:
    // 3:'b'->4, 4:'g'->3, 5:'y'->2, 8:'o'->1, 11:'r'->6, 13:'v'->5
    const lut: V32 = .{
        0, 0, 0, 4, 3, 2, 0, 0, 1, 0, 0, 6, 0, 5, 0, 0,
        0, 0, 0, 4, 3, 2, 0, 0, 1, 0, 0, 6, 0, 5, 0, 0,
    };
    const one_u8: V32 = @splat(1);
    const mask_0f: V32 = @splat(0x0F);

    var wraps: usize = 0;
    var min_idx: u8 = 6;
    var vmin: V32 = @splat(6);
    var prev_last: u8 = 6;

    const shift_mask: @Vector(32, i32) = .{
        -1, 0,  1,  2,  3,  4,  5,  6,
        7,  8,  9,  10, 11, 12, 13, 14,
        15, 16, 17, 18, 19, 20, 21, 22,
        23, 24, 25, 26, 27, 28, 29, 30,
    };

    var i: usize = 0;
    while (i + 32 <= input.len) : (i += 32) {
        const chunk: V32 = input[i..][0..32].*;
        const keys = ((chunk >> one_u8) ^ chunk) & mask_0f;
        const idx_i8: V32i = asm ("vpshufb %[k], %[l], %[out]"
            : [out] "=x" (-> V32i),
            : [l] "x" (lut),
              [k] "x" (keys),
        );
        const idx: V32 = @bitCast(idx_i8);

        vmin = @min(vmin, idx);

        const prev_v = @shuffle(u8, idx, @as(V32, @splat(prev_last)), shift_mask);

        const ge_mask: V32i = @bitCast(@select(u8, prev_v >= idx, @as(V32, @splat(0xFF)), @as(V32, @splat(0))));
        const bitmask: u32 = asm ("vpmovmskb %[m], %[out]"
            : [out] "=r" (-> u32),
            : [m] "x" (ge_mask),
        );
        wraps += @popCount(bitmask);
        prev_last = idx[31];
    }

    min_idx = @min(min_idx, @reduce(.Min, vmin));

    while (i < input.len) : (i += 1) {
        const cur = toIndex(input[i]);
        if (cur <= prev_last) wraps += 1;
        if (cur < min_idx) min_idx = cur;
        prev_last = cur;
    }

    const p1 = (wraps * 6 + prev_last) - 6;
    const p2 = 6 * input.len - (6 - min_idx);
    return .{ .p1 = p1, .p2 = p2 };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    const warmup_iters = 100;
    for (0..warmup_iters) |_| {
        std.mem.doNotOptimizeAway(solve(input));
    }

    const iters = 1000;
    const start = std.Io.Clock.awake.now(io);
    var result: Result = undefined;
    for (0..iters) |_| {
        result = solve(input);
        std.mem.doNotOptimizeAway(result);
    }
    const end = std.Io.Clock.awake.now(io);

    const elapsed_ns = start.durationTo(end).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / (1000.0 * @as(f64, iters));
    std.debug.print("Part 1: {}\n", .{result.p1});
    std.debug.print("Part 2: {}\n", .{result.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}

test "matches scalar reference" {
    const raw = @embedFile("input.txt");
    const input = std.mem.trimEnd(u8, raw, " \t\r\n");

    var prev: usize = 6;
    var p1: usize = 0;
    var furthest: usize = 0;
    for (input) |b| {
        const cur: usize = toIndex(b);
        p1 += if (cur > prev) cur - prev else 6 + cur - prev;
        if (6 - cur > furthest) furthest = 6 - cur;
        prev = cur;
    }
    const p2 = 6 * input.len - furthest;

    const got = solve(raw);
    try std.testing.expectEqual(p1, got.p1);
    try std.testing.expectEqual(p2, got.p2);
}
