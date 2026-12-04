const std = @import("std");

const Result = struct { p1: usize, p2: usize };

const Pair = struct { i: u16, j: u16, dist: u32 };

const BUCKETS: usize = 4;
const SIZE: u32 = 10_000 * 10_000;
const LIMIT_DIST: u32 = BUCKETS * SIZE;

fn lessThan(_: void, a: Pair, b: Pair) bool {
    return a.dist < b.dist;
}

inline fn find(parent: *[1024]u16, x: u16) u16 {
    var cur = x;
    while (parent[cur] != cur) {
        const p = parent[cur];
        parent[cur] = parent[p];
        cur = p;
    }
    return cur;
}

pub fn solve(input: []const u8) Result {
    var bx: [1024]i32 = undefined;
    var by: [1024]i32 = undefined;
    var bz: [1024]i32 = undefined;
    var box_count: usize = 0;

    var idx: usize = 0;
    while (idx < input.len) {
        var vals: [3]i32 = undefined;
        var v: usize = 0;
        while (v < 3) : (v += 1) {
            while (idx < input.len and input[idx] < '0') : (idx += 1) {}
            if (idx >= input.len) break;
            var val: i32 = 0;
            while (idx < input.len and input[idx] >= '0' and input[idx] <= '9') : (idx += 1) {
                val = val * 10 + @as(i32, input[idx] - '0');
            }
            vals[v] = val;
        }
        if (v < 3) break;
        bx[box_count] = vals[0];
        by[box_count] = vals[1];
        bz[box_count] = vals[2];
        box_count += 1;
    }

    var buckets: [BUCKETS][8192]Pair = undefined;
    var bucket_lens: [BUCKETS]usize = .{ 0, 0, 0, 0 };

    const V8 = @Vector(8, i32);
    const V8u = @Vector(8, u32);
    const limit_v: V8u = @splat(LIMIT_DIST);

    for (0..box_count) |left| {
        const lx: V8 = @splat(bx[left]);
        const ly: V8 = @splat(by[left]);
        const lz: V8 = @splat(bz[left]);

        var right: usize = left + 1;
        while (right + 8 <= box_count) : (right += 8) {
            const rx: V8 = bx[right..][0..8].*;
            const ry: V8 = by[right..][0..8].*;
            const rz: V8 = bz[right..][0..8].*;

            const dx = rx -% lx;
            const dy = ry -% ly;
            const dz = rz -% lz;

            const max_coord: V8u = @splat(20_000);
            const in_box = (@abs(dx) < max_coord) & (@abs(dy) < max_coord) & (@abs(dz) < max_coord);
            const dist_v: V8u = @bitCast(dx *% dx +% dy *% dy +% dz *% dz);
            const ok = in_box & (dist_v < limit_v);
            const ok_i32: V8 = @select(i32, ok, @as(V8, @splat(-1)), @as(V8, @splat(0)));
            var mask: u32 = asm ("vpmovmskb %[m], %[out]"
                : [out] "=r" (-> u32),
                : [m] "x" (@as(@Vector(32, i8), @bitCast(ok_i32))),
            ) & 0x11111111;

            if (mask != 0) {
                const dist_arr: [8]u32 = dist_v;
                while (mask != 0) {
                    const k = @ctz(mask) >> 2;
                    const d = dist_arr[k];
                    const b_idx = d / SIZE;
                    const pos = bucket_lens[b_idx];
                    buckets[b_idx][pos] = .{ .i = @intCast(left), .j = @intCast(right + k), .dist = d };
                    bucket_lens[b_idx] = pos + 1;
                    mask &= mask - 1;
                }
            }
        }

        while (right < box_count) : (right += 1) {
            const dx: i64 = bx[right] - bx[left];
            const dy: i64 = by[right] - by[left];
            const dz: i64 = bz[right] - bz[left];
            const d64: u64 = @intCast(dx * dx + dy * dy + dz * dz);
            if (d64 < LIMIT_DIST) {
                const d: u32 = @intCast(d64);
                const b_idx = d / SIZE;
                const pos = bucket_lens[b_idx];
                buckets[b_idx][pos] = .{ .i = @intCast(left), .j = @intCast(right), .dist = d };
                bucket_lens[b_idx] = pos + 1;
            }
        }
    }

    for (0..BUCKETS) |b| {
        std.mem.sortUnstable(Pair, buckets[b][0..bucket_lens[b]], {}, lessThan);
    }

    var parent: [1024]u16 = undefined;
    var size: [1024]u16 = undefined;
    for (0..box_count) |k| {
        parent[k] = @intCast(k);
        size[k] = 1;
    }

    var p1: usize = 0;
    var p2: usize = 0;
    var taken: usize = 0;

    outer: for (0..BUCKETS) |b| {
        for (buckets[b][0..bucket_lens[b]]) |pair| {
            var x = find(&parent, pair.i);
            var y = find(&parent, pair.j);
            if (x != y) {
                if (size[x] < size[y]) {
                    const tmp = x;
                    x = y;
                    y = tmp;
                }
                parent[y] = x;
                size[x] += size[y];
                if (size[x] == box_count) {
                    p2 = @as(usize, @intCast(bx[pair.i])) * @as(usize, @intCast(bx[pair.j]));
                    break :outer;
                }
            }
            taken += 1;
            if (taken == 1000) {
                var top = [_]usize{ 0, 0, 0 };
                for (0..box_count) |k| {
                    if (parent[k] != k) continue;
                    const s: usize = size[k];
                    if (s > top[0]) {
                        top[2] = top[1];
                        top[1] = top[0];
                        top[0] = s;
                    } else if (s > top[1]) {
                        top[2] = top[1];
                        top[1] = s;
                    } else if (s > top[2]) {
                        top[2] = s;
                    }
                }
                p1 = top[0] * top[1] * top[2];
            }
        }
    }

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
