const std = @import("std");

const Result = struct { p1: u32, p2: u32 };

const WorkerCtx = struct {
    input: []const u8,
    trees_x: []const i16,
    trees_y: []const i16,
    trees_idx: []const i32,
    num_trees: usize,
    stride_i: i32,
    height: i16,
    next_i: std.atomic.Value(usize),
    p1: [6]u32,
    p2: [6]u32,

    fn run(self: *@This(), tid: usize) void {
        const V16i = @Vector(16, i16);
        const height_v: V16i = @splat(self.height);
        var local_p1: u32 = 0;
        var local_p2: u32 = 0;

        while (true) {
            const start_i = self.next_i.fetchAdd(16, .monotonic);
            if (start_i >= self.num_trees) break;
            const end_i = @min(start_i + 16, self.num_trees);

            for (start_i..end_i) |i| {
                const fx = self.trees_x[i];
                const fy = self.trees_y[i];
                const f_idx = self.trees_idx[i];
                const max_sy = fy + fx;

                const fx_v: V16i = @splat(fx);
                const fy_v: V16i = @splat(fy);

                var j: usize = i + 1;
                while (j < self.num_trees and self.trees_y[j] <= max_sy) : (j += 16) {
                    const sx_v: V16i = self.trees_x[j..][0..16].*;
                    const sy_v: V16i = self.trees_y[j..][0..16].*;

                    const dx_v = sx_v -% fx_v;
                    const dy_v = sy_v -% fy_v;

                    const valid = (sx_v > fx_v) & ((sy_v +% dx_v) < height_v) & (dy_v <= fx_v);
                    const valid_i16: V16i = @select(i16, valid, @as(V16i, @splat(-1)), @as(V16i, @splat(0)));
                    const byte_mask: u32 = asm ("vpmovmskb %[m], %[out]"
                        : [out] "=r" (-> u32),
                        : [m] "x" (@as(@Vector(32, i8), @bitCast(valid_i16))),
                    );
                    var mask = byte_mask & 0x55555555;
                    while (mask != 0) {
                        const k = @ctz(mask) >> 1;
                        const jk = j + k;
                        const sx: i32 = self.trees_x[jk];
                        const sy: i32 = self.trees_y[jk];
                        const dx: i32 = sx - fx;
                        const dy: i32 = sy - fy;
                        const p3_idx: usize = @intCast(f_idx + dx * self.stride_i - dy);
                        const p4_idx: usize = @intCast(@as(i32, @intCast(p3_idx)) + (self.trees_idx[jk] - f_idx));
                        const hit: u32 = @intFromBool(self.input[p3_idx] == '#' and self.input[p4_idx] == '#');
                        local_p2 += hit;
                        local_p1 += hit & @intFromBool(dy == 0);
                        mask &= mask - 1;
                    }
                }
            }
        }

        self.p1[tid] = local_p1;
        self.p2[tid] = local_p2;
    }
};

const Pool = struct {
    initialized: bool = false,
    ctx: ?*WorkerCtx = null,
    epoch: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    done_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),

    fn workerLoop(self: *Pool, tid: usize) void {
        var seen_epoch: u32 = 0;
        while (true) {
            var cur = self.epoch.load(.acquire);
            while (cur == seen_epoch) {
                std.atomic.spinLoopHint();
                cur = self.epoch.load(.acquire);
            }
            seen_epoch = cur;
            if (self.ctx) |c| {
                c.run(tid);
            }
            _ = self.done_count.fetchAdd(1, .release);
        }
    }

    fn ensureInit(self: *Pool) void {
        if (self.initialized) return;
        self.initialized = true;
        for (1..6) |t| {
            const th = std.Thread.spawn(.{}, workerLoop, .{ self, t }) catch continue;
            th.detach();
        }
    }

    fn dispatch(self: *Pool, ctx: *WorkerCtx) void {
        self.ensureInit();
        self.ctx = ctx;
        self.done_count.store(0, .release);
        _ = self.epoch.fetchAdd(1, .release);
        ctx.run(0);
        while (self.done_count.load(.acquire) < 5) {
            std.atomic.spinLoopHint();
        }
    }
};

var global_pool: Pool = .{};

pub fn solve(raw_input: []const u8) Result {
    const input = std.mem.trimEnd(u8, raw_input, " \t\r\n");
    if (input.len == 0) return .{ .p1 = 0, .p2 = 0 };

    const nl_pos = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const width: i16 = @intCast(if (nl_pos > 0 and input[nl_pos - 1] == '\r') nl_pos - 1 else nl_pos);
    const stride: usize = if (nl_pos < input.len) nl_pos + 1 else input.len;
    const height: i16 = @intCast((input.len + stride - 1) / stride);

    var trees_x: [16400]i16 = undefined;
    var trees_y: [16400]i16 = undefined;
    var trees_idx: [16400]i32 = undefined;
    var num_trees: usize = 0;

    var y: i16 = 0;
    var row_start: usize = 0;
    while (row_start < input.len) : ({
        row_start += stride;
        y += 1;
    }) {
        const row_end = @min(row_start + @as(usize, @intCast(width)), input.len);
        const row = input[row_start..row_end];
        var x: usize = 0;

        const V32 = @Vector(32, u8);
        const hash_v: V32 = @splat('#');
        while (x + 32 <= row.len) : (x += 32) {
            const chunk: V32 = row[x..][0..32].*;
            const eq: @Vector(32, i8) = @bitCast(@select(u8, chunk == hash_v, @as(V32, @splat(0xFF)), @as(V32, @splat(0))));
            var mask: u32 = asm ("vpmovmskb %[m], %[out]"
                : [out] "=r" (-> u32),
                : [m] "x" (eq),
            );
            while (mask != 0) {
                const bit = @ctz(mask);
                trees_x[num_trees] = @intCast(x + bit);
                trees_y[num_trees] = y;
                trees_idx[num_trees] = @intCast(row_start + x + bit);
                num_trees += 1;
                mask &= mask - 1;
            }
        }
        while (x < row.len) : (x += 1) {
            if (row[x] == '#') {
                trees_x[num_trees] = @intCast(x);
                trees_y[num_trees] = y;
                trees_idx[num_trees] = @intCast(row_start + x);
                num_trees += 1;
            }
        }
    }

    for (0..16) |p| {
        trees_x[num_trees + p] = -1;
        trees_y[num_trees + p] = height;
        trees_idx[num_trees + p] = 0;
    }

    var ctx = WorkerCtx{
        .input = input,
        .trees_x = &trees_x,
        .trees_y = &trees_y,
        .trees_idx = &trees_idx,
        .num_trees = num_trees,
        .stride_i = @intCast(stride),
        .height = height,
        .next_i = std.atomic.Value(usize).init(0),
        .p1 = .{ 0, 0, 0, 0, 0, 0 },
        .p2 = .{ 0, 0, 0, 0, 0, 0 },
    };

    if (num_trees < 256) {
        ctx.run(0);
        return .{ .p1 = ctx.p1[0], .p2 = ctx.p2[0] };
    }

    global_pool.dispatch(&ctx);

    var part_one: u32 = 0;
    var part_two: u32 = 0;
    for (0..6) |t| {
        part_one += ctx.p1[t];
        part_two += ctx.p2[t];
    }

    return .{ .p1 = part_one, .p2 = part_two };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    const warmup_iters = 20;
    for (0..warmup_iters) |_| {
        std.mem.doNotOptimizeAway(solve(input));
    }

    const iters = 200;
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

test "sample grid" {
    const sample =
        \\#..#
        \\....
        \\....
        \\#..#
    ;
    const res = solve(sample);
    try std.testing.expectEqual(@as(u32, 1), res.p1);
    try std.testing.expectEqual(@as(u32, 1), res.p2);

    const tilted =
        \\.#.
        \\#.#
        \\.#.
    ;
    const res2 = solve(tilted);
    try std.testing.expectEqual(@as(u32, 0), res2.p1);
    try std.testing.expectEqual(@as(u32, 1), res2.p2);
}
