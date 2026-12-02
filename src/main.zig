const std = @import("std");
const Io = std.Io;
const print = @import("./lazy.zig").print;
const parser = @import("./parser.zig");
const zoogler = @import("./query.zig");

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

fn printFuncs(t: std.Io.Terminal, funcs: []const parser.Function) !void {
    for (funcs) |func| {
        try t.setColor(.dim);
        try t.writer.print("{s}:{d}: ", .{ func.path, func.line_no });
        try t.setColor(.reset);
        try func.render(t);
        try t.writer.writeAll("\n");
    }
}

fn Hit(comptime T: type) type {
    return struct { func: *const T, score: usize, };
}
fn searchFuncs(alloc: std.mem.Allocator, funcs: []const parser.Function, query: zoogler.Query) ![]Hit(parser.Function) {
    var hits: std.ArrayList(Hit(parser.Function)) = .empty;
    for (funcs) |*func| {
        if (!query.matches(func.*)) continue;
        try hits.append(alloc, .{ .func = func, .score = query.score(func.*) });
    }
    return try hits.toOwnedSlice(alloc);
}

fn better(_: void, a: Hit(parser.Function), b: Hit(parser.Function)) bool {
    if (a.score != b.score) return a.score > b.score;
    return a.func.name.len < b.func.name.len;
}

fn sort(alloc: std.mem.Allocator, hits: []Hit(parser.Function)) ![]parser.Function {
    var best: std.ArrayList(parser.Function) = .empty;
    std.mem.sort(Hit(parser.Function), hits, {}, better);
    for (hits) |hit| {
        try best.append(alloc, hit.func.*);
    }
    return try best.toOwnedSlice(alloc);
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 2) {
        std.log.err("usage: zoogle <query...> -- [paths...]", .{});
        std.process.exit(2);
    }
    var query: zoogler.Query = .{};
    var paths: std.ArrayList([]const u8) = .empty;
    try paths.append(arena, @import("options").std_dir);
    for (args[1..], 1..) |arg, i| {
        if (std.mem.eql(u8, arg, "--")) {
            for (args[i + 1 ..]) |p| try paths.append(arena, p);
            break;
        }
        try query.add(arena, arg);
    }

    var funcs: std.ArrayList(parser.Function) = .empty;
    for (paths.items) |p|
        try walk(init.io, arena, init.gpa, &funcs, p);

    var buf: [8192]u8 = undefined;
    var out: Io.File.Writer = .init(.stdout(), init.io, &buf);
    const no_color = init.environ_map.get("NO_COLOR") != null;
    const mode: Io.Terminal.Mode = try .detect(init.io, .stdout(), no_color, false);
    const term: Io.Terminal = .{
        .writer = &out.interface,
        .mode = mode,
    };

    // try printFuncs(term, &funcs);
    // try out.interface.flush();

    const filtered = try searchFuncs(arena, funcs.items, query);
    const best = try sort(arena, filtered);
    try printFuncs(term, best);
    try out.interface.flush();
}
