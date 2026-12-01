const std = @import("std");
const Io = std.Io;
const print = @import("./lazy.zig").print;
const parser = @import("./parser.zig");

fn isIgnoredDir(name: []const u8) bool {
    return name[0] == '.' or
    std.mem.eql(u8, name, "zig-out") or
    std.mem.eql(u8, name, "zig-pkg");
}

fn walk(io: Io, alloc: std.mem.Allocator, temp: std.mem.Allocator, funcs: *std.ArrayList(parser.Function), root: []const u8) !void {
    var dir = try Io.Dir.cwd().openDir(io, root, . {.iterate = true});
    defer dir.close(io);

    var walker = try dir.walkSelectively(alloc);
    defer walker.deinit();
    while (try walker.next(io)) |entry| switch (entry.kind) {
        .directory => if (!isIgnoredDir(entry.basename)) try walker.enter(io, entry),
        .file => {
            if (!std.mem.endsWith(u8, entry.basename, ".zig")) continue;

            const path = try std.fs.path.join(alloc, &.{ root, entry.path });
            const parsed = try parser.parseFile(io, alloc, temp, path);
            try funcs.appendSlice(alloc, parsed.functions);
        },
        else => unreachable
    };
}

fn printFuncs(t: std.Io.Terminal, funcs: *std.ArrayList(parser.Function)) !void {
    for (funcs.items) |func| {
        try t.setColor(.dim);
        try t.writer.print("{s}:{d}: ", .{ func.path, func.line_no });
        try t.setColor(.reset);
        try func.render(t);
        try t.writer.writeAll("\n");
    }
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) {
        std.log.err("usage: zoogle <file.zig>", .{});
        std.process.exit(2);
    }
    const paths = [_][]const u8 { ".", @import("options").std_dir };

    var funcs: std.ArrayList(parser.Function) = .empty;
    for (paths) |p|
    try walk(init.io, arena, init.gpa, &funcs, p);

    var buf: [8192]u8 = undefined;
    var out: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const no_color = init.environ_map.get("NO_COLOR") != null;
    const mode: Io.Terminal.Mode = try .detect(init.io, .stdout(), no_color, false);
    const term: Io.Terminal = .{
        .writer = &out.interface,
        .mode = mode,
    };

    try printFuncs(term, &funcs);


    try out.interface.flush();
}
