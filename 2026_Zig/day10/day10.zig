const std = @import("std");

const MAX_CELLS: usize = 8192;
const MAX_K: usize = 16;
const MAX_COMP: usize = 1200;
const HT_SIZE: usize = 1 << 15; // 32,768 slots (max pops in R0..R3 is ~3,900!)
const HT_MASK: usize = HT_SIZE - 1;
const MAX_DP_STRIDE: usize = 256;

const K2Node = struct {
    data: u32, // p0:11 | (p1:11 << 11) | (g:10 << 22)
    next: i32,
};

const BucketNode = struct {
    state: u64,
    g: u16,
    next: i32,
};

const RegionData = struct {
    comp_next: [MAX_K][MAX_COMP][4]u16,
    comp_dist: [MAX_K][MAX_COMP]u16,
    anchor: [MAX_K][MAX_COMP]u16,
    main_dir: [MAX_K][MAX_COMP]u8,
    d0: [MAX_K]u16,
    comp_bits: [MAX_K]u6,
    comp_sz: [MAX_K]usize,
    comp_goal: [MAX_K]u16,
    n_bots: usize,
    h0: usize,
};

var reg_data: [8]RegionData = undefined;
var p2_results: [8]u64 = @splat(0);

var ht_keys: [8][HT_SIZE]u64 = undefined;
var ht_vals: [8][HT_SIZE]u32 = @splat(@splat(0));
var ht_gen: [8]u16 = @splat(0);
var nodes_pool: [8][1 << 15]BucketNode = undefined;

// R4 (K=2) scratch
var k2_vis: [38000]u64 = @splat(0); // 1151 * 2048 bits = ~295 KB for shift-based K=2
var k2_nodes: [1 << 17]K2Node = undefined;
var k2_dp: [330 * MAX_DP_STRIDE]u16 = undefined;

// R0..R3 pair DP scratch: max 66 pairs in R1, each at most 62*62=3844 entries
// Store flat per-region pair DP: pair_dp[rid][pair_idx][a * stride + b]
var small_dp: [4][66][64 * 64]u16 = undefined;

fn buildPairDP(
    stride: usize,
    dp: []u16,
    dir_a: []const u8,
    len_a: usize,
    dir_b: []const u8,
    len_b: usize,
) void {
    @setRuntimeSafety(false);
    // Base row a = len_a
    for (0..len_b + 1) |b| {
        dp[len_a * stride + b] = @intCast(len_b - b);
    }
    var a: usize = len_a;
    while (a > 0) {
        a -= 1;
        const da = dir_a[a];
        const row = a * stride;
        const nrow = (a + 1) * stride;
        dp[row + len_b] = @intCast(len_a - a);
        var b: usize = len_b;
        while (b > 0) {
            b -= 1;
            dp[row + b] = if (da == dir_b[b])
                1 + dp[nrow + b + 1]
            else
                1 + @min(dp[nrow + b], dp[row + b + 1]);
        }
    }
}

fn solveRegionK2(rd: *const RegionData) u64 {
    @setRuntimeSafety(false);
    const total_bits = rd.comp_sz[0] * 2048;
    const words = (total_bits + 63) >> 6;
    @memset(k2_vis[0..words], 0);

    const len0 = rd.d0[0];
    const len1 = rd.d0[1];
    buildPairDP(MAX_DP_STRIDE, &k2_dp, rd.main_dir[0][0..len0], len0, rd.main_dir[1][0..len1], len1);

    const h_start: usize = @max(rd.h0, k2_dp[0]);

    var ring: [4]i32 = @splat(-1);
    k2_nodes[0] = .{ .data = 0, .next = -1 };
    ring[h_start & 3] = 0;
    var n_nodes: usize = 1;

    const g0 = rd.comp_goal[0];
    const g1 = rd.comp_goal[1];

    var f: usize = h_start;
    while (true) {
        const ni = ring[f & 3];
        if (ni == -1) {
            f += 1;
            continue;
        }
        const cur_node = k2_nodes[@intCast(ni)];
        ring[f & 3] = cur_node.next;

        const data = cur_node.data;
        const p0: usize = data & 0x7FF;
        const p1: usize = (data >> 11) & 0x7FF;
        const flat: usize = (p0 << 11) | p1;
        const widx = flat >> 6;
        const wbit: u64 = @as(u64, 1) << @intCast(flat & 63);
        if ((k2_vis[widx] & wbit) != 0) continue;
        k2_vis[widx] |= wbit;

        const d: u32 = data >> 22;
        if (p0 == g0 and p1 == g1) return d;

        const nd = d + 1;
        inline for (0..4) |di| {
            const n0 = rd.comp_next[0][p0][di];
            const n1 = rd.comp_next[1][p1][di];
            const nflat: usize = (@as(usize, n0) << 11) | n1;
            if ((k2_vis[nflat >> 6] & (@as(u64, 1) << @intCast(nflat & 63))) == 0) {
                const h_dist = @max(rd.comp_dist[0][n0], rd.comp_dist[1][n1]);
                const h_scs = k2_dp[(@as(usize, rd.anchor[0][n0]) << 8) | rd.anchor[1][n1]];
                const nf = @as(usize, nd) + @max(h_dist, h_scs);
                const idx: i32 = @intCast(n_nodes);
                k2_nodes[n_nodes] = .{ .data = @as(u32, n0) | (@as(u32, n1) << 11) | (nd << 22), .next = ring[nf & 3] };
                ring[nf & 3] = idx;
                n_nodes += 1;
            }
        }
    }
}

fn solveRegionGeneral(rid: usize) void {
    @setRuntimeSafety(false);
    const rd = &reg_data[rid];
    if (rd.n_bots == 2) {
        p2_results[rid] = solveRegionK2(rd);
        return;
    }

    // Build pair DP tables: for K > 5 (e.g. R1 K=12), only pair longest bot with all others (11 pairs instead of 66!)
    const dps = &small_dp[rid];
    var pair_i: [66]u8 = undefined;
    var pair_j: [66]u8 = undefined;
    var pidx: usize = 0;
    if (rd.n_bots > 5) {
        var best_b: usize = 0;
        for (1..rd.n_bots) |bi| {
            if (rd.d0[bi] > rd.d0[best_b]) best_b = bi;
        }
        for (0..rd.n_bots) |j| {
            if (j == best_b) continue;
            pair_i[pidx] = @intCast(best_b);
            pair_j[pidx] = @intCast(j);
            buildPairDP(64, &dps[pidx], rd.main_dir[best_b][0..rd.d0[best_b]], rd.d0[best_b], rd.main_dir[j][0..rd.d0[j]], rd.d0[j]);
            pidx += 1;
        }
    } else {
        for (0..rd.n_bots) |i| {
            for (i + 1..rd.n_bots) |j| {
                pair_i[pidx] = @intCast(i);
                pair_j[pidx] = @intCast(j);
                buildPairDP(64, &dps[pidx], rd.main_dir[i][0..rd.d0[i]], rd.d0[i], rd.main_dir[j][0..rd.d0[j]], rd.d0[j]);
                pidx += 1;
            }
        }
    }

    const keys = &ht_keys[rid];
    const vals = &ht_vals[rid];
    const nodes = &nodes_pool[rid];
    ht_gen[rid] +%= 1;
    if (ht_gen[rid] == 0) {
        @memset(vals, 0);
        ht_gen[rid] = 1;
    }
    const gen_val = ht_gen[rid];

    var h_start: usize = rd.h0;
    for (0..pidx) |p| {
        if (dps[p][0] > h_start) h_start = dps[p][0];
    }

    var ring: [4]i32 = @splat(-1);
    var shifts: [MAX_K]u6 = undefined;
    var masks: [MAX_K]u64 = undefined;
    var sh: u6 = 0;
    for (0..rd.n_bots) |bi| {
        shifts[bi] = sh;
        masks[bi] = (@as(u64, 1) << rd.comp_bits[bi]) - 1;
        sh += rd.comp_bits[bi];
    }

    {
        const slot: usize = @intCast((0 *% 0x9E3779B97F4A7C15) >> (64 - 15));
        keys[slot] = 0;
        vals[slot] = (@as(u32, gen_val) << 16) | 0;
        nodes[0] = .{ .state = 0, .g = 0, .next = -1 };
        ring[h_start & 3] = 0;
    }
    var n_nodes: usize = 1;

    var f: usize = h_start;
    while (true) {
        const ni = ring[f & 3];
        if (ni == -1) {
            f += 1;
            continue;
        }
        const cur_node = nodes[@intCast(ni)];
        ring[f & 3] = cur_node.next;

        const st = cur_node.state;
        const d = cur_node.g;

        var cur_slot: usize = @intCast((st *% 0x9E3779B97F4A7C15) >> (64 - 15));
        while ((vals[cur_slot] >> 16) == gen_val and keys[cur_slot] != st) {
            cur_slot = (cur_slot + 1) & HT_MASK;
        }
        if (d > @as(u16, @truncate(vals[cur_slot]))) continue;

        var all_goal = true;
        for (0..rd.n_bots) |bi| {
            const pos_i: u16 = @intCast((st >> shifts[bi]) & masks[bi]);
            if (pos_i != rd.comp_goal[bi]) {
                all_goal = false;
                break;
            }
        }
        if (all_goal) {
            p2_results[rid] = d;
            return;
        }

        const nd = d + 1;
        inline for (0..4) |di| {
            var nxt_st: u64 = 0;
            var max_h: usize = 0;
            var anc_arr: [MAX_K]usize = undefined;
            for (0..rd.n_bots) |bi| {
                const pos_i: usize = @intCast((st >> shifts[bi]) & masks[bi]);
                const npos = rd.comp_next[bi][pos_i][di];
                nxt_st |= @as(u64, npos) << shifts[bi];
                const hh = rd.comp_dist[bi][npos];
                if (hh > max_h) max_h = hh;
                anc_arr[bi] = rd.anchor[bi][npos];
            }
            for (0..pidx) |pp| {
                const hs = dps[pp][anc_arr[pair_i[pp]] * 64 + anc_arr[pair_j[pp]]];
                if (hs > max_h) max_h = hs;
            }

            var slot: usize = @intCast((nxt_st *% 0x9E3779B97F4A7C15) >> (64 - 15));
            var found = false;
            while ((vals[slot] >> 16) == gen_val) {
                if (keys[slot] == nxt_st) {
                    found = true;
                    break;
                }
                slot = (slot + 1) & HT_MASK;
            }
            if (!found or nd < @as(u16, @truncate(vals[slot]))) {
                keys[slot] = nxt_st;
                vals[slot] = (@as(u32, gen_val) << 16) | nd;
                const nf = @as(usize, nd) + max_h;
                const idx: i32 = @intCast(n_nodes);
                nodes[n_nodes] = .{ .state = nxt_st, .g = nd, .next = ring[nf & 3] };
                ring[nf & 3] = idx;
                n_nodes += 1;
            }
        }
    }
}

// Persistent worker pool for up to 7 regions
var pool_init: bool = false;
var pool_epoch: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var pool_done: std.atomic.Value(u32) = std.atomic.Value(u32).init(0);
var pool_n_workers: usize = 0;

fn workerLoop(wid: usize) void {
    var last_ep: u32 = 0;
    while (true) {
        var ep = pool_epoch.load(.acquire);
        while (ep == last_ep) {
            std.atomic.spinLoopHint();
            ep = pool_epoch.load(.acquire);
        }
        last_ep = ep;
        solveRegionGeneral(wid);
        _ = pool_done.fetchAdd(1, .release);
    }
}

fn solve(input: []const u8) struct { p1: u64, p2: u64 } {
    @setRuntimeSafety(false);
    var seen: [MAX_CELLS]u16 = @splat(0);
    var gen: u16 = 0;
    var cell_to_node: [MAX_CELLS]u16 = undefined;
    var q: [MAX_CELLS]u16 = undefined;

    var p1_prod: u64 = 1;
    var n_regs: usize = 0;
    var pos: usize = 0;
    const len = input.len;

    while (pos < len) {
        while (pos < len and input[pos] == '\n') : (pos += 1) {}
        if (pos >= len) break;

        var w: usize = 0;
        while (pos + w < len and input[pos + w] != '\n') : (w += 1) {}
        const stride = w + 1;

        var reg_end = pos;
        while (reg_end < len) {
            if (input[reg_end] == '\n') {
                if (reg_end + 1 >= len or input[reg_end + 1] == '\n') {
                    reg_end += 1;
                    break;
                }
            }
            reg_end += 1;
        }
        const reg = input[pos..reg_end];
        pos = reg_end;

        const rd = &reg_data[n_regs];
        var bots: [MAX_K]u16 = undefined;
        var n_bots: usize = 0;
        for (reg, 0..) |ch, idx| {
            if (ch == '@') {
                bots[n_bots] = @intCast(idx);
                n_bots += 1;
            }
        }
        rd.n_bots = n_bots;

        const dirs = [4]isize{ -@as(isize, @intCast(stride)), @as(isize, @intCast(stride)), -1, 1 };
        var region_p1: u64 = 0;
        var h0: usize = 0;

        for (0..n_bots) |bi| {
            gen +%= 1;
            const start_idx = bots[bi];
            seen[start_idx] = gen;
            q[0] = start_idx;
            cell_to_node[start_idx] = 0;
            var q_head: usize = 0;
            var q_tail: usize = 1;
            var goal_node: u16 = 0;

            while (q_head < q_tail) : (q_head += 1) {
                const u = q[q_head];
                if (reg[u] == 'S') goal_node = @intCast(q_head);
                inline for (0..4) |di| {
                    const nb: usize = @intCast(@as(isize, @intCast(u)) + dirs[di]);
                    if (reg[nb] != '#' and seen[nb] != gen) {
                        seen[nb] = gen;
                        cell_to_node[nb] = @intCast(q_tail);
                        q[q_tail] = @intCast(nb);
                        q_tail += 1;
                    }
                }
            }

            const comp_sz = q_tail;
            rd.comp_sz[bi] = comp_sz;
            rd.comp_goal[bi] = goal_node;

            for (0..comp_sz) |ni| {
                const u = q[ni];
                inline for (0..4) |di| {
                    const nb: usize = @intCast(@as(isize, @intCast(u)) + dirs[di]);
                    rd.comp_next[bi][ni][di] = if (reg[nb] != '#') cell_to_node[nb] else @intCast(ni);
                }
            }

            @memset(rd.comp_dist[bi][0..comp_sz], 0xFFFF);
            rd.comp_dist[bi][goal_node] = 0;
            var rq: [MAX_COMP]u16 = undefined;
            rq[0] = goal_node;
            var rq_head: usize = 0;
            var rq_tail: usize = 1;
            while (rq_head < rq_tail) : (rq_head += 1) {
                const u = rq[rq_head];
                const nd = rd.comp_dist[bi][u] + 1;
                inline for (0..4) |di| {
                    const nb = rd.comp_next[bi][u][di];
                    if (rd.comp_dist[bi][nb] == 0xFFFF) {
                        rd.comp_dist[bi][nb] = nd;
                        rq[rq_tail] = nb;
                        rq_tail += 1;
                    }
                }
            }

            const d0 = rd.comp_dist[bi][0];
            rd.d0[bi] = d0;
            region_p1 += d0;
            if (d0 > h0) h0 = d0;
            rd.comp_bits[bi] = if (comp_sz <= 32) 5 else if (comp_sz <= 128) 7 else 11;

            // Extract main path 0 -> goal_node and propagate anchor_idx outward
            @memset(rd.anchor[bi][0..comp_sz], 0xFFFF);
            var cur: u16 = 0;
            var step: u16 = 0;
            rq_tail = 0;
            while (cur != goal_node) : (step += 1) {
                rd.anchor[bi][cur] = step;
                rq[rq_tail] = cur;
                rq_tail += 1;
                const want_d = rd.comp_dist[bi][cur] - 1;
                inline for (0..4) |di| {
                    const nb = rd.comp_next[bi][cur][di];
                    if (nb != cur and rd.comp_dist[bi][nb] == want_d) {
                        rd.main_dir[bi][step] = @intCast(di);
                        cur = nb;
                        break;
                    }
                }
            }
            rd.anchor[bi][goal_node] = d0;
            rq[rq_tail] = goal_node;
            rq_tail += 1;

            rq_head = 0;
            while (rq_head < rq_tail) : (rq_head += 1) {
                const u = rq[rq_head];
                const anc = rd.anchor[bi][u];
                inline for (0..4) |di| {
                    const nb = rd.comp_next[bi][u][di];
                    if (rd.anchor[bi][nb] == 0xFFFF) {
                        rd.anchor[bi][nb] = anc;
                        rq[rq_tail] = nb;
                        rq_tail += 1;
                    }
                }
            }
        }
        rd.h0 = h0;
        p1_prod *= region_p1;
        n_regs += 1;
    }

    if (!pool_init) {
        pool_n_workers = n_regs - 1;
        for (0..pool_n_workers) |wi| {
            const t = std.Thread.spawn(.{}, workerLoop, .{wi}) catch unreachable;
            t.detach();
        }
        pool_init = true;
    }

    pool_done.store(0, .release);
    _ = pool_epoch.fetchAdd(1, .release);
    solveRegionGeneral(n_regs - 1);
    while (pool_done.load(.acquire) < pool_n_workers) {
        std.atomic.spinLoopHint();
    }

    var p2_prod: u64 = 1;
    for (0..n_regs) |ri| {
        p2_prod *= p2_results[ri];
    }
    return .{ .p1 = p1_prod, .p2 = p2_prod };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    var rt_input: []const u8 = input;
    std.mem.doNotOptimizeAway(&rt_input);

    const warmup_iters = 5;
    for (0..warmup_iters) |_| {
        std.mem.doNotOptimizeAway(solve(rt_input));
    }

    const iters = 100;
    const start = std.Io.Clock.awake.now(io);
    var res: @TypeOf(solve(rt_input)) = undefined;
    for (0..iters) |_| {
        res = solve(rt_input);
        std.mem.doNotOptimizeAway(res);
    }
    const elapsed_ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / (1000.0 * @as(f64, iters));

    std.debug.print("Part 1: {}\n", .{res.p1});
    std.debug.print("Part 2: {}\n", .{res.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
