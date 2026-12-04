const std = @import("std");

const MAX_DIM = 144;
const MAX_CELLS = MAX_DIM * MAX_DIM;

const Result = struct {
    p1: u32,
    p2: u32,
};

const Candidate = struct {
    bx: u8,
    by: u8,
    sx: u8,
    sy: u8,
};

fn runSingle(
    width: usize,
    stop_up: []const u8,
    stop_right: []const u8,
    stop_down: []const u8,
    stop_left: []const u8,
    stamps: []u16,
    gen: u16,
    bx: usize,
    by: usize,
    sx: usize,
    sy: usize,
    sdir: u8,
) u32 {
    var x = sx;
    var y = sy;
    sw: switch (sdir) {
        0 => {
            const idx = y * width + x;
            if (stamps[idx] == gen) return 1;
            stamps[idx] = gen;
            const bstop: usize = if (x == bx and by < y) by + 1 else 0;
            const ny: usize = @max(@as(usize, stop_up[idx]), bstop);
            if (ny == 0) return 0;
            y = ny;
            continue :sw 1;
        },
        1 => {
            const idx = y * width + x;
            const bstop: usize = if (y == by and bx > x) bx - 1 else 255;
            const nx: usize = @min(@as(usize, stop_right[idx]), bstop);
            if (nx == 255) return 0;
            x = nx;
            continue :sw 2;
        },
        2 => {
            const idx = y * width + x;
            const bstop: usize = if (x == bx and by > y) by - 1 else 255;
            const ny: usize = @min(@as(usize, stop_down[idx]), bstop);
            if (ny == 255) return 0;
            y = ny;
            continue :sw 3;
        },
        else => {
            const idx = y * width + x;
            const bstop: usize = if (y == by and bx < x) bx + 1 else 0;
            const nx: usize = @max(@as(usize, stop_left[idx]), bstop);
            if (nx == 0) return 0;
            x = nx;
            continue :sw 0;
        },
    }
}

fn runDual(
    width: usize,
    stop_up: []const u8,
    stop_right: []const u8,
    stop_down: []const u8,
    stop_left: []const u8,
    stamps: []u16,
    gen_a: u16,
    gen_b: u16,
    c0: Candidate,
    c1: Candidate,
    sdir: u8,
) u32 {
    const bx0: usize = c0.bx;
    const by0: usize = c0.by;
    const bx1: usize = c1.bx;
    const by1: usize = c1.by;
    var x0: usize = c0.sx;
    var y0: usize = c0.sy;
    var x1: usize = c1.sx;
    var y1: usize = c1.sy;

    sw: switch (sdir) {
        0 => {
            const idx0 = y0 * width + x0;
            const idx1 = y1 * width + x1;
            const hit0 = stamps[idx0] == gen_a;
            const hit1 = stamps[idx1] == gen_b;
            if (hit0 or hit1) {
                var res: u32 = 0;
                if (hit0) {
                    res += 1;
                } else {
                    res += runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_a, bx0, by0, x0, y0, 0);
                }
                if (hit1) {
                    res += 1;
                } else {
                    res += runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_b, bx1, by1, x1, y1, 0);
                }
                return res;
            }
            stamps[idx0] = gen_a;
            stamps[idx1] = gen_b;
            const b0: usize = if (x0 == bx0 and by0 < y0) by0 + 1 else 0;
            const b1: usize = if (x1 == bx1 and by1 < y1) by1 + 1 else 0;
            const ny0: usize = @max(@as(usize, stop_up[idx0]), b0);
            const ny1: usize = @max(@as(usize, stop_up[idx1]), b1);
            if (ny0 == 0) {
                if (ny1 == 0) return 0;
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_b, bx1, by1, x1, ny1, 1);
            }
            if (ny1 == 0) {
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_a, bx0, by0, x0, ny0, 1);
            }
            y0 = ny0;
            y1 = ny1;
            continue :sw 1;
        },
        1 => {
            const idx0 = y0 * width + x0;
            const idx1 = y1 * width + x1;
            const b0: usize = if (y0 == by0 and bx0 > x0) bx0 - 1 else 255;
            const b1: usize = if (y1 == by1 and bx1 > x1) bx1 - 1 else 255;
            const nx0: usize = @min(@as(usize, stop_right[idx0]), b0);
            const nx1: usize = @min(@as(usize, stop_right[idx1]), b1);
            if (nx0 == 255) {
                if (nx1 == 255) return 0;
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_b, bx1, by1, nx1, y1, 2);
            }
            if (nx1 == 255) {
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_a, bx0, by0, nx0, y0, 2);
            }
            x0 = nx0;
            x1 = nx1;
            continue :sw 2;
        },
        2 => {
            const idx0 = y0 * width + x0;
            const idx1 = y1 * width + x1;
            const b0: usize = if (x0 == bx0 and by0 > y0) by0 - 1 else 255;
            const b1: usize = if (x1 == bx1 and by1 > y1) by1 - 1 else 255;
            const ny0: usize = @min(@as(usize, stop_down[idx0]), b0);
            const ny1: usize = @min(@as(usize, stop_down[idx1]), b1);
            if (ny0 == 255) {
                if (ny1 == 255) return 0;
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_b, bx1, by1, x1, ny1, 3);
            }
            if (ny1 == 255) {
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_a, bx0, by0, x0, ny0, 3);
            }
            y0 = ny0;
            y1 = ny1;
            continue :sw 3;
        },
        else => {
            const idx0 = y0 * width + x0;
            const idx1 = y1 * width + x1;
            const b0: usize = if (y0 == by0 and bx0 < x0) bx0 + 1 else 0;
            const b1: usize = if (y1 == by1 and bx1 < x1) bx1 + 1 else 0;
            const nx0: usize = @max(@as(usize, stop_left[idx0]), b0);
            const nx1: usize = @max(@as(usize, stop_left[idx1]), b1);
            if (nx0 == 0) {
                if (nx1 == 0) return 0;
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_b, bx1, by1, nx1, y1, 0);
            }
            if (nx1 == 0) {
                return runSingle(width, stop_up, stop_right, stop_down, stop_left, stamps, gen_a, bx0, by0, nx0, y0, 0);
            }
            x0 = nx0;
            x1 = nx1;
            continue :sw 0;
        },
    }
}

fn solve(input: []const u8) Result {
    const line_end = std.mem.indexOfScalar(u8, input, '\n') orelse 0;
    var width = line_end;
    const stride = line_end + 1;
    if (line_end > 0 and input[line_end - 1] == '\r') {
        width = line_end - 1;
    }
    const height = if (stride > 0) input.len / stride else 0;
    if (width == 0 or height == 0) return Result{ .p1 = 0, .p2 = 0 };

    const size = width * height;

    var stop_up: [MAX_CELLS]u8 = undefined;
    var stop_down: [MAX_CELLS]u8 = undefined;
    var stop_left: [MAX_CELLS]u8 = undefined;
    var stop_right: [MAX_CELLS]u8 = undefined;

    var start_x: usize = 0;
    var start_y: usize = 0;

    var last_col: [MAX_DIM]u8 = @splat(0);

    for (0..height) |y| {
        const row_in = input[y * stride ..][0..width];
        const row_off = y * width;
        var last_l: u8 = 0;
        for (0..width) |x| {
            const idx = row_off + x;
            stop_left[idx] = last_l;
            stop_up[idx] = last_col[x];
            const ch = row_in[x];
            if (ch == '#') {
                last_l = @intCast(x + 1);
                last_col[x] = @intCast(y + 1);
            } else if (ch == '^') {
                start_x = x;
                start_y = y;
            }
        }
        var last_r: u8 = 255;
        var xr: usize = width;
        while (xr > 0) {
            xr -= 1;
            stop_right[row_off + xr] = last_r;
            if (row_in[xr] == '#') {
                last_r = @intCast(xr - 1);
            }
        }
    }

    var last_col_down: [MAX_DIM]u8 = @splat(255);
    var yr: usize = height;
    while (yr > 0) {
        yr -= 1;
        const row_in = input[yr * stride ..][0..width];
        const row_off = yr * width;
        for (0..width) |x| {
            stop_down[row_off + x] = last_col_down[x];
            if (row_in[x] == '#') {
                last_col_down[x] = @intCast(yr - 1);
            }
        }
    }

    var visited: [MAX_CELLS]u8 = undefined;
    @memset(visited[0..size], 0);

    var buckets: [4][4096]Candidate = undefined;
    var bucket_len: [4]usize = .{ 0, 0, 0, 0 };

    var cx: usize = start_x;
    var cy: usize = start_y;
    var dir: u8 = 0;
    visited[start_y * width + start_x] = 1;
    var p1: u32 = 1;

    while (true) {
        var nx: usize = cx;
        var ny: usize = cy;
        switch (dir) {
            0 => {
                if (cy == 0) break;
                ny = cy - 1;
            },
            1 => {
                if (cx + 1 == width) break;
                nx = cx + 1;
            },
            2 => {
                if (cy + 1 == height) break;
                ny = cy + 1;
            },
            else => {
                if (cx == 0) break;
                nx = cx - 1;
            },
        }
        if (input[ny * stride + nx] == '#') {
            dir = (dir + 1) & 3;
        } else {
            const nidx = ny * width + nx;
            if (visited[nidx] == 0) {
                visited[nidx] = 1;
                p1 += 1;
                const sdir = (dir + 1) & 3;
                const blen = bucket_len[sdir];
                buckets[sdir][blen] = .{
                    .bx = @intCast(nx),
                    .by = @intCast(ny),
                    .sx = @intCast(cx),
                    .sy = @intCast(cy),
                };
                bucket_len[sdir] = blen + 1;
            }
            cx = nx;
            cy = ny;
        }
    }

    var stamps: [MAX_CELLS]u16 = undefined;
    @memset(stamps[0..size], 0);
    var gen: u16 = 0;
    var loops: u32 = 0;

    for (0..4) |sdir| {
        const len = bucket_len[sdir];
        const cands = buckets[sdir][0..len];
        var i: usize = 0;
        while (i + 1 < len) : (i += 2) {
            if (gen >= 65533) {
                @memset(stamps[0..size], 0);
                gen = 0;
            }
            const gen_a = gen + 1;
            const gen_b = gen + 2;
            gen += 2;
            loops += runDual(
                width,
                stop_up[0..size],
                stop_right[0..size],
                stop_down[0..size],
                stop_left[0..size],
                stamps[0..size],
                gen_a,
                gen_b,
                cands[i],
                cands[i + 1],
                @intCast(sdir),
            );
        }
        if (i < len) {
            if (gen >= 65534) {
                @memset(stamps[0..size], 0);
                gen = 0;
            }
            gen += 1;
            loops += runSingle(
                width,
                stop_up[0..size],
                stop_right[0..size],
                stop_down[0..size],
                stop_left[0..size],
                stamps[0..size],
                gen,
                cands[i].bx,
                cands[i].by,
                cands[i].sx,
                cands[i].sy,
                @intCast(sdir),
            );
        }
    }

    return Result{ .p1 = p1, .p2 = loops };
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
