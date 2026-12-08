const std = @import("std");

const Result = struct { p1: usize, p2: usize };

const OpKind = enum(u8) {
    append,
    mul,
    div,
    replace,
    octal,
    bksp,
};

const Button = struct {
    kind: OpKind,
    a: u16,
    b: i16,
};

inline fn pushBranchless(num: u16, seen: *[10_001]u8, numbers: *[10_001]u16, next_tail: *usize) void {
    const is_new: usize = seen[num] ^ 1;
    seen[num] = 1;
    numbers[next_tail.*] = num;
    next_tail.* += is_new;
}

inline fn sumSlice(slice: []const u16) usize {
    const V8 = @Vector(8, u32);
    var acc: V8 = @splat(0);
    var idx: usize = 0;
    while (idx + 16 <= slice.len) : (idx += 16) {
        const v: [16]u16 = slice[idx..][0..16].*;
        const lo: V8 = @as(@Vector(8, u16), v[0..8].*);
        const hi: V8 = @as(@Vector(8, u16), v[8..16].*);
        acc += lo + hi;
    }
    var sum: usize = @reduce(.Add, acc);
    while (idx < slice.len) : (idx += 1) {
        sum += slice[idx];
    }
    return sum;
}

pub fn solve(input: []const u8) Result {
    var buttons_buf: [16]Button = undefined;
    var num_buttons: usize = 0;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and input[i] != '[') : (i += 1) {}
        if (i >= input.len) break;
        i += 1;
        const start = i;
        while (i < input.len and input[i] != ']') : (i += 1) {}
        const tok = input[start..i];
        if (i < input.len) i += 1;

        if (tok.len == 1) {
            buttons_buf[num_buttons] = .{ .kind = .append, .a = tok[0] - '0', .b = 0 };
            num_buttons += 1;
        } else if (tok[0] == '*') {
            buttons_buf[num_buttons] = .{ .kind = .mul, .a = tok[1] - '0', .b = 0 };
            num_buttons += 1;
        } else if (tok[0] == '/') {
            buttons_buf[num_buttons] = .{ .kind = .div, .a = tok[1] - '0', .b = 0 };
            num_buttons += 1;
        } else if (tok[0] == 'o') {
            buttons_buf[num_buttons] = .{ .kind = .octal, .a = 0, .b = 0 };
            num_buttons += 1;
        } else if (tok[0] == 'b') {
            buttons_buf[num_buttons] = .{ .kind = .bksp, .a = 0, .b = 0 };
            num_buttons += 1;
        } else {
            const a: u16 = tok[0] - '0';
            const b: i16 = @as(i16, tok[3] - '0') - @as(i16, @intCast(a));
            buttons_buf[num_buttons] = .{ .kind = .replace, .a = a, .b = b };
            num_buttons += 1;
        }
    }

    const buttons = buttons_buf[0..num_buttons];

    var numbers: [10_001]u16 = undefined;
    var seen: [10_001]u8 = @splat(0);
    numbers[0] = 0;
    seen[0] = 1;
    seen[10_000] = 1;

    var head: usize = 0;
    var tail: usize = 1;
    var round: usize = 0;
    var p1: usize = 0;

    while (head < tail and round < 10_000) {
        if (round == 3) {
            p1 = sumSlice(numbers[0..tail]);
        }
        const cur_tail = tail;
        var next_tail = cur_tail;
        const todo = numbers[head..cur_tail];

        for (buttons) |btn| {
            switch (btn.kind) {
                .append => {
                    const a = btn.a;
                    for (todo) |n| {
                        if (n < 1000) pushBranchless(n * 10 + a, &seen, &numbers, &next_tail);
                    }
                },
                .mul => {
                    const a = btn.a;
                    const limit: u16 = if (a == 0) 10_000 else 9999 / a + 1;
                    for (todo) |n| {
                        if (n < limit) pushBranchless(n * a, &seen, &numbers, &next_tail);
                    }
                },
                .div => {
                    switch (btn.a) {
                        1 => for (todo) |n| pushBranchless(n, &seen, &numbers, &next_tail),
                        2 => for (todo) |n| pushBranchless(n >> 1, &seen, &numbers, &next_tail),
                        3 => for (todo) |n| pushBranchless(n / 3, &seen, &numbers, &next_tail),
                        4 => for (todo) |n| pushBranchless(n >> 2, &seen, &numbers, &next_tail),
                        5 => for (todo) |n| pushBranchless(n / 5, &seen, &numbers, &next_tail),
                        6 => for (todo) |n| pushBranchless(n / 6, &seen, &numbers, &next_tail),
                        7 => for (todo) |n| pushBranchless(n / 7, &seen, &numbers, &next_tail),
                        8 => for (todo) |n| pushBranchless(n >> 3, &seen, &numbers, &next_tail),
                        9 => for (todo) |n| pushBranchless(n / 9, &seen, &numbers, &next_tail),
                        else => {},
                    }
                },
                .octal => {
                    for (todo) |n| {
                        if (n < 4096) {
                            const num = 1000 * ((n >> 9) & 7) + 100 * ((n >> 6) & 7) + 10 * ((n >> 3) & 7) + (n & 7);
                            pushBranchless(num, &seen, &numbers, &next_tail);
                        }
                    }
                },
                .bksp => {
                    for (todo) |n| {
                        pushBranchless(n / 10, &seen, &numbers, &next_tail);
                    }
                },
                .replace => {
                    const a = btn.a;
                    const diff = btn.b;
                    const V16 = @Vector(16, u16);
                    const V16i = @Vector(16, i16);
                    const a_v: V16 = @splat(a);
                    const diff_v: V16i = @splat(diff);
                    const c10_v: V16 = @splat(10);
                    const c100_v: V16 = @splat(100);
                    const c1000_v: V16 = @splat(1000);
                    const magic16: V16 = @splat(52429);
                    const sh3: @Vector(16, u4) = @splat(3);

                    var idx: usize = 0;
                    while (idx + 16 <= todo.len) : (idx += 16) {
                        const nv: V16 = todo[idx..][0..16].*;
                        const hi1: V16 = asm ("vpmulhuw %[m], %[v], %[out]"
                            : [out] "=x" (-> V16),
                            : [v] "x" (nv),
                              [m] "x" (magic16),
                        );
                        const q1 = hi1 >> sh3;
                        const d0 = nv - q1 * c10_v;

                        const hi2: V16 = asm ("vpmulhuw %[m], %[v], %[out]"
                            : [out] "=x" (-> V16),
                            : [v] "x" (q1),
                              [m] "x" (magic16),
                        );
                        const q2 = hi2 >> sh3;
                        const d1 = q1 - q2 * c10_v;

                        const hi3: V16 = asm ("vpmulhuw %[m], %[v], %[out]"
                            : [out] "=x" (-> V16),
                            : [v] "x" (q2),
                              [m] "x" (magic16),
                        );
                        const d3 = hi3 >> sh3;
                        const d2 = q2 - d3 * c10_v;

                        const m0 = @select(i16, d0 == a_v, @as(V16i, @splat(1)), @as(V16i, @splat(0)));
                        const m1 = @select(i16, (d1 == a_v) & (nv >= c10_v), @as(V16i, @splat(10)), @as(V16i, @splat(0)));
                        const m2 = @select(i16, (d2 == a_v) & (nv >= c100_v), @as(V16i, @splat(100)), @as(V16i, @splat(0)));
                        const m3 = @select(i16, (d3 == a_v) & (nv >= c1000_v), @as(V16i, @splat(1000)), @as(V16i, @splat(0)));
                        const res: V16 = @intCast(@as(V16i, @intCast(nv)) + (m0 + m1 + m2 + m3) * diff_v);
                        const arr: [16]u16 = res;
                        inline for (0..16) |k| {
                            pushBranchless(arr[k], &seen, &numbers, &next_tail);
                        }
                    }
                    while (idx < todo.len) : (idx += 1) {
                        const n = todo[idx];
                        const q1 = n / 10;
                        const d0 = n - q1 * 10;
                        const q2 = q1 / 10;
                        const d1 = q1 - q2 * 10;
                        const d3 = q2 / 10;
                        const d2 = q2 - d3 * 10;
                        const delta: i16 = @as(i16, @intFromBool(d0 == a)) +
                            10 * @as(i16, @intFromBool(d1 == a and n >= 10)) +
                            100 * @as(i16, @intFromBool(d2 == a and n >= 100)) +
                            1000 * @as(i16, @intFromBool(d3 == a and n >= 1000));
                        const num: u16 = @intCast(@as(i16, @intCast(n)) + delta * diff);
                        pushBranchless(num, &seen, &numbers, &next_tail);
                    }
                },
            }
        }

        head = cur_tail;
        tail = next_tail;
        round += 1;
    }

    const total = sumSlice(numbers[0..tail]);
    if (round <= 3) p1 = total;
    return .{ .p1 = p1, .p2 = total };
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
    std.debug.print("Part 2: {}\n", .{result.p2});
    std.debug.print("Time: {d:.2} microseconds\n", .{elapsed_us});
}
