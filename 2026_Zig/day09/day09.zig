const std = @import("std");

const W: usize = 140;
const H: usize = 140;
const ROWS: usize = H + 2;
const STRIDE: usize = W + 2;
const GRID_LEN: usize = ROWS * STRIDE;
const V4 = @Vector(4, u64);

const BITS8_TO_BYTES: [256]u64 = blk: {
    @setEvalBranchQuota(5000);
    var t: [256]u64 = @splat(0);
    for (0..256) |m| {
        var v: u64 = 0;
        for (0..8) |b| {
            if ((m & (@as(usize, 1) << @intCast(b))) != 0) {
                v |= @as(u64, 1) << @intCast(b * 8);
            }
        }
        t[m] = v;
    }
    break :blk t;
};

inline fn addBitToCols(acc: *[8]u64, x_in: u64) void {
    var carry = x_in;
    inline for (0..8) |b| {
        const cur = acc[b];
        acc[b] = cur ^ carry;
        carry = cur & carry;
    }
}

const SCORE_LUT: [16]u64 = blk: {
    var t: [16]u64 = @splat(0);
    t[0b0011] = 2; // | (U+D)
    t[0b1100] = 3; // - (L+R)
    t[0b1010] = 5; // F (D+R)
    t[0b0110] = 7; // 7 (D+L)
    t[0b1001] = 11; // L (U+R)
    t[0b0101] = 13; // J (U+L)
    break :blk t;
};

inline fn rowMask32(v: @Vector(32, u8), ch: u8) u32 {
    return @bitCast(v == @as(@Vector(32, u8), @splat(ch)));
}

inline fn shl1(v: V4) V4 {
    const z: V4 = @splat(0);
    const shifted_lanes = @shuffle(u64, v, z, [4]i32{ -1, 0, 1, 2 });
    return (v << @as(V4, @splat(1))) | (shifted_lanes >> @as(V4, @splat(63)));
}

inline fn shr1(v: V4) V4 {
    const z: V4 = @splat(0);
    const shifted_lanes = @shuffle(u64, v, z, [4]i32{ 1, 2, 3, -1 });
    return (v >> @as(V4, @splat(1))) | (shifted_lanes << @as(V4, @splat(63)));
}

const MAX_U: usize = 2048;
const TrailKind = enum(u2) { state, other, sz };
const TrailEntry = packed struct(u32) {
    idx: u11,
    kind: TrailKind,
    _pad: u3 = 0,
    val: u16,
};

const ChainStep = struct {
    delta: i16,
    next_prev_d: u8,
};

const CHAIN_LUT: [64]ChainStep = blk: {
    var t: [64]ChainStep = undefined;
    const deltas = [4]i16{ -@as(i16, STRIDE), @as(i16, STRIDE), -1, 1 };
    const opp = [4]u8{ 1, 0, 3, 2 };
    for (0..16) |cm| {
        for (0..4) |pd| {
            const rem = cm ^ (@as(usize, 1) << @intCast(pd));
            if (rem != 0) {
                const nd: usize = @ctz(rem);
                t[(cm << 2) | pd] = .{ .delta = deltas[nd], .next_prev_d = opp[nd] };
            } else {
                t[(cm << 2) | pd] = .{ .delta = 0, .next_prev_d = 0 };
            }
        }
    }
    break :blk t;
};

const CompactSolver = struct {
    k1: [MAX_U]u8,
    k0: [MAX_U]u8,
    other: [MAX_U]u16,
    comp_size: [MAX_U]u16,
    nb: [MAX_U][4]u16, // U=0, D=1, L=2, R=3; 0xFFFF if not undecided
    pos: [MAX_U]u16, // (r << 8) | c
    q: [MAX_U * 2]u16,
    trail: [16384]TrailEntry,
    trail_len: usize,
    n_undec: usize,
    total_cells: u16,

    inline fn saveState(self: *CompactSolver, u: u16) void {
        const packed_st: u16 = @as(u16, self.k1[u]) | (@as(u16, self.k0[u]) << 8);
        self.trail[self.trail_len] = .{ .idx = @intCast(u), .kind = .state, .val = packed_st };
        self.trail_len += 1;
    }
    inline fn saveK1(self: *CompactSolver, u: u16) void {
        self.saveState(u);
    }
    inline fn saveK0(self: *CompactSolver, u: u16) void {
        self.saveState(u);
    }
    inline fn saveOther(self: *CompactSolver, u: u16) void {
        self.trail[self.trail_len] = .{ .idx = @intCast(u), .kind = .other, .val = self.other[u] };
        self.trail_len += 1;
    }
    inline fn saveSz(self: *CompactSolver, u: u16) void {
        self.trail[self.trail_len] = .{ .idx = @intCast(u), .kind = .sz, .val = self.comp_size[u] };
        self.trail_len += 1;
    }

    fn rollback(self: *CompactSolver, mark: usize) void {
        @setRuntimeSafety(false);
        while (self.trail_len > mark) {
            self.trail_len -= 1;
            const e = self.trail[self.trail_len];
            switch (e.kind) {
                .state => {
                    self.k1[e.idx] = @truncate(e.val);
                    self.k0[e.idx] = @truncate(e.val >> 8);
                },
                .other => self.other[e.idx] = e.val,
                .sz => self.comp_size[e.idx] = e.val,
            }
        }
    }

    inline fn set0(self: *CompactSolver, u: u16, bit: u8, q_len: *usize) bool {
        @setRuntimeSafety(false);
        if (u == 0xFFFF) return true;
        if ((self.k1[u] & bit) != 0) return false;
        if ((self.k0[u] & bit) != 0) return true;
        self.saveK0(u);
        self.k0[u] |= bit;
        self.q[q_len.*] = u;
        q_len.* += 1;
        return true;
    }

    inline fn checkClose(self: *CompactSolver, eu: u16, ev: u16, q_len: *usize) bool {
        @setRuntimeSafety(false);
        if (self.nb[eu][3] == ev and (self.k1[eu] & 8) == 0) {
            if (!self.set0(eu, 8, q_len) or !self.set0(ev, 4, q_len)) return false;
        } else if (self.nb[eu][2] == ev and (self.k1[eu] & 4) == 0) {
            if (!self.set0(eu, 4, q_len) or !self.set0(ev, 8, q_len)) return false;
        } else if (self.nb[eu][1] == ev and (self.k1[eu] & 2) == 0) {
            if (!self.set0(eu, 2, q_len) or !self.set0(ev, 1, q_len)) return false;
        } else if (self.nb[eu][0] == ev and (self.k1[eu] & 1) == 0) {
            if (!self.set0(eu, 1, q_len) or !self.set0(ev, 2, q_len)) return false;
        }
        return true;
    }

    fn addEdge(self: *CompactSolver, u: u16, bu: u8, v: u16, bv: u8, q_len: *usize) bool {
        @setRuntimeSafety(false);
        if ((self.k1[u] & bu) != 0) return true;
        if (v == 0xFFFF) return false;
        if ((self.k0[u] & bu) != 0 or (self.k0[v] & bv) != 0) return false;
        self.saveK1(u);
        self.saveK1(v);
        self.k1[u] |= bu;
        self.k1[v] |= bv;
        self.q[q_len.*] = u;
        q_len.* += 1;
        self.q[q_len.*] = v;
        q_len.* += 1;

        const eu = self.other[u];
        const ev = self.other[v];
        if (eu == v) {
            return self.comp_size[eu] == self.total_cells;
        }
        const nsz = self.comp_size[eu] + self.comp_size[ev];
        self.saveOther(eu);
        self.saveOther(ev);
        self.saveSz(eu);
        self.saveSz(ev);
        self.other[eu] = ev;
        self.other[ev] = eu;
        self.comp_size[eu] = nsz;
        self.comp_size[ev] = nsz;

        if (nsz < self.total_cells) {
            return self.checkClose(eu, ev, q_len);
        }
        return true;
    }

    fn propagate(self: *CompactSolver, init_len: usize) bool {
        @setRuntimeSafety(false);
        var q_len: usize = init_len;

        while (q_len > 0) {
            q_len -= 1;
            const u = self.q[q_len];
            const m1 = self.k1[u];
            const m0 = self.k0[u];
            if ((m1 & m0) != 0) return false;
            const c1 = @popCount(@as(u4, @intCast(m1)));
            const c0 = @popCount(@as(u4, @intCast(m0)));
            if (c1 > 2 or c0 > 2) return false;

            if (c1 == 2 and (m1 | m0) != 15) {
                self.saveK0(u);
                self.k0[u] |= (15 ^ m1);
            }
            if (c0 == 2 and (m1 | m0) != 15) {
                const nm1 = 15 ^ m0;
                if ((nm1 & 1) != 0 and !self.addEdge(u, 1, self.nb[u][0], 2, &q_len)) return false;
                if ((nm1 & 2) != 0 and !self.addEdge(u, 2, self.nb[u][1], 1, &q_len)) return false;
                if ((nm1 & 4) != 0 and !self.addEdge(u, 4, self.nb[u][2], 8, &q_len)) return false;
                if ((nm1 & 8) != 0 and !self.addEdge(u, 8, self.nb[u][3], 4, &q_len)) return false;
            }
            const fm0 = self.k0[u];
            if ((fm0 & 1) != 0 and !self.set0(self.nb[u][0], 2, &q_len)) return false;
            if ((fm0 & 2) != 0 and !self.set0(self.nb[u][1], 1, &q_len)) return false;
            if ((fm0 & 4) != 0 and !self.set0(self.nb[u][2], 8, &q_len)) return false;
            if ((fm0 & 8) != 0 and !self.set0(self.nb[u][3], 4, &q_len)) return false;
        }
        return true;
    }

    fn dfs(self: *CompactSolver, start_idx: usize) bool {
        @setRuntimeSafety(false);
        var best_u: u16 = 0xFFFF;
        var next_idx: usize = start_idx;
        for (start_idx..self.n_undec) |i| {
            const u: u16 = @intCast(i);
            const m0 = self.k0[u];
            const m1 = self.k1[u];
            if ((m1 | m0) != 15) {
                if (best_u == 0xFFFF) {
                    best_u = u;
                    next_idx = i;
                }
                if ((m1 | m0) != 0) {
                    best_u = u;
                    break;
                }
            }
        }
        if (best_u == 0xFFFF) return true;

        const u = best_u;
        const undec: u8 = 15 ^ (self.k1[u] | self.k0[u]);
        const bit: u8 = undec & (~undec +% 1);
        const dir: usize = @ctz(bit);
        const v = self.nb[u][dir];
        if (v == 0xFFFF) {
            // Can't connect outside undecided set (neighbor is solved/obs and already 0)
            const mark0 = self.trail_len;
            self.saveK0(u);
            self.k0[u] |= bit;
            self.q[0] = u;
            if (self.propagate(1) and self.dfs(next_idx)) return true;
            self.rollback(mark0);
            return false;
        }
        const vb: u8 = switch (dir) {
            0 => 2,
            1 => 1,
            2 => 8,
            else => 4,
        };

        // Branch 1: edge = 1
        const mark1 = self.trail_len;
        self.q[0] = u;
        self.q[1] = v;
        var q_len: usize = 2;
        self.saveK1(u);
        self.saveK1(v);
        self.k1[u] |= bit;
        self.k1[v] |= vb;
        const eu = self.other[u];
        const ev = self.other[v];
        var ok = true;
        if (eu == v) {
            ok = (self.comp_size[eu] == self.total_cells);
        } else {
            const nsz = self.comp_size[eu] + self.comp_size[ev];
            self.saveOther(eu);
            self.saveOther(ev);
            self.saveSz(eu);
            self.saveSz(ev);
            self.other[eu] = ev;
            self.other[ev] = eu;
            self.comp_size[eu] = nsz;
            self.comp_size[ev] = nsz;
            if (nsz < self.total_cells) {
                ok = self.checkClose(eu, ev, &q_len);
            }
        }
        if (ok and self.propagate(q_len) and self.dfs(next_idx)) return true;
        self.rollback(mark1);

        // Branch 2: edge = 0
        const mark0 = self.trail_len;
        self.saveK0(u);
        self.saveK0(v);
        self.k0[u] |= bit;
        self.k0[v] |= vb;
        self.q[0] = u;
        self.q[1] = v;
        if (self.propagate(2) and self.dfs(next_idx)) return true;
        self.rollback(mark0);

        return false;
    }
};

fn solve(input: []const u8) struct { p1: u64, p2: u64 } {
    @setRuntimeSafety(false);
    const zero: V4 = @splat(0);
    var active: [ROWS]V4 = @splat(zero);
    var k1u: [ROWS]V4 = @splat(zero);
    var k1d: [ROWS]V4 = @splat(zero);
    var k1l: [ROWS]V4 = @splat(zero);
    var k1r: [ROWS]V4 = @splat(zero);
    var k0u: [ROWS]V4 = @splat(zero);
    var k0d: [ROWS]V4 = @splat(zero);
    var k0l: [ROWS]V4 = @splat(zero);
    var k0r: [ROWS]V4 = @splat(zero);

    for (0..H) |r| {
        const row_in = input[r * (W + 1) ..][0..W];
        const rr = r + 1;
        var a: [4]u64 = .{ 0, 0, 0, 0 };
        var u1a: [4]u64 = .{ 0, 0, 0, 0 };
        var d1a: [4]u64 = .{ 0, 0, 0, 0 };
        var l1a: [4]u64 = .{ 0, 0, 0, 0 };
        var r1a: [4]u64 = .{ 0, 0, 0, 0 };
        var u0a: [4]u64 = .{ 0, 0, 0, 0 };
        var d0a: [4]u64 = .{ 0, 0, 0, 0 };
        var l0a: [4]u64 = .{ 0, 0, 0, 0 };
        var r0a: [4]u64 = .{ 0, 0, 0, 0 };

        inline for (0..2) |wi| {
            const V32 = @Vector(32, u8);
            const v0: V32 = @as(*align(1) const V32, @ptrCast(row_in[wi * 64 ..].ptr)).*;
            const v1: V32 = @as(*align(1) const V32, @ptrCast(row_in[wi * 64 + 32 ..].ptr)).*;
            const m_obs = @as(u64, rowMask32(v0, '#')) | (@as(u64, rowMask32(v1, '#')) << 32);
            const m_v = @as(u64, rowMask32(v0, '|')) | (@as(u64, rowMask32(v1, '|')) << 32);
            const m_h = @as(u64, rowMask32(v0, '-')) | (@as(u64, rowMask32(v1, '-')) << 32);
            const m_f = @as(u64, rowMask32(v0, 'F')) | (@as(u64, rowMask32(v1, 'F')) << 32);
            const m_7 = @as(u64, rowMask32(v0, '7')) | (@as(u64, rowMask32(v1, '7')) << 32);
            const m_l = @as(u64, rowMask32(v0, 'L')) | (@as(u64, rowMask32(v1, 'L')) << 32);
            const m_j = @as(u64, rowMask32(v0, 'J')) | (@as(u64, rowMask32(v1, 'J')) << 32);
            a[wi] = ~m_obs;
            u1a[wi] = m_v | m_l | m_j;
            d1a[wi] = m_v | m_f | m_7;
            l1a[wi] = m_h | m_7 | m_j;
            r1a[wi] = m_h | m_f | m_l;
            u0a[wi] = m_h | m_f | m_7;
            d0a[wi] = m_h | m_l | m_j;
            l0a[wi] = m_v | m_f | m_l;
            r0a[wi] = m_v | m_7 | m_j;
        }
        var tail_buf: [16]u8 = @splat('#');
        @memcpy(tail_buf[0..12], row_in[128..140]);
        const vt: @Vector(16, u8) = tail_buf;
        const m_obs: u64 = @as(u16, @bitCast(vt == @as(@Vector(16, u8), @splat('#'))));
        const m_v: u64 = @as(u16, @bitCast(vt == @as(@Vector(16, u8), @splat('|'))));
        const m_h: u64 = @as(u16, @bitCast(vt == @as(@Vector(16, u8), @splat('-'))));
        const m_f: u64 = @as(u16, @bitCast(vt == @as(@Vector(16, u8), @splat('F'))));
        const m_7: u64 = @as(u16, @bitCast(vt == @as(@Vector(16, u8), @splat('7'))));
        const m_l: u64 = @as(u16, @bitCast(vt == @as(@Vector(16, u8), @splat('L'))));
        const m_j: u64 = @as(u16, @bitCast(vt == @as(@Vector(16, u8), @splat('J'))));
        a[2] = (~m_obs) & 0xFFF;
        u1a[2] = m_v | m_l | m_j;
        d1a[2] = m_v | m_f | m_7;
        l1a[2] = m_h | m_7 | m_j;
        r1a[2] = m_h | m_f | m_l;
        u0a[2] = m_h | m_f | m_7;
        d0a[2] = m_h | m_l | m_j;
        l0a[2] = m_v | m_f | m_l;
        r0a[2] = m_v | m_7 | m_j;

        active[rr] = a;
        k1u[rr] = u1a;
        k1d[rr] = d1a;
        k1l[rr] = l1a;
        k1r[rr] = r1a;
        k0u[rr] = u0a;
        k0d[rr] = d0a;
        k0l[rr] = l0a;
        k0r[rr] = r0a;
    }

    for (1..H + 1) |r| {
        const act = active[r];
        k0u[r] |= act & ~active[r - 1];
        k0d[r] |= act & ~active[r + 1];
        k0l[r] |= act & ~shl1(act);
        k0r[r] |= act & ~shr1(act);
    }

    while (true) {
        var changed: V4 = zero;
        for (1..H + 1) |r| {
            const act = active[r];
            const old_u1 = k1u[r];
            const old_d1 = k1d[r];
            const old_l1 = k1l[r];
            const old_r1 = k1r[r];
            const old_u0 = k0u[r];
            const old_d0 = k0d[r];
            const old_l0 = k0l[r];
            const old_r0 = k0r[r];

            const vu1 = (old_u1 | k1d[r - 1]) & act;
            const vd1 = (old_d1 | k1u[r + 1]) & act;
            const vl1 = (old_l1 | shl1(old_r1)) & act;
            const vr1 = (old_r1 | shr1(vl1)) & act;

            const vu0 = (old_u0 | k0d[r - 1]) & act;
            const vd0 = (old_d0 | k0u[r + 1]) & act;
            const vl0 = (old_l0 | shl1(old_r0)) & act;
            const vr0 = (old_r0 | shr1(vl0)) & act;

            const c1_2 = (vu1 & vd1) | (vu1 & vl1) | (vu1 & vr1) | (vd1 & vl1) | (vd1 & vr1) | (vl1 & vr1);
            const c0_2 = (vu0 & vd0) | (vu0 & vl0) | (vu0 & vr0) | (vd0 & vl0) | (vd0 & vr0) | (vl0 & vr0);

            const nu0 = vu0 | ((~vu1) & c1_2 & act);
            const nd0 = vd0 | ((~vd1) & c1_2 & act);
            const nl0 = vl0 | ((~vl1) & c1_2 & act);
            const nr0 = vr0 | ((~vr1) & c1_2 & act);

            const nu1 = vu1 | ((~vu0) & c0_2 & act);
            const nd1 = vd1 | ((~vd0) & c0_2 & act);
            const nl1 = vl1 | ((~vl0) & c0_2 & act);
            const nr1 = vr1 | ((~vr0) & c0_2 & act);

            changed |= (nu0 ^ old_u0) | (nd0 ^ old_d0) | (nl0 ^ old_l0) | (nr0 ^ old_r0) |
                (nu1 ^ old_u1) | (nd1 ^ old_d1) | (nl1 ^ old_l1) | (nr1 ^ old_r1);

            k0u[r] = nu0;
            k0d[r] = nd0;
            k0l[r] = nl0;
            k0r[r] = nr0;
            k1u[r] = nu1;
            k1d[r] = nd1;
            k1l[r] = nl1;
            k1r[r] = nr1;
        }
        if (@reduce(.Or, changed) == 0) break;
    }

    var p1: u64 = 0;
    var total_cells: u16 = 0;
    var k1_grid: [GRID_LEN]u8 = undefined;
    var id_map: [GRID_LEN]u16 = undefined;
    var solver: CompactSolver = undefined;
    solver.n_undec = 0;
    solver.trail_len = 0;

    for (1..H + 1) |r| {
        const rf: u64 = r;
        const act: [4]u64 = active[r];
        const vu1: [4]u64 = k1u[r];
        const vd1: [4]u64 = k1d[r];
        const vl1: [4]u64 = k1l[r];
        const vr1: [4]u64 = k1r[r];
        const vu0: [4]u64 = k0u[r];
        const vd0: [4]u64 = k0d[r];
        const vl0: [4]u64 = k0l[r];
        const vr0: [4]u64 = k0r[r];

        var row_score: u64 = 0;
        var row_col_sum: u64 = 0;
        const row_base = r * STRIDE + 1;

        inline for (0..3) |w| {
            total_cells += @popCount(act[w]);
            const m_v = vu1[w] & vd1[w];
            const m_h = vl1[w] & vr1[w];
            const m_f = vd1[w] & vr1[w];
            const m_7 = vd1[w] & vl1[w];
            const m_l = vu1[w] & vr1[w];
            const m_j = vu1[w] & vl1[w];
            const solved = m_v | m_h | m_f | m_7 | m_l | m_j;

            row_score += 2 * @as(u64, @popCount(m_v)) + 3 * @as(u64, @popCount(m_h)) + 5 * @as(u64, @popCount(m_f)) +
                7 * @as(u64, @popCount(m_7)) + 11 * @as(u64, @popCount(m_l)) + 13 * @as(u64, @popCount(m_j));

            const c_base: u64 = @as(u64, w) * 64;
            inline for (.{ m_v, m_h, m_f, m_7, m_l, m_j }, .{ @as(u64, 2), 3, 5, 7, 11, 13 }, .{ @as(u8, 3), 12, 10, 6, 9, 5 }) |mask, wt, m4| {
                var mm = mask;
                var cs: u64 = 0;
                while (mm != 0) : (mm &= mm - 1) {
                    const b: u6 = @intCast(@ctz(mm));
                    cs += c_base + b;
                    k1_grid[row_base + w * 64 + b] = m4;
                }
                row_col_sum += wt * cs;
            }

            var obs = (~act[w]) & (if (w == 2) @as(u64, 0xFFF) else @as(u64, 0xFFFFFFFFFFFFFFFF));
            while (obs != 0) : (obs &= obs - 1) {
                const b: u6 = @intCast(@ctz(obs));
                k1_grid[row_base + w * 64 + b] = 0xFF;
            }

            var un = act[w] & ~solved;
            while (un != 0) : (un &= un - 1) {
                const b: u6 = @intCast(@ctz(un));
                const c = w * 64 + b;
                const gidx = row_base + c;
                k1_grid[gidx] = 0;
                const uid: u16 = @intCast(solver.n_undec);
                solver.n_undec += 1;
                id_map[gidx] = uid;
                solver.pos[uid] = @intCast((r << 8) | c);
                solver.other[uid] = uid;
                solver.comp_size[uid] = 1;
                const bit: u64 = @as(u64, 1) << b;
                solver.k1[uid] = @as(u8, @intFromBool((vu1[w] & bit) != 0)) |
                    (@as(u8, @intFromBool((vd1[w] & bit) != 0)) << 1) |
                    (@as(u8, @intFromBool((vl1[w] & bit) != 0)) << 2) |
                    (@as(u8, @intFromBool((vr1[w] & bit) != 0)) << 3);
                solver.k0[uid] = @as(u8, @intFromBool((vu0[w] & bit) != 0)) |
                    (@as(u8, @intFromBool((vd0[w] & bit) != 0)) << 1) |
                    (@as(u8, @intFromBool((vl0[w] & bit) != 0)) << 2) |
                    (@as(u8, @intFromBool((vr0[w] & bit) != 0)) << 3);
            }
        }
        p1 += rf * row_score + 1000 * row_col_sum;
    }

    // Border in k1_grid = 0xFF
    @memset(k1_grid[0..STRIDE], 0xFF);
    @memset(k1_grid[(H + 1) * STRIDE .. GRID_LEN], 0xFF);
    for (1..H + 1) |r| {
        k1_grid[r * STRIDE] = 0xFF;
        k1_grid[r * STRIDE + W + 1] = 0xFF;
    }

    solver.total_cells = total_cells;

    const deltas = [4]isize{ -@as(isize, STRIDE), @as(isize, STRIDE), -1, 1 };
    const opp = [4]usize{ 1, 0, 3, 2 };

    var chain_u: [2048]u16 = undefined;
    var chain_cur: [2048]u16 = undefined;
    var chain_pd: [2048]u8 = undefined;
    var n_chains: usize = 0;

    // Build nb[uid][0..3] and collect chain starts
    for (0..solver.n_undec) |i| {
        const u: u16 = @intCast(i);
        const rc = solver.pos[u];
        const r: usize = rc >> 8;
        const c: usize = rc & 255;
        const gidx: isize = @intCast(r * STRIDE + 1 + c);

        inline for (0..4) |d| {
            const ng: usize = @intCast(gidx + deltas[d]);
            solver.nb[u][d] = if (k1_grid[ng] == 0) id_map[ng] else 0xFFFF;
        }

        const k1_u = solver.k1[u];
        if (k1_u != 0) {
            const d: usize = @ctz(@as(u4, @intCast(k1_u)));
            chain_u[n_chains] = u;
            chain_cur[n_chains] = @intCast(gidx + deltas[d]);
            chain_pd[n_chains] = @intCast(opp[d]);
            n_chains += 1;
        }
    }

    // Walk chains with 4-way ILP to hide L1/LUT pointer-chase latency
    var ci: usize = 0;
    var lu: [4]u16 = .{ 0, 0, 0, 0 };
    var lcur: [4]u16 = .{ 0, 0, 0, 0 };
    var lpd: [4]u8 = .{ 0, 0, 0, 0 };
    var lsteps: [4]u16 = .{ 0, 0, 0, 0 };
    var lactive: [4]bool = .{ false, false, false, false };
    var active_cnt: usize = 0;

    inline for (0..4) |k| {
        while (ci < n_chains) {
            const u = chain_u[ci];
            ci += 1;
            if (solver.other[u] == u) {
                lu[k] = u;
                lcur[k] = chain_cur[ci - 1];
                lpd[k] = chain_pd[ci - 1];
                lsteps[k] = 0;
                lactive[k] = true;
                active_cnt += 1;
                break;
            }
        }
    }

    while (active_cnt > 0) {
        inline for (0..4) |k| {
            if (lactive[k]) {
                const cm = k1_grid[lcur[k]];
                if (cm == 0) {
                    const u = lu[k];
                    const v = id_map[lcur[k]];
                    const eu = solver.other[u];
                    const ev = solver.other[v];
                    if (eu != v) {
                        const nsz = solver.comp_size[eu] + solver.comp_size[ev] + lsteps[k];
                        solver.other[eu] = ev;
                        solver.other[ev] = eu;
                        solver.comp_size[eu] = nsz;
                        solver.comp_size[ev] = nsz;
                    }
                    lactive[k] = false;
                    active_cnt -= 1;
                    while (ci < n_chains) {
                        const nu = chain_u[ci];
                        ci += 1;
                        if (solver.other[nu] == nu) {
                            lu[k] = nu;
                            lcur[k] = chain_cur[ci - 1];
                            lpd[k] = chain_pd[ci - 1];
                            lsteps[k] = 0;
                            lactive[k] = true;
                            active_cnt += 1;
                            break;
                        }
                    }
                } else {
                    lsteps[k] += 1;
                    const st = CHAIN_LUT[(cm << 2) | lpd[k]];
                    lcur[k] = @bitCast(@as(i16, @bitCast(lcur[k])) +% st.delta);
                    lpd[k] = st.next_prev_d;
                }
            }
        }
    }

    var init_len: usize = 0;
    for (0..solver.n_undec) |i| {
        const eu: u16 = @intCast(i);
        if (@popCount(@as(u4, @intCast(solver.k1[eu]))) < 2) {
            const ev = solver.other[eu];
            if (eu < ev and solver.comp_size[eu] < solver.total_cells) {
                if (!solver.checkClose(eu, ev, &init_len)) break;
            }
        }
    }

    _ = solver.propagate(init_len);
    _ = solver.dfs(0);

    var p2: u64 = p1;
    for (0..solver.n_undec) |i| {
        const u: u16 = @intCast(i);
        const rc = solver.pos[u];
        const r64: u64 = (rc >> 8) - 1;
        const c64: u64 = rc & 255;
        p2 += SCORE_LUT[solver.k1[u]] * (1 + r64 + 1000 * c64);
    }

    return .{ .p1 = p1, .p2 = p2 };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    var rt_input: []const u8 = input;
    std.mem.doNotOptimizeAway(&rt_input);

    const warmup_iters = 100;
    for (0..warmup_iters) |_| {
        std.mem.doNotOptimizeAway(solve(rt_input));
    }

    const iters = 1000;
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
