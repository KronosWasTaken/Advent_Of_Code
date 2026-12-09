const std = @import("std");

const Result = struct {
    p1: usize,
    p2: usize,
};

const Cup = u32;
const max_p2: u32 = 1_000_000;

fn parseInput(buf: []Cup, input: []const u8) []Cup {
    var len: usize = 0;
    for (input) |char| {
        if (char >= '1' and char <= '9') {
            buf[len] = @as(Cup, char - '0');
            len += 1;
        }
    }
    return buf[0..len];
}

inline fn play(cups: [*]Cup, start: Cup, comptime max: Cup, comptime rounds: usize) void {
    @setRuntimeSafety(false);
    var current: Cup = start;

    var i: usize = 0;
    while (i < rounds) : (i += 1) {
        const a = cups[current];
        const b = cups[a];
        const c = cups[b];
        const next_cur = cups[c];

        var dest: Cup = if (current > 1) current - 1 else max;
        while (dest == a or dest == b or dest == c) {
            dest = if (dest > 1) dest - 1 else max;
        }

        cups[current] = next_cur;
        cups[c] = cups[dest];
        cups[dest] = a;
        current = next_cur;
    }
}

fn part1(input: []const Cup) usize {
    const start = input[0];
    var cups: [10]Cup = @splat(0);

    var current = start;
    for (input[1..]) |next| {
        cups[current] = next;
        current = next;
    }
    cups[current] = start;
    play(&cups, start, 9, 100);

    var value: usize = 0;
    var x: Cup = 1;
    for (0..8) |_| {
        x = cups[x];
        value = value * 10 + x;
    }
    return value;
}

fn part2(input: []const Cup) usize {
    const start = input[0];
    const align_2m = comptime std.mem.Alignment.fromByteUnits(2 * 1024 * 1024);
    const cups_slice = std.heap.page_allocator.alignedAlloc(Cup, align_2m, max_p2 + 8) catch unreachable;
    defer std.heap.page_allocator.free(cups_slice);
    _ = std.os.linux.madvise(@ptrCast(cups_slice.ptr), cups_slice.len * @sizeOf(Cup), std.os.linux.MADV.HUGEPAGE);
    const cups: [*]Cup = cups_slice.ptr;

    const Vec = @Vector(8, u32);
    var v: Vec = .{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const step: Vec = @splat(8);
    var i: usize = 0;
    while (i <= max_p2) : (i += 8) {
        cups_slice[i..][0..8].* = v;
        v += step;
    }

    var current = start;
    for (input[1..]) |next| {
        cups[current] = next;
        current = next;
    }
    cups[current] = 10;
    cups[max_p2] = start;
    play(cups, start, max_p2, 10_000_000);

    const first: usize = cups[1];
    const second: usize = cups[first];
    return first * second;
}

fn solve(input_data: []const u8) Result {
    var input_buf: [16]Cup = undefined;
    const cups = parseInput(&input_buf, input_data);
    if (cups.len == 0) return .{ .p1 = 0, .p2 = 0 };

    return .{
        .p1 = part1(cups),
        .p2 = part2(cups),
    };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    std.mem.doNotOptimizeAway(solve(input));

    const start = std.Io.Clock.awake.now(io);
    var result = solve(input);
    std.mem.doNotOptimizeAway(&result);
    const elapsed_ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / 1000.0;

    std.debug.print("Part 1: {}\nPart 2: {}\n", .{ result.p1, result.p2 });
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
