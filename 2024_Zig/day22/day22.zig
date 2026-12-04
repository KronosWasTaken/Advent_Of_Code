const std = @import("std");

const Result = struct {
    p1: u64,
    p2: u16,
};

const mask: u32 = 0xffffff;
const Vec = @Vector(8, u32);
const Vec64 = @Vector(8, u64);
const mask_vec: Vec = @splat(mask);
const ten_vec: Vec = @splat(10);
const nine_vec: Vec = @splat(9);
const magic_10: Vec64 = @splat(0x1999999A);
const mul_a_vec: Vec = @splat(6859);
const mul_b_vec: Vec = @splat(361);
const mul_c_vec: Vec = @splat(19);

inline fn hash(n_in: u32) u32 {
    var n = n_in;
    n = (n ^ (n << 6)) & mask;
    n = (n ^ (n >> 5)) & mask;
    return (n ^ (n << 11)) & mask;
}

inline fn hashVec(n_in: Vec) Vec {
    var n = n_in;
    n = (n ^ (n << @splat(@as(u5, 6)))) & mask_vec;
    n = (n ^ (n >> @splat(@as(u5, 5)))) & mask_vec;
    return (n ^ (n << @splat(@as(u5, 11)))) & mask_vec;
}

inline fn mod10Vec(n: Vec) Vec {
    const prod = @as(Vec64, n) * magic_10;
    const q: Vec = @intCast(prod >> @splat(@as(u6, 32)));
    return n - q * ten_vec;
}

inline fn toIndex(previous: u32, current: u32) u32 {
    return 9 + current % 10 - previous % 10;
}

fn processScalar(start_num: u32, id: u16, seen: []u16, part_two: *[130336]u16) u32 {
    const zeroth = start_num;
    const first = hash(zeroth);
    const second = hash(first);
    const third = hash(second);

    var a: u32 = undefined;
    var b = toIndex(zeroth, first);
    var c = toIndex(first, second);
    var d = toIndex(second, third);

    var number = third;
    var previous = third % 10;

    var step: u32 = 3;
    while (step < 2000) : (step += 1) {
        number = hash(number);
        const price = number % 10;
        a = b;
        b = c;
        c = d;
        d = 9 + price - previous;
        const index: usize = @intCast(6859 * a + 361 * b + 19 * c + d);
        previous = price;
        if (seen[index] != id) {
            part_two[index] += @intCast(price);
            seen[index] = id;
        }
    }

    return number;
}

fn processSimd(chunk: [8]u32, seen: *[130336]u8, part_two: *[130336]u16) u64 {
    @memset(seen, 0xff);

    const zeroth: Vec = chunk;
    const first = hashVec(zeroth);
    const second = hashVec(first);
    const third = hashVec(second);

    const p0 = mod10Vec(zeroth);
    const p1 = mod10Vec(first);
    const p2 = mod10Vec(second);
    const p3 = mod10Vec(third);

    var a: Vec = undefined;
    var b = nine_vec + p1 - p0;
    var c = nine_vec + p2 - p1;
    var d = nine_vec + p3 - p2;

    var number = third;
    var previous = p3;

    var step: u32 = 3;
    while (step < 2000) : (step += 1) {
        number = hashVec(number);
        const prices = mod10Vec(number);
        a = b;
        b = c;
        c = d;
        d = nine_vec + prices - previous;
        const indices = mul_a_vec * a + mul_b_vec * b + mul_c_vec * c + d;
        previous = prices;

        const idxs: [8]u32 = indices;
        const price_arr: [8]u32 = prices;
        inline for (0..8) |lane| {
            const index: usize = idxs[lane];
            const bit: u8 = (seen[index] >> @as(u3, lane)) & 1;
            seen[index] &= ~(@as(u8, 1) << @as(u3, lane));
            part_two[index] += @as(u16, @intCast(price_arr[lane])) * bit;
        }
    }

    return @reduce(.Add, @as(Vec64, number));
}

const WorkerData = struct {
    numbers: []const u32,
    start_chunk: usize,
    end_chunk: usize,
    p1: u64 = 0,
    part_two: [130336]u16 = @splat(0),
    seen: [130336]u8 = undefined,

    fn run(self: *WorkerData) void {
        var acc: u64 = 0;
        var c_idx = self.start_chunk;
        while (c_idx < self.end_chunk) : (c_idx += 1) {
            const base = c_idx * 8;
            const chunk: [8]u32 = self.numbers[base..][0..8].*;
            acc += processSimd(chunk, &self.seen, &self.part_two);
        }
        self.p1 = acc;
    }
};

pub fn solve(input: []const u8) Result {
    var numbers_buf: [4096]u32 = undefined;
    var num_count: usize = 0;

    var i: usize = 0;
    while (i < input.len) {
        while (i < input.len and (input[i] < '0' or input[i] > '9')) : (i += 1) {}
        if (i >= input.len) break;
        var val: u32 = 0;
        while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
            val = val * 10 + @as(u32, input[i] - '0');
        }
        numbers_buf[num_count] = val;
        num_count += 1;
    }

    const numbers = numbers_buf[0..num_count];
    const simd_chunks = numbers.len / 8;

    const num_threads = 6;
    var workers: [num_threads]WorkerData = undefined;
    for (0..num_threads) |t| {
        workers[t] = .{
            .numbers = numbers,
            .start_chunk = simd_chunks * t / num_threads,
            .end_chunk = simd_chunks * (t + 1) / num_threads,
            .p1 = 0,
            .part_two = @splat(0),
            .seen = undefined,
        };
    }

    var threads: [num_threads - 1]?std.Thread = .{ null, null, null, null, null };
    for (0..num_threads - 1) |t| {
        threads[t] = std.Thread.spawn(.{}, WorkerData.run, .{&workers[t + 1]}) catch null;
    }
    workers[0].run();
    for (threads) |maybe_t| {
        if (maybe_t) |t| t.join();
    }

    var part_one: u64 = 0;
    for (0..num_threads) |t| {
        part_one += workers[t].p1;
    }

    // Handle remaining < 8 numbers on worker 0
    var seen_scalar: [130336]u16 = @splat(std.math.maxInt(u16));
    var id: u16 = 0;
    var rem = simd_chunks * 8;
    while (rem < numbers.len) : (rem += 1) {
        part_one += processScalar(numbers[rem], id, &seen_scalar, &workers[0].part_two);
        id += 1;
    }

    // Merge part_two arrays and find max using AVX2
    const V16 = @Vector(16, u16);
    var vmax: V16 = @splat(0);
    var idx: usize = 0;
    while (idx < 130336) : (idx += 16) {
        var sum: V16 = workers[0].part_two[idx..][0..16].*;
        inline for (1..num_threads) |t| {
            const vt: V16 = workers[t].part_two[idx..][0..16].*;
            sum +%= vt;
        }
        vmax = @max(vmax, sum);
    }

    return .{ .p1 = part_one, .p2 = @reduce(.Max, vmax) };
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
