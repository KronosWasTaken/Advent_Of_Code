const std = @import("std");

const Result = struct {
    p1: usize,
    p2: usize,
};

const MAX_W = 128;
const MAX_H = 128;
const MAX_CELLS = 16384;
const MAX_SEATS = 16384;
const SENTINEL: u16 = 0xFFFF;
const V = @Vector(32, u8);

fn simulatePart1(
    grid_a: *[MAX_CELLS]u8,
    grid_b: *[MAX_CELLS]u8,
    seat_mask: *const [MAX_CELLS]u8,
    width: usize,
    height: usize,
    stride: usize,
) usize {
    const zero: V = @splat(0);
    const ones: V = @splat(1);
    const four: V = @splat(4);

    var cur: [*]u8 = grid_a;
    var nxt: [*]u8 = grid_b;

    while (true) {
        var diff: V = zero;
        var y: usize = 1;
        while (y <= height) : (y += 1) {
            const row_base = y * stride + 32;
            var x: usize = 0;
            while (x < width + 1) : (x += 32) {
                const idx = row_base + x;
                const ul = @as(*align(1) const V, @ptrCast(&cur[idx - stride - 1])).*;
                const u = @as(*align(32) const V, @ptrCast(@alignCast(&cur[idx - stride]))).*;
                const ur = @as(*align(1) const V, @ptrCast(&cur[idx - stride + 1])).*;
                const l = @as(*align(1) const V, @ptrCast(&cur[idx - 1])).*;
                const c = @as(*align(32) const V, @ptrCast(@alignCast(&cur[idx]))).*;
                const r = @as(*align(1) const V, @ptrCast(&cur[idx + 1])).*;
                const dl = @as(*align(1) const V, @ptrCast(&cur[idx + stride - 1])).*;
                const d = @as(*align(32) const V, @ptrCast(@alignCast(&cur[idx + stride]))).*;
                const dr = @as(*align(1) const V, @ptrCast(&cur[idx + stride + 1])).*;
                const mask = @as(*align(32) const V, @ptrCast(@alignCast(&seat_mask[idx]))).*;

                const sum = (ul +% u +% ur) +% (l +% r) +% (dl +% d +% dr);
                const become_occ = (c == zero) & (sum == zero);
                const stay_occ = (c != zero) & (sum < four);
                const new_raw = @select(u8, become_occ | stay_occ, ones, zero);
                const new_val = new_raw & mask;

                @as(*align(32) V, @ptrCast(@alignCast(&nxt[idx]))).* = new_val;
                diff |= (new_val ^ c);
            }
        }

        if (@reduce(.Or, diff) == 0) break;

        const tmp = cur;
        cur = nxt;
        nxt = tmp;
    }

    var acc: @Vector(32, u16) = @splat(0);
    var y: usize = 1;
    while (y <= height) : (y += 1) {
        const row_base = y * stride + 32;
        var x: usize = 0;
        while (x < width + 1) : (x += 32) {
            const v = @as(*align(32) const V, @ptrCast(@alignCast(&cur[row_base + x]))).*;
            acc += @intCast(v);
        }
    }
    return @reduce(.Add, acc);
}

fn simulatePart2(
    states_a: *[MAX_SEATS + 1]u8,
    states_b: *[MAX_SEATS + 1]u8,
    neighbors: *const [MAX_SEATS * 8]u16,
    seat_count: usize,
) usize {
    var cur: [*]u8 = states_a;
    var nxt: [*]u8 = states_b;

    while (true) {
        var changed: u8 = 0;
        var i: usize = 0;
        var base: usize = 0;
        while (i < seat_count) : ({
            i += 1;
            base += 8;
        }) {
            const occ: u8 = (cur[neighbors[base]] +% cur[neighbors[base + 1]]) +%
                (cur[neighbors[base + 2]] +% cur[neighbors[base + 3]]) +%
                (cur[neighbors[base + 4]] +% cur[neighbors[base + 5]]) +%
                (cur[neighbors[base + 6]] +% cur[neighbors[base + 7]]);

            const c = cur[i];
            const next_val: u8 = @intFromBool((c == 0 and occ == 0) or (c != 0 and occ < 5));
            nxt[i] = next_val;
            changed |= (next_val ^ c);
        }

        if (changed == 0) break;

        const tmp = cur;
        cur = nxt;
        nxt = tmp;
    }

    var total: usize = 0;
    for (cur[0..seat_count]) |s| {
        total += s;
    }
    return total;
}

inline fn addEdge(
    neighbors: *[MAX_SEATS * 8]u16,
    counts: *[MAX_SEATS]u8,
    a: u16,
    b: u16,
) void {
    const ca = counts[a];
    neighbors[@as(usize, a) * 8 + ca] = b;
    counts[a] = ca + 1;

    const cb = counts[b];
    neighbors[@as(usize, b) * 8 + cb] = a;
    counts[b] = cb + 1;
}

fn solve(input: []const u8) Result {
    var width: usize = 0;
    while (width < input.len and input[width] != '\n' and input[width] != '\r') : (width += 1) {}
    const stride: usize = (width + 2 + 31) & ~@as(usize, 31);

    var grid_a: [MAX_CELLS]u8 align(32) = @splat(0);
    var grid_b: [MAX_CELLS]u8 align(32) = @splat(0);
    var seat_mask: [MAX_CELLS]u8 align(32) = @splat(0);

    var neighbors: [MAX_SEATS * 8]u16 = undefined;
    var counts: [MAX_SEATS]u8 = @splat(0);
    var states_a: [MAX_SEATS + 1]u8 = undefined;
    var states_b: [MAX_SEATS + 1]u8 = undefined;

    var last_col: [MAX_W]u16 = @splat(SENTINEL);
    var last_d1: [MAX_W + MAX_H]u16 = @splat(SENTINEL);
    var last_d2: [MAX_W + MAX_H]u16 = @splat(SENTINEL);

    var seat_count: usize = 0;
    var height: usize = 0;
    var pos: usize = 0;

    while (pos < input.len) {
        if (input[pos] == '\n' or input[pos] == '\r') {
            pos += 1;
            continue;
        }
        if (pos + width > input.len) break;

        const y = height;
        const row_base = (y + 1) * stride + 32 + 1;
        var last_row: u16 = SENTINEL;

        var x: usize = 0;
        while (x < width) : (x += 1) {
            const ch = input[pos + x];
            if (ch != '.') {
                const occ: u8 = @intFromBool(ch == '#');
                grid_a[row_base + x] = occ;
                seat_mask[row_base + x] = 1;

                const s: u16 = @intCast(seat_count);
                seat_count += 1;
                states_a[s] = occ;

                if (last_row != SENTINEL) addEdge(&neighbors, &counts, last_row, s);
                last_row = s;

                if (last_col[x] != SENTINEL) addEdge(&neighbors, &counts, last_col[x], s);
                last_col[x] = s;

                const d1_idx = x + MAX_H - 1 - y;
                if (last_d1[d1_idx] != SENTINEL) addEdge(&neighbors, &counts, last_d1[d1_idx], s);
                last_d1[d1_idx] = s;

                const d2_idx = x + y;
                if (last_d2[d2_idx] != SENTINEL) addEdge(&neighbors, &counts, last_d2[d2_idx], s);
                last_d2[d2_idx] = s;
            }
        }

        height += 1;
        pos += width;
        if (pos < input.len and input[pos] == '\r') pos += 1;
        if (pos < input.len and input[pos] == '\n') pos += 1;
    }

    const dummy: u16 = @intCast(seat_count);
    states_a[seat_count] = 0;
    states_b[seat_count] = 0;

    var s: usize = 0;
    while (s < seat_count) : (s += 1) {
        var k: usize = counts[s];
        const base = s * 8;
        while (k < 8) : (k += 1) {
            neighbors[base + k] = dummy;
        }
    }

    const p1 = simulatePart1(&grid_a, &grid_b, &seat_mask, width, height, stride);
    const p2 = simulatePart2(&states_a, &states_b, &neighbors, seat_count);

    return .{ .p1 = p1, .p2 = p2 };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();
    const start = std.Io.Clock.awake.now(io);
    const result = solve(input);
    std.mem.doNotOptimizeAway(result);
    const elapsed_ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / 1000.0;
    std.debug.print("Part 1: {}\n", .{result.p1});
    std.debug.print("Part 2: {}\n", .{result.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
