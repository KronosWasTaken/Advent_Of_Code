const std = @import("std");

const Result = struct {
    p1: [16]u8,
    p2: [16]u8,
    len: u8,
};

fn fillSplit(seed: []const u8, lo: u64, len: usize, out: []u8, rev: bool) void {
    fillRange(seed, lo, len, out, rev);
}

inline fn fillRange(seed: []const u8, lo: u64, len: usize, out: []u8, rev: bool) void {
    const s_len: u64 = seed.len;
    var cur_lo = lo;
    var cur_len = len;
    var cur_out = out;
    var cur_rev = rev;

    while (cur_len > 0) {
        if (cur_lo < s_len) {
            const take: usize = @intCast(@min(cur_len, s_len - cur_lo));
            const lo_u: usize = @intCast(cur_lo);
            const src = seed[lo_u .. lo_u + take];
            if (!cur_rev) {
                @memcpy(cur_out[0..take], src);
                cur_out = cur_out[take..];
            } else {
                const dst_start = cur_len - take;
                @memcpy(cur_out[dst_start .. dst_start + take], src);
                std.mem.reverse(u8, cur_out[dst_start .. dst_start + take]);
                cur_out = cur_out[0..dst_start];
            }
            cur_lo += take;
            cur_len -= take;
            continue;
        }

        const d: u64 = cur_lo - s_len;
        var n: u64 = @intFromFloat((1.0 + @sqrt(@as(f64, @floatFromInt(8 * d + 1)))) * 0.5);
        var l_prev: u64 = s_len + ((n - 1) * n) / 2;
        if (l_prev > cur_lo) {
            n -= 1;
            l_prev = s_len + ((n - 1) * n) / 2;
        }

        const step_end = l_prev + n;
        const avail: usize = @intCast(step_end - cur_lo);
        if (avail >= cur_len) {
            const j_end = (cur_lo + cur_len - 1) - l_prev;
            cur_lo = 2 * n - 2 - j_end;
            cur_rev = !cur_rev;
        } else {
            if (!cur_rev) {
                fillSplit(seed, step_end, cur_len - avail, cur_out[avail..cur_len], false);
                cur_out = cur_out[0..avail];
            } else {
                fillSplit(seed, step_end, cur_len - avail, cur_out[0 .. cur_len - avail], true);
                cur_out = cur_out[cur_len - avail .. cur_len];
            }
            const j_end = (cur_lo + avail - 1) - l_prev;
            cur_lo = 2 * n - 2 - j_end;
            cur_len = avail;
            cur_rev = !cur_rev;
        }
    }
}

inline fn parseInput(input: []const u8) struct { seed: []const u8, start: u64, len: usize } {
    var i: usize = 6;
    while (i < input.len and input[i] == ' ') : (i += 1) {}
    const s = i;
    while (i < input.len and input[i] >= 'a' and input[i] <= 'z') : (i += 1) {}
    const seed = input[s..i];

    while (i < input.len and (input[i] < '0' or input[i] > '9')) : (i += 1) {}
    var start: u64 = 0;
    while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
        start = start * 10 + @as(u64, input[i] - '0');
    }

    while (i < input.len and (input[i] < '0' or input[i] > '9')) : (i += 1) {}
    var length: usize = 0;
    while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
        length = length * 10 + @as(usize, input[i] - '0');
    }

    return .{ .seed = seed, .start = start, .len = length };
}

pub fn solve(input: []const u8) Result {
    const parsed = parseInput(input);
    var res: Result = undefined;
    res.len = @intCast(parsed.len);

    const p1_base: u64 = parsed.start - 1;
    const p2_base: u64 = p1_base + 100_000_000_000_000;

    fillRange(parsed.seed, p1_base, parsed.len, res.p1[0..parsed.len], false);
    fillRange(parsed.seed, p2_base, parsed.len, res.p2[0..parsed.len], false);

    return res;
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    const warmup_iters = 1000;
    for (0..warmup_iters) |_| {
        std.mem.doNotOptimizeAway(solve(input));
    }

    const iters = 100_000;
    const start = std.Io.Clock.awake.now(io);
    var result: Result = undefined;
    for (0..iters) |_| {
        result = solve(input);
        std.mem.doNotOptimizeAway(result);
    }
    const end = std.Io.Clock.awake.now(io);

    const elapsed_ns = start.durationTo(end).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / (1000.0 * @as(f64, iters));
    std.debug.print("Part 1: {s}\n", .{result.p1[0..result.len]});
    std.debug.print("Part 2: {s}\n", .{result.p2[0..result.len]});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}

test "example part 1 and part 2" {
    const sample =
        \\Seed: abcde
        \\Password start: 60
        \\Password length: 8
    ;
    const got = solve(sample);
    try std.testing.expectEqualStrings("dceacbed", got.p1[0..got.len]);
    try std.testing.expectEqualStrings("edebcaac", got.p2[0..got.len]);
}
