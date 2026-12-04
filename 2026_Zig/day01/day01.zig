const std = @import("std");

const Result = struct { p1: u32, p2: u32 };

pub fn solve(input: []const u8) Result {
    var freq0: [1008]u16 = @splat(0);
    var freq1: [1008]u16 = @splat(0);

    var i: usize = 0;
    const V32 = @Vector(32, u8);
    const V32i = @Vector(32, i8);
    const V16i = @Vector(16, i16);
    const V16 = @Vector(16, u16);
    const V8 = @Vector(8, u32);
    const zero_u8: V32 = @splat('0');
    const nine_u8: V32 = @splat(9);
    const mask_nl8: V8 = @splat(0xFF000000);
    const val_nl8: V8 = @splat(0x0A000000);
    const dig_mask: V32 = @bitCast(@as(V8, @splat(0x00FFFFFF)));
    const mul_i8: V32i = @bitCast(@as(V8, @splat(0x00010A64)));
    const ones_i16: V16i = @splat(1);

    // 2x unrolled (64 bytes = 16 lines per iteration) with dual independent histograms
    while (i + 64 <= input.len) {
        @prefetch(input.ptr + i + 256, .{ .rw = .read, .locality = 3, .cache = .data });
        const raw0: V32 = input[i..][0..32].*;
        const raw1: V32 = input[i + 32 ..][0..32].*;
        const w0: V8 = @bitCast(raw0);
        const w1: V8 = @bitCast(raw1);

        const sub0 = (raw0 -% zero_u8) & dig_mask;
        const sub1 = (raw1 -% zero_u8) & dig_mask;

        const nl_ok = @reduce(.And, ((w0 & mask_nl8) == val_nl8) & ((w1 & mask_nl8) == val_nl8));
        const dig_ok = @reduce(.And, (sub0 <= nine_u8) & (sub1 <= nine_u8));
        if (nl_ok and dig_ok) {
            const p0: V16i = asm ("vpmaddubsw %[m], %[s], %[out]"
                : [out] "=x" (-> V16i),
                : [s] "x" (sub0),
                  [m] "x" (mul_i8),
            );
            const p1: V16i = asm ("vpmaddubsw %[m], %[s], %[out]"
                : [out] "=x" (-> V16i),
                : [s] "x" (sub1),
                  [m] "x" (mul_i8),
            );
            const id0_i: @Vector(8, i32) = asm ("vpmaddwd %[o], %[p], %[out]"
                : [out] "=x" (-> @Vector(8, i32)),
                : [p] "x" (p0),
                  [o] "x" (ones_i16),
            );
            const id1_i: @Vector(8, i32) = asm ("vpmaddwd %[o], %[p], %[out]"
                : [out] "=x" (-> @Vector(8, i32)),
                : [p] "x" (p1),
                  [o] "x" (ones_i16),
            );
            const id0: V8 = @bitCast(id0_i);
            const id1: V8 = @bitCast(id1_i);
            inline for (0..8) |k| {
                freq0[id0[k]] += 1;
                freq1[id1[k]] += 1;
            }
            i += 64;
            continue;
        }
        break;
    }

    while (i + 32 <= input.len) {
        const raw: V32 = input[i..][0..32].*;
        const words: V8 = @bitCast(raw);
        const sub = (raw -% zero_u8) & dig_mask;
        const nl_ok = @reduce(.And, (words & mask_nl8) == val_nl8);
        const dig_ok = @reduce(.And, sub <= nine_u8);
        if (nl_ok and dig_ok) {
            const pairs: V16i = asm ("vpmaddubsw %[m], %[s], %[out]"
                : [out] "=x" (-> V16i),
                : [s] "x" (sub),
                  [m] "x" (mul_i8),
            );
            const ids_i32: @Vector(8, i32) = asm ("vpmaddwd %[o], %[p], %[out]"
                : [out] "=x" (-> @Vector(8, i32)),
                : [p] "x" (pairs),
                  [o] "x" (ones_i16),
            );
            const ids: V8 = @bitCast(ids_i32);
            inline for (0..8) |k| {
                freq0[ids[k]] += 1;
            }
            i += 32;
            continue;
        }
        break;
    }

    while (i + 3 < input.len) {
        if (input[i + 3] == '\n' and input[i] >= '0' and input[i + 1] >= '0' and input[i + 2] >= '0') {
            const id = @as(u32, input[i] - '0') * 100 + @as(u32, input[i + 1] - '0') * 10 + @as(u32, input[i + 2] - '0');
            freq0[id] += 1;
            i += 4;
            continue;
        }
        break;
    }

    while (i < input.len) {
        if (input[i] >= '0' and input[i] <= '9') {
            var id: u32 = 0;
            while (i < input.len and input[i] >= '0' and input[i] <= '9') : (i += 1) {
                id = id * 10 + @as(u32, input[i] - '0');
            }
            freq0[id] += 1;
        } else {
            i += 1;
        }
    }

    var top_c = [3]u16{ 0, 0, 0 };
    var top_id = [3]u32{ 0, 0, 0 };
    const max_u16 = std.math.maxInt(u16);
    var bot_c = [3]u16{ max_u16, max_u16, max_u16 };
    var bot_id = [3]u32{ 0, 0, 0 };

    const zero16: V16 = @splat(0);
    const max16: V16 = @splat(max_u16);

    var chunk_idx: usize = 0;
    while (chunk_idx < 1000) : (chunk_idx += 16) {
        const v0: V16 = freq0[chunk_idx..][0..16].*;
        const v1: V16 = freq1[chunk_idx..][0..16].*;
        const v = v0 + v1;

        if (@reduce(.Max, v) > top_c[2]) {
            const arr: [16]u16 = v;
            for (arr, 0..) |count, k| {
                if (count > top_c[2]) {
                    const cur_id: u32 = @intCast(chunk_idx + k);
                    if (count > top_c[0]) {
                        top_c[2] = top_c[1];
                        top_id[2] = top_id[1];
                        top_c[1] = top_c[0];
                        top_id[1] = top_id[0];
                        top_c[0] = count;
                        top_id[0] = cur_id;
                    } else if (count > top_c[1]) {
                        top_c[2] = top_c[1];
                        top_id[2] = top_id[1];
                        top_c[1] = count;
                        top_id[1] = cur_id;
                    } else {
                        top_c[2] = count;
                        top_id[2] = cur_id;
                    }
                }
            }
        }

        const vnz = @select(u16, v == zero16, max16, v);
        if (@reduce(.Min, vnz) < bot_c[2]) {
            const arr_nz: [16]u16 = vnz;
            for (arr_nz, 0..) |nz, k| {
                if (nz < bot_c[2]) {
                    const cur_id: u32 = @intCast(chunk_idx + k);
                    if (nz < bot_c[0]) {
                        bot_c[2] = bot_c[1];
                        bot_id[2] = bot_id[1];
                        bot_c[1] = bot_c[0];
                        bot_id[1] = bot_id[0];
                        bot_c[0] = nz;
                        bot_id[0] = cur_id;
                    } else if (nz < bot_c[1]) {
                        bot_c[2] = bot_c[1];
                        bot_id[2] = bot_id[1];
                        bot_c[1] = nz;
                        bot_id[1] = cur_id;
                    } else {
                        bot_c[2] = nz;
                        bot_id[2] = cur_id;
                    }
                }
            }
        }
    }

    return .{
        .p1 = top_id[0] * top_id[1] * top_id[2],
        .p2 = bot_id[0] * bot_id[1] * bot_id[2],
    };
}

pub fn main() !void {
    const input = @embedFile("input.txt");
    const io = std.Io.Threaded.global_single_threaded.io();

    const warmup_iters = 100;
    for (0..warmup_iters) |_| {
        std.mem.doNotOptimizeAway(solve(input));
    }

    const iters = 1000;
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
