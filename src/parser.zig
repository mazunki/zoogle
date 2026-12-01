const std = @import("std");
const Io = std.Io;

const Ast = std.zig.Ast;

pub const Parsed = struct {
    functions: []const Function,
    errors: usize,
};

const Function = struct {
    name: []const u8,
    params: []const Param,
    returns: []const u8,

    line: usize,

    const Param = struct { name: []const u8, type: []const u8, };

    fn init(alloc: std.mem.Allocator, tree: *const Ast, node: Ast.Node.Index, line: usize) !?Function {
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
            .line = line,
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

    pub fn render(f: Function, t: Io.Terminal) !void {
        const w = t.writer;
        try t.setColor(.bold);
        try w.writeAll(f.name);
        try t.setColor(.reset);

        try w.writeAll("(");
        for (f.params, 0..) |p, n| {
            if (n > 0) try w.writeAll(", ");
            try w.print("{s}: ", .{p.name});
            try t.setColor(.cyan);
            try w.writeAll(p.type);
            try t.setColor(.reset);
        }
        try w.writeAll(") ");

        try t.setColor(.yellow);
        try w.writeAll(f.returns);
        try t.setColor(.reset);
    }
};

fn parseFuncs(alloc: std.mem.Allocator, tree: Ast) ![]Function {
    var funcs: std.ArrayList(Function) = .empty;
    for (tree.nodes.items(.tag), 0..) |tag, n| {
        if (tag != .fn_decl) continue;

        const node: Ast.Node.Index = @fromBackingInt(@intCast(n));
        const f = try Function.init(alloc, &tree, node, 0);
        try funcs.append(alloc, f.?);
    }

    return funcs.toOwnedSlice(alloc);
}

pub fn parse(alloc: std.mem.Allocator, text: []const u8) !Parsed {
    const textz: [:0]const u8 = try alloc.dupeSentinel(u8, text, 0);
    const tree = try Ast.parse(alloc, textz, .{});

    const funcs = try parseFuncs(alloc, tree);

    return .{
        .functions = funcs,
        .errors = 0, // TODO
    };
}
