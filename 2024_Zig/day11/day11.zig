const std = @import("std");

const Result = struct {
    p1: u64,
    p2: u64,
};

const Stone = struct {
    first: u16,
    second: u16,
};

const MAX_STONES: usize = 8192;
const HASH_CAP: usize = 16384;
const HASH_MASK: usize = HASH_CAP - 1;

const POW10 = [20]u64{
    1,
    10,
    100,
    1000,
    10000,
    100000,
    1000000,
    10000000,
    100000000,
    1000000000,
    10000000000,
    100000000000,
    1000000000000,
    10000000000000,
    100000000000000,
    1000000000000000,
    10000000000000000,
    100000000000000000,
    1000000000000000000,
    10000000000000000000,
};

inline fn digitsCount(v: u64) u6 {
    const t: u6 = @intCast((@as(u32, 64 - @clz(v)) * 1233) >> 12);
    return t + 1 - @intFromBool(v < POW10[t]);
}

const StoneTable = struct {
    keys: [HASH_CAP]u64 = undefined,
    vals: [HASH_CAP]u16 = @splat(0),
    todo: [MAX_STONES]u64 = undefined,
    count: u16 = 1, // index 0 is a dummy sink for non-splitting stones

    inline fn getOrInsert(self: *StoneTable, key: u64, is_new: *bool) u16 {
        var slot: usize = ((key *% 0x9e3779b97f4a7c15) >> 50) & HASH_MASK;
        while (true) {
            const idx = self.vals[slot];
            if (idx == 0) {
                const new_idx = self.count;
                self.count = new_idx + 1;
                self.keys[slot] = key;
                self.vals[slot] = new_idx;
                self.todo[new_idx] = key;
                is_new.* = true;
                return new_idx;
            }
            if (self.keys[slot] == key) {
                is_new.* = false;
                return idx;
            }
            slot = (slot + 1) & HASH_MASK;
        }
    }

    inline fn indexOf(self: *StoneTable, key: u64) u16 {
        var slot: usize = ((key *% 0x9e3779b97f4a7c15) >> 50) & HASH_MASK;
        while (true) {
            const idx = self.vals[slot];
            if (idx == 0) {
                const new_idx = self.count;
                self.count = new_idx + 1;
                self.keys[slot] = key;
                self.vals[slot] = new_idx;
                self.todo[new_idx] = key;
                return new_idx;
            }
            if (self.keys[slot] == key) return idx;
            slot = (slot + 1) & HASH_MASK;
        }
    }
};

fn solve(input: []const u8) Result {
    var table: StoneTable = .{};
    var stones: [MAX_STONES]Stone = undefined;
    var buf_a: [MAX_STONES]u64 = undefined;
    var buf_b: [MAX_STONES]u64 = undefined;

    var cur: *[MAX_STONES]u64 = &buf_a;
    var nxt: *[MAX_STONES]u64 = &buf_b;

    var i: usize = 0;
    while (i < input.len) {
        if (input[i] < '0' or input[i] > '9') {
            i += 1;
            continue;
        }
        var value: u64 = 0;
        while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
            value = value * 10 + @as(u64, input[i] - '0');
        }
        var is_new: bool = false;
        const idx = table.getOrInsert(value, &is_new);
        if (is_new) {
            cur[idx] = 1;
        } else {
            cur[idx] += 1;
        }
    }

    var p1: u64 = 0;
    var expanded_until: usize = 1;

    var blink: usize = 0;
    while (blink < 75) : (blink += 1) {
        if (blink == 25) {
            var sum: u64 = 0;
            for (cur[1..table.count]) |amt| sum += amt;
            p1 = sum;
        }

        const old_count: usize = table.count;
        for (expanded_until..old_count) |idx| {
            const number = table.todo[idx];
            if (number == 0) {
                stones[idx] = .{ .first = table.indexOf(1), .second = 0 };
            } else {
                const digits = digitsCount(number);
                if ((digits & 1) == 0) {
                    const power = POW10[digits >> 1];
                    const first = table.indexOf(number / power);
                    const second = table.indexOf(number % power);
                    stones[idx] = .{ .first = first, .second = second };
                } else {
                    stones[idx] = .{ .first = table.indexOf(number * 2024), .second = 0 };
                }
            }
        }
        expanded_until = old_count;

        @memset(nxt[0..table.count], 0);
        for (1..old_count) |idx| {
            const amt = cur[idx];
            const s = stones[idx];
            nxt[s.first] += amt;
            nxt[s.second] += amt;
        }

        const tmp = cur;
        cur = nxt;
        nxt = tmp;
    }

    var p2: u64 = 0;
    for (cur[1..table.count]) |amt| p2 += amt;
    return .{ .p1 = p1, .p2 = p2 };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();
    const start = std.Io.Clock.awake.now(io);
    var result = solve(input);
    std.mem.doNotOptimizeAway(&result);
    const elapsed_ns = start.durationTo(std.Io.Clock.awake.now(io)).nanoseconds;
    const elapsed_us = @as(f64, @floatFromInt(elapsed_ns)) / 1000.0;
    std.debug.print("Part 1: {}\n", .{result.p1});
    std.debug.print("Part 2: {}\n", .{result.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
