
const std = @import("std");
const Io = std.Io;

pub fn print(comptime fmt: []const u8, toks: anytype) !void {
    const io = Io.Threaded.global_single_threaded.io();
    var buf: [8192]u8 = undefined;
    var out: Io.File.Writer = .init(.stdout(), io, &buf);

    out.interface.print(fmt, toks) catch return;
    out.interface.flush() catch return;
}
