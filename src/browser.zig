//! A page of a browser: its rows, where it stands and what each row is. What lists a folder,
//! or later a library, makes one; the scene draws it (`scene.browser`). docs/spec/browser.md.
const std = @import("std");
const limits = @import("constants.zig").browser;
const Fault = @import("files/op.zig").Fault;
const Text = @import("text.zig").Text;

/// How a socket's drive stands, from an empty socket to one let go. The words are INFO's.
pub const Standing = enum(u8) {
    /// Nothing is in the socket.
    absent,
    /// What is in it is being looked at.
    checking,
    /// It is no drive we take, or could not be had: a `Refusal` says why.
    refused,
    mounting,
    /// It may be read.
    present,
    /// It is being let go.
    leaving,
    /// Let go and still in its socket: it may be pulled.
    ejected,
    /// It could not be let go.
    stuck,

    /// Whether the drive may be pulled: what the light beside its socket says.
    pub fn use(self: Standing) Use {
        return switch (self) {
            .checking, .mounting, .present, .stuck => .in_use,
            .leaving => .letting_go,
            .absent, .refused, .ejected => .free,
        };
    }

    /// The one word for each.
    pub fn word(self: Standing) []const u8 {
        return standing_words.get(self);
    }
};

/// What a socket's drive is to whoever would pull it.
pub const Use = enum {
    /// Not to be pulled: lit.
    in_use,
    /// Nor yet: blinking.
    letting_go,
    /// It may be, or there is none: dark.
    free,
};

const standing_words: std.enums.EnumArray(Standing, []const u8) = .init(.{
    .absent = "EMPTY",
    .checking = "CHECKING",
    .refused = "REFUSED",
    .mounting = "MOUNTING",
    .present = "PRESENT",
    .leaving = "LEAVING",
    .ejected = "EJECTED",
    .stuck = "STUCK",
});

/// What a row is.
pub const What = union(enum) {
    folder,
    file,
    /// A socket and how its drive stands.
    drive: Standing,
    /// Another device's files, and whether it is reached.
    desktop: bool,
};

pub const Row = struct {
    /// For the screen, by `cut`: never what a file is opened by.
    name: Text(limits.name_bytes) = .{},
    what: What,

    /// Whether OPEN enters it.
    pub fn opens(self: *const Row) bool {
        return switch (self.what) {
            .folder => true,
            .file => false,
            .drive => |standing| standing == .present,
            .desktop => |reached| reached,
        };
    }
};

/// The page being read, there, or not to be had and why.
pub const State = union(enum) { reading, ready, failed: Fault };

/// Where a page stands: its first row's index in the folder, and how many names the folder has.
pub const Stands = struct { first: u16, total: u16 };

/// A view: the path and the rows are its maker's.
pub const Page = struct {
    /// The listing's generation: a selection made in another is not marked.
    generation: u32 = 0,
    state: State = .ready,
    /// Where it is, as the path line says it; null on the first page, the sources.
    path: ?[]const u8 = null,
    /// Whether UP, PREV and NEXT have somewhere to go.
    up: bool = false,
    before: bool = false,
    after: bool = false,
    /// At most `constants.browser.rows_most`.
    rows: []const Row = &.{},
    /// Null where the folder was not counted.
    stands: ?Stands = null,
    /// How many names of the folder are no names, and are not among its rows.
    passed_over: u16 = 0,
};

const testing = std.testing;

test "OPEN enters a folder, a present drive and a desktop that is reached, and nothing else" {
    for ([_]What{ .folder, .{ .drive = .present }, .{ .desktop = true } }) |what|
        try testing.expect((Row{ .what = what }).opens());
    for ([_]What{ .file, .{ .desktop = false } }) |what|
        try testing.expect(!(Row{ .what = what }).opens());
    for (std.enums.values(Standing)) |standing|
        try testing.expectEqual(standing == .present, (Row{ .what = .{ .drive = standing } }).opens());
}

test "a drive may be pulled once it is let go or was never taken, and not while it is looked at, mounted, being let go or stuck" {
    for (std.enums.values(Standing)) |standing| try testing.expectEqual(switch (standing) {
        .absent, .refused, .ejected => Use.free,
        .leaving => .letting_go,
        .checking, .mounting, .present, .stuck => .in_use,
    }, standing.use());
}

test "a drive's states have a word each, no two the same" {
    for (std.enums.values(Standing), 0..) |one, i| {
        try testing.expect(one.word().len != 0);
        for (std.enums.values(Standing)[0..i]) |other| try testing.expect(!std.mem.eql(u8, one.word(), other.word()));
    }
}
