const std = @import("std");
const Io = std.Io;
const print = @import("./lazy.zig").print;

const Ast = std.zig.Ast;

const Function = struct {
    name: []const u8,
    params: []const Param,
    returns: []const u8,

    const Param = struct { name: []const u8, type: []const u8, };

    fn init(alloc: std.mem.Allocator, tree: *const Ast, node: Ast.Node.Index) !?Function {
        var buf: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buf, node).?;
        const fn_name = tree.tokenSlice(proto.name_token.?);
        const fn_ret = tree.getNodeSource(proto.ast.return_type.unwrap().?);

        var params: std.ArrayList(Param) = .empty;
        var it = proto.iterate(tree);
        while (it.next()) |param| {
            const pname = if (param.name_token) |t| tree.tokenSlice(t) else "_";
            const ptype = if (param.type_expr) |te| tree.getNodeSource(te) else "anytype";

            const p = Param{ .name = pname, .type = ptype };
            try params.append(alloc, p);
        }
        return .{
            .name = fn_name,
            .params = try params.toOwnedSlice(alloc),
            .returns = fn_ret,
        };
    }

    pub fn format(f: Function, w: *Io.Writer) Io.Writer.Error!void {
        try w.print("{s}(", .{f.name});
        for (f.params, 0..) |p, n| {
            if (n > 0) try w.writeAll(", ");
            try w.print("{s}: {s}", .{ p.name, p.type });
        }
        try w.print(") {s}", .{f.returns});
    }
};

fn parseFuncs(alloc: std.mem.Allocator, tree: Ast) ![]Function {
    var funcs: std.ArrayList(Function) = .empty;
    for (tree.nodes.items(.tag), 0..) |tag, n| {
        if (tag != .fn_decl) continue;

        const node: Ast.Node.Index = @fromBackingInt(@intCast(n));
        const f = try Function.init(alloc, &tree, node);
        try funcs.append(alloc, f.?);
    }

    return funcs.toOwnedSlice(alloc);
}

fn parse(alloc: std.mem.Allocator, text: []const u8) !void {
    const textz: [:0]const u8 = try alloc.dupeSentinel(u8, text, 0);
    const tree = try Ast.parse(alloc, textz, .{});

    const funcs = try parseFuncs(alloc, tree);
    for (funcs) |func|
        try print("{f}\n", .{func});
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
