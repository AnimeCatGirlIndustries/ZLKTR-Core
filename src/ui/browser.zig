//! The file browser as the interface holds it: the row chosen on the page shown and what
//! has been asked of the disk (docs/spec/ui.md, "The model"). The rows stay the listing's;
//! what a press needs to know of them comes in as a `Listing`.
const std = @import("std");
const constants = @import("../constants.zig");
const effects_of = @import("effect.zig");
const Effects = effects_of.Effects;

/// The most rows a page has: one bit each in a `Listing`.
const rows_most = constants.browser.rows_most;

/// A page as its holder says it, without its rows.
pub const Listing = extern struct {
    /// A selection made on another generation names nothing.
    generation: u32 = 0,
    /// The rows OPEN enters, and those whose right end ejects a stick; a bit a row.
    opens: u32 = 0,
    ejects: u32 = 0,
    count: u8 = 0,
    /// The page can be chosen from: not still being read, and not failed.
    ready: bool = false,
    /// In a source, whose files can be loaded; not on the first page, the sources.
    inside: bool = false,
    /// Whether UP, PREV and NEXT have somewhere to go.
    up: bool = false,
    before: bool = false,
    after: bool = false,
    _: [2]u8 = @splat(0),

    fn has(rows: u32, row: u8) bool {
        return row < rows_most and rows >> @intCast(row) & 1 != 0;
    }
};

comptime {
    std.debug.assert(rows_most == @bitSizeOf(@FieldType(Listing, "opens")));
    @import("layout.zig").whole(Listing);
    @import("layout.zig").whole(Browser);
}

pub const Browser = extern struct {
    listing: Listing = .{},
    /// The row chosen, which a wheel may leave out of sight.
    selected: u8 = 0,
    /// The first row shown.
    scroll: u8 = 0,
    /// Something was asked of the disk and no page has answered: nothing more is asked, so
    /// that no press acts on a page about to go.
    pending: bool = false,
    _: u8 = 0,

    /// The browser put up: at the page's first row, and free to ask. An asking the holder
    /// never answered holds it up no longer than that.
    pub fn opened(browser: *Browser) void {
        browser.* = .{ .listing = browser.listing };
    }

    /// A page from its holder, of at most `constants.browser.rows_most` rows. A new one, one
    /// that is not ready, and one whose count differs are met at the first row, with the
    /// rows at the top.
    pub fn heard(browser: *Browser, listing: Listing) void {
        std.debug.assert(listing.count <= rows_most);
        if (listing.generation != browser.listing.generation) browser.* = .{};
        const count = browser.listing.count;
        browser.listing = listing;
        if (!listing.ready or listing.count != count) {
            browser.selected = 0;
            browser.scroll = 0;
        }
    }

    /// The row chosen, where one can be.
    fn chosen(browser: *const Browser) ?u8 {
        const listing = &browser.listing;
        return if (!browser.pending and listing.ready and browser.selected < listing.count) browser.selected else null;
    }

    /// The choice moved along the page by `by` rows, held at its ends and kept in sight.
    pub fn move(browser: *Browser, by: i32, fit: u8) void {
        const from = browser.chosen() orelse return;
        browser.selected = @intCast(std.math.clamp(@as(i32, from) +| by, 0, browser.listing.count - 1));
        browser.find(fit);
    }

    /// The page scrolled so that the choice is in sight.
    fn find(browser: *Browser, fit: u8) void {
        if (browser.selected < browser.scroll) browser.scroll = browser.selected;
        if (browser.selected - browser.scroll >= fit) browser.scroll = browser.selected - fit + 1;
    }

    /// The row chosen, to be acted on: only one in sight. One a wheel has left out of sight
    /// is brought back into sight, and is acted on by the next asking: nobody saw what it was.
    fn meant(browser: *Browser, fit: u8) ?u8 {
        const row = browser.chosen() orelse return null;
        const scroll = browser.scroll;
        browser.find(fit);
        return if (browser.scroll == scroll) row else null;
    }

    /// The page scrolled by `by` rows, held at its ends, where a row can be chosen. The
    /// choice stays, in sight or not: the next move along the page brings the page back to it.
    pub fn slide(browser: *Browser, by: i32, fit: u8) void {
        if (browser.chosen() == null) return;
        browser.scroll = @intCast(std.math.clamp(@as(i32, browser.scroll) +| by, 0, browser.listing.count -| fit));
    }

    /// The row shown `n` from the top chosen.
    pub fn choose(browser: *Browser, n: u8) void {
        const row = browser.scroll +| n;
        if (browser.chosen() != null and row < browser.listing.count) browser.selected = row;
    }

    /// A press on the right end of the row shown `n` from the top: a stick ejected where
    /// the row has one, on a page that is ready and has nothing asked of it; else the row
    /// chosen.
    pub fn end(browser: *Browser, n: u8, effects: *Effects) void {
        const row = browser.scroll +| n;
        if (browser.chosen() == null or !Listing.has(browser.listing.ejects, row)) return browser.choose(n);
        effects.add(.asked(.eject, .{ .generation = browser.listing.generation, .row = row }));
    }

    /// The chosen row opened, where it can be entered and is in sight of the `fit` rows shown.
    pub fn open(browser: *Browser, fit: u8, effects: *Effects) void {
        const row = browser.meant(fit) orelse return;
        if (Listing.has(browser.listing.opens, row)) browser.ask(.enter, effects);
    }

    pub const Turn = enum { up, previous, next, refresh };

    /// The page above, before or after, or this one read again, where there is one.
    pub fn turn(browser: *Browser, to: Turn, effects: *Effects) void {
        const listing = &browser.listing;
        switch (to) {
            .up => if (listing.up) browser.ask(.up, effects),
            .previous => if (listing.before) browser.ask(.previous, effects),
            .next => if (listing.after) browser.ask(.next, effects),
            .refresh => if (listing.inside) browser.ask(.refresh, effects),
        }
    }

    /// The chosen file into a deck, where it is in sight of the `fit` rows shown: nothing on a
    /// folder or among the sources.
    pub fn load(browser: *Browser, deck: u8, fit: u8, effects: *Effects) void {
        const row = browser.meant(fit) orelse return;
        if (!browser.listing.inside or Listing.has(browser.listing.opens, row)) return;
        effects.add(.asked(.load, .{ .generation = browser.listing.generation, .row = row, .deck = deck }));
    }

    fn ask(browser: *Browser, what: effects_of.Effect.What, effects: *Effects) void {
        if (browser.pending) return;
        effects.add(.asked(what, .{ .generation = browser.listing.generation, .row = browser.selected }));
        browser.pending = true;
    }
};
