const std = @import("std");

fn solve(data: []const u8) [2]u32 {
    @setRuntimeSafety(false);
    var paper: u32 = 0;
    var ribbon: u32 = 0;
    var i: usize = 0;

    while (i < data.len) {
        var l: u32 = data[i] - '0';
        i += 1;
        while (data[i] != 'x') : (i += 1) {
            l = l * 10 + (data[i] - '0');
        }
        i += 1;

        var w: u32 = data[i] - '0';
        i += 1;
        while (data[i] != 'x') : (i += 1) {
            w = w * 10 + (data[i] - '0');
        }
        i += 1;

        var h: u32 = data[i] - '0';
        i += 1;
        while (i < data.len and data[i] != '\n' and data[i] != '\r') : (i += 1) {
            h = h * 10 + (data[i] - '0');
        }
        while (i < data.len and (data[i] == '\n' or data[i] == '\r')) : (i += 1) {}

        if (l > w) { const t = l; l = w; w = t; }
        if (w > h) { const t = w; w = h; h = t; }
        if (l > w) { const t = l; l = w; w = t; }

        const lw = l * w;
        paper += 2 * (lw + w * h + h * l) + lw;
        ribbon += 2 * (l + w) + (lw * h);
    }
    return .{ paper, ribbon };
}

pub fn main() !void {
    const data = @embedFile("input.txt");

    const _io = std.Io.Threaded.global_single_threaded.io();
    const _timer_start = std.Io.Clock.awake.now(_io);
    const result = solve(data);
    const elapsed_ns = _timer_start.durationTo(std.Io.Clock.awake.now(_io)).nanoseconds;
    const avg_us = @as(f64, @floatFromInt(elapsed_ns)) / 1000.0;

    std.debug.print("Part 1: {}\n", .{result[0]});
    std.debug.print("Part 2: {}\n", .{result[1]});
    std.debug.print("Time: {d:.3} microseconds\n", .{avg_us});
}
