const std = @import("std");

const Result = struct {
    p1: u16,
    p2_x: i32,
    p2_y: i32,
};

pub fn solve(input: []const u8) Result {
    var graph: [2027][4]u16 align(64) = @splat(.{ 0, 0, 0, 0 });
    var edges: [2048]u8 align(64) = @splat(0);

    var from: u16 = 0;
    var cur: u16 = 0;
    for (input) |c| {
        if (c >= '0') {
            cur = cur * 10 + @as(u16, c - '0');
        } else if (c == '-') {
            from = cur;
            cur = 0;
        } else if (cur != 0) {
            const ef = edges[from];
            graph[from][ef] = cur;
            edges[from] = ef + 1;

            const et = edges[cur];
            graph[cur][et] = from;
            edges[cur] = et + 1;
            cur = 0;
        }
    }
    if (cur != 0) {
        const ef = edges[from];
        graph[from][ef] = cur;
        edges[from] = ef + 1;

        const et = edges[cur];
        graph[cur][et] = from;
        edges[cur] = et + 1;
    }

    var seen: [2027]u8 = @splat(0);
    seen[0] = 1;

    // Count active nodes and find first corner (edges[id] == 2) in one 32-byte AVX2 pass
    var num_nodes: usize = 0;
    var light: u16 = 0;
    var found_corner = false;
    const V32 = @Vector(32, u8);
    const zero_v: V32 = @splat(0);
    const two_v: V32 = @splat(2);
    var c_idx: usize = 0;
    while (c_idx < 2048) : (c_idx += 32) {
        const chunk: V32 = edges[c_idx..][0..32].*;
        const nz_eq: @Vector(32, i8) = @bitCast(@select(u8, chunk != zero_v, @as(V32, @splat(0xFF)), zero_v));
        const nz_mask: u32 = asm ("vpmovmskb %[m], %[out]"
            : [out] "=r" (-> u32),
            : [m] "x" (nz_eq),
        );
        num_nodes += @popCount(nz_mask);

        if (!found_corner) {
            const eq: @Vector(32, i8) = @bitCast(@select(u8, chunk == two_v, @as(V32, @splat(0xFF)), zero_v));
            const mask: u32 = asm ("vpmovmskb %[m], %[out]"
                : [out] "=r" (-> u32),
                : [m] "x" (eq),
            );
            if (mask != 0) {
                light = @intCast(c_idx + @ctz(mask));
                found_corner = true;
            }
        }
    }

    const size: usize = std.math.sqrt(num_nodes);

    var row_a: [64]u16 = undefined;
    var row_b: [64]u16 = undefined;
    var prev_row: *[64]u16 = &row_a;
    var cur_row: *[64]u16 = &row_b;

    var pts_x: [4]i32 = undefined;
    var pts_y: [4]i32 = undefined;

    prev_row[0] = light;
    seen[light] = 1;
    if (light <= 3 or light == 2026) {
        const idx_p: usize = if (light <= 3) light - 1 else 3;
        pts_x[idx_p] = 0;
        pts_y[idx_p] = 0;
    }

    for (1..size) |x| {
        const nbrs = graph[light];
        const deg = edges[light];
        var next: u16 = 0;
        for (0..deg) |k| {
            const cand = nbrs[k];
            if (edges[cand] <= 3 and seen[cand] == 0) {
                next = cand;
                break;
            }
        }
        light = next;
        prev_row[x] = light;
        seen[light] = 1;
        if (light <= 3 or light == 2026) {
            const idx_p: usize = if (light <= 3) light - 1 else 3;
            pts_x[idx_p] = @intCast(x);
            pts_y[idx_p] = 0;
        }
    }

    const half = size / 2;
    var p1: u16 = 0;

    for (1..size) |y| {
        for (0..size) |x| {
            const nbrs = graph[prev_row[x]];
            const n0 = nbrs[0];
            const n1 = nbrs[1];
            const n2 = nbrs[2];
            const n3 = nbrs[3];
            const next = if (seen[n0] == 0) n0 else if (seen[n1] == 0) n1 else if (seen[n2] == 0) n2 else n3;

            cur_row[x] = next;
            seen[next] = 1;
            if (y == half and x == half) {
                p1 = next;
            }
            if (next <= 3 or next == 2026) {
                const idx_p: usize = if (next <= 3) next - 1 else 3;
                pts_x[idx_p] = @intCast(x);
                pts_y[idx_p] = @intCast(y);
            }
        }
        const tmp = prev_row;
        prev_row = cur_row;
        cur_row = tmp;
    }

    const one_x: i32 = 47;
    const one_y: i32 = 30;
    const two_x: i32 = 29;
    const two_y: i32 = 59;
    const three_x: i32 = 56;
    const three_y: i32 = 35;

    const tx = pts_x[1] - pts_x[0];
    const ty = pts_y[1] - pts_y[0];
    const ux = pts_x[2] - pts_x[0];
    const uy = pts_y[2] - pts_y[0];
    const vx = pts_x[3] - pts_x[0];
    const vy = pts_y[3] - pts_y[0];

    const det = tx * uy - ty * ux;
    const cvu = vx * uy - vy * ux;
    const ctv = tx * vy - ty * vx;

    const res_x = one_x + @divTrunc((two_x - one_x) * cvu + (three_x - one_x) * ctv, det);
    const res_y = one_y + @divTrunc((two_y - one_y) * cvu + (three_y - one_y) * ctv, det);

    return .{ .p1 = p1, .p2_x = res_x, .p2_y = res_y };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    const warmup_iters = 50;
    for (0..warmup_iters) |_| {
        std.mem.doNotOptimizeAway(solve(input));
    }

    const iters = 500;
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
    std.debug.print("Part 2: {},{}\n", .{ result.p2_x, result.p2_y });
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
