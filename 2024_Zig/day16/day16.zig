const std = @import("std");

const Result = struct {
    p1: u32,
    p2: u32,
};

const MAX_CELLS = 24576;
const MAX_STATES = MAX_CELLS * 4;
const INF: u32 = std.math.maxInt(u32);
const NONE: u32 = std.math.maxInt(u32);
const BUCKETS: usize = 1024;
const BUCKET_MASK: u32 = BUCKETS - 1;

const Node = struct {
    state: u32,
    next: u32,
};

const BackItem = struct {
    state: u32,
    cost: u32,
};

fn solve(input: []const u8) Result {
    const line_end = std.mem.indexOfScalar(u8, input, '\n') orelse input.len;
    const stride: isize = @intCast(line_end + 1);
    const num_cells = input.len;
    const num_states = num_cells * 4;

    const start_cell: u32 = @intCast(std.mem.indexOfScalar(u8, input, 'S').?);
    const end_cell: u32 = @intCast(std.mem.indexOfScalar(u8, input, 'E').?);

    const dir_offsets = [4]isize{ 1, stride, -1, -stride };

    var dist: [MAX_STATES]u32 = undefined;
    @memset(dist[0..num_states], INF);

    var heads: [BUCKETS]u32 = undefined;
    @memset(&heads, NONE);
    var mask: [16]u64 = @splat(0);

    var nodes: [MAX_STATES]Node = undefined;
    var node_cnt: u32 = 0;

    const start_state: u32 = start_cell << 2;
    dist[start_state] = 0;
    nodes[node_cnt] = .{ .state = start_state, .next = NONE };
    heads[0] = node_cnt;
    node_cnt += 1;
    mask[0] = 1;

    var cur_cost: u32 = 0;
    var cur_bucket: usize = 0;
    var lowest: u32 = INF;

    while (true) {
        if (heads[cur_bucket] == NONE) {
            const word = cur_bucket >> 6;
            const bit: u6 = @truncate(cur_bucket);
            const shifted = mask[word] >> bit;
            var next_bucket: usize = undefined;
            if (shifted != 0) {
                next_bucket = cur_bucket + @ctz(shifted);
            } else {
                var w = (word + 1) & 15;
                var found = false;
                var iter: usize = 0;
                while (iter < 16) : (iter += 1) {
                    if (mask[w] != 0) {
                        next_bucket = (w << 6) + @ctz(mask[w]);
                        found = true;
                        break;
                    }
                    w = (w + 1) & 15;
                }
                if (!found) break;
            }
            const delta: u32 = @intCast((next_bucket -% cur_bucket) & BUCKET_MASK);
            cur_cost += delta;
            cur_bucket = next_bucket;
        }

        if (cur_cost > lowest) break;

        const idx = heads[cur_bucket];
        const next_idx = nodes[idx].next;
        heads[cur_bucket] = next_idx;
        if (next_idx == NONE) {
            mask[cur_bucket >> 6] &= ~(@as(u64, 1) << @as(u6, @truncate(cur_bucket)));
        }

        const state = nodes[idx].state;
        if (dist[state] < cur_cost) continue;

        const cell = state >> 2;
        if (cell == end_cell) {
            lowest = cur_cost;
            continue;
        }

        const dir = state & 3;

        // Forward step (cost + 1)
        const fwd_cell: u32 = @intCast(@as(isize, @intCast(cell)) + dir_offsets[dir]);
        if (input[fwd_cell] != '#') {
            const fwd_state = (fwd_cell << 2) | dir;
            const fwd_cost = cur_cost + 1;
            if (fwd_cost < dist[fwd_state]) {
                dist[fwd_state] = fwd_cost;
                const b: usize = @intCast(fwd_cost & BUCKET_MASK);
                nodes[node_cnt] = .{ .state = fwd_state, .next = heads[b] };
                heads[b] = node_cnt;
                node_cnt += 1;
                mask[b >> 6] |= @as(u64, 1) << @as(u6, @truncate(b));
            }
        }

        // Left turn (cost + 1000)
        const turn_cost = cur_cost + 1000;
        if (turn_cost <= lowest) {
            const left_dir = (dir + 3) & 3;
            const left_fwd: u32 = @intCast(@as(isize, @intCast(cell)) + dir_offsets[left_dir]);
            if (input[left_fwd] != '#') {
                const left_state = (cell << 2) | left_dir;
                if (turn_cost < dist[left_state]) {
                    dist[left_state] = turn_cost;
                    const b: usize = @intCast(turn_cost & BUCKET_MASK);
                    nodes[node_cnt] = .{ .state = left_state, .next = heads[b] };
                    heads[b] = node_cnt;
                    node_cnt += 1;
                    mask[b >> 6] |= @as(u64, 1) << @as(u6, @truncate(b));
                }
            }

            // Right turn (cost + 1000)
            const right_dir = (dir + 1) & 3;
            const right_fwd: u32 = @intCast(@as(isize, @intCast(cell)) + dir_offsets[right_dir]);
            if (input[right_fwd] != '#') {
                const right_state = (cell << 2) | right_dir;
                if (turn_cost < dist[right_state]) {
                    dist[right_state] = turn_cost;
                    const b: usize = @intCast(turn_cost & BUCKET_MASK);
                    nodes[node_cnt] = .{ .state = right_state, .next = heads[b] };
                    heads[b] = node_cnt;
                    node_cnt += 1;
                    mask[b >> 6] |= @as(u64, 1) << @as(u6, @truncate(b));
                }
            }
        }
    }

    // Part 2: Backtrack all shortest paths
    var on_path: [MAX_CELLS]u8 = undefined;
    @memset(on_path[0..num_cells], 0);

    var back_q: [MAX_CELLS * 2]BackItem = undefined;
    var back_len: usize = 0;

    var d: u32 = 0;
    while (d < 4) : (d += 1) {
        const end_state = (end_cell << 2) | d;
        if (dist[end_state] == lowest) {
            back_q[back_len] = .{ .state = end_state, .cost = lowest };
            back_len += 1;
            dist[end_state] = INF;
        }
    }

    var p2: u32 = 0;
    var back_head: usize = 0;
    while (back_head < back_len) : (back_head += 1) {
        const item = back_q[back_head];
        const cell = item.state >> 2;
        if (on_path[cell] == 0) {
            on_path[cell] = 1;
            p2 += 1;
        }
        if (item.cost == 0) continue;

        const dir = item.state & 3;
        const prev_cell: u32 = @intCast(@as(isize, @intCast(cell)) - dir_offsets[dir]);
        const prev_fwd_state = (prev_cell << 2) | dir;
        const prev_fwd_cost = item.cost - 1;
        if (dist[prev_fwd_state] == prev_fwd_cost) {
            back_q[back_len] = .{ .state = prev_fwd_state, .cost = prev_fwd_cost };
            back_len += 1;
            dist[prev_fwd_state] = INF;
        }

        if (item.cost >= 1000) {
            const turn_prev_cost = item.cost - 1000;
            const left_dir = (dir + 3) & 3;
            const left_state = (cell << 2) | left_dir;
            if (dist[left_state] == turn_prev_cost) {
                back_q[back_len] = .{ .state = left_state, .cost = turn_prev_cost };
                back_len += 1;
                dist[left_state] = INF;
            }
            const right_dir = (dir + 1) & 3;
            const right_state = (cell << 2) | right_dir;
            if (dist[right_state] == turn_prev_cost) {
                back_q[back_len] = .{ .state = right_state, .cost = turn_prev_cost };
                back_len += 1;
                dist[right_state] = INF;
            }
        }
    }

    return .{ .p1 = lowest, .p2 = p2 };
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
