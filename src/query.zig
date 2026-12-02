
const std = @import("std");
const parser = @import("./parser.zig");

pub fn matches(func: parser.Function, query: []const u8) bool {
    var query_words = std.mem.tokenizeScalar(u8, query, ' ');
    while (query_words.next()) |word| {
        if (std.ascii.findIgnoreCase(func.name, word) == null) return false;
    }
    return true;
}

pub fn matchesAny(func: parser.Function, queries: [][]const u8) bool {
    for (queries) |q| {
        if (matches(func, q)) return true;
    }
    return false;
}

pub fn score(func: parser.Function, queries: []const []const u8) usize {
    var n: usize = 0;
    for (queries) |q| {
        if (matches(func, q)) n+=1;
    }
    return n;
}

pub const Query = struct {
    pub const Param = struct {
        name: ?[]const u8 = null,
        type: ?[]const u8 = null,
        // without a colon: in the name or the type
        either: ?[]const u8 = null,

        fn fits(want: Param, name: []const u8, ty: []const u8) bool {
            if (want.either) |e| {
                if (std.ascii.findIgnoreCase(name, e) == null and !accepts(ty, e)) return false;
            }
            if (want.name) |n| if (std.ascii.findIgnoreCase(name, n) == null) return false;
            if (want.type) |t| if (!accepts(ty, t)) return false;
            return true;
        }
    };

    words: std.ArrayList([]const u8) = .empty,
    params: std.ArrayList(Param) = .empty,
    returns: ?[]const u8 = null,

    // (x) is a parameter named or typed x
    // (name:T), (name:) and (:T) force its meaning
    // :T is the return type, anything else is part of the function name
    pub fn add(q: *Query, alloc: std.mem.Allocator, arg: []const u8) !void {
        if (arg.len >= 2 and arg[0] == '(' and arg[arg.len - 1] == ')') {
            var depth: usize = 0;
            var start: usize = 1;
            for (arg[1 .. arg.len - 1], 1..) |c, i| switch (c) {
                '(', '[', '{' => depth += 1,
                ')', ']', '}' => depth -|= 1,
                ',' => if (depth == 0) {
                    try q.addParam(alloc, arg[start..i]);
                    start = i + 1;
                },
                else => {},
            };
            try q.addParam(alloc, arg[start .. arg.len - 1]);
        } else if (arg.len > 1 and arg[0] == ':') {
            q.returns = arg[1..];
        } else {
            try q.words.append(alloc, arg);
        }
    }

    fn addParam(q: *Query, alloc: std.mem.Allocator, text: []const u8) !void {
        const t = std.mem.trim(u8, text, " ");
        if (t.len == 0) return;
        const colon = topLevel(t, ':') orelse return q.params.append(alloc, .{ .either = t });
        const name = std.mem.trim(u8, t[0..colon], " ");
        const ty = std.mem.trim(u8, t[colon + 1 ..], " ");
        try q.params.append(alloc, .{
            .name = if (name.len > 0) name else null,
            .type = if (ty.len > 0) ty else null,
        });
    }


    // every word is in the name,
    // every (T) has a parameter of its own
    pub fn matches(q: Query, func: parser.Function) bool {
        for (q.words.items) |word| {
            if (std.ascii.findIgnoreCase(func.name, word) == null) return false;
        }
        if (q.returns) |want| {
            if (!gives(func.returns, want)) return false;
        }
        var used: u64 = 0;
        for (q.params.items) |want| {
            for (func.params, 0..) |p, i| {
                const bit = @as(u64, 1) << @intCast(@min(i, 63));
                if (used & bit != 0) continue;
                if (!want.fits(p.name, p.type)) continue;
                used |= bit;
                break;
            } else return false;
        }
        return true;
    }

    // how many (T) params appear in the function's order
    // we know every word is in the name already
    pub fn score(q: Query, func: parser.Function) usize {
        return q.inOrder(func);
    }

    // greedy, so an early loose match can cost a later one
    fn inOrder(q: Query, func: parser.Function) usize {
        var n: usize = 0;
        var next: usize = 0;
        for (q.params.items) |want| {
            for (func.params[next..], next..) |p, i| {
                if (!want.fits(p.name, p.type)) continue;
                n += 1;
                next = i + 1;
                break;
            }
        }
        return n;
    }
};

// outside brackets: [:0]u8 has a colon of its own,
// error{A}!T a ! inside braces
fn topLevel(text: []const u8, char: u8) ?usize {
    var depth: usize = 0;
    for (text, 0..) |c, i| {
        switch (c) {
            '(', '[', '{' => depth += 1,
            ')', ']', '}' => depth -|= 1,
            else => {},
        }
        if (c == char and depth == 0) return i;
    }
    return null;
}

// a bare name like Allocator is looked for inside the type; anything with
// []*?! in it is a whole type and has to be the same one
fn isWhole(want: []const u8) bool {
    return std.mem.findAny(u8, want, "[]*?!") != null;
}

// `[]u8` can go where `[]const u8` is asked for
fn accepts(param: []const u8, want: []const u8) bool {
    if (!isWhole(want)) return std.mem.find(u8, param, want) != null;
    return same(param, want, .{ .strip = !hasConst(want) });
}

// asking for []const u8 is happy with []u8 too
// without a ! of its own, checks error union too
fn gives(returns: []const u8, want: []const u8) bool {
    if (!isWhole(want)) return std.mem.find(u8, returns, want) != null;
    if (want[0] == '!') {
        const bang = topLevel(returns, '!') orelse return false;
        return want.len == 1 or gives(returns[bang + 1 ..], want[1..]);
    }
    const payload = if (topLevel(want, '!') == null)
        if (topLevel(returns, '!')) |bang| returns[bang + 1 ..] else returns
    else
        returns;
    return same(payload, want, .{ .strip = hasConst(want) });
}

fn hasConst(text: []const u8) bool {
    var it = std.mem.tokenizeAny(u8, text, " []*?!(){},");
    while (it.next()) |t| if (std.mem.eql(u8, t, "const")) return true;
    return false;
}

const Same = struct { strip: bool };

fn same(a: []const u8, b: []const u8, opts: Same) bool {
    var abuf: [256]u8 = undefined;
    var bbuf: [256]u8 = undefined;
    const x = normalise(&abuf, a, opts.strip) orelse return false;
    const y = normalise(&bbuf, b, opts.strip) orelse return false;
    return std.mem.eql(u8, x, y);
}

fn normalise(buf: []u8, text: []const u8, strip: bool) ?[]const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        const c = text[i];
        if (strip and isConstAt(text, i)) {
            i += "const".len;
            continue;
        }
        i += 1;
        if (c == ' ' or c == '\t' or c == '\n') continue;
        if (n == buf.len) return null;
        buf[n] = c;
        n += 1;
    }
    return buf[0..n];
}

fn isConstAt(text: []const u8, i: usize) bool {
    if (!std.mem.startsWith(u8, text[i..], "const")) return false;
    const end = i + "const".len;
    const before = i == 0 or !isIdent(text[i - 1]);
    const after = end == text.len or !isIdent(text[end]);
    return before and after;
}

fn isIdent(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}
