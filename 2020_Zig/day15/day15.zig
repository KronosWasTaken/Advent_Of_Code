const std = @import("std");

const Result = struct {
    p1: u32,
    p2: u32,
};

const THRESHOLD: usize = 0x20000; // 131,072 entries = 512 KB (fits in Zen 3+ L2)
const LIMIT1: u32 = 2020;
const LIMIT2: u32 = 30_000_000;

fn parseNumbers(buf: []u32, input: []const u8) []u32 {
    var count: usize = 0;
    var i: usize = 0;
    while (i < input.len) {
        if (input[i] < '0' or input[i] > '9') {
            i += 1;
            continue;
        }
        var value: u32 = 0;
        while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
            value = value * 10 + @as(u32, input[i] - '0');
        }
        buf[count] = value;
        count += 1;
    }
    return buf[0..count];
}

inline fn stepTurn(spoken: [*]u32, seen: [*]u64, zeroth: *u32, last: *u32, i: u32) void {
    const cur = last.*;
    if (cur == 0) {
        const prev = zeroth.*;
        zeroth.* = i;
        last.* = if (prev == 0) 0 else i - prev;
    } else if (cur < THRESHOLD) {
        const prev = spoken[cur];
        spoken[cur] = i;
        last.* = if (prev == 0) 0 else i - prev;
    } else {
        const base = @as(usize, cur) >> 6;
        const mask = @as(u64, 1) << @as(u6, @intCast(cur & 63));
        const word = seen[base];
        if ((word & mask) == 0) {
            seen[base] = word | mask;
            spoken[cur] = i;
            last.* = 0;
        } else {
            const prev = spoken[cur];
            spoken[cur] = i;
            last.* = i - prev;
        }
    }
}

fn solve(input: []const u8) Result {
    var num_buf: [64]u32 = undefined;
    const numbers = parseNumbers(&num_buf, input);

    const allocator = std.heap.page_allocator;
    const align_2m = comptime std.mem.Alignment.fromByteUnits(2 * 1024 * 1024);

    const spoken_slice = allocator.alignedAlloc(u32, align_2m, LIMIT2) catch unreachable;
    defer allocator.free(spoken_slice);
    _ = std.os.linux.madvise(@ptrCast(spoken_slice.ptr), spoken_slice.len * @sizeOf(u32), std.os.linux.MADV.HUGEPAGE);

    const seen_slice = allocator.alignedAlloc(u64, align_2m, LIMIT2 / 64 + 1) catch unreachable;
    defer allocator.free(seen_slice);
    _ = std.os.linux.madvise(@ptrCast(seen_slice.ptr), seen_slice.len * @sizeOf(u64), std.os.linux.MADV.HUGEPAGE);

    const spoken: [*]u32 = spoken_slice.ptr;
    const seen: [*]u64 = seen_slice.ptr;

    var zeroth: u32 = 0;
    for (numbers[0 .. numbers.len - 1], 1..) |value, turn| {
        if (value == 0) {
            zeroth = @intCast(turn);
        } else {
            spoken[value] = @intCast(turn);
            if (value >= THRESHOLD) {
                seen[value >> 6] |= @as(u64, 1) << @as(u6, @intCast(value & 63));
            }
        }
    }

    var last: u32 = numbers[numbers.len - 1];

    @setRuntimeSafety(false);
    var i: u32 = @intCast(numbers.len);
    while (i < LIMIT1) : (i += 1) {
        stepTurn(spoken, seen, &zeroth, &last, i);
    }
    const part1 = last;

    while (i < LIMIT2) : (i += 1) {
        stepTurn(spoken, seen, &zeroth, &last, i);
    }

    return .{
        .p1 = part1,
        .p2 = last,
    };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();
    const start = std.Io.Clock.awake.now(io);
    var result = solve(input);
    std.mem.doNotOptimizeAway(&result);
    const elapsed_ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / 1000.0;
    std.debug.print("Part 1: {}\n", .{result.p1});
    std.debug.print("Part 2: {}\n", .{result.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
