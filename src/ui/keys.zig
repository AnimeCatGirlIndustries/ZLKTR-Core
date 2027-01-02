//! Which key, with which modifiers, asks what: one table for every target
//! (docs/spec/ui.md, "Actions"). A target maps its platform's codes to `Key` and knows no
//! binding; the step reads the table.
const std = @import("std");
const Action = @import("input.zig").Action;
const Input = @import("input.zig").Input;

/// A key, by what is on it, whatever code a platform has for it.
pub const Key = enum(u8) {
    a,
    b,
    c,
    d,
    e,
    f,
    g,
    h,
    i,
    j,
    k,
    l,
    m,
    n,
    o,
    p,
    q,
    r,
    s,
    t,
    u,
    v,
    w,
    x,
    y,
    z,
    @"0",
    @"1",
    @"2",
    @"3",
    @"4",
    @"5",
    @"6",
    @"7",
    @"8",
    @"9",
    up,
    down,
    left,
    right,
    enter,
    escape,
    tab,
    backspace,
    delete,
    home,
    end,
    page_up,
    page_down,
    space,
    f1,
    f2,
    f3,
    f4,
    f5,
    f6,
    f7,
    f8,
    f9,
    f10,
    f11,
    f12,
};

/// The modifiers held with a key. `super` is the key a Mac's keyboard calls Command.
pub const With = packed struct(u8) {
    shift: bool = false,
    control: bool = false,
    alt: bool = false,
    super: bool = false,
    _: u4 = 0,
};

const Row = struct { key: Key, with: With = .{}, asks: Input.Asked };

const table = [_]Row{
    .{ .key = .tab, .with = .{ .control = true }, .asks = .{ .action = .view_next } },
    .{ .key = .tab, .with = .{ .control = true, .shift = true }, .asks = .{ .action = .view_previous } },
    .{ .key = .page_down, .with = .{ .control = true }, .asks = .{ .action = .section_next } },
    .{ .key = .page_up, .with = .{ .control = true }, .asks = .{ .action = .section_previous } },
    .{ .key = .tab, .asks = .{ .action = .object_next } },
    .{ .key = .tab, .with = .{ .shift = true }, .asks = .{ .action = .object_previous } },
    .{ .key = .up, .asks = .{ .action = .go_up } },
    .{ .key = .down, .asks = .{ .action = .go_down } },
    .{ .key = .left, .asks = .{ .action = .go_left } },
    .{ .key = .right, .asks = .{ .action = .go_right } },
    .{ .key = .enter, .asks = .{ .action = .activate } },
    .{ .key = .space, .asks = .{ .action = .activate } },
    .{ .key = .escape, .asks = .{ .action = .back } },
    .{ .key = .home, .asks = .{ .action = .home } },
    .{ .key = .escape, .with = .{ .shift = true }, .asks = .{ .action = .home } },
    .{ .key = .page_up, .asks = .{ .action = .page_previous } },
    .{ .key = .page_down, .asks = .{ .action = .page_next } },
    .{ .key = .f1, .asks = .{ .action = .menu } },
    .{ .key = .f2, .asks = .{ .action = .browser } },
    .{ .key = .f5, .asks = .{ .action = .load_first } },
    .{ .key = .f6, .asks = .{ .action = .load_second } },
};

/// What a key asks with exactly these modifiers held; null for a key the table does not
/// name.
pub fn asked(key: Key, with: With) ?Input.Asked {
    for (&table) |row| if (row.key == key and row.with == with) return row.asks;
    return null;
}

/// The action with a hold that a key going up ends, whatever modifiers are held by then; null
/// for a key with none.
pub fn released(key: Key) ?Action {
    for (&table) |row| if (row.key == key and row.asks.action.holds()) return row.asks.action;
    return null;
}

const testing = std.testing;

test "no two rows of the table are one key with the same modifiers" {
    for (&table, 0..) |row, i| {
        for (table[i + 1 ..]) |other| try testing.expect(row.key != other.key or row.with != other.with);
    }
}

test "a key with a modifier its row does not name asks nothing, nor does a key with no row" {
    try testing.expectEqual(@as(?Input.Asked, null), asked(.enter, .{ .shift = true }));
    try testing.expectEqual(@as(?Input.Asked, null), asked(.tab, .{ .super = true }));
    try testing.expectEqual(@as(?Input.Asked, null), asked(.escape, .{ .shift = true, .alt = true }));
    for ([_]Key{ .q, .@"1", .backspace, .f12 }) |key| try testing.expectEqual(@as(?Input.Asked, null), asked(key, .{}));
}
