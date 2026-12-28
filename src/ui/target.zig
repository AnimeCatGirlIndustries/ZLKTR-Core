//! A place of the screen something can be done at, named so that a touch, a click and a
//! key's focus mean the same one (docs/spec/ui.md, "Targets, focus and the cursor"). Where
//! each is, is `scene.targets`' to say: `at` finds it and `boxOf` gives its place back.
const std = @import("std");

pub const Target = extern struct {
    kind: Kind = .none,
    /// The deck it belongs to, by its number; 0 for one that is no deck's.
    deck: u8 = 0,
    /// Which of its kind: a part, a button or a tab by its number, a row counted from the
    /// top of those shown. 0 for a kind with one.
    index: u8 = 0,

    pub const Kind = enum(u8) {
        /// Nothing is done here.
        none,
        /// The block on a deck's flank that opens its brake, start and lift panel.
        opener,
        /// A part of that panel (`targets.Part`).
        part,
        /// The panel off its parts, which keeps what is beneath from being pressed.
        panel,
        /// The pairing box's parts (`targets.PairingPart`).
        pairing,
        browser_button,
        browser_row,
        /// A row's right end: on the first page, where a stick is ejected.
        browser_row_end,
        menu_tab,
        menu_row,
    };

    pub fn eql(a: Target, b: Target) bool {
        return std.meta.eql(a, b);
    }
};

/// What is over the decks now, which decides what a place is.
pub const Showing = struct {
    /// Each deck's brake, start and lift panel, by the deck's number, when whole.
    panels: u8 = 0,
    pairing: bool = false,
    over: Over = .none,

    pub const Over = enum(u8) { none, menu, browser };

    pub fn panelOf(showing: Showing, deck: u8) bool {
        return showing.panels >> @intCast(deck) & 1 != 0;
    }
};
