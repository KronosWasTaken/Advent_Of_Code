const std = @import("std");

const Result = struct { p1: usize, p2: usize };

inline fn instructionsShort(barcode: []const u8) usize {
    const len = barcode.len;
    if (len <= 1) return len;
    var size: usize = 1;
    outer: while (size < len) : (size += 1) {
        var i: usize = 0;
        while (i < size) : (i += 1) {
            var j: usize = i;
            while (j < len and barcode[j] == '?') : (j += size) {}
            if (j < len) {
                const first = barcode[j];
                j += size;
                while (j < len) : (j += size) {
                    const c = barcode[j];
                    if (c != '?' and c != first) continue :outer;
                }
            }
        }
        return size;
    }
    return len;
}

fn instructionsLong(barcode: []const u8) usize {
    const len = barcode.len;
    var size: usize = 1;
    const limit_32 = @min(len, 32);

    outer: while (size < limit_32) : (size += 1) {
        var i: usize = 0;
        while (i < size) : (i += 1) {
            var j: usize = i;
            while (j < len and barcode[j] == '?') : (j += size) {}
            if (j < len) {
                const first = barcode[j];
                j += size;
                while (j < len) : (j += size) {
                    const c = barcode[j];
                    if (c != '?' and c != first) continue :outer;
                }
            }
        }
        return size;
    }

    const V32 = @Vector(32, u8);
    const q_v: V32 = @splat('?');
    const v0: V32 = if (len >= 32) barcode[0..32].* else undefined;

    outer32: while (size < len) : (size += 1) {
        if (size + 32 <= len) {
            const v1: V32 = barcode[size..][0..32].*;
            const conflict1 = (v0 != q_v) & (v1 != q_v) & (v0 != v1);
            if (@reduce(.Or, conflict1)) continue :outer32;

            if (2 * size + 32 <= len) {
                const v2: V32 = barcode[2 * size ..][0..32].*;
                const conflict2 = ((v0 != q_v) & (v2 != q_v) & (v0 != v2)) |
                    ((v1 != q_v) & (v2 != q_v) & (v1 != v2));
                if (@reduce(.Or, conflict2)) continue :outer32;
            }
        }

        var i: usize = 0;
        while (i < size) : (i += 1) {
            var j: usize = i;
            while (j < len and barcode[j] == '?') : (j += size) {}
            if (j < len) {
                const first = barcode[j];
                j += size;
                while (j < len) : (j += size) {
                    const c = barcode[j];
                    if (c != '?' and c != first) continue :outer32;
                }
            }
        }
        return size;
    }
    return len;
}

const NUM_THREADS = 6;

const WorkerCtx = struct {
    chunks: [NUM_THREADS][]const u8 = undefined,
    p1: [NUM_THREADS]usize = .{ 0, 0, 0, 0, 0, 0 },
    flat_bufs: [NUM_THREADS][8192]u8 = undefined,
    flat_lens: [NUM_THREADS]usize = .{ 0, 0, 0, 0, 0, 0 },

    fn run(self: *WorkerCtx, tid: usize) void {
        const slice = self.chunks[tid];
        var flat_len: usize = 0;
        var p1: usize = 0;
        var line_len: usize = 0;
        const buf = &self.flat_bufs[tid];

        for (slice) |c| {
            if (c == '\n') {
                if (line_len > 0) {
                    p1 += instructionsShort(buf[flat_len - line_len .. flat_len]);
                    line_len = 0;
                }
            } else {
                buf[flat_len] = c;
                flat_len += 1;
                line_len += 1;
            }
        }
        if (line_len > 0) {
            p1 += instructionsShort(buf[flat_len - line_len .. flat_len]);
        }

        self.p1[tid] = p1;
        self.flat_lens[tid] = flat_len;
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
        for (1..NUM_THREADS) |t| {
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
        while (self.done_count.load(.acquire) < NUM_THREADS - 1) {
            std.atomic.spinLoopHint();
        }
    }
};

var global_pool: Pool = .{};

pub fn solve(input: []const u8) Result {
    if (input.len < 4096) {
        var flat: [4096]u8 = undefined;
        var flat_len: usize = 0;
        var p1: usize = 0;
        var line_len: usize = 0;
        for (input) |c| {
            if (c == '\n') {
                if (line_len > 0) {
                    p1 += instructionsShort(flat[flat_len - line_len .. flat_len]);
                    line_len = 0;
                }
            } else {
                flat[flat_len] = c;
                flat_len += 1;
                line_len += 1;
            }
        }
        if (line_len > 0) p1 += instructionsShort(flat[flat_len - line_len .. flat_len]);
        return .{ .p1 = p1, .p2 = instructionsLong(flat[0..flat_len]) };
    }

    var ctx: WorkerCtx = undefined;
    var boundaries: [NUM_THREADS + 1]usize = undefined;
    boundaries[0] = 0;
    boundaries[NUM_THREADS] = input.len;
    for (1..NUM_THREADS) |t| {
        var pos = input.len * t / NUM_THREADS;
        while (pos < input.len and input[pos] != '\n') : (pos += 1) {}
        if (pos < input.len) pos += 1;
        boundaries[t] = pos;
    }
    for (0..NUM_THREADS) |t| {
        ctx.chunks[t] = input[boundaries[t]..boundaries[t + 1]];
    }

    global_pool.dispatch(&ctx);

    var p1: usize = 0;
    var flat: [32768]u8 = undefined;
    var flat_len: usize = 0;
    for (0..NUM_THREADS) |t| {
        p1 += ctx.p1[t];
        const fl = ctx.flat_lens[t];
        @memcpy(flat[flat_len..][0..fl], ctx.flat_bufs[t][0..fl]);
        flat_len += fl;
    }

    const p2 = instructionsLong(flat[0..flat_len]);
    return .{ .p1 = p1, .p2 = p2 };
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
