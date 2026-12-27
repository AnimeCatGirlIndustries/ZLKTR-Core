//! Which key, with which modifiers, asks for what (docs/spec/ui.md, "Keys" and "Actions").
//! One table for every target: a target says which key was pressed and knows no binding.
const std = @import("std");

/// A key by what it is, never by a platform's code: each target maps its own codes to these
/// once.
pub const Key = enum(u8) {
    // zig fmt: off
    a, b, c, d, e, f, g, h, i, j, k, l, m, n, o, p, q, r, s, t, u, v, w, x, y, z,
    @"0", @"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9",
    up, down, left, right,
    enter, escape, tab, backspace, delete, home, end, page_up, page_down, space,
    f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12,
    // zig fmt: on
};

pub const Modifiers = packed struct(u8) {
    shift: bool = false,
    control: bool = false,
    alt: bool = false,
    super: bool = false,
    _: u4 = 0,

    /// One of those that make a key a command and not a character is held.
    pub fn command(m: Modifiers) bool {
        return m.control or m.alt or m.super;
    }
};

/// What a control or a key asks of the interface.
pub const Action = enum(u8) {
    menu,
    browser,
    /// Close what is on top: the on-screen keyboard, the text field, the panel.
    back,
    /// Move the focus along a list or a panel's targets.
    next,
    previous,
    /// Change the focused row's value a step. On a target with no value the arrows that
    /// ask for these move the focus instead.
    increase,
    decrease,
    page_next,
    page_previous,
    first,
    last,
    tab_next,
    tab_previous,
    /// What a press on the focused target does.
    activate,
    search,
    keyboard,
    load_first,
    load_second,

    /// A key held down asks again at each of its repeats. Only a move does: a held key
    /// opens a panel, presses a target or loads a deck once.
    pub fn repeats(action: Action) bool {
        return switch (action) {
            .next, .previous, .increase, .decrease, .page_next, .page_previous => true,
            else => false,
        };
    }
};

pub const Row = struct { key: Key, with: Modifiers = .{}, action: Action };

pub const table = [_]Row{
    .{ .key = .up, .action = .previous },
    .{ .key = .down, .action = .next },
    .{ .key = .left, .action = .decrease },
    .{ .key = .right, .action = .increase },
    .{ .key = .enter, .action = .activate },
    .{ .key = .space, .action = .activate },
    .{ .key = .escape, .action = .back },
    .{ .key = .tab, .action = .tab_next },
    .{ .key = .tab, .with = .{ .shift = true }, .action = .tab_previous },
    .{ .key = .page_up, .action = .page_previous },
    .{ .key = .page_down, .action = .page_next },
    .{ .key = .home, .action = .first },
    .{ .key = .end, .action = .last },
    .{ .key = .f1, .action = .menu },
    .{ .key = .f2, .action = .browser },
    .{ .key = .f3, .action = .search },
    .{ .key = .f, .with = .{ .control = true }, .action = .search },
    .{ .key = .f4, .action = .keyboard },
    .{ .key = .f5, .action = .load_first },
    .{ .key = .f6, .action = .load_second },
};

comptime {
    // a key with its modifiers asks for one thing
    for (table, 0..) |row, i| for (table[i + 1 ..]) |other| {
        std.debug.assert(row.key != other.key or row.with != other.with);
    };
}

/// The action a key's press, or its repeat, asks for; null when it asks for nothing. The
/// modifiers are the row's exactly: a key held with one more is another key. What a key
/// does to a focused text field is the step's, asked before this.
pub fn asked(key: Key, with: Modifiers, repeat: bool) ?Action {
    for (table) |row| {
        if (row.key != key or row.with != with) continue;
        return if (repeat and !row.action.repeats()) null else row.action;
    }
    return null;
}

const testing = std.testing;

test "a key asks for its row's action, with the row's modifiers and no others" {
    try testing.expectEqual(Action.menu, asked(.f1, .{}, false).?);
    try testing.expectEqual(Action.tab_next, asked(.tab, .{}, false).?);
    try testing.expectEqual(Action.tab_previous, asked(.tab, .{ .shift = true }, false).?);
    try testing.expectEqual(Action.search, asked(.f, .{ .control = true }, false).?);
    try testing.expectEqual(null, asked(.f, .{}, false));
    try testing.expectEqual(null, asked(.f, .{ .control = true, .shift = true }, false));
    try testing.expectEqual(null, asked(.f1, .{ .alt = true }, false));
    try testing.expectEqual(null, asked(.f12, .{}, false));
}

test "a held key moves again at each repeat, and opens, presses and loads once" {
    try testing.expectEqual(Action.next, asked(.down, .{}, true).?);
    try testing.expectEqual(Action.increase, asked(.right, .{}, true).?);
    for ([_]Key{ .f1, .f2, .f5, .enter, .space, .escape, .tab }) |key| {
        try testing.expect(asked(key, .{}, false) != null);
        try testing.expectEqual(null, asked(key, .{}, true));
    }
}

test "every action has a key" {
    for (std.enums.values(Action)) |wanted| {
        for (table) |row| {
            if (row.action == wanted) break;
        } else return error.TestUnexpectedResult;
    }
}

test "a character's key is told from a command's by the modifiers" {
    try testing.expect(!(Modifiers{ .shift = true }).command());
    for ([_]Modifiers{ .{ .control = true }, .{ .alt = true }, .{ .super = true } }) |m| try testing.expect(m.command());
}
