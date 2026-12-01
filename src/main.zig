const std = @import("std");
const Io = std.Io;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) {
        std.log.err("usage: zoogle <file.zig>", .{});
        std.process.exit(2);
    }

    const source = try Io.Dir.cwd().readFileAllocOptions(init.io, args[1], arena, .unlimited, .of(u8), 0);

    var buf: [8192]u8 = undefined;
    var out: Io.File.Writer = .init(.stdout(), init.io, &buf);

    // TODO: list the functions
    try out.interface.print("{d} bytes\n", .{source.len});

    try out.interface.flush();
}
