const std = @import("std");

const Result = struct {
    p1: usize,
    p2: usize,
};

const HEIGHT: usize = 256;
const R_OFFSET: i32 = 128;
const Q_OFFSET: i32 = 128;
const RowVec = @Vector(4, u64);

inline fn fullAdder(a: RowVec, b: RowVec, c: RowVec) struct { sum: RowVec, carry: RowVec } {
    const ab = a ^ b;
    return .{
        .sum = ab ^ c,
        .carry = (a & b) | (ab & c),
    };
}

inline fn shiftEast(v: RowVec) RowVec {
    const zero: RowVec = @splat(0);
    const hi = @shuffle(u64, v, zero, [4]i32{ 1, 2, 3, -1 });
    return (v >> @splat(1)) | (hi << @splat(63));
}

inline fn shiftWest(v: RowVec) RowVec {
    const zero: RowVec = @splat(0);
    const lo = @shuffle(u64, v, zero, [4]i32{ -1, 0, 1, 2 });
    return (v << @splat(1)) | (lo >> @splat(63));
}

fn solve(input: []const u8) Result {
    var grid_a: [HEIGHT][4]u64 = std.mem.zeroes([HEIGHT][4]u64);
    var grid_b: [HEIGHT][4]u64 = std.mem.zeroes([HEIGHT][4]u64);

    var min_r: usize = HEIGHT - 2;
    var max_r: usize = 1;

    var i: usize = 0;
    while (i < input.len) {
        var q: i32 = Q_OFFSET;
        var r: i32 = R_OFFSET;
        while (i < input.len and input[i] != '\n') {
            const c = input[i];
            if (c == 'e') {
                q += 1;
                i += 1;
            } else if (c == 'w') {
                q -= 1;
                i += 1;
            } else if (c == 's') {
                r += 1;
                if (input[i + 1] == 'w') q -= 1;
                i += 2;
            } else if (c == 'n') {
                r -= 1;
                if (input[i + 1] == 'e') q += 1;
                i += 2;
            } else {
                i += 1;
            }
        }
        if (i < input.len and input[i] == '\n') i += 1;

        const row: usize = @intCast(r);
        const col: usize = @intCast(q);
        const w: usize = col >> 6;
        const bit: u6 = @intCast(col & 63);
        grid_a[row][w] ^= (@as(u64, 1) << bit);

        if (row < min_r) min_r = row;
        if (row > max_r) max_r = row;
    }

    var part1: usize = 0;
    for (min_r..max_r + 1) |row| {
        const v: RowVec = grid_a[row];
        part1 += @reduce(.Add, @popCount(v));
    }

    var cur_grid = &grid_a;
    var next_grid = &grid_b;

    var day: usize = 0;
    while (day < 100) : (day += 1) {
        const r_start = min_r - 1;
        const r_end = max_r + 1;

        var new_min_r: usize = r_end;
        var new_max_r: usize = r_start;

        var above: RowVec = cur_grid[r_start - 1];
        var mid: RowVec = cur_grid[r_start];

        var row = r_start;
        while (row <= r_end) : (row += 1) {
            const below: RowVec = cur_grid[row + 1];

            const e = shiftEast(mid);
            const west = shiftWest(mid);
            const sw = shiftWest(below);
            const ne = shiftEast(above);

            const fa1 = fullAdder(e, west, below);
            const fa2 = fullAdder(sw, above, ne);
            const b0 = fa1.sum ^ fa2.sum;
            const c3 = fa1.sum & fa2.sum;
            const fa3 = fullAdder(fa1.carry, fa2.carry, c3);
            const b1 = fa3.sum;
            const b2 = fa3.carry;

            const next_v = ~b2 & (b0 ^ b1) & (b1 | mid);
            next_grid[row] = next_v;

            if (@reduce(.Or, next_v) != 0) {
                if (row < new_min_r) new_min_r = row;
                if (row > new_max_r) new_max_r = row;
            }

            above = mid;
            mid = below;
        }

        min_r = new_min_r;
        max_r = new_max_r;

        const tmp = cur_grid;
        cur_grid = next_grid;
        next_grid = tmp;
    }

    var part2: usize = 0;
    for (min_r..max_r + 1) |row| {
        const v: RowVec = cur_grid[row];
        part2 += @reduce(.Add, @popCount(v));
    }

    return .{ .p1 = part1, .p2 = part2 };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();
    const start = std.Io.Clock.awake.now(io);
    const result = solve(input);
    const elapsed_ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / 1000.0;
    std.debug.print("Part 1: {}\n", .{result.p1});
    std.debug.print("Part 2: {}\n", .{result.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
