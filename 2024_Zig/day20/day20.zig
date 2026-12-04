const std = @import("std");

const Result = struct {
    p1: u32,
    p2: u32,
};

const PAD: usize = 20;
const MAX_TIME: i32 = 1_000_000_000;

pub fn solve(input: []const u8) Result {
    const line_end = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    var width = line_end;
    const stride = line_end + 1;
    if (line_end > 0 and input[line_end - 1] == '\r') {
        width = line_end - 1;
    }
    const height = if (stride > 0) input.len / stride else 0;

    var start_x: usize = 0;
    var start_y: usize = 0;
    var end_x: usize = 0;
    var end_y: usize = 0;

    for (0..height) |y| {
        const row = input[y * stride .. y * stride + width];
        if (std.mem.indexOfScalar(u8, row, 'S')) |sx| {
            start_x = sx;
            start_y = y;
        }
        if (std.mem.indexOfScalar(u8, row, 'E')) |ex| {
            end_x = ex;
            end_y = y;
        }
    }

    const p_width = width + 2 * PAD;
    const p_height = height + 2 * PAD;
    var time_buf: [40000]i32 = undefined;
    const total_cells = p_width * p_height;
    @memset(time_buf[0..total_cells], MAX_TIME);

    var track_pidx: [16384]usize = undefined;
    var track_len: usize = 0;

    var cx = start_x;
    var cy = start_y;
    var dx: isize = 1;
    var dy: isize = 0;

    const dirs = [_][2]isize{ .{ 1, 0 }, .{ -1, 0 }, .{ 0, 1 }, .{ 0, -1 } };
    for (dirs) |d| {
        const nx: usize = @intCast(@as(isize, @intCast(cx)) + d[0]);
        const ny: usize = @intCast(@as(isize, @intCast(cy)) + d[1]);
        if (input[ny * stride + nx] != '#') {
            dx = d[0];
            dy = d[1];
            break;
        }
    }

    var elapsed: i32 = 0;
    while (cx != end_x or cy != end_y) {
        const pidx = (cy + PAD) * p_width + (cx + PAD);
        time_buf[pidx] = elapsed;
        track_pidx[track_len] = pidx;
        track_len += 1;
        elapsed += 1;

        const opts = [_][2]isize{ .{ dx, dy }, .{ -dy, dx }, .{ dy, -dx } };
        for (opts) |d| {
            const nx: usize = @intCast(@as(isize, @intCast(cx)) + d[0]);
            const ny: usize = @intCast(@as(isize, @intCast(cy)) + d[1]);
            if (input[ny * stride + nx] != '#') {
                dx = d[0];
                dy = d[1];
                cx = nx;
                cy = ny;
                break;
            }
        }
    }
    const end_pidx = (end_y + PAD) * p_width + (end_x + PAD);
    time_buf[end_pidx] = elapsed;
    track_pidx[track_len] = end_pidx;
    track_len += 1;

    // Part 1
    var p1: u32 = 0;
    for (track_pidx[0..track_len]) |pidx| {
        const t1 = time_buf[pidx];
        const tr = time_buf[pidx + 2];
        if (tr != MAX_TIME and @as(i32, @intCast(@abs(t1 - tr))) >= 102) p1 += 1;
        const td = time_buf[pidx + 2 * p_width];
        if (td != MAX_TIME and @as(i32, @intCast(@abs(t1 - td))) >= 102) p1 += 1;
    }

    // Part 2 with comptime-unrolled 8-wide AVX2 contiguous row loads
    const V8 = @Vector(8, i32);
    const max_v: V8 = @splat(MAX_TIME);
    const hundred_v: V8 = @splat(100);
    const ones_v: V8 = @splat(1);
    const zero_v: V8 = @splat(0);
    const base_seq: V8 = .{ 0, 1, 2, 3, 4, 5, 6, 7 };

    var p2_vec: V8 = @splat(0);
    var p2_scalar: u32 = 0;

    for (track_pidx[0..track_len]) |pidx| {
        const t1 = time_buf[pidx];
        const t1_v: V8 = @splat(t1);

        // y_off = 0, x_off in 2..21 (19 elements = 8 + 8 + 3)
        inline for (.{ 2, 10 }) |x_start| {
            const t2_v: V8 = time_buf[pidx + x_start ..][0..8].*;
            const dist_v: V8 = comptime @as(V8, @splat(x_start)) + base_seq;
            const diff_v: V8 = @intCast(@abs(t1_v -% t2_v));
            const ok = (t2_v != max_v) & ((diff_v -% dist_v) >= hundred_v);
            p2_vec += @select(i32, ok, ones_v, zero_v);
        }
        inline for (18..21) |x_off| {
            const t2 = time_buf[pidx + x_off];
            if (t2 != MAX_TIME and @as(i32, @intCast(@abs(t1 - t2))) - @as(i32, @intCast(x_off)) >= 100) {
                p2_scalar += 1;
            }
        }

        // y_off in 1..21 (all offsets & distances comptime-known)
        inline for (1..21) |y_off| {
            const row_base = pidx + y_off * p_width;
            const y_i: i32 = @intCast(y_off);
            const x_min: comptime_int = @as(comptime_int, y_off) - 20;
            const x_max: comptime_int = 21 - @as(comptime_int, y_off);

            comptime var x_off: comptime_int = x_min;
            inline while (x_off + 8 <= x_max) : (x_off += 8) {
                const addr: usize = @intCast(@as(isize, @intCast(row_base)) + x_off);
                const t2_v: V8 = time_buf[addr..][0..8].*;
                const dist_v: V8 = comptime blk: {
                    var d: [8]i32 = undefined;
                    for (0..8) |k| {
                        const xv = x_off + @as(comptime_int, k);
                        d[k] = (if (xv < 0) -xv else xv) + y_i;
                    }
                    break :blk d;
                };
                const diff_v: V8 = @intCast(@abs(t1_v -% t2_v));
                const ok = (t2_v != max_v) & ((diff_v -% dist_v) >= hundred_v);
                p2_vec += @select(i32, ok, ones_v, zero_v);
            }
            inline while (x_off < x_max) : (x_off += 1) {
                const addr: usize = @intCast(@as(isize, @intCast(row_base)) + x_off);
                const t2 = time_buf[addr];
                const dist: i32 = comptime (if (x_off < 0) -x_off else x_off) + y_i;
                if (t2 != MAX_TIME and @as(i32, @intCast(@abs(t1 - t2))) - dist >= 100) {
                    p2_scalar += 1;
                }
            }
        }
    }

    const p2: u32 = p2_scalar + @as(u32, @intCast(@reduce(.Add, p2_vec)));

    return .{ .p1 = p1, .p2 = p2 };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();
    const start = std.Io.Clock.awake.now(io);
    const result = solve(input);
    const end = std.Io.Clock.awake.now(io);
    const elapsed_ns = start.durationTo(end).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / 1000.0;
    std.debug.print("Part 1: {}\n", .{result.p1});
    std.debug.print("Part 2: {}\n", .{result.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
