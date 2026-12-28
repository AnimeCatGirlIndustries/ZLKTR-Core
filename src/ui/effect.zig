//! What an input leaves to be done, which the step's caller carries out (docs/spec/ui.md,
//! "Effects").
const std = @import("std");
const constants = @import("../constants.zig");

pub const Effect = extern struct {
    what: What,
    _: [3]u8 = @splat(0),
    of: Choice,

    pub const What = enum(u8) {
        /// Of the listing's holder: a page asked for, the row chosen entered, its stick
        /// ejected or its file loaded.
        up,
        previous,
        next,
        refresh,
        enter,
        eject,
        load,
        /// Of a deck: a part of its brake, start and lift panel pressed. What that changes,
        /// and whether the panel is locked, is the deck's.
        part,
        /// Of the network's holder: the pairing code that stands ended.
        cancel,
    };

    /// A row of the page that was seen, so that a page gone since names no other file.
    pub const Choice = extern struct {
        generation: u32 = 0,
        /// The row, or the part of a deck's panel by its number.
        row: u8 = 0,
        /// The deck a load or a part is for, by its number; 0 for the rest.
        deck: u8 = 0,
        _: [2]u8 = @splat(0),
    };

    pub fn asked(what: What, of: Choice) Effect {
        return .{ .what = what, .of = of };
    }
};

comptime {
    @import("layout.zig").whole(Effect);
    @import("layout.zig").whole(Effect.Choice);
}

/// What one input left: `step` empties it first, so a caller carries each input's out
/// before the next.
pub const Effects = struct {
    items: [constants.ui.effects_most]Effect = undefined,
    count: usize = 0,
    /// Those there was no room for, never written past the list.
    lost: u32 = 0,

    pub fn add(effects: *Effects, effect: Effect) void {
        if (effects.count == effects.items.len) {
            effects.lost +|= 1;
            return;
        }
        effects.items[effects.count] = effect;
        effects.count += 1;
    }

    pub fn slice(effects: *const Effects) []const Effect {
        return effects.items[0..effects.count];
    }
};

test "effects past the list's room are counted and not written" {
    var effects: Effects = .{};
    for (0..constants.ui.effects_most + 2) |_| effects.add(.asked(.up, .{ .generation = 1, .row = 0 }));
    try std.testing.expectEqual(constants.ui.effects_most, effects.slice().len);
    try std.testing.expectEqual(@as(u32, 2), effects.lost);
}
