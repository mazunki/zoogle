const std = @import("std");
const Io = std.Io;
const Ast = std.zig.Ast;

pub fn meow(a: u32, b: u32) u64 {
    return a + b;
}

fn print(comptime fmt: []const u8, toks: anytype) !void {
    const io = Io.Threaded.global_single_threaded.io();
    var buf: [8192]u8 = undefined;
    var out: Io.File.Writer = .init(.stdout(), io, &buf);

    out.interface.print(fmt, toks) catch return;
    out.interface.flush() catch return;
}

fn parse(alloc: std.mem.Allocator, text: []const u8) !void {
    const textz: [:0]const u8 = try alloc.dupeSentinel(u8, text, 0);
    const tree = try Ast.parse(alloc, textz, .{});

    for (tree.nodes.items(.tag), 0..) |tag, n| {
        if (tag != .fn_decl) continue;

        const node: Ast.Node.Index = @fromBackingInt(@intCast(n));
        var buf: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buf, node).?;
        const fn_name = tree.tokenSlice(proto.name_token.?);
        const fn_ret = tree.getNodeSource(proto.ast.return_type.unwrap().?);

        var params: std.ArrayList([]const u8) = .empty;

        var it = proto.iterate(&tree);
        while (it.next()) |param| {
            const pname = tree.tokenSlice(param.name_token.?);
            const ptype = if (param.type_expr) |te| tree.getNodeSource(te) else "anytype";

            const pexpr = try std.fmt.allocPrint(alloc, "{s}: {s}", .{pname, ptype});
            try params.append(alloc, pexpr);
        }

        try print("{s}({s}) {s}\n", .{
            fn_name,
            try std.mem.join(alloc, ", ", params.items),
            fn_ret,
        });

    }

}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 2) {
        std.log.err("usage: zoogle <file.zig>", .{});
        std.process.exit(2);
    }

    const source = try Io.Dir.cwd().readFileAlloc(init.io, args[1], arena, .unlimited);
    try parse(arena, source);
}
