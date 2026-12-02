const std = @import("std");
const Io = std.Io;

const Ast = std.zig.Ast;

const Lines = struct {
    source: []const u8,
    pos: usize = 0,
    line: usize = 1,

    fn at(l: *Lines, pos: usize) usize {
        l.line += std.mem.countScalar(u8, l.source[l.pos..pos], '\n');
        l.pos = pos;
        return l.line;
    }
};

pub const Parsed = struct {
    functions: []const Function,
    errors: usize,
};

pub const Function = struct {
    line_no: usize,
    name: []const u8,
    params: []const Param,
    returns: []const u8,
    path: []const u8,

    const Param = struct { name: []const u8, type: []const u8, };

    fn init(alloc: std.mem.Allocator, tree: *const Ast, node: Ast.Node.Index, path: []const u8, lines: *Lines) !?Function {
        var buf: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buf, node).?;
        const fn_name = tree.tokenSlice(proto.name_token.?);
        const ret = proto.ast.return_type.unwrap().?;
        // the ! of an inferred error set sits before the return type node
        const inferred = tree.tokenTag(tree.firstToken(ret) - 1) == .bang;
        const fn_ret = if (inferred)
            try std.fmt.allocPrint(alloc, "!{s}", .{tree.getNodeSource(ret)})
        else
            tree.getNodeSource(ret);

        var params: std.ArrayList(Param) = .empty;
        var it = proto.iterate(tree);
        while (it.next()) |param| {
            const pname = if (param.name_token) |t| tree.tokenSlice(t) else "_";
            const ptype = if (param.type_expr) |te| tree.getNodeSource(te) else "anytype";

            const p = Param{ .name = pname, .type = ptype };
            try params.append(alloc, p);
        }
        return .{
            .line_no = lines.at(tree.tokenStart(proto.name_token.?)),
            .name = fn_name,
            .params = try params.toOwnedSlice(alloc),
            .returns = fn_ret,
            .path = path,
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

const Parser = struct {
    alloc: std.mem.Allocator,
    path: []const u8,
    tree: *const Ast,
    lines: Lines,

    fn init(alloc: std.mem.Allocator, path: []const u8, tree: *const Ast) Parser {
        return .{
            .alloc = alloc,
            .path = path,
            .tree = tree,
            .lines = .{ .source = tree.source },
        };
    }

    fn functions(p: *Parser) ![]const Function {
        var funcs: std.ArrayList(Function) = .empty;
        for (p.tree.nodes.items(.tag), 0..) |tag, n| {
            if (tag != .fn_decl) continue;

            const node: Ast.Node.Index = @fromBackingInt(@intCast(n));
            const f = try p.function(node);

            try funcs.append(p.alloc, f);
        }
        return funcs.toOwnedSlice(p.alloc);
    }

    fn function(p: *Parser, node: Ast.Node.Index) !Function {
        const f = try Function.init(p.alloc, p.tree, node, p.path, &p.lines);
        return f.?;
    }
};

pub fn parseFile(io: Io, alloc: std.mem.Allocator, temp: std.mem.Allocator, path: []const u8) !Parsed {
    const source = try Io.Dir.cwd().readFileAlloc(io, path, alloc, .unlimited);
    const textz: [:0]const u8 = try alloc.dupeSentinel(u8, source, 0);
    return parse(alloc, temp, path, textz);
}

pub fn parse(alloc: std.mem.Allocator, temp: std.mem.Allocator, path: []const u8, source: [:0]const u8) !Parsed {
    var tree = try Ast.parse(temp, source, .{});
    defer tree.deinit(temp);

    var p: Parser = .init(alloc, path, &tree);
    return .{
        .functions = try p.functions(),
        .errors = tree.errors.len,
    };
}
