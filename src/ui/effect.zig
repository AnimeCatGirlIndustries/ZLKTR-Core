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
        /// Of the menu's holder: a row of a tab pressed. What the row does is its.
        row,
        /// Of the asker: the question answered, its number in `generation`, and in `row` 1 for
        /// a yes and 0 for a no.
        answered,
        /// Of the progress's holder: the tool is to be stopped, and how it ended has been read.
        stop,
        read,
        /// Of the listing's holder: the drive of a source let go, the source's number in `row`.
        /// It names no page, as it was asked by no row.
        eject_source,
        /// Of the listing's holder: a source's first level asked for, the source's number in
        /// `row`, or the first page, the sources, where it is not there; and the first page.
        /// Each names the page's generation, as a page asked for does.
        source,
        sources,
    };

    /// A row of the page that was seen, so that a page gone since names no other file.
    pub const Choice = extern struct {
        /// The page's generation, or a question's number; 0 for the rest.
        generation: u32 = 0,
        /// The row, of a page or of a menu's tab, the part of a deck's panel by its number, a
        /// source's number, or a question's answer.
        row: u8 = 0,
        /// The deck a load or a part is for, by its number; 0 for the rest.
        deck: u8 = 0,
        /// The menu's tab a row is of, by its number; 0 for the rest.
        tab: u8 = 0,
        _: u8 = 0,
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
/// before the next. No input leaves more than the list holds.
pub const Effects = struct {
    items: [constants.ui.effects_most]Effect = undefined,
    count: usize = 0,

    pub fn add(effects: *Effects, effect: Effect) void {
        std.debug.assert(effects.count < effects.items.len);
        effects.items[effects.count] = effect;
        effects.count += 1;
    }

    pub fn slice(effects: *const Effects) []const Effect {
        return effects.items[0..effects.count];
    }
};
