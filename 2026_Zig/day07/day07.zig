const std = @import("std");

const Result = struct {
    p1_t: i64,
    p1_u: i64,
    p2_t: i64,
    p2_u: i64,
};

inline fn packName(slice: []const u8) u32 {
    var acc: u32 = 0;
    for (slice) |c| {
        acc = (acc << 5) | @as(u32, c - 'A' + 1);
    }
    return acc;
}

const Interner = struct {
    keys: [2048]u32 = @splat(0),
    vals: [2048]u16 = undefined,
    count: u16 = 0,

    inline fn getOrPut(self: *Interner, key: u32) u16 {
        var idx: usize = (@as(usize, key) *% 0x9E3779B1) & 2047;
        while (true) {
            const k = self.keys[idx];
            if (k == key) return self.vals[idx];
            if (k == 0) {
                self.keys[idx] = key;
                const id = self.count;
                self.vals[idx] = id;
                self.count = id + 1;
                return id;
            }
            idx = (idx + 1) & 2047;
        }
    }

    inline fn get(self: *const Interner, key: u32) ?u16 {
        var idx: usize = (@as(usize, key) *% 0x9E3779B1) & 2047;
        while (true) {
            const k = self.keys[idx];
            if (k == key) return self.vals[idx];
            if (k == 0) return null;
            idx = (idx + 1) & 2047;
        }
    }
};

inline fn parseSigned(input: []const u8, pos: *usize) i64 {
    var i = pos.*;
    var neg = false;
    if (input[i] == '-') {
        neg = true;
        i += 1;
    } else if (input[i] == '+') {
        i += 1;
    }
    var val: i64 = 0;
    while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
        val = val * 10 + @as(i64, input[i] - '0');
    }
    pos.* = i;
    return if (neg) -val else val;
}

inline fn isAlpha(c: u8) bool {
    return (c >= 'A' and c <= 'Z') or (c >= 'a' and c <= 'z');
}

inline fn readWord(input: []const u8, pos: *usize) []const u8 {
    var i = pos.*;
    while (i < input.len and !isAlpha(input[i])) : (i += 1) {}
    const start = i;
    while (i < input.len and isAlpha(input[i])) : (i += 1) {}
    pos.* = i;
    return input[start..i];
}

const Term = struct {
    col: u16,
    val: f64,
};

const Between = struct {
    z: u16,
    x: u16,
    y: u16,
};

const MAX_VARS = 1024;
const MAX_ROWS = 512;
const MAX_TERMS = 16384;

fn ufFind(v: u16, parent: *[MAX_VARS]u16, ot: *[MAX_VARS]i64, ou: *[MAX_VARS]i64) u16 {
    const p = parent[v];
    if (p == v) return v;
    const root = ufFind(p, parent, ot, ou);
    ot[v] += ot[p];
    ou[v] += ou[p];
    parent[v] = root;
    return root;
}

pub fn solve(input: []const u8) Result {
    var interner = Interner{};

    var uf_parent: [MAX_VARS]u16 = undefined;
    for (0..MAX_VARS) |k| uf_parent[k] = @intCast(k);
    var uf_ot: [MAX_VARS]i64 = @splat(0);
    var uf_ou: [MAX_VARS]i64 = @splat(0);

    var known: [MAX_VARS]u8 = @splat(0);
    var val_t: [MAX_VARS]f64 = undefined;
    var val_u: [MAX_VARS]f64 = undefined;

    var betweens: [MAX_ROWS]Between = undefined;
    var num_betweens: usize = 0;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and !isAlpha(input[i])) : (i += 1) {}
        if (i >= input.len) break;

        const w0 = readWord(input, &i);
        const id0 = interner.getOrPut(packName(w0));
        _ = readWord(input, &i); // "is"
        i += 1; // skip space

        if (input[i] == 'a') {
            i += 3; // "at "
            const t = parseSigned(input, &i);
            i += 1; // ','
            const u = parseSigned(input, &i);

            const r = ufFind(id0, &uf_parent, &uf_ot, &uf_ou);
            known[r] = 1;
            val_t[r] = @floatFromInt(t - uf_ot[id0]);
            val_u[r] = @floatFromInt(u - uf_ou[id0]);
        } else if (input[i] == 'b') {
            i += 8; // "between "
            const wx = readWord(input, &i);
            const idx = interner.getOrPut(packName(wx));
            _ = readWord(input, &i); // "and"
            const wy = readWord(input, &i);
            const idy = interner.getOrPut(packName(wy));

            betweens[num_betweens] = .{ .z = id0, .x = idx, .y = idy };
            num_betweens += 1;
        } else {
            // "t,u from x"
            const dt = parseSigned(input, &i);
            i += 1; // ','
            const du = parseSigned(input, &i);
            _ = readWord(input, &i); // "from"
            const wx = readWord(input, &i);
            const idx = interner.getOrPut(packName(wx));

            const ry = ufFind(id0, &uf_parent, &uf_ot, &uf_ou);
            const rx = ufFind(idx, &uf_parent, &uf_ot, &uf_ou);
            if (ry != rx) {
                const diff_t = uf_ot[idx] + dt - uf_ot[id0];
                const diff_u = uf_ou[idx] + du - uf_ou[id0];
                uf_parent[ry] = rx;
                uf_ot[ry] = diff_t;
                uf_ou[ry] = diff_u;
                if (known[ry] != 0 and known[rx] == 0) {
                    known[rx] = 1;
                    val_t[rx] = val_t[ry] - @as(f64, @floatFromInt(diff_t));
                    val_u[rx] = val_u[ry] - @as(f64, @floatFromInt(diff_u));
                }
            }
        }
    }

    // Build sparse matrix ONLY for reduced `between` equations
    var row_start: [MAX_ROWS]u32 = undefined;
    var row_len: [MAX_ROWS]u16 = undefined;
    var row_cap: [MAX_ROWS]u16 = undefined;
    var row_t: [MAX_ROWS]f64 = undefined;
    var row_u: [MAX_ROWS]f64 = undefined;
    var row_used: [MAX_ROWS]u8 = @splat(0);
    var terms: [MAX_TERMS]Term = undefined;
    var terms_top: u32 = 0;
    var num_rows: usize = 0;

    var col_head: [MAX_VARS]i32 = @splat(-1);
    var col_deg: [MAX_VARS]u16 = @splat(0);
    var edge_row: [MAX_TERMS]u16 = undefined;
    var edge_next: [MAX_TERMS]i32 = undefined;
    var num_edges: u32 = 0;

    const addColRef = struct {
        inline fn call(col: u16, r: u16, ch: *[MAX_VARS]i32, cd: *[MAX_VARS]u16, er: *[MAX_TERMS]u16, en: *[MAX_TERMS]i32, ne: *u32) void {
            const e = ne.*;
            ne.* = e + 1;
            er[e] = r;
            en[e] = ch[col];
            ch[col] = @intCast(e);
            cd[col] += 1;
        }
    }.call;

    var queue: [MAX_VARS]u16 = undefined;
    var q_head: usize = 0;
    var q_tail: usize = 0;

    for (betweens[0..num_betweens]) |bt| {
        const rz = ufFind(bt.z, &uf_parent, &uf_ot, &uf_ou);
        const rx = ufFind(bt.x, &uf_parent, &uf_ot, &uf_ou);
        const ry = ufFind(bt.y, &uf_parent, &uf_ot, &uf_ou);

        var rt: f64 = @floatFromInt(uf_ot[bt.x] + uf_ot[bt.y] - 2 * uf_ot[bt.z]);
        var ru: f64 = @floatFromInt(uf_ou[bt.x] + uf_ou[bt.y] - 2 * uf_ou[bt.z]);

        var cols: [3]u16 = undefined;
        var vals: [3]f64 = undefined;
        var n: usize = 0;

        const addTerm = struct {
            inline fn call(c: u16, v: f64, cs: *[3]u16, vs: *[3]f64, nn: *usize, kn: *const [MAX_VARS]u8, vt_arr: *const [MAX_VARS]f64, vu_arr: *const [MAX_VARS]f64, rt_p: *f64, ru_p: *f64) void {
                if (kn[c] != 0) {
                    rt_p.* -= v * vt_arr[c];
                    ru_p.* -= v * vu_arr[c];
                    return;
                }
                for (0..nn.*) |k| {
                    if (cs[k] == c) {
                        vs[k] += v;
                        return;
                    }
                }
                cs[nn.*] = c;
                vs[nn.*] = v;
                nn.* += 1;
            }
        }.call;

        addTerm(rz, 2.0, &cols, &vals, &n, &known, &val_t, &val_u, &rt, &ru);
        addTerm(rx, -1.0, &cols, &vals, &n, &known, &val_t, &val_u, &rt, &ru);
        addTerm(ry, -1.0, &cols, &vals, &n, &known, &val_t, &val_u, &rt, &ru);

        // Compact non-zeros
        var nz: usize = 0;
        for (0..n) |k| {
            if (@abs(vals[k]) > 1e-9) {
                cols[nz] = cols[k];
                vals[nz] = vals[k];
                nz += 1;
            }
        }

        if (nz == 0) continue;
        if (nz == 1) {
            const c = cols[0];
            if (known[c] == 0) {
                known[c] = 1;
                val_t[c] = rt / vals[0];
                val_u[c] = ru / vals[0];
                queue[q_tail] = c;
                q_tail += 1;
            }
            continue;
        }

        const r: u16 = @intCast(num_rows);
        num_rows += 1;
        row_start[r] = terms_top;
        row_len[r] = @intCast(nz);
        row_cap[r] = @intCast(nz);
        row_t[r] = rt;
        row_u[r] = ru;
        for (0..nz) |k| {
            terms[terms_top + k] = .{ .col = cols[k], .val = vals[k] };
            addColRef(cols[k], r, &col_head, &col_deg, &edge_row, &edge_next, &num_edges);
        }
        terms_top += @intCast(nz);
    }

    var col_done: [MAX_VARS]u8 = known;

    // Peel remaining 1-unknown equations via BFS
    while (q_head < q_tail) {
        const v = queue[q_head];
        q_head += 1;
        const vt = val_t[v];
        const vu = val_u[v];

        var e = col_head[v];
        while (e != -1) : (e = edge_next[@intCast(e)]) {
            const r = edge_row[@intCast(e)];
            if (row_used[r] != 0) continue;

            const rs = row_start[r];
            var rl = row_len[r];
            var k: u16 = 0;
            while (k < rl) : (k += 1) {
                if (terms[rs + k].col == v) {
                    const c = terms[rs + k].val;
                    row_t[r] -= c * vt;
                    row_u[r] -= c * vu;
                    rl -= 1;
                    terms[rs + k] = terms[rs + rl];
                    row_len[r] = rl;
                    break;
                }
            }

            if (rl == 1) {
                const rem = terms[rs];
                const u_var = rem.col;
                row_used[r] = 1;
                if (known[u_var] == 0) {
                    known[u_var] = 1;
                    col_done[u_var] = 1;
                    val_t[u_var] = row_t[r] / rem.val;
                    val_u[u_var] = row_u[r] / rem.val;
                    queue[q_tail] = u_var;
                    q_tail += 1;
                }
            }
        }
    }

    const shovel_id = interner.get(packName("SHOVEL")).?;
    const x_id = interner.get(packName("X")).?;
    const shovel_root = ufFind(shovel_id, &uf_parent, &uf_ot, &uf_ou);
    const x_root = ufFind(x_id, &uf_parent, &uf_ot, &uf_ou);

    if (known[shovel_root] != 0 and known[x_root] != 0) {
        return .{
            .p1_t = @intFromFloat(@round(val_t[shovel_root] + @as(f64, @floatFromInt(uf_ot[shovel_id])))),
            .p1_u = @intFromFloat(@round(val_u[shovel_root] + @as(f64, @floatFromInt(uf_ou[shovel_id])))),
            .p2_t = @intFromFloat(@round(val_t[x_root] + @as(f64, @floatFromInt(uf_ot[x_id])))),
            .p2_u = @intFromFloat(@round(val_u[x_root] + @as(f64, @floatFromInt(uf_ou[x_id])))),
        };
    }

    const num_vars: usize = interner.count;
    var pivot_row_for_col: [MAX_VARS]i16 = @splat(-1);
    var dense: [MAX_VARS]f64 = @splat(0.0);
    var dense_cols: [MAX_VARS]u16 = undefined;

    var order: [MAX_VARS]u16 = undefined;
    var order_len: usize = 0;
    for (0..num_vars) |c| {
        if (col_done[c] == 0 and col_deg[c] <= 2) {
            order[order_len] = @intCast(c);
            order_len += 1;
        }
    }
    for (0..num_vars) |c| {
        if (col_done[c] == 0 and col_deg[c] > 2) {
            order[order_len] = @intCast(c);
            order_len += 1;
        }
    }

    var piv_order: [MAX_VARS]u16 = undefined;
    var piv_order_len: usize = 0;

    for (order[0..order_len]) |id| {
        if (col_done[id] != 0) continue;

        var best_r: i16 = -1;
        var best_len: u16 = std.math.maxInt(u16);
        var e = col_head[id];
        while (e != -1) : (e = edge_next[@intCast(e)]) {
            const r = edge_row[@intCast(e)];
            if (row_used[r] != 0) continue;
            const rs = row_start[r];
            const rl = row_len[r];
            for (terms[rs .. rs + rl]) |term| {
                if (term.col == id and @abs(term.val) > 1e-9) {
                    if (rl < best_len) {
                        best_len = rl;
                        best_r = @intCast(r);
                    }
                    break;
                }
            }
        }
        if (best_r == -1) continue;

        const from: u16 = @intCast(best_r);
        row_used[from] = 1;
        col_done[id] = 1;
        pivot_row_for_col[id] = best_r;
        piv_order[piv_order_len] = id;
        piv_order_len += 1;

        const eq_start = row_start[from];
        const eq_len = row_len[from];
        var piv_val: f64 = 1.0;
        for (terms[eq_start .. eq_start + eq_len]) |term| {
            if (term.col == id) {
                piv_val = term.val;
                break;
            }
        }
        const inv_piv = 1.0 / piv_val;

        e = col_head[id];
        while (e != -1) : (e = edge_next[@intCast(e)]) {
            const to = edge_row[@intCast(e)];
            if (to == from or row_used[to] != 0) continue;

            const to_start = row_start[to];
            const to_len = row_len[to];
            var coeff: f64 = 0.0;
            for (terms[to_start .. to_start + to_len]) |term| {
                if (term.col == id) {
                    coeff = term.val;
                    break;
                }
            }
            if (@abs(coeff) <= 1e-9) continue;

            const factor = coeff * inv_piv;
            row_t[to] -= factor * row_t[from];
            row_u[to] -= factor * row_u[from];

            var d_len: usize = 0;
            for (terms[to_start .. to_start + to_len]) |term| {
                dense[term.col] = term.val;
                dense_cols[d_len] = term.col;
                d_len += 1;
            }
            for (terms[eq_start .. eq_start + eq_len]) |term| {
                if (dense[term.col] == 0.0) {
                    dense_cols[d_len] = term.col;
                    d_len += 1;
                    if (col_done[term.col] == 0) {
                        addColRef(term.col, to, &col_head, &col_deg, &edge_row, &edge_next, &num_edges);
                    }
                }
                dense[term.col] -= factor * term.val;
            }

            var new_len: u16 = 0;
            if (d_len <= row_cap[to]) {
                for (dense_cols[0..d_len]) |c| {
                    const v = dense[c];
                    dense[c] = 0.0;
                    if (@abs(v) > 1e-9) {
                        terms[to_start + new_len] = .{ .col = c, .val = v };
                        new_len += 1;
                    }
                }
            } else {
                const new_start = terms_top;
                for (dense_cols[0..d_len]) |c| {
                    const v = dense[c];
                    dense[c] = 0.0;
                    if (@abs(v) > 1e-9) {
                        terms[new_start + new_len] = .{ .col = c, .val = v };
                        new_len += 1;
                    }
                }
                row_start[to] = new_start;
                row_cap[to] = new_len;
                terms_top += new_len;
            }
            row_len[to] = new_len;
        }
    }

    var p_idx: usize = piv_order_len;
    while (p_idx > 0) {
        p_idx -= 1;
        const id = piv_order[p_idx];
        const r: usize = @intCast(pivot_row_for_col[id]);
        const s = row_start[r];
        const l = row_len[r];
        var rt = row_t[r];
        var ru = row_u[r];
        var piv: f64 = 1.0;
        for (terms[s .. s + l]) |term| {
            if (term.col == id) {
                piv = term.val;
            } else if (known[term.col] != 0) {
                rt -= term.val * val_t[term.col];
                ru -= term.val * val_u[term.col];
            }
        }
        known[id] = 1;
        val_t[id] = rt / piv;
        val_u[id] = ru / piv;
    }

    return .{
        .p1_t = @intFromFloat(@round(val_t[shovel_root] + @as(f64, @floatFromInt(uf_ot[shovel_id])))),
        .p1_u = @intFromFloat(@round(val_u[shovel_root] + @as(f64, @floatFromInt(uf_ou[shovel_id])))),
        .p2_t = @intFromFloat(@round(val_t[x_root] + @as(f64, @floatFromInt(uf_ot[x_id])))),
        .p2_u = @intFromFloat(@round(val_u[x_root] + @as(f64, @floatFromInt(uf_ou[x_id])))),
    };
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
    std.debug.print("Part 1: {},{}\n", .{ result.p1_t, result.p1_u });
    std.debug.print("Part 2: {},{}\n", .{ result.p2_t, result.p2_u });
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}

test "verify against exact integer elimination" {
    const input = @embedFile("input.txt");
    var interner = Interner{};
    const T_COL: u16 = 0;
    const U_COL: u16 = 1;
    interner.count = 2;

    var rows: [1024][1026]i64 = undefined;
    for (0..1024) |r| {
        @memset(&rows[r], 0);
    }
    var num_rows: usize = 0;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and !isAlpha(input[i])) : (i += 1) {}
        if (i >= input.len) break;

        const w0 = readWord(input, &i);
        const id0 = interner.getOrPut(packName(w0));
        _ = readWord(input, &i);
        i += 1;

        const r = num_rows;
        num_rows += 1;

        if (input[i] == 'a') {
            i += 3;
            const t = parseSigned(input, &i);
            i += 1;
            const u = parseSigned(input, &i);
            rows[r][id0] = 1;
            rows[r][T_COL] = t;
            rows[r][U_COL] = u;
        } else if (input[i] == 'b') {
            i += 8;
            const wx = readWord(input, &i);
            const idx = interner.getOrPut(packName(wx));
            _ = readWord(input, &i);
            const wy = readWord(input, &i);
            const idy = interner.getOrPut(packName(wy));
            rows[r][id0] = 2;
            rows[r][idx] -= 1;
            rows[r][idy] -= 1;
        } else {
            const t = parseSigned(input, &i);
            i += 1;
            const u = parseSigned(input, &i);
            _ = readWord(input, &i);
            const wx = readWord(input, &i);
            const idx = interner.getOrPut(packName(wx));
            rows[r][id0] = 1;
            rows[r][T_COL] = t;
            rows[r][U_COL] = u;
            rows[r][idx] -= 1;
        }
    }

    const num_vars: usize = interner.count;
    var used: [1024]bool = @splat(false);
    var piv_row: [1024]usize = @splat(0);

    for (2..num_vars) |col| {
        var found: ?usize = null;
        for (0..num_rows) |r| {
            if (!used[r] and rows[r][col] != 0) {
                found = r;
                break;
            }
        }
        const from = found orelse continue;
        used[from] = true;
        piv_row[col] = from;
        const piv = rows[from][col];

        for (0..num_rows) |to| {
            if (to == from or rows[to][col] == 0) continue;
            const coeff = rows[to][col];
            var g: u64 = 0;
            for (0..num_vars) |c| {
                rows[to][c] = rows[to][c] * piv - coeff * rows[from][c];
                g = std.math.gcd(g, @abs(rows[to][c]));
            }
            if (g > 1) {
                const gi: i64 = @intCast(g);
                for (0..num_vars) |c| {
                    rows[to][c] = @divExact(rows[to][c], gi);
                }
            }
        }
    }

    const shovel = interner.get(packName("SHOVEL")).?;
    const x_id = interner.get(packName("X")).?;
    const sr = piv_row[shovel];
    const xr = piv_row[x_id];

    const exp_p1_t = @divExact(rows[sr][T_COL], rows[sr][shovel]);
    const exp_p1_u = @divExact(rows[sr][U_COL], rows[sr][shovel]);
    const exp_p2_t = @divExact(rows[xr][T_COL], rows[xr][x_id]);
    const exp_p2_u = @divExact(rows[xr][U_COL], rows[xr][x_id]);

    const got = solve(input);
    try std.testing.expectEqual(exp_p1_t, got.p1_t);
    try std.testing.expectEqual(exp_p1_u, got.p1_u);
    try std.testing.expectEqual(exp_p2_t, got.p2_t);
    try std.testing.expectEqual(exp_p2_u, got.p2_u);
}
