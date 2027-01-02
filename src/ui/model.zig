//! The interface's state and the one function that changes it (docs/spec/ui.md): what is over the decks, the menu's tab and how far it is scrolled, the file
//! browser, the decks' panels, the pairing box, the question's, a tool's progress, and the selection.
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const Browser = @import("browser.zig").Browser;
const Effects = @import("effect.zig").Effects;
const Action = @import("input.zig").Action;
const Input = @import("input.zig").Input;
const keys = @import("keys.zig");
const Listing = @import("browser.zig").Listing;
const Said = @import("said.zig").Said;
const Refused = @import("../deck/model.zig").Refused;
const Standing = @import("../browser.zig").Standing;
const Showing = @import("target.zig").Showing;
const Target = @import("target.zig").Target;
const Way = @import("target.zig").Way;

/// A deck's brake, start and lift panel in time, as `scene.overlay_times` reads it: when it
/// last began to grow, and when it was last adjusted; 0 is never.
pub const Panel = extern struct {
    shown: units.MonoNs = .from(0),
    adjusted: units.MonoNs = .from(0),

    pub fn times(panel: Panel, comptime S: type) S.overlay_times.Times {
        return .{ .shown_ns = panel.shown.value(), .adjusted_ns = panel.adjusted.value() };
    }

    /// Opened, or kept up.
    fn adjust(panel: *Panel, comptime S: type, at: units.MonoNs) void {
        const now = panel.times(S).adjust(at.value());
        panel.set(S, now);
    }

    /// Put away while whole.
    fn away(panel: *Panel, comptime S: type, at: units.MonoNs) void {
        panel.set(S, panel.times(S).away(at.value()));
    }

    fn set(panel: *Panel, comptime S: type, now: S.overlay_times.Times) void {
        panel.* = .{ .shown = .from(now.shown_ns), .adjusted = .from(now.adjusted_ns) };
    }
};

/// What the pairing box is up for: a code that stands, or for a while one that ended.
pub const Pairing = extern struct {
    /// When the last code ended; read only when `ended`.
    ended_at: units.MonoNs = .from(0),
    standing: bool = false,
    ended: bool = false,
    _: [6]u8 = @splat(0),

    fn up(pairing: Pairing, comptime S: type, at: units.MonoNs) bool {
        return S.targets.pairingUp(pairing.standing, if (pairing.ended) pairing.ended_at.value() else null, at.value());
    }
};

/// The question as its asker last said it (docs/spec/question.md): what a program's one
/// asker publishes, handed in by `ui.questioned`. Its words stay the asker's.
pub const Asking = extern struct {
    /// When it came, and when it ended by itself; the second read only when `ended`.
    came_at: units.MonoNs = .from(0),
    ended_at: units.MonoNs = .from(0),
    /// Its number, which no other question of the program's has had; 0 while none is asked.
    number: u32 = 0,
    /// Its act can be done now.
    can: bool = false,
    ended: bool = false,
    _: [2]u8 = @splat(0),
};

/// The question's box: the question last asked, what became of it, and the box's own
/// selection.
pub const Question = extern struct {
    came_at: units.MonoNs = .from(0),
    /// When it ended by itself; read only in that state.
    ended_at: units.MonoNs = .from(0),
    number: u32 = 0,
    state: State = .none,
    can: bool = false,
    /// The selection is on the act, and not on CANCEL.
    act: bool = false,
    /// An input showed the mark there.
    marked: bool = false,

    /// None; asked and not answered; answered; ended by itself.
    pub const State = enum(u8) { none, stands, no, yes, ended };

    /// What its box is at a time: asking, saying why it ended, or not up.
    pub fn showing(question: Question, at: units.MonoNs) Showing.Question {
        return switch (question.state) {
            .stands => .stands,
            .ended => if (at.value() -| question.ended_at.value() < said_ns) .ended else .none,
            .none, .no, .yes => .none,
        };
    }

    const said_ns = constants.ui.question_said_ms * std.time.ns_per_ms;
    const guard_ns = constants.ui.question_guard_ms * std.time.ns_per_ms;

    fn on(question: Question, comptime S: type) Target {
        const part: S.targets.QuestionPart = if (question.act) .act else .cancel;
        return .{ .kind = .question, .index = @backingInt(part) };
    }

    /// Answered: the box goes in this step.
    fn answer(question: *Question, yes: bool, effects: *Effects) void {
        question.state = if (yes) .yes else .no;
        effects.add(.asked(.answered, .{ .generation = question.number, .row = @intFromBool(yes) }));
    }
};

/// The selection: the one target a controller's encoder, a keyboard's keys and a pointing
/// device act on, and whether its mark shows.
const Focus = extern struct {
    /// Where in the view that is up an input last put it. Where it stands now is
    /// `Model.selected`'s to say: a panel that came or went, or the pairing box put up, leaves
    /// this as it was.
    on: Target = .{ .kind = .opener },
    /// A move or an activate showed its mark, and since then no finger has touched the panel
    /// and nothing else has moved the selection: an input or a deck's control that finds it
    /// standing elsewhere clears this (`Model.settle`), as does a code that comes or ends and a
    /// page met afresh.
    marked: bool = false,
    /// A pointing device's motion that has not yet made a step, in its counts, across and
    /// down. Cleared by every input that is not a motion or a tick, so a roll starts from wherever
    /// the selection was put.
    rolled: [2]i16 = @splat(0),
    /// The pointing device's secondary button is down, and that press is spent: a section was
    /// moved to since, or it began under a box or a progress.
    held: bool = false,
    moved: bool = false,
    _: [6]u8 = @splat(0),
};

pub const Model = extern struct {
    /// The panel over the decks: one at a time.
    over: Showing.Over = .none,
    /// The menu's tab, by its number: the one shown, and the one it opens on. Its holder
    /// may set it before the first input, to a tab the scene has.
    tab: u8 = 0,
    /// The rows of the tab shown that are scrolled off the menu's top.
    scroll: u8 = 0,
    /// The browser was put up from the menu, which shows again when the browser is closed.
    beneath: bool = false,
    /// How many rows each tab has, by the tab's number. The menu's content is its target's,
    /// which says this once, before the first input.
    tab_rows: [constants.ui.menu_tabs_most]u8 = @splat(0),
    browser: Browser = .{},
    /// The program has no decks: the menu is what is always up, which its holder says before
    /// the first input (`Model.alone`).
    no_decks: bool = false,
    /// A tool's progress, which covers all else, as its holder last said it, and whether an
    /// input showed the mark on its button.
    progress: Showing.Progress = .none,
    progress_marked: bool = false,
    _: u8 = 0,
    /// Each deck's, by the deck's number.
    panels: [decks]Panel = @splat(.{}),
    pairing: Pairing = .{},
    focus: Focus = .{},
    question: Question = .{},
    /// When `progress` was last changed.
    progress_at: units.MonoNs = .from(0),
    /// Each source's eject being held, by the source's number: when its control went down, and
    /// 0 when it is up or its hold has acted.
    ejecting: [source_count]units.MonoNs = @splat(.from(0)),
    /// When BACK went down in the browser below its first page, and 0 when it is up, did
    /// something else or its hold has ended.
    leaving: units.MonoNs = .from(0),
    /// What each deck's band says of a press that did nothing, by the deck's number: the last.
    notices: [decks]Notice = @splat(.{}),
    /// How each source's drive stands, by the source's number, as its holder last said it.
    drives: [source_count]Standing = @splat(.absent),
    _end: [6]u8 = @splat(0),

    const Notice = extern struct {
        at: units.MonoNs = .from(0),
        what: Said.What = .none,
        /// Of `refused` alone.
        why: Refused = .no_track,
        _: [6]u8 = @splat(0),

        fn of(at: units.MonoNs, word: Said) Notice {
            return switch (word) {
                .refused => |why| .{ .at = at, .what = .refused, .why = why },
                else => .{ .at = at, .what = word },
            };
        }

        fn said(notice: *const Notice) Said {
            return switch (notice.what) {
                .refused => .{ .refused = notice.why },
                inline else => |what| what,
            };
        }
    };

    pub const decks = 2;
    /// The sources with a control of their own that lets their drive go.
    pub const source_count = 2;

    /// The model of a program that has no decks.
    pub const alone: Model = .{ .over = .menu, .no_decks = true, .focus = .{ .on = first(.menu) } };

    /// What is over the decks at a time.
    fn showing(model: *const Model, comptime S: type, at: units.MonoNs) Showing {
        var is: Showing = .{ .over = model.over, .pairing = model.pairing.up(S, at), .question = model.question.showing(at), .progress = model.progress, .decks = !model.no_decks };
        for (model.panels, 0..) |panel, deck| {
            if (panel.times(S).whole(at.value())) is.panels |= @as(u8, 1) << @intCast(deck);
        }
        return is;
    }

    /// A view put up, the selection at its first place: the decks' is a part of the first
    /// deck's panel while that is whole.
    fn put(model: *Model, comptime S: type, at: units.MonoNs, over: Showing.Over) void {
        model.raise(over);
        if (over == .none) model.focus.on = deckPlace(S, model.showing(S, at), 0);
    }

    /// A view put up, before the decks' first place is found: that is `put`'s, as it needs
    /// the time and the scene.
    fn raise(model: *Model, over: Showing.Over) void {
        if (over == .browser) model.browser.opened();
        if (over == .menu) model.scroll = 0;
        model.over = over;
        model.beneath = false;
        model.focus.on = first(over);
    }

    /// The browser closed by its own CLOSE: to the menu it was put up from, which with no decks
    /// is always there, its tab and its rows as they were, the selection on the first of those
    /// shown.
    fn shut(model: *Model, comptime S: type, at: units.MonoNs) void {
        if (model.beneath or model.no_decks) {
            model.over = .menu;
            model.beneath = false;
            model.focus.on = first(.menu);
        } else model.put(S, at, .none);
    }

    /// A view's first place.
    fn first(over: Showing.Over) Target {
        return .{ .kind = switch (over) {
            .none => .opener,
            .menu => .menu_row,
            .browser => .browser_row,
        } };
    }

    /// Where the selection stands with `showing` over the decks. On a progress's button, and
    /// nowhere while it has none. On one of the question's two
    /// buttons while one is asked, and nowhere while its box says why it ended. On the pairing box's
    /// CANCEL while a code stands, and nowhere while the box only says why one ended. Else
    /// in the view that is up, where it was last put if that is still there and at the
    /// view's first place if not: a row of the menu's tab, by its count from the top of
    /// those shown; the browser's chosen row, that row's right end where it ejects a stick,
    /// or a button; a deck's block, and a part of its panel while the panel is whole.
    /// Nowhere on a tab with no rows, nor on a page with no row to choose until it is put
    /// on a button.
    fn selected(model: *const Model, comptime S: type, is: Showing) Target {
        if (is.progress != .none) {
            const part = S.targets.progressButton(is.progress) orelse return .{};
            return .{ .kind = .progress, .index = @backingInt(part) };
        }
        switch (is.question) {
            .stands => return model.question.on(S),
            .ended => return .{},
            .none => {},
        }
        if (is.pairing) return if (model.pairing.standing) .{ .kind = .pairing, .index = @backingInt(S.targets.PairingPart.cancel) } else .{};
        const on = model.focus.on;
        switch (model.over) {
            .menu => {
                const rows = model.tab_rows[model.tab];
                if (rows == 0) return .{};
                if (on.kind == .menu_row and on.index < S.targets.rows_fit and model.scroll +| on.index < rows) return on;
                return .{ .kind = .menu_row };
            },
            .browser => {
                if (on.kind == .browser_button) return on;
                const row = model.browser.shown() orelse return .{};
                if (on.kind == .browser_row_end and model.browser.ejects()) return .{ .kind = .browser_row_end, .index = row };
                return .{ .kind = .browser_row, .index = row };
            },
            .none => {
                const deck: u8 = if (on.kind == .opener or on.kind == .part) on.deck else 0;
                return if (on.kind == .part and is.panelOf(deck)) on else deckPlace(S, is, deck);
            },
        }
    }

    /// A deck's first place: the first part of its panel a touch acts on while it is whole,
    /// else its block.
    fn deckPlace(comptime S: type, is: Showing, deck: u8) Target {
        if (!is.panelOf(deck)) return .{ .kind = .opener, .deck = deck };
        return .{ .kind = .part, .deck = deck, .index = @backingInt(S.targets.touched[0]) };
    }

    /// The first place of the deck `by` after the one `on` is of, round.
    fn deckBy(comptime S: type, is: Showing, on: Target, by: i8) Target {
        return deckPlace(S, is, @intCast(@mod(@as(i32, on.deck) + by, decks)));
    }

    /// Whether the mark shows with the selection standing on `on`: an input showed it, and
    /// put the selection there. On the browser's row it stays with the row chosen, which
    /// says by itself which row that is. The pairing box has the one target, and its coming
    /// took the mark away. The question's box has a mark of its own.
    fn marked(model: *const Model, on: Target) bool {
        if (on.kind == .question) return model.question.marked;
        if (on.kind == .progress) return model.progress_marked;
        if (!model.focus.marked) return false;
        const put_on = model.focus.on;
        return switch (on.kind) {
            .question, .progress => unreachable,
            .pairing => true,
            .browser_row, .browser_row_end => on.kind == put_on.kind,
            else => on.kind == put_on.kind and on.deck == put_on.deck and on.index == put_on.index,
        };
    }

    /// The mark ended where an input or a deck's knob finds the selection elsewhere than an
    /// input put it: it does not come back with the place, so a panel's part marked before
    /// its panel went is not pressed the next time the panel is out. With neither between, a
    /// mark on a deck's block shows again when that deck's panel has gone.
    fn settle(model: *Model, comptime S: type, at: units.MonoNs) void {
        if (!model.marked(model.selected(S, model.showing(S, at)))) model.focus.marked = false;
    }

    /// Whether the mark was showing where the selection stands, so that a move or an
    /// activate acts. Where it was not it is shown, and that is all the input does: nothing
    /// is moved from or pressed that nobody saw marked. But for the browser's chosen row,
    /// whose own bar always shows, and a selection that stands nowhere, which has no mark.
    fn seen(model: *Model, on: Target) bool {
        if (on.kind == .none) return true;
        const was = model.marked(on);
        if (on.kind == .question) {
            model.question.marked = true;
            return was;
        }
        if (on.kind == .progress) {
            model.progress_marked = true;
            return was;
        }
        model.focus.marked = true;
        // the place in the view under the pairing box is kept for when the box has gone
        if (on.kind != .pairing) model.focus.on = on;
        return was or on.kind == .browser_row;
    }

    /// The selection put on the browser's first button, its mark shown: where a move goes on
    /// a page with no row to choose.
    fn buttons(model: *Model, comptime S: type) void {
        model.focus.on = .{ .kind = .browser_button, .index = @backingInt(S.targets.BrowserPart.up) };
        model.focus.marked = true;
    }

    /// The selection moved along the menu's rows from `on` by `by`, held at the tab's ends,
    /// the rows scrolled to keep it in sight.
    fn rowBy(model: *Model, comptime S: type, on: Target, by: i32) void {
        const rows: i32 = model.tab_rows[model.tab];
        const fit: i32 = S.targets.rows_fit;
        const to = std.math.clamp((@as(i32, model.scroll) + on.index) +| by, 0, rows - 1);
        var scroll: i32 = model.scroll;
        if (to < scroll) scroll = to;
        if (to - scroll >= fit) scroll = to - fit + 1;
        model.scroll = @intCast(scroll);
        model.focus.on = .{ .kind = .menu_row, .index = @intCast(to - scroll) };
    }

    /// The browser's choice moved along its page by `by`, and the selection on it.
    fn browse(model: *Model, comptime S: type, by: i32) void {
        model.browser.move(by, S.targets.browser_rows_fit);
        model.focus.on = .{ .kind = .browser_row };
    }

    /// The selection moved one place a way, by where things are: the row above or below;
    /// from the browser's first row up to its buttons, along them, and down again; a row's
    /// right end and back; the other deck's block; the cell of a panel that way, which
    /// keeps the panel up, and past the panel's edge towards the other deck that deck's
    /// first place; on a page with no row to choose, the browser's first button. Nothing where
    /// there is no place that way. Under the question's box, between its two buttons. False when
    /// it only showed the mark.
    fn go(model: *Model, comptime S: type, at: units.MonoNs, way: Way) bool {
        const is = model.showing(S, at);
        const on = model.selected(S, is);
        if (!model.seen(on)) return false;
        const focus = &model.focus;
        switch (on.kind) {
            .question => switch (way) {
                .left, .right => model.question.act = way == .right,
                .up, .down => {},
            },
            .menu_row => switch (way) {
                .up => model.rowBy(S, on, -1),
                .down => model.rowBy(S, on, 1),
                .left, .right => {},
            },
            .browser_row, .browser_row_end => switch (way) {
                .up => if (model.browser.selected == 0) {
                    focus.on = .{ .kind = .browser_button, .index = @backingInt(S.targets.BrowserPart.up) };
                } else model.browse(S, -1),
                .down => model.browse(S, 1),
                .right => if (model.browser.ejects()) {
                    focus.on = .{ .kind = .browser_row_end };
                },
                .left => focus.on = .{ .kind = .browser_row },
            },
            .browser_button => switch (way) {
                .left => focus.on = .{ .kind = .browser_button, .index = on.index -| 1 },
                .right => focus.on = .{ .kind = .browser_button, .index = @min(on.index + 1, std.enums.values(S.targets.BrowserPart).len - 1) },
                .down => if (model.browser.shown() != null) {
                    focus.on = .{ .kind = .browser_row };
                },
                .up => {},
            },
            .opener => switch (way) {
                .left => focus.on = deckPlace(S, is, on.deck -| 1),
                .right => focus.on = deckPlace(S, is, @min(on.deck + 1, decks - 1)),
                .up, .down => {},
            },
            .part => {
                model.panels[on.deck].adjust(S, at);
                if (S.targets.partBeside(@fromBackingInt(@intCast(on.index)), way)) |to| {
                    focus.on = .{ .kind = .part, .deck = on.deck, .index = @backingInt(to) };
                } else if (way == .left and on.deck > 0) {
                    focus.on = deckPlace(S, is, on.deck - 1);
                } else if (way == .right and on.deck + 1 < decks) {
                    focus.on = deckPlace(S, is, on.deck + 1);
                }
            },
            .none => if (model.nowhereInBrowser(S, at)) {
                model.buttons(S);
                return false;
            },
            .pairing, .progress => {},
            .panel, .menu_tab => unreachable,
        }
        return true;
    }

    /// Whether the selection stands nowhere because the browser's page has no row to choose.
    fn nowhereInBrowser(model: *const Model, comptime S: type, at: units.MonoNs) bool {
        const is = model.showing(S, at);
        return is.over == .browser and !is.covered();
    }

    /// The selection moved along the list it is in by `by`, held at the list's ends: the
    /// menu's rows, or the browser's page from wherever in the browser it stood, while a row can
    /// be chosen on it; or along the question's two buttons. With the decks alone a turn is the lanes' and nothing of the selection's
    /// (docs/spec/ui-rest.md, "The lanes' zoom").
    fn along(model: *Model, comptime S: type, at: units.MonoNs, by: i32) void {
        const is = model.showing(S, at);
        if (is.over == .none and !is.covered()) return;
        const on = model.selected(S, is);
        if (!model.seen(on)) return;
        switch (on.kind) {
            .menu_row => model.rowBy(S, on, by),
            .browser_row, .browser_row_end, .browser_button => if (model.browser.shown() != null) model.browse(S, by),
            .none => if (model.nowhereInBrowser(S, at)) model.buttons(S),
            .question => if (by != 0) {
                model.question.act = by > 0;
            },
            .pairing, .progress => {},
            .opener, .part, .panel, .menu_tab => unreachable,
        }
    }

    /// The selection's target pressed, with its mark showing: what a finger's press there
    /// does, but for the browser's chosen row, which is entered where a finger chooses it.
    /// What the press puts up or closes is the hand's doing, and the mark goes with it.
    fn activate(model: *Model, comptime S: type, at: units.MonoNs, effects: *Effects) void {
        const on = model.selected(S, model.showing(S, at));
        if (!model.seen(on)) return;
        switch (on.kind) {
            .none => {},
            .browser_row => model.browser.open(effects),
            else => model.hit(S, at, on, .press, effects),
        }
    }

    /// The menu turned to the tab `by` after the one shown, round, its first row selected.
    fn tabBy(model: *Model, comptime S: type, by: i8) void {
        model.tabTo(@intCast(@mod(@as(i32, model.tab) + by, S.layout.menu_tabs)));
    }

    fn tabTo(model: *Model, tab: u8) void {
        model.tab = tab;
        model.scroll = 0;
        model.focus.on = first(.menu);
    }

    /// The selection moved one target on in reading order, or back: a tab's rows; the
    /// browser's buttons, then its page's rows, each followed by its right end where that
    /// ejects a stick; a deck's block, or its panel's parts while the panel is whole. Past a
    /// section's last it goes on with the next section's first, round, and back likewise.
    /// Nothing but the mark shown where none was, and nothing under the pairing box. Under the
    /// question's, its other button.
    fn object(model: *Model, comptime S: type, at: units.MonoNs, forward: bool) void {
        const is = model.showing(S, at);
        const on = model.selected(S, is);
        if (!model.seen(on)) return;
        if (on.kind == .question) model.question.act = !model.question.act;
        if (is.covered()) return;
        const by: i8 = if (forward) 1 else -1;
        // from a tab with no rows, or a page with none to choose
        model.focus.marked = true;
        switch (model.over) {
            .menu => {
                const rows = model.tab_rows[model.tab];
                const row = model.scroll +| on.index;
                if (on.kind == .menu_row and (if (forward) row + 1 < rows else row > 0)) return model.rowBy(S, on, by);
                model.tabBy(S, by);
                if (!forward and model.tab_rows[model.tab] != 0) model.rowBy(S, first(.menu), std.math.maxInt(i16));
            },
            .browser => model.objectInBrowser(S, on, by),
            .none => {
                const parts = &S.targets.touched;
                if (on.kind == .part) {
                    model.panels[on.deck].adjust(S, at);
                    const to = @as(i32, @intCast(partNumber(S, on))) + by;
                    if (to >= 0 and to < @as(i32, parts.len)) {
                        model.focus.on.index = @backingInt(parts[@intCast(to)]);
                        return;
                    }
                }
                model.focus.on = deckBy(S, is, on, by);
                if (!forward and model.focus.on.kind == .part) model.focus.on.index = @backingInt(parts[parts.len - 1]);
            },
        }
    }

    /// `object` in the browser, from `on`: its buttons from left to right, then the page's
    /// rows, each followed by its right end where that ejects a stick, then the buttons again.
    fn objectInBrowser(model: *Model, comptime S: type, on: Target, by: i8) void {
        const browser = &model.browser;
        const forward = by > 0;
        const count: i32 = std.enums.values(S.targets.BrowserPart).len;
        const outside = on.kind == .browser_button or on.kind == .none;
        if (outside) {
            const from: i32 = if (on.kind == .browser_button) on.index else if (forward) -1 else count;
            const to = from + by;
            if ((to >= 0 and to < count) or browser.chosen() == null) {
                model.focus.on = .{ .kind = .browser_button, .index = @intCast(@mod(to, count)) };
                return;
            }
            model.browse(S, if (forward) std.math.minInt(i16) else std.math.maxInt(i16));
        } else if (forward and on.kind == .browser_row and browser.ejects()) {
            model.focus.on = .{ .kind = .browser_row_end };
            return;
        } else if (!forward and on.kind == .browser_row_end) {
            model.focus.on = .{ .kind = .browser_row };
            return;
        } else if (browser.selected == (if (forward) browser.listing.count - 1 else 0)) {
            model.focus.on = .{ .kind = .browser_button, .index = @intCast(if (forward) 0 else count - 1) };
            return;
        } else model.browse(S, by);
        // back onto a row is onto its right end, where it has one
        if (!forward and browser.ejects()) model.focus.on = .{ .kind = .browser_row_end };
    }

    /// Where a part stands among those a touch acts on.
    fn partNumber(comptime S: type, on: Target) usize {
        return for (S.targets.touched, 0..) |part, i| {
            if (@backingInt(part) == on.index) break i;
        } else 0;
    }

    /// The browser's next page or its last, and the menu's rows by as many as are in sight.
    /// Nothing with the decks alone.
    fn pageBy(model: *Model, comptime S: type, at: units.MonoNs, forward: bool, effects: *Effects) void {
        switch (model.over) {
            .none => {},
            .menu => model.along(S, at, if (forward) S.targets.rows_fit else -@as(i32, S.targets.rows_fit)),
            .browser => if (!model.pairing.up(S, at)) model.browser.turn(if (forward) .next else .previous, effects),
        }
    }

    /// The view `by` after the one that is up put up, of the three in their places left to
    /// right: the browser, the decks, the menu; round.
    fn viewBy(model: *Model, comptime S: type, at: units.MonoNs, by: i8) void {
        const ring = [_]Showing.Over{ .browser, .none, .menu };
        const from: i32 = switch (model.over) {
            .browser => 0,
            .none => 1,
            .menu => 2,
        };
        model.put(S, at, ring[@intCast(@mod(from + by, @as(i32, ring.len)))]);
    }

    /// One step back, the first of these that there is: a question answered no; a code that stands given up, as its
    /// CANCEL does; the panel the selection is on put away; in the browser the folder above,
    /// and on its first page the browser closed as its CLOSE does; the menu closed. Nothing
    /// while the pairing box says why a code ended: that goes by itself. With no decks the menu
    /// stays.
    fn back(model: *Model, comptime S: type, at: units.MonoNs, effects: *Effects) void {
        if (model.question.state == .stands) return model.question.answer(false, effects);
        if (model.pairing.standing) return effects.add(.asked(.cancel, .{}));
        if (model.pairing.up(S, at)) return;
        switch (model.over) {
            .none => {
                const on = model.selected(S, model.showing(S, at));
                if (on.kind != .part) return;
                model.panels[on.deck].away(S, at);
                model.focus.on = .{ .kind = .opener, .deck = on.deck };
            },
            .menu => if (!model.no_decks) model.put(S, at, .none),
            .browser => if (model.browser.listing.inside) {
                model.browser.turn(.up, effects);
                model.leaving = at;
            } else model.shut(S, at),
        }
    }

    /// The selection moved to the next section of the view that is up, or the one before,
    /// round from the last to the first. The menu's sections are its tabs, the decks' the decks;
    /// the browser has one. With no mark showing it is shown, and that is all, but in the menu:
    /// its open tab is always seen, so the next one is opened and the mark is on its first row.
    /// Nothing under a box and a progress, which is the one case it says false.
    fn section(model: *Model, comptime S: type, at: units.MonoNs, by: i8) bool {
        const is = model.showing(S, at);
        if (is.covered()) return false;
        const on = model.selected(S, is);
        if (!model.seen(on) and model.over != .menu) return true;
        model.focus.marked = true;
        switch (model.over) {
            .menu => model.tabBy(S, by),
            .browser => {},
            .none => model.focus.on = deckBy(S, is, on, by),
        }
        return true;
    }

    /// A pointing device's motion. Each `constants.ui.motion_step` counts along an axis
    /// move the selection one place that way and clear what the other axis had, so a roll
    /// that drifts does not wander; a step that only showed the mark clears both. With the
    /// secondary button down a sideways roll of that much moves a section, once a hold. At
    /// most `constants.ui.motion_steps_most` steps an input: what a longer motion has
    /// beyond them is dropped.
    fn rolled(model: *Model, comptime S: type, at: units.MonoNs, by: Input.Motion) void {
        const one: i32 = constants.ui.motion_step;
        const most: i32 = one * constants.ui.motion_steps_most;
        const focus = &model.focus;
        var x = std.math.clamp(@as(i32, focus.rolled[0]) +| by.dx, -most, most);
        var y = std.math.clamp(@as(i32, focus.rolled[1]) +| by.dy, -most, most);
        if (focus.held) {
            y = 0;
            if (!focus.moved and @abs(x) >= one) {
                focus.moved = model.section(S, at, if (x > 0) 1 else -1);
                x = 0;
            }
            if (focus.moved) x = 0;
        } else while (@max(@abs(x), @abs(y)) >= one) {
            const across = @abs(x) >= @abs(y);
            const way: Way = if (across) (if (x > 0) .right else .left) else if (y > 0) .down else .up;
            if (across) {
                x -= std.math.sign(x) * one;
                y = 0;
            } else {
                y -= std.math.sign(y) * one;
                x = 0;
            }
            if (!model.go(S, at, way)) {
                x = 0;
                y = 0;
            }
        }
        focus.rolled = .{ @intCast(x), @intCast(y) };
    }

    /// The holds whose time is up by `at`, each acting once. Every step asks, so the input that
    /// brings a control's coming up late still finds the time it was down.
    fn held(model: *Model, comptime S: type, at: units.MonoNs, effects: *Effects) void {
        for (&model.ejecting, 0..) |*since, source| {
            if (since.value() == 0 or at.value() -| since.value() < eject_ns) continue;
            since.* = .from(0);
            effects.add(.asked(.eject_source, .{ .row = @intCast(source) }));
            // its holder does nothing with it then
            if (model.drives[source] == .stuck) model.notices = @splat(.of(at, .stuck));
        }
        if (model.leaving.value() == 0 or at.value() -| model.leaving.value() < back_ns) return;
        // the folder above was asked for as it went down: its page comes before another is asked
        const shown = model.over == .browser and !model.showing(S, at).covered();
        if (shown and model.browser.pending) return;
        model.leaving = .from(0);
        if (shown) model.browser.sources(effects);
    }

    const eject_ns = constants.ui.eject_hold_ms * std.time.ns_per_ms;
    const back_ns = constants.ui.back_hold_ms * std.time.ns_per_ms;

    /// Whether an action is the interface's while a question's box or a progress is up: a move,
    /// a press and a step back. What any other would act on may be covered.
    fn ofCover(action: Action) bool {
        return switch (action) {
            .activate, .back, .next, .go_up, .go_down, .go_left, .go_right, .object_next, .object_previous => true,
            else => false,
        };
    }

    /// What a control's action, or a key's, does.
    fn act(model: *Model, comptime S: type, at: units.MonoNs, asked: Input.Asked, effects: *Effects) void {
        // a drive's own, whatever is in sight: what it may not be let go for is its holder's
        switch (asked.action) {
            .eject_first, .eject_second => {
                const source = @intFromBool(asked.action == .eject_second);
                const since = &model.ejecting[source];
                // let go before its time: what it wants is about neither deck, so both say it
                if (asked.value == 0 and since.value() != 0) switch (model.drives[source]) {
                    .present => model.notices = @splat(.of(at, .keep_stop)),
                    .stuck => model.notices = @splat(.of(at, .stuck)),
                    .absent, .checking, .refused, .mounting, .leaving, .ejected => {},
                };
                since.* = if (asked.value != 0) at else .from(0);
                return;
            },
            // come up, whatever has come over the browser since
            .back => if (asked.value == 0) {
                model.leaving = .from(0);
                return;
            },
            else => {},
        }
        const question = model.question.showing(at);
        if (model.progress != .none) {
            // a step back is its way out once it has ended, and never a stop
            if (asked.action == .back) return if (model.progress == .ended and progressTakes(model.progress_at, at)) effects.add(.asked(.read, .{}));
            if (!ofCover(asked.action)) return;
        } else if (question == .ended or (question == .stands and !ofCover(asked.action))) return; // one that says why it ended goes by itself
        // with no decks there is nothing beside the menu, nor beneath it
        if (model.no_decks) switch (asked.action) {
            .browser, .load_first, .load_second, .source_first, .source_second, .view_next, .view_previous => return,
            .menu, .home => return if (model.over != .menu) model.put(S, at, .menu),
            else => {},
        };
        switch (asked.action) {
            .menu => model.put(S, at, if (model.over == .menu) .none else .menu),
            .browser => model.put(S, at, if (model.over == .browser) .none else .browser),
            // with the browser closed a load puts it up, so that a file can be chosen
            .load_first, .load_second => if (model.over != .browser) {
                model.put(S, at, .browser);
            } else model.browser.load(@intFromBool(asked.action == .load_second), effects),
            .source_first, .source_second => {
                if (model.over != .browser) model.put(S, at, .browser);
                model.browser.source(@intFromBool(asked.action == .source_second), effects);
            },
            .next => model.along(S, at, asked.value),
            .activate => model.activate(S, at, effects),
            .go_up => _ = model.go(S, at, .up),
            .go_down => _ = model.go(S, at, .down),
            .go_left => _ = model.go(S, at, .left),
            .go_right => _ = model.go(S, at, .right),
            .object_next, .object_previous => model.object(S, at, asked.action == .object_next),
            .section_next, .section_previous => _ = model.section(S, at, if (asked.action == .section_next) 1 else -1),
            .view_next, .view_previous => model.viewBy(S, at, if (asked.action == .view_next) 1 else -1),
            .page_next, .page_previous => model.pageBy(S, at, asked.action == .page_next, effects),
            .back => model.back(S, at, effects),
            .home => if (model.over != .none) model.put(S, at, .none),
            .eject_first, .eject_second => unreachable,
        }
    }

    /// What a finger at a place does, at a time: what is there is hit, and a press puts
    /// the selection there where the view that is up has it: on a row of the menu, a deck's
    /// block or a part of its panel with the decks alone, and on the browser's chosen row for
    /// a press anywhere on the browser. Elsewhere it leaves the selection where it was.
    fn land(model: *Model, comptime S: type, at: units.MonoNs, on: Input.Touch, effects: *Effects) void {
        const target = S.targets.at(on.place.x, on.place.y, model.showing(S, at));
        model.hit(S, at, target, on.phase, effects);
        if (on.phase == .press) switch (target.kind) {
            .opener, .part => if (model.over == .none) {
                model.focus.on = target;
            },
            .menu_row => if (model.scroll +| target.index < model.tab_rows[model.tab]) {
                model.focus.on = target;
            },
            // CLOSE has put the selection where it goes
            .browser_row, .browser_row_end, .browser_button => if (model.over == .browser) {
                model.focus.on = first(.browser);
            },
            .none, .panel, .pairing, .question, .progress, .menu_tab => {},
        };
    }

    /// A target hit, by a finger or as the selection: a deck's panel or its opener is
    /// opened or kept up, and a press presses the target.
    fn hit(model: *Model, comptime S: type, at: units.MonoNs, target: Target, phase: Input.Phase, effects: *Effects) void {
        switch (target.kind) {
            .opener, .part, .panel => model.panels[target.deck].adjust(S, at),
            else => {},
        }
        if (phase == .press) model.press(S, at, target, effects);
    }

    /// Whether the question's act takes a press now.
    fn takes(model: *const Model, comptime S: type, at: units.MonoNs) bool {
        var panels: [decks]S.overlay_times.Times = undefined;
        for (model.panels, &panels) |panel, *times| times.* = panel.times(S);
        return questionTakes(S, model.question, &panels, at);
    }

    /// What a press on a target does.
    fn press(model: *Model, comptime S: type, at: units.MonoNs, target: Target, effects: *Effects) void {
        const browser = &model.browser;
        switch (target.kind) {
            .browser_row => browser.choose(target.index),
            .browser_row_end => browser.end(target.index, effects),
            .browser_button => switch (@as(S.targets.BrowserPart, @fromBackingInt(@intCast(target.index)))) {
                .close => model.shut(S, at),
                .open => browser.open(effects),
                .up => browser.turn(.up, effects),
                .previous => browser.turn(.previous, effects),
                .next => browser.turn(.next, effects),
                .refresh => browser.turn(.refresh, effects),
            },
            .part => effects.add(.asked(.part, .{ .deck = target.deck, .row = target.index })),
            .pairing => if (@as(S.targets.PairingPart, @fromBackingInt(target.index)) == .cancel and model.pairing.standing) effects.add(.asked(.cancel, .{})),
            .question => switch (@as(S.targets.QuestionPart, @fromBackingInt(target.index))) {
                .cancel => model.question.answer(false, effects),
                .act => if (model.takes(S, at)) model.question.answer(true, effects),
                .box => {},
            },
            .progress => if (progressTakes(model.progress_at, at)) effects.add(.asked(switch (@as(S.targets.ProgressPart, @fromBackingInt(target.index))) {
                .stop => .stop,
                .leave => .read,
            }, .{})),
            .menu_tab => model.tabTo(target.index),
            // what a row does is its holder's: the model says which was pressed
            .menu_row => {
                const row = model.scroll +| target.index;
                if (row < model.tab_rows[model.tab]) effects.add(.asked(.row, .{ .row = row, .tab = model.tab }));
            },
            .none, .opener, .panel => {},
        }
    }
};

comptime {
    for (.{ Focus, Panel, Pairing, Asking, Question, Model.Notice, Model }) |T| @import("layout.zig").whole(T);
    std.debug.assert(@sizeOf(Model) <= constants.ui.model_most_bytes);
    // its size and each field's place, in bytes: a layout that moves one fails here
    std.debug.assert(@sizeOf(Model) == 200);
    std.debug.assert(@offsetOf(Model, "over") == 0);
    std.debug.assert(@offsetOf(Model, "tab") == 1);
    std.debug.assert(@offsetOf(Model, "scroll") == 2);
    std.debug.assert(@offsetOf(Model, "beneath") == 3);
    std.debug.assert(@offsetOf(Model, "tab_rows") == 4);
    std.debug.assert(@offsetOf(Model, "browser") == 12);
    std.debug.assert(@offsetOf(Model, "no_decks") == 36 and @offsetOf(Model, "progress") == 37 and @offsetOf(Model, "progress_marked") == 38);
    std.debug.assert(@offsetOf(Model, "panels") == 40);
    std.debug.assert(@offsetOf(Model, "pairing") == 72);
    std.debug.assert(@offsetOf(Model, "focus") == 88 and @sizeOf(Focus) == 16);
    std.debug.assert(@offsetOf(Model, "question") == 104 and @sizeOf(Question) == 24 and @sizeOf(Asking) == 24);
    std.debug.assert(@offsetOf(Model, "progress_at") == 128);
    std.debug.assert(@offsetOf(Model, "ejecting") == 136 and @offsetOf(Model, "leaving") == 152);
    std.debug.assert(@offsetOf(Model, "notices") == 160 and @sizeOf(Model.Notice) == 16 and @offsetOf(Model.Notice, "what") == 8 and @offsetOf(Model.Notice, "why") == 9);
    std.debug.assert(@offsetOf(Model, "drives") == 192);
}

/// The model after one input. `S` is the scene at the target's layout, whose targets say
/// what is where; `effects` is what this input leaves, in place of what it held.
pub fn step(comptime S: type, model: *Model, input: *const Input, effects: *Effects) void {
    comptime std.debug.assert(S.deck_count == Model.decks);
    comptime std.debug.assert(S.layout.menu_tabs <= constants.ui.menu_tabs_most);
    std.debug.assert(model.tab < S.layout.menu_tabs);
    effects.count = 0;
    model.held(S, input.at, effects);
    // a tick is no hand's: the mark and a roll begun stay as they are
    switch (input.what) {
        .tick => return,
        .deck_refused => {
            const refusal = input.of.deck_refused;
            model.notices[refusal.deck] = .of(input.at, .{ .refused = refusal.why });
            return;
        },
        else => {},
    }
    const focus = &model.focus;
    model.settle(S, input.at);
    // a roll goes on from wherever anything else put the selection
    if (input.what != .motion) focus.rolled = @splat(0);
    switch (input.what) {
        .action => model.act(S, input.at, input.of.action, effects),
        .touch => {
            // a finger on the panel: the mark is not what is in use
            focus.marked = false;
            model.question.marked = false;
            model.progress_marked = false;
            model.land(S, input.at, input.of.touch, effects);
        },
        .motion => model.rolled(S, input.at, input.of.motion),
        .button => {
            const clicked = input.of.button;
            switch (clicked.button) {
                .primary => if (clicked.down) model.activate(S, input.at, effects),
                .secondary => if (clicked.down) {
                    focus.held = true;
                    // one that begins under a box or a progress is spent: nothing of it reaches
                    // what is beneath when that has gone
                    focus.moved = model.showing(S, input.at).covered();
                } else if (focus.held) {
                    // let go with no roll between: the next section
                    if (!focus.moved) _ = model.section(S, input.at, 1);
                    focus.held = false;
                    focus.moved = false;
                },
                .middle => {},
            }
        },
        .wheel => model.along(S, input.at, input.of.wheel.notches),
        // a key acts as it goes down; what it asks is the table's, and its repeats ask again
        // only for a move. Its coming up ends the hold of an action that has one
        .key => {
            const pressed = input.of.key;
            if (!pressed.down) {
                if (keys.released(pressed.key)) |action| model.act(S, input.at, .{ .action = action, .value = 0 }, effects);
                return;
            }
            const asks = keys.asked(pressed.key, pressed.with) orelse return;
            if (!pressed.repeat or asks.action.repeats()) model.act(S, input.at, asks, effects);
        },
        // a pointing device gone: the button held is let go, and that is no click
        .device => if (!input.of.device.present) {
            focus.held = false;
            focus.moved = false;
        },
        .tick, .deck_refused => unreachable,
    }
}

/// The target the selection's mark is on at a time, which the scene draws
/// (`scene.screen.build`); null while no mark shows.
pub fn focused(comptime S: type, model: *const Model, at: units.MonoNs) ?Target {
    const on = model.selected(S, model.showing(S, at));
    return if (model.marked(on)) on else null;
}

/// A deck's brake, start or lift changed by its own control at a time: its panel shows it.
/// `deck` is the deck's number, less than `Model.decks`.
pub fn adjusted(comptime S: type, model: *Model, deck: u8, at: units.MonoNs) void {
    model.settle(S, at);
    model.panels[deck].adjust(S, at);
}

/// The browser put up by a row of the menu: closed by its CLOSE, it shows the menu's tab and
/// its rows as they were, the selection on the first of those shown. Put up with no menu shown, it is the browser alone.
pub fn browsed(model: *Model) void {
    const from_menu = model.over == .menu;
    model.raise(.browser);
    model.beneath = from_menu;
}

/// The pairing's standing from the network's holder. A code that comes or ends moves the
/// selection, so the mark goes.
pub fn paired(model: *Model, pairing: Pairing) void {
    if (pairing.standing != model.pairing.standing) model.focus.marked = false;
    model.pairing = pairing;
}

/// The question from its asker, when what it says moved. One with another number than the
/// last comes, its box up with the selection on CANCEL, in the place of any before it; a later
/// word of the same one says whether its act can be done and whether it ended. One that ended
/// says why, unless it was answered no. The place beneath is kept and its mark goes, as with
/// the pairing box.
pub fn questioned(model: *Model, asking: Asking) void {
    const question = &model.question;
    if (asking.number == 0) {
        question.state = .none;
    } else if (asking.number != question.number) {
        question.* = .{ .number = asking.number, .came_at = asking.came_at, .ended_at = asking.ended_at, .can = asking.can, .state = if (asking.ended) .ended else .stands };
        model.focus.marked = false;
    } else {
        question.can = asking.can;
        if (asking.ended) switch (question.state) {
            .stands, .yes => {
                question.ended_at = asking.ended_at;
                question.state = .ended;
                model.focus.marked = false;
            },
            // over, with nothing to say: an answer given back after this finds no question
            .no => question.state = .none,
            .none, .ended => {},
        };
    }
}

/// An answer could not be handed to the asker: its question stands again as if it came at
/// `at`, where it is the last one the asker said and has not ended.
pub fn unanswered(model: *Model, number: u32, at: units.MonoNs) void {
    const question = &model.question;
    if (question.number != number or (question.state != .no and question.state != .yes)) return;
    question.* = .{ .number = number, .came_at = at, .can = question.can, .state = .stands };
    model.focus.marked = false;
}

/// A tool's progress from its holder, at a time, when it moved. It covers all else at once: a
/// question that is up goes with no answer and no word of it after. What is beneath is as it
/// was when it has gone, and a question that came meanwhile comes then. Its mark goes with each
/// change, and for `constants.ui.question_guard_ms` after one its button takes no press, so that
/// a press meant for one button, or for what was beneath, is not the next one's.
pub fn progressed(model: *Model, progress: Showing.Progress, at: units.MonoNs) void {
    if (progress == model.progress) return;
    if (model.progress == .none) {
        model.question.state = .none;
        model.focus.marked = false;
    } else if (progress == .none and model.question.state == .stands) model.question.came_at = at;
    model.progress = progress;
    model.progress_at = at;
    model.progress_marked = false;
}

/// Whether a progress's button takes a press at a time, from when it last changed
/// (`Model.progress_at`): not one meant for what was there before, by the question's guard.
pub fn progressTakes(changed: units.MonoNs, at: units.MonoNs) bool {
    return at.value() -| changed.value() >= Question.guard_ns;
}

/// Whether a question's act takes a press at a time: it stands, its act can be done, and its
/// box has been in sight for `constants.ui.question_guard_ms` with no deck's panel over it.
/// The step asks at a press, and a frame at the time it is lit, from the panels' times.
pub fn questionTakes(comptime S: type, question: Question, panels: *const [Model.decks]S.overlay_times.Times, at: units.MonoNs) bool {
    if (question.state != .stands or !question.can) return false;
    var since = question.came_at.value();
    for (panels) |panel| since = @max(since, panel.goneAt());
    return at.value() -| since >= Question.guard_ns;
}

/// A page from the listing's holder, when its generation or its state moved.
pub fn listed(model: *Model, listing: Listing) void {
    if (!model.browser.heard(listing)) return;
    // a page met afresh has another row chosen, and a stick's right end was the last one's.
    // A button is where it was
    if (model.focus.on.kind == .browser_row or model.focus.on.kind == .browser_row_end) {
        model.focus.on = Model.first(.browser);
        model.focus.marked = false;
    }
}

/// What an action's control does is not known: it was found down, or its link went silent. The
/// hold it began ends and never acts, however long it was; nothing else moves. Nothing for an
/// action with no hold.
pub fn unheld(model: *Model, action: Action) void {
    switch (action) {
        .eject_first => model.ejecting[0] = .from(0),
        .eject_second => model.ejecting[1] = .from(0),
        .back => model.leaving = .from(0),
        else => {},
    }
}

/// How a source's drive stands: from the drives' holder, when it changes. `source` is less than
/// `Model.source_count`.
pub fn stands(model: *Model, source: u8, standing: Standing) void {
    std.debug.assert(source < Model.source_count);
    model.drives[source] = standing;
}

/// What a deck's band says at a time of a press that did nothing. `deck` is less than
/// `Model.decks`. A time before the press, as a reader on another thread may have, counts as
/// the press's own.
pub fn said(model: *const Model, deck: u8, at: units.MonoNs) Said {
    const notice = &model.notices[deck];
    return if (at.value() -| notice.at.value() < notice_ns) notice.said() else .none;
}

const notice_ns = constants.ui.refusal_ms * std.time.ns_per_ms;

/// The holder could not take the page asked for: one may be asked for again. For no other
/// effect.
pub fn refused(model: *Model) void {
    model.browser.pending = false;
}

const testing = std.testing;
const TestScene = @import("../scene.zig").TestScene;
const Effect = @import("effect.zig").Effect;
const targets = TestScene.targets;
const pop_ns = TestScene.overlay_times.pop_ns;
const stay_ns = TestScene.overlay_times.hide_ns;

/// The middle of a target's place.
fn middle(target: Target) Input.Place {
    const b = targets.boxOf(target);
    return .{ .x = @intCast(b.x + @as(i32, b.w / 2)), .y = @intCast(b.y + @as(i32, b.h / 2)) };
}

/// A finger's report at the middle of a target's place.
fn touch(at: u64, phase: Input.Phase, target: Target) Input {
    return .happened(.from(at), .touch, .{ .place = middle(target), .phase = phase });
}

/// A step that leaves nothing to be done, checked.
fn given(model: *Model, input: *const Input) void {
    var effects: Effects = .{};
    step(TestScene, model, input, &effects);
    std.debug.assert(effects.count == 0);
}

fn acted(model: *Model, action: Action, value: i16) void {
    given(model, &.happened(.from(1), .action, .{ .action = action, .value = value }));
}

/// What one input leaves.
fn left(model: *Model, input: *const Input) Effects {
    var effects: Effects = .{};
    step(TestScene, model, input, &effects);
    return effects;
}

/// The browser over the decks on a page.
fn browsing(listing: Listing) Model {
    var model: Model = .{ .over = .browser };
    listed(&model, listing);
    return model;
}
const folder: Listing = .{ .generation = 4, .count = 30, .opens = 0b11, .ready = true, .inside = true, .up = true, .after = true };
const sources: Listing = .{ .generation = 2, .count = 3, .opens = 0b111, .ejects = 0b10, .ready = true };

/// The menu over the decks, its tabs with these many rows each, from the first.
fn menu(rows: []const u8) Model {
    var model: Model = .{ .over = .menu };
    @memcpy(model.tab_rows[0..rows.len], rows);
    return model;
}

/// The counts of motion that move the selection one place.
const stride: i32 = constants.ui.motion_step;

/// A pointing device's motion.
fn roll(model: *Model, at: u64, dx: i32, dy: i32) void {
    given(model, &.happened(.from(at), .motion, .{ .dx = dx, .dy = dy }));
}

fn button(at: u64, which: Input.Button, down: bool) Input {
    return .happened(.from(at), .button, .{ .button = which, .down = down });
}

/// The secondary button pressed and let go.
fn click(model: *Model, at: u64) void {
    given(model, &button(at, .secondary, true));
    given(model, &button(at, .secondary, false));
}

/// What a control's action leaves at a time.
fn ask(model: *Model, at: u64, action: Action, value: i16) Effects {
    return left(model, &.happened(.from(at), .action, .{ .action = action, .value = value }));
}

/// An action on a source's drive and on nothing in sight, which no box or progress keeps off.
fn ofDrive(action: Action) bool {
    return action == .eject_first or action == .eject_second;
}

/// The target the mark is on.
fn marked(model: *const Model, at: u64) ?Target {
    return focused(TestScene, model, .from(at));
}

fn partOf(deck: u8, which: targets.Part) Target {
    return .{ .kind = .part, .deck = deck, .index = @backingInt(which) };
}

fn rowAt(n: u8) Target {
    return .{ .kind = .menu_row, .index = n };
}

test "the menu's and the browser's controls put each up and close it, one over the decks at a time" {
    var model: Model = .{};
    acted(&model, .menu, 1);
    try testing.expectEqual(Showing.Over.menu, model.over);
    acted(&model, .browser, 1);
    try testing.expectEqual(Showing.Over.browser, model.over);
    acted(&model, .browser, 1);
    try testing.expectEqual(Showing.Over.none, model.over);
    acted(&model, .menu, 1);
    acted(&model, .menu, 1);
    try testing.expectEqual(Model{}, model);
}

test "the menu's tab is chosen by a press and kept while the menu is closed" {
    const last: u8 = TestScene.layout.menu_tabs - 1;
    var model = menu(&.{});
    given(&model, &touch(1, .press, .{ .kind = .menu_tab, .index = last }));
    try testing.expectEqual(last, model.tab);
    acted(&model, .menu, 1);
    acted(&model, .menu, 1);
    try testing.expectEqual(Showing.Over.menu, model.over);
    try testing.expectEqual(last, model.tab);
}

test "a control's turn moves the selection along the menu's rows, held at the tab's ends, and the rows scroll to keep it in sight; a tab pressed, and the menu put up again, are at the top" {
    const fit: u8 = @intCast(targets.rows_fit);
    const second: Target = .{ .kind = .menu_tab, .index = 1 };
    var model = menu(&.{ 1, fit + 5 });
    // the first tab has one row: the selection stays on it and nothing scrolls
    acted(&model, .next, 3);
    acted(&model, .next, 3);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    try testing.expectEqual(@as(u8, 0), model.scroll);
    given(&model, &touch(1, .press, second));
    acted(&model, .next, 1);
    // within those shown nothing scrolls
    acted(&model, .next, 3);
    try testing.expectEqual(@as(?Target, rowAt(3)), marked(&model, 1));
    try testing.expectEqual(@as(u8, 0), model.scroll);
    // past them the rows scroll, to the tab's last row at the foot
    acted(&model, .next, 40);
    try testing.expectEqual(@as(?Target, rowAt(fit - 1)), marked(&model, 1));
    try testing.expectEqual(@as(u8, 5), model.scroll);
    // a control turned back is a move of less than nothing: up the rows shown first
    acted(&model, .next, -2);
    try testing.expectEqual(@as(?Target, rowAt(fit - 3)), marked(&model, 1));
    try testing.expectEqual(@as(u8, 5), model.scroll);
    acted(&model, .next, -40);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    try testing.expectEqual(@as(u8, 0), model.scroll);
    // its own tab pressed
    acted(&model, .next, fit + 1);
    try testing.expectEqual(@as(u8, 2), model.scroll);
    given(&model, &touch(1, .press, second));
    try testing.expectEqual(@as(u8, 0), model.scroll);
    // closed and put up again
    acted(&model, .next, 1);
    acted(&model, .next, fit + 1);
    try testing.expectEqual(@as(u8, 2), model.scroll);
    acted(&model, .menu, 1);
    acted(&model, .menu, 1);
    try testing.expectEqual(Showing.Over.menu, model.over);
    try testing.expectEqual(@as(u8, 0), model.scroll);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
}

test "a press on a row of the menu's tab is left to its caller, by the tab and the row as scrolled; below the tab's rows it is nothing" {
    const fit: u8 = @intCast(targets.rows_fit);
    var model = menu(&.{ 2, fit + 5 });
    const second: Target = .{ .kind = .menu_row, .index = 1 };
    try testing.expectEqualSlices(Effect, &.{.asked(.row, .{ .row = 1, .tab = 0 })}, left(&model, &touch(1, .press, second)).slice());
    // the tab has no third row
    given(&model, &touch(2, .press, .{ .kind = .menu_row, .index = 2 }));
    // on the second tab, scrolled by three
    given(&model, &touch(2, .press, .{ .kind = .menu_tab, .index = 1 }));
    acted(&model, .next, 1);
    acted(&model, .next, fit + 2);
    try testing.expectEqual(@as(u8, 3), model.scroll);
    try testing.expectEqualSlices(Effect, &.{.asked(.row, .{ .row = 4, .tab = 1 })}, left(&model, &touch(3, .press, second)).slice());
}

test "the browser put up from the menu is closed to the menu as it was by CLOSE; its own control closes both, and the menu's shows the menu alone" {
    const close: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.close) };
    var model = menu(&.{ 1, 1, 1 });
    given(&model, &touch(1, .press, .{ .kind = .menu_tab, .index = 1 }));
    browsed(&model);
    try testing.expect(model.over == .browser and model.beneath);
    given(&model, &touch(2, .press, close));
    try testing.expect(model.over == .menu and !model.beneath);
    try testing.expectEqual(@as(u8, 1), model.tab);
    // the browser's own control closes both
    browsed(&model);
    acted(&model, .browser, 1);
    try testing.expect(model.over == .none and !model.beneath);
    // the menu's control shows the menu, with nothing over it to close
    acted(&model, .menu, 1);
    browsed(&model);
    acted(&model, .menu, 1);
    try testing.expect(model.over == .menu and !model.beneath);
    // put up with no menu beneath, CLOSE shows the decks
    model = .{};
    browsed(&model);
    try testing.expect(model.over == .browser and !model.beneath);
    given(&model, &touch(7, .press, close));
    try testing.expectEqual(Showing.Over.none, model.over);
}

test "a control's turn chooses a row, held at the page's ends and kept in sight" {
    var model = browsing(folder);
    acted(&model, .next, -1);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    for (0..targets.browser_rows_fit) |_| acted(&model, .next, 1);
    try testing.expectEqual(targets.browser_rows_fit, model.browser.selected);
    try testing.expectEqual(@as(u8, 1), model.browser.scroll);
    acted(&model, .next, std.math.maxInt(i16));
    try testing.expectEqual(@as(u8, 29), model.browser.selected);
    acted(&model, .next, std.math.minInt(i16));
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    try testing.expectEqual(@as(u8, 0), model.browser.scroll);
}

test "a page is asked for once until one comes or the asking is refused; a new page is met at its first row" {
    const push: Input = .happened(.from(1), .action, .{ .action = .activate });
    var model = browsing(folder);
    acted(&model, .next, 1);
    try testing.expectEqualSlices(Effect, &.{.asked(.enter, .{ .generation = 4, .row = 1 })}, left(&model, &push).slice());
    // asked: neither again nor another, and no row is chosen on the page about to go
    given(&model, &push);
    given(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) }));
    acted(&model, .next, 1);
    try testing.expectEqual(@as(u8, 1), model.browser.selected);
    refused(&model);
    try testing.expectEqual(@as(usize, 1), left(&model, &push).count);
    var next = folder;
    next.generation = 5;
    listed(&model, next);
    try testing.expectEqual(Browser{ .listing = next }, model.browser);
    // the same page said again changes nothing
    acted(&model, .next, 2);
    listed(&model, next);
    try testing.expectEqual(@as(u8, 2), model.browser.selected);
}

test "a page that is not ready, or whose count differs, is met at its first row with its rows at the top" {
    var model = browsing(folder);
    acted(&model, .next, 20);
    try testing.expect(model.browser.selected == 20 and model.browser.scroll != 0);
    var reading = folder;
    reading.ready = false;
    listed(&model, reading);
    try testing.expect(model.browser.selected == 0 and model.browser.scroll == 0);
    // no row is chosen on it
    acted(&model, .next, 3);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    listed(&model, folder);
    acted(&model, .next, 20);
    var shorter = folder;
    shorter.count = 25;
    listed(&model, shorter);
    try testing.expect(model.browser.selected == 0 and model.browser.scroll == 0);
}

test "a load takes the file chosen into its deck, puts up a closed browser, and takes no folder and no source" {
    var model: Model = .{};
    acted(&model, .load_first, 1);
    try testing.expectEqual(Showing.Over.browser, model.over);
    listed(&model, sources);
    acted(&model, .load_first, 1);
    listed(&model, folder);
    acted(&model, .load_first, 1);
    acted(&model, .next, 2);
    try testing.expectEqualSlices(Effect, &.{.asked(.load, .{ .generation = 4, .row = 2, .deck = 1 })}, left(&model, &.happened(.from(1), .action, .{ .action = .load_second })).slice());
    try testing.expectEqualSlices(Effect, &.{.asked(.load, .{ .generation = 4, .row = 2, .deck = 0 })}, left(&model, &.happened(.from(1), .action, .{ .action = .load_first })).slice());
}

test "a page's button with no page that way, and OPEN and a push on a file's row, ask nothing" {
    // among the sources, with nothing above, before or after: no button asks
    var model = browsing(.{ .generation = 6, .count = 3, .opens = 0b001, .ready = true });
    for ([_]targets.BrowserPart{ .up, .previous, .next, .refresh }) |part| {
        given(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(part) }));
    }
    try testing.expect(!model.browser.pending);
    // the second row is a file: OPEN and the push enter nothing
    acted(&model, .next, 1);
    given(&model, &touch(2, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.open) }));
    acted(&model, .activate, 1);
    try testing.expectEqual(@as(u8, 1), model.browser.selected);
    try testing.expect(!model.browser.pending);
}

test "each target of the browser does its own thing, on a page scrolled and with one before it" {
    var page = folder;
    page.before = true;
    page.ejects = 1 << 9;
    page.opens = 1 << 8;
    const scrolled: Browser = .{ .listing = page, .selected = 8, .scroll = 6 };
    const Kind = Target.Kind;
    for ([_]struct { Kind, u8, ?Effect.What, u8 }{
        // the target and which, the effect it leaves, the row then chosen
        .{ .browser_button, @backingInt(targets.BrowserPart.up), .up, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.open), .enter, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.previous), .previous, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.next), .next, 8 },
        .{ .browser_button, @backingInt(targets.BrowserPart.refresh), .refresh, 8 },
        .{ .browser_row, 1, null, 7 },
        .{ .browser_row, 3, null, 9 },
        // an eject is of the row pressed, and the row chosen stays
        .{ .browser_row_end, 3, .eject, 8 },
        .{ .browser_row_end, 4, null, 10 },
    }) |row| {
        var model: Model = .{ .over = .browser, .browser = scrolled };
        const effects = left(&model, &touch(1, .press, .{ .kind = row[0], .index = row[1] }));
        try testing.expectEqual(row[3], model.browser.selected);
        try testing.expectEqual(@as(u8, 6), model.browser.scroll);
        if (row[2]) |what| {
            const of: u8 = if (what == .eject) 9 else 8;
            try testing.expectEqualSlices(Effect, &.{.asked(what, .{ .generation = 4, .row = of })}, effects.slice());
            try testing.expectEqual(what != .eject, model.browser.pending);
        } else try testing.expectEqual(@as(usize, 0), effects.count);
    }
}

test "a stick's row end ejects it only on a page that is ready and has nothing asked of it" {
    const end: Input = touch(1, .press, .{ .kind = .browser_row_end, .index = 1 });
    var model = browsing(sources);
    try testing.expectEqualSlices(Effect, &.{.asked(.eject, .{ .generation = 2, .row = 1 })}, left(&model, &end).slice());
    model.browser.pending = true;
    given(&model, &end);
    var reading = sources;
    reading.ready = false;
    model = browsing(reading);
    given(&model, &end);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
}

test "the browser put up again starts at the first row and may ask, whatever was left unanswered" {
    var model = browsing(folder);
    acted(&model, .next, 20);
    try testing.expectEqual(@as(usize, 1), left(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) })).count);
    try testing.expect(model.browser.pending);
    acted(&model, .browser, 1);
    acted(&model, .browser, 1);
    try testing.expectEqual(Browser{ .listing = folder }, model.browser);
}

test "a deck's block opens its panel, whose parts are pressed only while it is whole; the browser is beneath until then" {
    const lock: Target = .{ .kind = .part, .deck = 1, .index = @backingInt(targets.Part.lock) };
    var model = browsing(folder);
    const t = 10 * stay_ns;
    // a place on the panel with a row of the browser beneath it
    const beneath, const row = place: for (1..targets.browser_rows_fit) |n| {
        const b = targets.browserRow(@intCast(n));
        var x = b.x;
        while (x < b.x + @as(i32, b.w)) : (x += 1) {
            const found = targets.at(x, b.y + 1, .{ .over = .browser, .panels = 0b10 });
            if (found.deck == 1 and found.kind != .opener) break :place .{ Input.Place{ .x = @intCast(x), .y = @intCast(b.y + 1) }, @as(u8, @intCast(n)) };
        }
    } else unreachable;
    given(&model, &touch(t, .press, .{ .kind = .opener, .deck = 1 }));
    try testing.expectEqual(Panel{ .shown = .from(t), .adjusted = .from(t) }, model.panels[1]);
    try testing.expectEqual(Panel{}, model.panels[0]);
    // still growing: what is under the place is the browser's, and is pressed
    try testing.expect(model.browser.selected != row);
    given(&model, &.happened(.from(t + pop_ns - 1), .touch, .{ .place = beneath, .phase = .press }));
    try testing.expectEqual(row, model.browser.selected);
    try testing.expectEqual(t, model.panels[1].adjusted.value());
    // whole: the part is pressed, the panel kept up, and nothing beneath is touched
    const before = model.browser;
    const at = t + pop_ns;
    try testing.expectEqualSlices(Effect, &.{.asked(.part, .{ .deck = 1, .row = lock.index })}, left(&model, &touch(at, .press, lock)).slice());
    try testing.expectEqual(before, model.browser);
    try testing.expectEqual(at, model.panels[1].adjusted.value());
    // a finger moving on it keeps it up and presses nothing
    given(&model, &touch(at + 5, .move, lock));
    try testing.expectEqual(at + 5, model.panels[1].adjusted.value());
    // a finger moving onto the other deck's block opens its panel
    given(&model, &touch(at + 10, .move, .{ .kind = .opener, .deck = 0 }));
    try testing.expectEqual(at + 10, model.panels[0].adjusted.value());
    // gone again, the same place is the browser's
    try testing.expect(!model.showing(TestScene, .from(at + 5 + stay_ns + pop_ns)).panelOf(1));
}

test "a deck's own control shows its panel, and a second keeps it up" {
    var model: Model = .{};
    const t = 10 * stay_ns;
    adjusted(TestScene, &model, 0, .from(t));
    try testing.expectEqual(Panel{ .shown = .from(t), .adjusted = .from(t) }, model.panels[0]);
    adjusted(TestScene, &model, 0, .from(t + pop_ns));
    try testing.expectEqual(Panel{ .shown = .from(t), .adjusted = .from(t + pop_ns) }, model.panels[0]);
    try testing.expect(model.showing(TestScene, .from(t + pop_ns)).panelOf(0));
    try testing.expectEqual(Panel{}, model.panels[1]);
}

test "the pairing box takes a press before the browser; CANCEL ends the code that stands; an ended code's box goes by itself" {
    const cancel: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) };
    const box: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.box) };
    var model = browsing(folder);
    const before = model.browser;
    const t = 10 * stay_ns;
    paired(&model, .{ .standing = true });
    try testing.expectEqualSlices(Effect, &.{.asked(.cancel, .{})}, left(&model, &touch(t, .press, cancel)).slice());
    // off CANCEL the box takes the press and asks nothing
    given(&model, &touch(t, .press, box));
    // ended: the box says why, and its CANCEL has nothing to end
    paired(&model, .{ .ended = true, .ended_at = .from(t) });
    given(&model, &touch(t + 1, .press, cancel));
    given(&model, &touch(t + 1, .press, box));
    // an input taken just before the end was: the box is up
    given(&model, &touch(t - 1, .press, box));
    try testing.expectEqual(before, model.browser);
    // gone: the same place is the browser's
    try testing.expect(model.showing(TestScene, .from(t + targets.pairing_said_ns - 1)).pairing);
    try testing.expect(!model.showing(TestScene, .from(t + targets.pairing_said_ns)).pairing);
}

test "no mark shows until a key, a turn or a roll, and the first one only shows it where the selection stands; on a tab with no rows there is nothing to mark" {
    var model = menu(&.{ 3, 0 });
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    const before = model.scroll;
    acted(&model, .next, 2);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    try testing.expectEqual(before, model.scroll);
    // shown: the next one moves
    acted(&model, .next, 2);
    try testing.expectEqual(@as(?Target, rowAt(2)), marked(&model, 1));
    // a push shows it too, and presses nothing
    var pushed = menu(&.{ 3, 0 });
    acted(&pushed, .activate, 1);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&pushed, 1));
    try testing.expectEqualSlices(Effect, &.{.asked(.row, .{ .row = 0, .tab = 0 })}, ask(&pushed, 1, .activate, 1).slice());
    // and a roll
    var rolled = menu(&.{ 3, 0 });
    roll(&rolled, 1, 0, 8 * stride);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&rolled, 1));
    // the second tab has no rows
    given(&model, &touch(2, .press, .{ .kind = .menu_tab, .index = 1 }));
    acted(&model, .next, 1);
    acted(&model, .activate, 1);
    try testing.expectEqual(@as(?Target, null), marked(&model, 2));
}

test "a touch acts on what it touched, puts the selection there and takes the mark away; the next key shows it there" {
    var model = menu(&.{4});
    acted(&model, .next, 1);
    try testing.expectEqualSlices(Effect, &.{.asked(.row, .{ .row = 2, .tab = 0 })}, left(&model, &touch(1, .press, rowAt(2))).slice());
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    // the push that follows presses nothing: it shows the mark on the row touched
    acted(&model, .activate, 1);
    try testing.expectEqual(@as(?Target, rowAt(2)), marked(&model, 1));
    try testing.expectEqualSlices(Effect, &.{.asked(.row, .{ .row = 2, .tab = 0 })}, ask(&model, 1, .activate, 1).slice());
    // a finger that moves takes the mark away as well, and leaves the selection where it was
    given(&model, &touch(2, .move, rowAt(0)));
    try testing.expectEqual(@as(?Target, null), marked(&model, 2));
    roll(&model, 2, 0, stride);
    try testing.expectEqual(@as(?Target, rowAt(2)), marked(&model, 2));
    // a deck's block touched: the selection is on it
    var decks_up: Model = .{};
    const t = 10 * stay_ns;
    given(&decks_up, &touch(t, .press, .{ .kind = .opener, .deck = 1 }));
    acted(&decks_up, .object_next, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 1 }), marked(&decks_up, t));
    // anywhere on the browser: on its chosen row
    var browser = browsing(folder);
    browser.focus = .{ .on = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.refresh) }, .marked = true };
    given(&browser, &touch(3, .press, .{ .kind = .browser_row, .index = 2 }));
    acted(&browser, .next, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row, .index = 2 }), marked(&browser, 3));
}

test "a roll moves the selection one place for each step's counts along an axis, at most so many an input, and never a value" {
    var model = menu(&.{20});
    roll(&model, 1, 0, stride);
    // the roll that showed the mark is spent: the next place is a whole step on
    roll(&model, 1, 0, stride - 1);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    roll(&model, 1, 0, 1);
    try testing.expectEqual(@as(?Target, rowAt(1)), marked(&model, 1));
    roll(&model, 1, 0, -stride);
    roll(&model, 1, 0, -stride);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    // a long motion moves the most an input may, and what it had beyond is dropped
    const most: u8 = constants.ui.motion_steps_most;
    roll(&model, 1, 0, 20 * stride);
    try testing.expectEqual(@as(?Target, rowAt(most)), marked(&model, 1));
    roll(&model, 1, 0, stride - 1);
    try testing.expectEqual(@as(?Target, rowAt(most)), marked(&model, 1));
    // the largest there is, both ways at once
    roll(&model, 1, std.math.maxInt(i32), std.math.minInt(i32));
    roll(&model, 1, std.math.minInt(i32), std.math.maxInt(i32));
    // sideways on a row is nowhere, and no motion presses: nothing was left to be done
    try testing.expectEqual(@as(u8, 0), model.tab);
}

test "a step along one axis clears what the other had, and any input that is not a motion or a tick clears both" {
    const first: ?Target = .{ .kind = .opener, .deck = 0 };
    const second: ?Target = .{ .kind = .opener, .deck = 1 };
    var model: Model = .{};
    roll(&model, 1, stride, 0);
    try testing.expectEqual(first, marked(&model, 1));
    // nearly a step across, then a step down, which a deck's block has no place for
    roll(&model, 1, stride - 1, 0);
    roll(&model, 1, 0, stride);
    roll(&model, 1, 1, 0);
    try testing.expectEqual(first, marked(&model, 1));
    roll(&model, 1, stride - 1, 0);
    try testing.expectEqual(second, marked(&model, 1));
    // nearly a step back, a control's turn between, and the rest of it
    roll(&model, 1, 1 - stride, 0);
    acted(&model, .next, 1);
    roll(&model, 1, -1, 0);
    try testing.expectEqual(second, marked(&model, 1));
    roll(&model, 1, 1 - stride, 0);
    try testing.expectEqual(first, marked(&model, 1));
    // held at the last deck
    roll(&model, 1, -stride, 0);
    try testing.expectEqual(first, marked(&model, 1));
}

test "the primary button presses the selection: it leaves what a finger's press there leaves, and the same model" {
    const t = 10 * stay_ns;
    var whole: Model = .{};
    whole.panels[1] = .{ .shown = .from(t), .adjusted = .from(t) };
    var stick = browsing(sources);
    stick.browser.selected = 1;
    var code = browsing(folder);
    paired(&code, .{ .standing = true });
    for ([_]struct { Model, Target, u64, ?Effect }{
        .{ menu(&.{3}), rowAt(1), 5, .asked(.row, .{ .row = 1, .tab = 0 }) },
        .{ whole, partOf(1, .lock), t + pop_ns, .asked(.part, .{ .deck = 1, .row = @backingInt(targets.Part.lock) }) },
        .{ browsing(folder), .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.next) }, 5, .asked(.next, .{ .generation = 4, .row = 0 }) },
        .{ stick, .{ .kind = .browser_row_end, .index = 1 }, 5, .asked(.eject, .{ .generation = 2, .row = 1 }) },
        .{ code, .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) }, 5, .asked(.cancel, .{}) },
        // a deck's block: its panel opens
        .{ .{}, .{ .kind = .opener, .deck = 1 }, t, null },
    }) |case| {
        var by_button = case[0];
        by_button.focus = .{ .on = case[1], .marked = true };
        const pressed = left(&by_button, &button(case[2], .primary, true));
        var by_finger = case[0];
        const touched = left(&by_finger, &touch(case[2], .press, case[1]));
        try testing.expectEqualSlices(Effect, touched.slice(), pressed.slice());
        if (case[3]) |effect| {
            try testing.expectEqualSlices(Effect, &.{effect}, pressed.slice());
        } else try testing.expectEqual(case[2], by_button.panels[case[1].deck].adjusted.value());
        by_finger.focus = by_button.focus;
        try testing.expectEqual(by_finger, by_button);
        // let go, and the middle button: nothing
        const after = by_button;
        given(&by_button, &button(case[2], .primary, false));
        given(&by_button, &button(case[2], .middle, true));
        given(&by_button, &button(case[2], .middle, false));
        try testing.expectEqual(after, by_button);
    }
}

test "in the browser the chosen row is the selection and acts at once; a roll walks the rows, a stick's right end, and the buttons above the first row" {
    const buttons = targets.BrowserPart;
    var model = browsing(sources);
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    roll(&model, 1, 0, stride);
    try testing.expectEqual(@as(u8, 1), model.browser.selected);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row, .index = 1 }), marked(&model, 1));
    // the second row is a stick: its right end, which ejects it
    roll(&model, 1, stride, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row_end, .index = 1 }), marked(&model, 1));
    try testing.expectEqualSlices(Effect, &.{.asked(.eject, .{ .generation = 2, .row = 1 })}, left(&model, &button(1, .primary, true)).slice());
    // down from a right end is the next row; that one has no stick, so right of it is nowhere
    roll(&model, 1, 0, stride);
    roll(&model, 1, stride, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row, .index = 2 }), marked(&model, 1));
    // up past the first row: the first button, then along them, held at each end
    roll(&model, 1, 0, -3 * stride);
    try testing.expectEqual(@as(u8, 0), model.browser.selected);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = @backingInt(buttons.up) }), marked(&model, 1));
    roll(&model, 1, -stride, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = @backingInt(buttons.up) }), marked(&model, 1));
    roll(&model, 1, 2 * stride, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = @backingInt(buttons.previous) }), marked(&model, 1));
    roll(&model, 1, 8 * stride, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = @backingInt(buttons.close) }), marked(&model, 1));
    // a turn from a button is along the page
    acted(&model, .next, 2);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row, .index = 2 }), marked(&model, 1));
    // back up, and down from a button is the chosen row
    roll(&model, 1, 0, -3 * stride);
    roll(&model, 1, 0, stride);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row, .index = 0 }), marked(&model, 1));
    // the chosen row is entered; with the page asked for no row can be chosen, and the
    // selection is nowhere: a second push, and one while the next page is read, press nothing
    try testing.expectEqualSlices(Effect, &.{.asked(.enter, .{ .generation = 2, .row = 0 })}, left(&model, &button(1, .primary, true)).slice());
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    given(&model, &button(1, .primary, true));
    var opening = folder;
    opening.ready = false;
    listed(&model, opening);
    given(&model, &button(1, .primary, true));
    acted(&model, .activate, 1);
    try testing.expect(!model.browser.pending);
    // and read, its first row is the selection, with no mark until the next move
    listed(&model, folder);
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    acted(&model, .next, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row, .index = 0 }), marked(&model, 1));
    // a button is no row of the page: pressed, it keeps its mark as the next page comes, so a
    // second push is the page after
    const last: Target = .{ .kind = .browser_button, .index = @backingInt(buttons.next) };
    model.focus.on = last;
    try testing.expectEqualSlices(Effect, &.{.asked(.next, .{ .generation = 4, .row = 0 })}, ask(&model, 1, .activate, 1).slice());
    var after = folder;
    after.generation = 5;
    listed(&model, after);
    try testing.expectEqual(@as(?Target, last), marked(&model, 1));
    // with no mark showing, the first push enters the chosen row: its own mark always shows
    var fresh = browsing(sources);
    try testing.expectEqualSlices(Effect, &.{.asked(.enter, .{ .generation = 2, .row = 0 })}, ask(&fresh, 1, .activate, 1).slice());
    // on a page with no row to choose a push is nothing, and a turn, or a roll any way, is to
    // the first button, which the next push presses
    const nothing: Listing = .{ .generation = 7, .ready = true, .inside = true, .up = true };
    for ([_]Input{
        .happened(.from(1), .action, .{ .action = .next, .value = 1 }),
        .happened(.from(1), .wheel, .{ .notches = -1 }),
        .happened(.from(1), .motion, .{ .dx = 0, .dy = 5 * stride }),
        .happened(.from(1), .motion, .{ .dx = -5 * stride, .dy = 0 }),
    }) |move| {
        var bare = browsing(nothing);
        acted(&bare, .activate, 1);
        given(&bare, &move);
        try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = @backingInt(buttons.up) }), marked(&bare, 1));
        // turned again it stays there: the page has nothing to go along
        for ([_]i16{ 1, -1, 3 }) |by| {
            acted(&bare, .next, by);
            try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = @backingInt(buttons.up) }), marked(&bare, 1));
        }
        try testing.expectEqualSlices(Effect, &.{.asked(.up, .{ .generation = 7, .row = 0 })}, ask(&bare, 1, .activate, 1).slice());
    }
}

test "the secondary button moves between sections: a click to the next, round from the last to the first, the menu's with no mark showing too; held, a sideways roll moves one that way, once a hold" {
    const tabs = TestScene.layout.menu_tabs;
    const rows: [tabs]u8 = @splat(2);
    var model = menu(&rows);
    // with no mark showing the first click moves at once, and the mark is on the new tab's
    // first row; so does a key, and back
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    for ([_]Action{ .section_next, .section_previous }, [_]u8{ 1, tabs - 1 }) |action, tab| {
        var by_key = model;
        acted(&by_key, action, 1);
        try testing.expectEqual(tab, by_key.tab);
        try testing.expectEqual(@as(?Target, rowAt(0)), marked(&by_key, 1));
    }
    click(&model, 1);
    try testing.expectEqual(@as(u8, 1), model.tab);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    for (1..tabs) |_| click(&model, 1);
    try testing.expectEqual(@as(u8, 0), model.tab);
    // held: one section for the hold, whatever is rolled after, and none when let go
    given(&model, &button(2, .secondary, true));
    roll(&model, 2, -stride, 0);
    try testing.expectEqual(@as(u8, tabs - 1), model.tab);
    roll(&model, 2, -stride, 0);
    roll(&model, 2, 3 * stride, 0);
    roll(&model, 2, 0, stride);
    given(&model, &button(2, .secondary, false));
    try testing.expectEqual(@as(u8, tabs - 1), model.tab);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 2));
    given(&model, &button(3, .secondary, true));
    roll(&model, 3, stride, 0);
    given(&model, &button(3, .secondary, false));
    try testing.expectEqual(@as(u8, 0), model.tab);
    // a roll short of a step while held is a click
    given(&model, &button(4, .secondary, true));
    roll(&model, 4, stride - 1, 0);
    given(&model, &button(4, .secondary, false));
    try testing.expectEqual(@as(u8, 1), model.tab);
    // let go, a roll moves the selection again
    roll(&model, 4, 0, stride);
    try testing.expectEqual(@as(?Target, rowAt(1)), marked(&model, 4));
}

test "the decks are the decks' sections; the browser has one; under the pairing box nothing moves" {
    var model: Model = .{};
    click(&model, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, 1));
    click(&model, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 1 }), marked(&model, 1));
    click(&model, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, 1));
    var browser = browsing(folder);
    acted(&browser, .next, 3);
    const before = browser.browser;
    click(&browser, 1);
    click(&browser, 1);
    try testing.expectEqual(before, browser.browser);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_row, .index = 3 }), marked(&browser, 1));
    // the box put up over the menu, with its mark on a row: nobody put the mark on CANCEL
    var code = menu(&.{ 2, 2 });
    acted(&code, .next, 1);
    paired(&code, .{ .standing = true });
    click(&code, 1);
    given(&code, &button(1, .secondary, true));
    roll(&code, 1, stride, 0);
    try testing.expectEqual(@as(u8, 0), code.tab);
    try testing.expectEqual(@as(?Target, null), marked(&code, 1));
    // the box gone with the button still held: no mark comes back by itself, and a press that
    // began under the box moves nothing, by a roll or by being let go. The next one does
    paired(&code, .{});
    try testing.expectEqual(@as(?Target, null), marked(&code, 1));
    roll(&code, 1, stride, 0);
    given(&code, &button(1, .secondary, false));
    try testing.expectEqual(@as(?Target, null), marked(&code, 1));
    try testing.expectEqual(@as(u8, 0), code.tab);
    given(&code, &button(1, .secondary, true));
    roll(&code, 1, stride, 0);
    given(&code, &button(1, .secondary, false));
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&code, 1));
    try testing.expectEqual(@as(u8, 1), code.tab);
}

test "a push aimed at what the pairing box came up over does not press its CANCEL: the first shows the mark there, the second presses; while the box says why a code ended there is nothing to mark or press" {
    const cancel: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) };
    var model = menu(&.{3});
    acted(&model, .next, 1);
    acted(&model, .next, 2);
    paired(&model, .{ .standing = true });
    acted(&model, .activate, 1);
    try testing.expectEqual(@as(?Target, cancel), marked(&model, 1));
    // the code ended and nothing touched until the box has gone: the mark went with the code
    var alone = model;
    paired(&alone, .{ .ended = true, .ended_at = .from(1) });
    try testing.expectEqual(@as(?Target, null), marked(&alone, 1 + targets.pairing_said_ns));
    try testing.expectEqualSlices(Effect, &.{.asked(.cancel, .{})}, ask(&model, 1, .activate, 1).slice());
    paired(&model, .{ .ended = true, .ended_at = .from(1) });
    try testing.expectEqual(@as(?Target, null), marked(&model, 2));
    for ([_]Action{ .activate, .next, .activate }) |action| acted(&model, action, 1);
    roll(&model, 2, 0, stride);
    try testing.expectEqual(@as(?Target, null), marked(&model, 2));
    // the box gone, no mark until the next input, which shows it on the menu's row it was on
    try testing.expectEqual(@as(?Target, null), marked(&model, 2 + targets.pairing_said_ns));
    _ = ask(&model, 2 + targets.pairing_said_ns, .next, 1);
    try testing.expectEqual(@as(?Target, rowAt(2)), marked(&model, 2 + targets.pairing_said_ns));
}

test "one stick ejected, its row's right end is no other stick's: the page that comes has the selection on its first row, and a second press ejects nothing" {
    var both = sources;
    both.ejects = 0b11;
    var model = browsing(both);
    roll(&model, 1, 0, stride);
    roll(&model, 1, stride, 0);
    try testing.expectEqualSlices(Effect, &.{.asked(.eject, .{ .generation = 2, .row = 1 })}, left(&model, &button(1, .primary, true)).slice());
    var one = both;
    one.generation = 3;
    one.ejects = 0b01;
    listed(&model, one);
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    try testing.expectEqual(Target{ .kind = .browser_row }, model.selected(TestScene, model.showing(TestScene, .from(1))));
    try testing.expectEqualSlices(Effect, &.{.asked(.enter, .{ .generation = 3, .row = 0 })}, left(&model, &button(1, .primary, true)).slice());
}

test "what the view that is up does not hold, touched, leaves the selection where it was: a deck's block and the place below the tab's rows with the menu up, and the browser's CLOSE" {
    var model = menu(&.{10});
    acted(&model, .next, 1);
    acted(&model, .next, 5);
    for ([_]Target{ .{ .kind = .opener, .deck = 1 }, rowAt(12) }) |target| {
        given(&model, &touch(1, .press, target));
        acted(&model, .next, 1);
        try testing.expectEqual(@as(?Target, rowAt(5)), marked(&model, 1));
    }
    // the browser put up from the menu and closed: the menu's tab and rows as they were, the
    // selection on the first of those shown
    acted(&model, .next, 1);
    browsed(&model);
    given(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.close) }));
    try testing.expectEqual(Showing.Over.menu, model.over);
    acted(&model, .next, 1);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    // a deck's block with the browser up: the button stays the selection
    const refresh: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.refresh) };
    var browser = browsing(folder);
    browser.focus = .{ .on = refresh, .marked = true };
    given(&browser, &touch(1, .press, .{ .kind = .opener, .deck = 1 }));
    try testing.expectEqual(@as(?Target, null), marked(&browser, 1));
    roll(&browser, 1, 0, stride);
    try testing.expectEqual(@as(?Target, refresh), marked(&browser, 1));
}

test "a part marked before its panel went is not marked when the panel is out again: the push that follows shows the mark and presses nothing" {
    const t = 10 * stay_ns;
    const first: Target = partOf(0, targets.touched[0]);
    var model: Model = .{};
    adjusted(TestScene, &model, 0, .from(t));
    given(&model, &.happened(.from(t + pop_ns), .action, .{ .action = .object_next }));
    try testing.expectEqual(@as(?Target, first), marked(&model, t + pop_ns));
    // gone by itself, with no input; then its knob turned again
    const again = t + 10 * stay_ns;
    try testing.expectEqual(@as(?Target, null), marked(&model, again));
    adjusted(TestScene, &model, 0, .from(again));
    try testing.expectEqual(@as(?Target, null), marked(&model, again + pop_ns));
    try testing.expectEqual(@as(usize, 0), ask(&model, again + pop_ns, .activate, 1).count);
    try testing.expectEqual(@as(?Target, first), marked(&model, again + pop_ns));
    try testing.expectEqual(@as(usize, 1), ask(&model, again + pop_ns, .activate, 1).count);
}

test "a key, a roll and a push that only show the mark on a part do not keep its panel up; the next one does" {
    const t = 10 * stay_ns;
    const at = t + pop_ns;
    for ([_]Input{
        .happened(.from(at), .action, .{ .action = .object_next }),
        .happened(.from(at), .motion, .{ .dx = 0, .dy = stride }),
        .happened(.from(at), .action, .{ .action = .activate }),
    }) |input| {
        var model: Model = .{};
        adjusted(TestScene, &model, 0, .from(t));
        given(&model, &input);
        try testing.expectEqual(@as(?Target, partOf(0, targets.touched[0])), marked(&model, at));
        try testing.expectEqual(t, model.panels[0].adjusted.value());
        _ = left(&model, &input);
        try testing.expectEqual(at, model.panels[0].adjusted.value());
    }
}

test "a move to the other deck is to the first part of its panel while that is whole, from a block and from a panel's edge, and to its block while it is not" {
    const t = 10 * stay_ns;
    const at = t + pop_ns;
    for ([_]bool{ false, true }) |from_panel| {
        for ([_]bool{ false, true }) |to_panel| {
            var model: Model = .{};
            if (from_panel) adjusted(TestScene, &model, 0, .from(t));
            if (to_panel) adjusted(TestScene, &model, 1, .from(t));
            // the lock is at its panel's edge towards the other deck
            model.focus = .{ .on = if (from_panel) partOf(0, .lock) else .{ .kind = .opener }, .marked = true };
            roll(&model, at, stride, 0);
            try testing.expectEqual(@as(?Target, if (to_panel) partOf(1, targets.touched[0]) else .{ .kind = .opener, .deck = 1 }), marked(&model, at));
        }
    }
}

test "every input that is not a motion or a tick ends what a roll had begun" {
    const t = 10 * stay_ns;
    for ([_]Input{
        .happened(.from(t), .wheel, .{ .notches = 0 }),
        button(t, .middle, true),
        button(t, .primary, false),
        .happened(.from(t), .device, .{ .kind = .pointer, .present = true }),
        .happened(.from(t), .action, .{ .action = .next, .value = 0 }),
        touch(t, .move, rowAt(3)),
    }) |between| {
        var model = menu(&.{6});
        roll(&model, t, 0, stride);
        roll(&model, t, 0, stride - 1);
        given(&model, &between);
        roll(&model, t, 0, 1);
        // the touch took the mark away, and a count alone does not bring it back
        try testing.expectEqual(if (between.what == .touch) null else @as(?Target, rowAt(0)), marked(&model, t));
        try testing.expectEqual(rowAt(0), model.focus.on);
    }
}

test "a pointing device gone lets go the button held, and that is no click" {
    var model = menu(&.{ 3, 3 });
    click(&model, 1);
    given(&model, &button(2, .secondary, true));
    given(&model, &.happened(.from(2), .device, .{ .kind = .pointer, .present = false }));
    // a device that comes back rolls the selection, not a section
    given(&model, &.happened(.from(3), .device, .{ .kind = .pointer, .present = true }));
    roll(&model, 3, stride, 0);
    roll(&model, 3, 0, stride);
    try testing.expectEqual(@as(?Target, rowAt(1)), marked(&model, 3));
    given(&model, &button(3, .secondary, false));
    try testing.expectEqual(@as(u8, 1), model.tab);
}

test "a wheel's notches are a control's turn" {
    var turned = menu(&.{30});
    var wheeled = turned;
    for ([_]i16{ 2, 3, 40, -4, 0 }) |by| {
        acted(&turned, .next, by);
        given(&wheeled, &.happened(.from(1), .wheel, .{ .notches = by }));
        try testing.expectEqual(turned, wheeled);
    }
    try testing.expectEqual(@as(?Target, rowAt(targets.rows_fit - 5)), marked(&wheeled, 1));
    // more than a control's turn can say
    given(&wheeled, &.happened(.from(1), .wheel, .{ .notches = std.math.minInt(i32) }));
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&wheeled, 1));
    given(&wheeled, &.happened(.from(1), .wheel, .{ .notches = std.math.maxInt(i32) }));
    try testing.expectEqual(@as(u8, 30 - targets.rows_fit), wheeled.scroll);
}

test "with the decks alone a turn and a wheel's notches leave the selection, its mark and a panel's time as they are; on a pairing code they show CANCEL's mark" {
    const t = 10 * stay_ns;
    const w = t + pop_ns;
    for ([_]bool{ false, true }) |panel| {
        for ([_]bool{ false, true }) |mark| {
            var model: Model = .{};
            if (panel) adjusted(TestScene, &model, 0, .from(t));
            if (mark) _ = ask(&model, w, .object_next, 1);
            const before = model;
            for ([_]i16{ 1, -1, 40 }) |by| {
                _ = ask(&model, w, .next, by);
                given(&model, &.happened(.from(w), .wheel, .{ .notches = by }));
            }
            try testing.expectEqual(before, model);
        }
    }
    var code: Model = .{};
    paired(&code, .{ .standing = true });
    acted(&code, .next, 1);
    try testing.expectEqual(targets.PairingPart.cancel, @as(targets.PairingPart, @fromBackingInt(marked(&code, 1).?.index)));
}

test "a view put up has the selection at its first place" {
    var model = menu(&.{6});
    acted(&model, .next, 1);
    acted(&model, .next, 3);
    try testing.expectEqual(@as(?Target, rowAt(3)), marked(&model, 1));
    acted(&model, .menu, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, 1));
    acted(&model, .menu, 1);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
}

/// A key pressed, with these modifiers.
const guard_ns = Question.guard_ns;

/// A question that came at a time and whose act can be done.
fn askingOf(number: u32, at: u64) Asking {
    return .{ .number = number, .came_at = .from(at), .can = true };
}

fn answered(number: u32, yes: bool) Effect {
    return .asked(.answered, .{ .generation = number, .row = @intFromBool(yes) });
}

fn buttonOf(part: targets.QuestionPart) Target {
    return .{ .kind = .question, .index = @backingInt(part) };
}

test "a question's two buttons: two pushes at once are a CANCEL, and a yes by the selection is a turn or a way and a push, held at the two or round them" {
    const t = 10 * stay_ns;
    var model = menu(&.{3});
    acted(&model, .next, 1);
    acted(&model, .next, 2);
    questioned(&model, askingOf(7, t));
    try testing.expectEqual(@as(?Target, null), marked(&model, t));
    const asked = model;
    // the first push only shows the mark
    try testing.expectEqualSlices(Effect, &.{}, ask(&model, t, .activate, 1).slice());
    try testing.expectEqual(@as(?Target, buttonOf(.cancel)), marked(&model, t));
    try testing.expectEqualSlices(Effect, &.{answered(7, false)}, ask(&model, t, .activate, 1).slice());
    // gone in that step, the row beneath the selection again, its mark for the next input to show
    try testing.expectEqual(Showing.Question.none, model.question.showing(.from(t)));
    try testing.expectEqual(@as(?Target, null), marked(&model, t));
    _ = ask(&model, t, .next, 1);
    try testing.expectEqual(@as(?Target, rowAt(2)), marked(&model, t));

    const late = t + guard_ns;
    for ([_]struct { Action, i16, targets.QuestionPart }{
        .{ .next, 1, .act },               .{ .next, 5, .act },           .{ .next, -3, .cancel },
        .{ .go_right, 1, .act },           .{ .go_left, 1, .cancel },     .{ .go_left, 1, .cancel },
        .{ .object_next, 1, .act },        .{ .object_next, 1, .cancel }, .{ .object_previous, 1, .act },
        .{ .object_previous, 1, .cancel },
    }, 0..) |case, n| {
        if (n == 0) {
            model = asked;
            _ = ask(&model, late, .next, 1);
            try testing.expectEqual(@as(?Target, buttonOf(.cancel)), marked(&model, late));
        }
        _ = ask(&model, late, case[0], case[1]);
        try testing.expectEqual(@as(?Target, buttonOf(case[2])), marked(&model, late));
    }
    roll(&model, late, stride, 0);
    try testing.expectEqual(@as(?Target, buttonOf(.act)), marked(&model, late));
    given(&model, &.happened(.from(late), .wheel, .{ .notches = -1 }));
    given(&model, &.happened(.from(late), .wheel, .{ .notches = 1 }));
    try testing.expectEqualSlices(Effect, &.{answered(7, true)}, left(&model, &button(late, .primary, true)).slice());
    // answered once: neither its buttons' places nor a later word of the same number is a second
    _ = ask(&model, late, .menu, 1);
    questioned(&model, askingOf(7, t));
    for ([_]targets.QuestionPart{ .cancel, .act }) |part| given(&model, &touch(late, .press, buttonOf(part)));
}

test "the act takes a press only when it can be done and the box has been in sight for the guard with no deck's panel over it, by a finger and the selection alike; CANCEL at any time" {
    const t = 10 * stay_ns;
    const act = touch(0, .press, buttonOf(.act));
    const Case = struct { asking: Asking, panel: ?u64, at: u64, takes: bool };
    const gone = t + stay_ns + pop_ns;
    for ([_]Case{
        .{ .asking = askingOf(1, t), .panel = null, .at = t + guard_ns - 1, .takes = false },
        .{ .asking = askingOf(1, t), .panel = null, .at = t + guard_ns, .takes = true },
        // a time before it came, as another thread's may be
        .{ .asking = askingOf(1, t), .panel = null, .at = t - 1, .takes = false },
        .{ .asking = .{ .number = 1, .came_at = .from(t) }, .panel = null, .at = t + guard_ns, .takes = false },
        // a panel over it growing, whole, going, and gone for less than the guard; the whole
        // panel's place is its own, and is asked for by the selection alone
        .{ .asking = askingOf(1, t - stay_ns), .panel = t, .at = t + 1, .takes = false },
        .{ .asking = askingOf(1, t), .panel = t, .at = gone - 1, .takes = false },
        .{ .asking = askingOf(1, t), .panel = t, .at = gone + guard_ns - 1, .takes = false },
        .{ .asking = askingOf(1, t), .panel = t, .at = gone + guard_ns, .takes = true },
        // one that went before the question came
        .{ .asking = askingOf(1, gone), .panel = t, .at = gone + guard_ns, .takes = true },
    }) |case| {
        var model = browsing(folder);
        if (case.panel) |at| adjusted(TestScene, &model, 1, .from(at));
        questioned(&model, case.asking);
        const want: []const Effect = if (case.takes) &.{answered(1, true)} else &.{};
        var panels: [Model.decks]TestScene.overlay_times.Times = undefined;
        for (model.panels, &panels) |panel, *times| times.* = panel.times(TestScene);
        try testing.expectEqual(case.takes, questionTakes(TestScene, model.question, &panels, .from(case.at)));
        var by_finger = model;
        var pressed = act;
        pressed.at = .from(case.at);
        try testing.expectEqualSlices(Effect, want, left(&by_finger, &pressed).slice());
        var by_push = model;
        _ = ask(&by_push, case.at, .go_right, 1);
        _ = ask(&by_push, case.at, .go_right, 1);
        try testing.expectEqualSlices(Effect, want, ask(&by_push, case.at, .activate, 1).slice());
        try testing.expectEqualSlices(Effect, &.{answered(1, false)}, left(&model, &touch(case.at, .press, buttonOf(.cancel))).slice());
    }
}

test "an act whole panels lie over takes no push, and one that becomes possible with the mark on it takes the next" {
    const t = 10 * stay_ns;
    var model = browsing(folder);
    questioned(&model, askingOf(1, t - stay_ns));
    _ = ask(&model, t, .go_right, 1);
    _ = ask(&model, t, .go_right, 1);
    adjusted(TestScene, &model, 1, .from(t));
    const whole = t + pop_ns;
    try testing.expect(model.showing(TestScene, .from(whole)).panelOf(1));
    try testing.expectEqualSlices(Effect, &.{}, ask(&model, whole, .activate, 1).slice());
    questioned(&model, .{ .number = 1, .came_at = .from(t - stay_ns) });
    const late = t + 2 * stay_ns;
    try testing.expectEqualSlices(Effect, &.{}, ask(&model, late, .activate, 1).slice());
    questioned(&model, askingOf(1, t - stay_ns));
    try testing.expectEqualSlices(Effect, &.{answered(1, true)}, ask(&model, late, .activate, 1).slice());
}

test "while a question is asked no other action, no touch beside its box and no section moves anything, and back is its CANCEL; a deck's panel acts as ever" {
    const t = 10 * stay_ns;
    for ([_]Model{ browsing(folder), menu(&.{3}), .{} }) |view| for ([_]bool{ false, true }) |code| {
        var model = view;
        paired(&model, .{ .standing = code });
        questioned(&model, askingOf(3, t));
        const asked = model;
        for (std.enums.values(Action)) |action| {
            if (Model.ofCover(action) or ofDrive(action)) continue;
            try testing.expectEqualSlices(Effect, &.{}, ask(&model, t, action, 1).slice());
            try testing.expectEqual(asked, model);
        }
        for ([_]Target{ .{ .kind = .browser_row }, .{ .kind = .browser_button }, .{ .kind = .menu_tab, .index = 1 }, buttonOf(.box) }) |target| {
            // the box covers the rows beneath it, and a place of theirs beside it is their edge
            var beside = touch(t, .press, target);
            if (target.kind != .question) beside.of.touch.place = .{ .x = @intCast(targets.boxOf(target).x), .y = @intCast(targets.boxOf(target).y) };
            given(&model, &beside);
            try testing.expectEqual(asked, model);
        }
        // up and down show the mark on CANCEL and move nothing
        for (0..3) |n| {
            var up = model;
            switch (n) {
                0 => roll(&up, t, 0, stride),
                1 => _ = ask(&up, t, .go_up, 1),
                else => _ = ask(&up, t, .go_down, 1),
            }
            for (0..2) |_| {
                try testing.expectEqual(@as(?Target, buttonOf(.cancel)), marked(&up, t));
                _ = ask(&up, t, .go_up, 1);
                _ = ask(&up, t, .go_down, 1);
            }
            up.question.marked = false;
            up.focus.rolled = @splat(0);
            try testing.expectEqual(asked, up);
        }
        // a press of the secondary button is spent
        given(&model, &button(t, .secondary, true));
        roll(&model, t, stride, 0);
        try testing.expect(model.focus.held and model.focus.moved);
        given(&model, &button(t, .secondary, false));
        model.focus.rolled = @splat(0);
        try testing.expectEqual(asked, model);

        given(&model, &touch(t, .press, .{ .kind = .opener }));
        try testing.expect(model.showing(TestScene, .from(t + pop_ns)).panelOf(0));
        const lock = partOf(0, .lock);
        try testing.expectEqualSlices(Effect, &.{.asked(.part, .{ .row = lock.index })}, left(&model, &touch(t + pop_ns, .press, lock)).slice());
        try testing.expectEqualSlices(Effect, &.{answered(3, false)}, ask(&model, t + pop_ns, .back, 1).slice());
        // a code beneath stands still, and its box is up again
        try testing.expectEqual(code, model.showing(TestScene, .from(t + pop_ns)).pairing);
    };
}

test "a question's coming takes the mark beneath away, also where it goes before any input; and a finger takes the mark off its buttons" {
    var model = menu(&.{3});
    acted(&model, .next, 1);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    questioned(&model, askingOf(1, 1));
    var gone = model;
    questioned(&gone, .{});
    try testing.expectEqual(@as(?Target, null), marked(&gone, 1));
    acted(&model, .next, 1);
    acted(&model, .next, 1);
    try testing.expectEqual(@as(?Target, buttonOf(.act)), marked(&model, 1));
    given(&model, &touch(1, .press, buttonOf(.box)));
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
}

test "a question that ended by itself says why for its time, one answered yes too and one answered no not; meanwhile nothing reaches what is beneath, and it is never answered" {
    const t = 10 * stay_ns;
    const ended: Asking = .{ .number = 5, .came_at = .from(t), .ended_at = .from(t + 1), .ended = true };
    for ([_]Model{ browsing(folder), menu(&.{3}) }) |view| {
        var model = view;
        questioned(&model, askingOf(5, t));
        var no = model;
        try testing.expectEqualSlices(Effect, &.{answered(5, false)}, ask(&no, t, .back, 1).slice());
        questioned(&no, ended);
        try testing.expectEqual(Showing.Question.none, no.question.showing(.from(t + 1)));
        // nor is it asked again by its answer given back
        unanswered(&no, 5, .from(t + 2));
        try testing.expectEqual(Showing.Question.none, no.question.showing(.from(t + 2)));
        var yes = model;
        try testing.expectEqualSlices(Effect, &.{answered(5, true)}, left(&yes, &touch(t + guard_ns, .press, buttonOf(.act))).slice());
        questioned(&yes, ended);
        try testing.expectEqual(Showing.Question.ended, yes.question.showing(.from(t + 1)));

        // answered, and the mark moved beneath before the end is said: once that has gone a push
        // finds no mark and presses nothing. The same where the answer is given back and the
        // question then goes, with no input between
        for ([_]bool{ false, true }) |back| {
            var moved = view;
            questioned(&moved, askingOf(5, t));
            _ = left(&moved, &touch(t + guard_ns, .press, buttonOf(.act)));
            _ = ask(&moved, t + guard_ns, .next, 1);
            try testing.expect(marked(&moved, t + guard_ns) != null);
            if (back) {
                unanswered(&moved, 5, .from(t + guard_ns));
                questioned(&moved, .{});
            } else questioned(&moved, ended);
            const after = t + guard_ns + Question.said_ns;
            try testing.expectEqual(@as(?Target, null), marked(&moved, after));
            // but for the browser's chosen row, whose own bar always shows
            if (moved.over != .browser) try testing.expectEqualSlices(Effect, &.{}, ask(&moved, after, .activate, 1).slice());
        }

        questioned(&model, ended);
        const says = model;
        for (std.enums.values(Action)) |action| {
            if (ofDrive(action)) continue;
            try testing.expectEqualSlices(Effect, &.{}, ask(&model, t + guard_ns, action, 1).slice());
            try testing.expectEqual(says, model);
        }
        for (std.enums.values(targets.QuestionPart)) |part| given(&model, &touch(t + guard_ns, .press, buttonOf(part)));
        given(&model, &button(t + guard_ns, .primary, true));
        given(&model, &.happened(.from(t + guard_ns), .wheel, .{ .notches = 1 }));
        try testing.expectEqual(says, model);
        try testing.expectEqual(@as(?Target, null), marked(&model, t + guard_ns));
        const gone = t + 1 + Question.said_ns;
        try testing.expectEqual(Showing.Question.ended, model.question.showing(.from(gone - 1)));
        try testing.expectEqual(Showing.Question.none, model.question.showing(.from(gone)));
        // an end no answer can follow
        unanswered(&model, 5, .from(t + 2));
        try testing.expectEqual(says, model);
    }
}

test "a question takes the place of the one before, and goes when its asker says none; an answer not carried puts up its own alone, its guard anew" {
    const t = 10 * stay_ns;
    var model = menu(&.{3});
    questioned(&model, askingOf(1, t));
    _ = ask(&model, t, .go_right, 1);
    _ = ask(&model, t, .go_right, 1);
    questioned(&model, askingOf(2, t + guard_ns));
    try testing.expectEqual(@as(?Target, null), marked(&model, t + guard_ns));
    given(&model, &touch(t + guard_ns, .press, buttonOf(.act)));
    const late = t + 2 * guard_ns;
    try testing.expectEqualSlices(Effect, &.{answered(2, true)}, left(&model, &touch(late, .press, buttonOf(.act))).slice());
    const gone = model;
    unanswered(&model, 1, .from(late));
    try testing.expectEqual(gone, model);
    unanswered(&model, 2, .from(late));
    try testing.expectEqual(Showing.Question.stands, model.question.showing(.from(late)));
    given(&model, &touch(late + guard_ns - 1, .press, buttonOf(.act)));
    // standing, it has no answer to give back
    const again = model;
    unanswered(&model, 2, .from(late + 1));
    try testing.expectEqual(again, model);
    questioned(&model, .{});
    try testing.expectEqual(Showing.Question.none, model.question.showing(.from(late)));
    // the same one said again has gone, and an answer given back after that puts up nothing
    questioned(&model, askingOf(2, t));
    unanswered(&model, 2, .from(late));
    try testing.expectEqual(Showing.Question.none, model.question.showing(.from(late)));
}

fn progressOn(part: targets.ProgressPart) Target {
    return .{ .kind = .progress, .index = @backingInt(part) };
}

/// Each input but a press of the button under a progress, and what it leaves: nothing.
fn expectNothing(model: Model, at: u64) !void {
    for (std.enums.values(Action)) |action| {
        if (action == .activate or action == .back or ofDrive(action)) continue;
        var now = model;
        try testing.expectEqualSlices(Effect, &.{}, ask(&now, at, action, 1).slice());
        // but for the mark a move shows on a button
        now.progress_marked = model.progress_marked;
        try testing.expectEqual(model, now);
    }
    var now = model;
    given(&now, &button(at, .secondary, true));
    roll(&now, at, 2 * stride, 0);
    given(&now, &button(at, .secondary, false));
    now.focus.rolled = @splat(0);
    now.progress_marked = model.progress_marked;
    try testing.expectEqual(model, now);
    for ([_]Target{ .{ .kind = .menu_tab, .index = 2 }, .{ .kind = .menu_row, .index = 2 }, .{ .kind = .opener }, buttonOf(.cancel), buttonOf(.act) }) |target| {
        given(&now, &touch(at, .press, target));
        try testing.expectEqual(model, now);
    }
}

test "under a progress nothing acts but its button, which a first push only marks: none at work or stopping, STOP while it may be stopped, and once it has ended the way out, which back is too; and not before the guard of its last change is over" {
    var beneath: Model = .alone;
    @memcpy(beneath.tab_rows[0..2], &[_]u8{ 3, 20 });
    acted(&beneath, .section_next, 1);
    acted(&beneath, .section_next, 1);
    acted(&beneath, .next, 18);
    const was = beneath;
    for ([_]struct { Showing.Progress, ?targets.ProgressPart, ?Effect }{
        .{ .runs, null, null },
        .{ .stoppable, .stop, .asked(.stop, .{}) },
        .{ .stopping, null, null },
        .{ .ended, .leave, .asked(.read, .{}) },
    }) |case| {
        const model = &beneath;
        const came = 5 * guard_ns;
        progressed(model, .none, .from(came));
        progressed(model, case[0], .from(came));
        // a press meant for what was there before is nothing of the button's, and nor is back
        {
            var early = model.*;
            const at = came + guard_ns - 1;
            for (std.enums.values(targets.ProgressPart)) |part| try testing.expectEqualSlices(Effect, &.{}, left(&early, &touch(at, .press, progressOn(part))).slice());
            for ([_]Action{ .activate, .activate, .back }) |action| try testing.expectEqualSlices(Effect, &.{}, ask(&early, at, action, 1).slice());
        }
        const t = came + guard_ns;
        try testing.expectEqual(@as(?Target, null), marked(model, t));
        try expectNothing(model.*, t);
        const pressed: []const Effect = if (case[2]) |effect| &.{effect} else &.{};
        for (std.enums.values(targets.ProgressPart)) |part| {
            const now = left(model, &touch(t, .press, progressOn(part)));
            try testing.expectEqualSlices(Effect, if (case[1] == part) pressed else &.{}, now.slice());
            given(model, &touch(t, .move, progressOn(part)));
        }
        try testing.expectEqualSlices(Effect, &.{}, ask(model, t, .activate, 1).slice());
        try testing.expectEqual(if (case[1]) |part| progressOn(part) else null, marked(model, t));
        try testing.expectEqualSlices(Effect, pressed, ask(model, t, .activate, 1).slice());
        try testing.expectEqualSlices(Effect, if (case[0] == .ended) pressed else &.{}, ask(model, t, .back, 1).slice());
        // a turn and a finger: the mark shown, and taken away
        given(model, &touch(t, .press, .{ .kind = .menu_tab }));
        try testing.expectEqual(@as(?Target, null), marked(model, t));
        given(model, &.happened(.from(t), .wheel, .{ .notches = 1 }));
        try testing.expectEqual(if (case[1]) |part| progressOn(part) else null, marked(model, t));
        // the same one said again is no change
        const same = model.*;
        progressed(model, case[0], .from(t + 1));
        try testing.expectEqual(same, model.*);
    }
    // the guard is from the last change, not from when the progress came
    {
        var twice = was;
        const t = 9 * guard_ns;
        progressed(&twice, .runs, .from(t));
        progressed(&twice, .stoppable, .from(t + 2 * guard_ns));
        for ([_]struct { u64, bool }{ .{ t + 3 * guard_ns - 1, false }, .{ t + 3 * guard_ns, true } }) |case| {
            try testing.expectEqual(case[1], progressTakes(twice.progress_at, .from(case[0])));
            const want: []const Effect = if (case[1]) &.{.asked(.stop, .{})} else &.{};
            try testing.expectEqualSlices(Effect, want, left(&twice, &touch(case[0], .press, progressOn(.stop))).slice());
        }
    }
    // a press of the secondary button that began under it is no click when it has gone
    given(&beneath, &button(7, .secondary, true));
    // gone: the menu at the tab and the row it was on, no mark until the next input
    progressed(&beneath, .none, .from(7));
    given(&beneath, &button(7, .secondary, false));
    try testing.expectEqual(@as(?Target, null), marked(&beneath, 7));
    try testing.expectEqual(.{ was.over, was.tab, was.scroll, was.focus.on }, .{ beneath.over, beneath.tab, beneath.scroll, beneath.focus.on });
}

test "whatever is beneath a progress is not reached: the decks, the menu, the browser and a code that stands" {
    for ([_]Model{ .{}, menu(&.{20}), browsing(folder) }) |view| for ([_]bool{ false, true }) |code| {
        var model = view;
        paired(&model, .{ .standing = code });
        for (std.enums.values(Showing.Progress)) |progress| {
            if (progress == .none) continue;
            progressed(&model, progress, .from(5));
            try expectNothing(model, 5);
        }
    };
}

test "a progress takes the place of a question at once, with no answer and no word of it after; one that comes under it is asked when it has gone, its guard from then" {
    const t = 10 * stay_ns;
    const ended: Asking = .{ .number = 1, .came_at = .from(t), .ended_at = .from(t), .ended = true };
    for ([_]?Action{ null, .activate }) |answer_first| {
        var model: Model = .alone;
        model.tab_rows[0] = 3;
        questioned(&model, askingOf(1, t));
        if (answer_first) |_| try testing.expectEqualSlices(Effect, &.{answered(1, true)}, left(&model, &touch(t + guard_ns, .press, buttonOf(.act))).slice());
        progressed(&model, .runs, .from(t + guard_ns));
        try expectNothing(model, t + guard_ns);
        questioned(&model, ended);
        // one progress after another: the menu is not there between
        progressed(&model, .stoppable, .from(t + guard_ns));
        try expectNothing(model, t + guard_ns);
        var alone = model;
        progressed(&alone, .none, .from(t + guard_ns));
        try testing.expectEqual(Showing.Question.none, alone.question.showing(.from(t + guard_ns)));

        questioned(&model, askingOf(2, t));
        try expectNothing(model, t + guard_ns);
        const gone = t + 5 * guard_ns;
        progressed(&model, .none, .from(gone));
        given(&model, &touch(gone + guard_ns - 1, .press, buttonOf(.act)));
        try testing.expectEqualSlices(Effect, &.{answered(2, true)}, left(&model, &touch(gone + guard_ns, .press, buttonOf(.act))).slice());
    }
}

test "with no decks the menu is always up: back, its own control and home leave it, no view is beside it, and nothing finds a deck" {
    var model: Model = .alone;
    @memcpy(model.tab_rows[0..2], &[_]u8{ 3, 20 });
    acted(&model, .next, 1);
    acted(&model, .next, 1);
    try testing.expectEqual(@as(?Target, rowAt(1)), marked(&model, 1));
    const was = model;
    for ([_]Action{ .back, .menu, .home, .browser, .load_first, .load_second, .view_next, .view_previous, .source_first, .source_second }) |action| {
        acted(&model, action, 1);
        try testing.expectEqual(was, model);
    }
    for (0..Model.decks) |deck| given(&model, &touch(1, .press, .{ .kind = .opener, .deck = @intCast(deck) }));
    for (model.panels) |panel| try testing.expectEqual(Panel{}, panel);
    // a browser a row put up goes back to the menu by any of the ways out of it
    // or by its CLOSE, also where it was put up again while it was up
    for (1..3) |times| {
        for ([_]Action{ .back, .menu, .home }) |action| {
            model = was;
            for (0..times) |_| browsed(&model);
            try testing.expectEqual(Showing.Over.browser, model.over);
            acted(&model, action, 1);
            try testing.expectEqual(Showing.Over.menu, model.over);
        }
        model = was;
        for (0..times) |_| browsed(&model);
        given(&model, &touch(1, .press, .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.close) }));
        try testing.expectEqual(Showing.Over.menu, model.over);
        try testing.expectEqual(was.tab, model.tab);
    }
}

fn key(which: keys.Key, with: keys.With) Input {
    return .happened(.from(1), .key, .{ .key = which, .with = with });
}

test "each key is what its control is, the same model and the same effects; its going up is nothing but the end of a hold, as its control's is, and its repeats are the press again for a move and nothing for the rest; no other key asks anything" {
    const rows = [_]struct { keys.Key, keys.With, Action, enum { repeats, once } }{
        .{ .tab, .{ .control = true }, .view_next, .once },
        .{ .tab, .{ .control = true, .shift = true }, .view_previous, .once },
        .{ .page_down, .{ .control = true }, .section_next, .once },
        .{ .page_up, .{ .control = true }, .section_previous, .once },
        .{ .tab, .{}, .object_next, .repeats },
        .{ .tab, .{ .shift = true }, .object_previous, .repeats },
        .{ .up, .{}, .go_up, .repeats },
        .{ .down, .{}, .go_down, .repeats },
        .{ .left, .{}, .go_left, .repeats },
        .{ .right, .{}, .go_right, .repeats },
        .{ .enter, .{}, .activate, .once },
        .{ .space, .{}, .activate, .once },
        .{ .escape, .{}, .back, .once },
        .{ .escape, .{ .shift = true }, .home, .once },
        .{ .home, .{}, .home, .once },
        .{ .page_up, .{}, .page_previous, .repeats },
        .{ .page_down, .{}, .page_next, .repeats },
        .{ .f1, .{}, .menu, .once },
        .{ .f2, .{}, .browser, .once },
        .{ .f5, .{}, .load_first, .once },
        .{ .f6, .{}, .load_second, .once },
    };
    // every key with every set of modifiers: as many ask something as there are rows
    var asking: usize = 0;
    for (std.enums.values(keys.Key)) |which| {
        for (0..16) |bits| {
            const with: keys.With = .{ .shift = bits & 1 != 0, .control = bits & 2 != 0, .alt = bits & 4 != 0, .super = bits & 8 != 0 };
            asking += @intFromBool(keys.asked(which, with) != null);
        }
    }
    try testing.expectEqual(rows.len, asking);
    for (rows) |row| {
        const which, const with, const action, const held = row;
        try testing.expectEqual(Input.Asked{ .action = action }, keys.asked(which, with).?);
        for ([_]Model{ .{}, menu(&.{ 3, 0, 2 }), browsing(folder), browsing(sources) }) |start| {
            var typed = start;
            typed.focus.marked = true;
            var controlled = typed;
            var pressed = key(which, with);
            for ([_]bool{ false, true }) |again| {
                pressed.of.key.repeat = again;
                const by_key = left(&typed, &pressed);
                if (again and held == .once) {
                    try testing.expectEqual(@as(usize, 0), by_key.count);
                } else {
                    const by_control = ask(&controlled, 1, action, 1);
                    try testing.expectEqualSlices(Effect, by_control.slice(), by_key.slice());
                }
                // but for a mark that had nowhere to show, which any input ends
                controlled.settle(TestScene, .from(1));
                typed.settle(TestScene, .from(1));
                try testing.expectEqual(controlled, typed);
            }
            pressed.of.key = .{ .key = which, .with = with, .down = false };
            given(&typed, &pressed);
            if (action.holds()) try testing.expectEqual(0, ask(&controlled, 1, action, 0).count);
            try testing.expectEqual(controlled, typed);
        }
    }
}

test "each way asked is one place that way, and each section the one on that side" {
    var model = menu(&.{ 3, 2, 4 });
    acted(&model, .go_down, 1);
    for ([_]struct { Action, u8, u8 }{
        .{ .go_down, 0, 1 },
        .{ .go_down, 0, 2 },
        .{ .go_up, 0, 1 },
        .{ .section_next, 1, 0 },
        .{ .section_next, 2, 0 },
        .{ .section_previous, 1, 0 },
    }) |one| {
        acted(&model, one[0], 1);
        try testing.expectEqual(one[1], model.tab);
        try testing.expectEqual(@as(?Target, rowAt(one[2])), marked(&model, 1));
    }
    var decks: Model = .{};
    acted(&decks, .go_right, 1);
    for ([_]struct { Action, u8 }{ .{ .go_right, 1 }, .{ .go_left, 0 } }) |one| {
        acted(&decks, one[0], 1);
        try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = one[1] }), marked(&decks, 1));
    }
}

test "object by object through the menu: each row of a tab, then the next tab's first, a tab with no rows one step, round to the first; and back, onto each tab's last" {
    var model = menu(&.{ 2, 0, 1 });
    acted(&model, .object_next, 1);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    const tabs = TestScene.layout.menu_tabs;
    acted(&model, .object_next, 1);
    try testing.expectEqual(@as(?Target, rowAt(1)), marked(&model, 1));
    acted(&model, .object_next, 1);
    try testing.expectEqual(@as(u8, 1), model.tab);
    try testing.expectEqual(@as(?Target, null), marked(&model, 1));
    acted(&model, .object_next, 1);
    try testing.expectEqual(@as(u8, 2), model.tab);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    for (0..tabs - 2) |_| acted(&model, .object_next, 1);
    try testing.expectEqual(@as(u8, 0), model.tab);
    try testing.expectEqual(@as(?Target, rowAt(0)), marked(&model, 1));
    for (0..tabs - 2) |_| acted(&model, .object_previous, 1);
    try testing.expectEqual(@as(u8, 2), model.tab);
    acted(&model, .object_previous, 1);
    acted(&model, .object_previous, 1);
    try testing.expectEqual(@as(u8, 0), model.tab);
    try testing.expectEqual(@as(?Target, rowAt(1)), marked(&model, 1));
}

test "object by object through the browser: its buttons, its rows and each one's right end where it ejects, round; and back the same way" {
    var model = browsing(sources);
    const last = std.enums.values(targets.BrowserPart).len - 1;
    var seen: [last + 1 + 4]Target = undefined;
    for (0..last + 1) |i| seen[i] = .{ .kind = .browser_button, .index = @intCast(i) };
    seen[last + 1 ..][0..4].* = .{ .{ .kind = .browser_row, .index = 0 }, .{ .kind = .browser_row, .index = 1 }, .{ .kind = .browser_row_end, .index = 1 }, .{ .kind = .browser_row, .index = 2 } };
    // from the first row, which is where the browser has the selection
    for (0..2 * seen.len) |i| {
        acted(&model, .object_next, 1);
        try testing.expectEqual(@as(?Target, seen[(last + 2 + i) % seen.len]), marked(&model, 1));
    }
    for (0..2 * seen.len) |i| {
        acted(&model, .object_previous, 1);
        try testing.expectEqual(@as(?Target, seen[(last + 2 * seen.len - i) % seen.len]), marked(&model, 1));
    }
    // a page with no row to choose has the buttons alone
    var empty = browsing(.{ .generation = 9, .ready = true, .inside = true });
    for (0..last + 2) |i| {
        acted(&empty, .object_next, 1);
        try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = @intCast(i % (last + 1)) }), marked(&empty, 1));
    }
    acted(&empty, .object_previous, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .browser_button, .index = last }), marked(&empty, 1));
}

test "object by object over the decks: a block, or a whole panel's parts, each of which keeps it up, then the other deck; and back onto a panel's last" {
    const t = 10 * stay_ns;
    var model: Model = .{};
    _ = ask(&model, t, .object_next, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, t));
    _ = ask(&model, t, .activate, 1);
    const w = t + pop_ns;
    // whole: the first only shows the mark there
    for (targets.touched, 0..) |part, i| {
        _ = ask(&model, w + i, .object_next, 1);
        try testing.expectEqual(@as(?Target, partOf(0, part)), marked(&model, w + i));
    }
    try testing.expectEqual(w + targets.touched.len - 1, model.panels[0].adjusted.value());
    _ = ask(&model, w + 20, .object_next, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 1 }), marked(&model, w + 20));
    _ = ask(&model, w + 21, .object_previous, 1);
    try testing.expectEqual(@as(?Target, partOf(0, targets.touched[targets.touched.len - 1])), marked(&model, w + 21));
}

test "object by object with both panels whole: every part of each, round to the first, and back the same way" {
    const t = 10 * stay_ns;
    const parts = targets.touched;
    var model: Model = .{};
    for (0..Model.decks) |deck| adjusted(TestScene, &model, @intCast(deck), .from(t));
    const w = t + pop_ns;
    _ = ask(&model, w, .object_next, 1);
    for (1..2 * parts.len + 1) |n| {
        _ = ask(&model, w, .object_next, 1);
        const at = n % (2 * parts.len);
        try testing.expectEqual(@as(?Target, partOf(@intCast(at / parts.len), parts[at % parts.len])), marked(&model, w));
    }
    for (1..2 * parts.len + 1) |n| {
        _ = ask(&model, w, .object_previous, 1);
        const at = 2 * parts.len - n;
        try testing.expectEqual(@as(?Target, partOf(@intCast(at / parts.len), parts[at % parts.len])), marked(&model, w));
    }
}

test "under the pairing box a walk by objects shows CANCEL's mark and moves nothing" {
    var model = menu(&.{3});
    acted(&model, .object_next, 1);
    acted(&model, .object_next, 1);
    paired(&model, .{ .standing = true });
    for (0..3) |_| acted(&model, .object_next, 1);
    try testing.expectEqual(targets.PairingPart.cancel, @as(targets.PairingPart, @fromBackingInt(marked(&model, 1).?.index)));
    paired(&model, .{});
    try testing.expectEqual(rowAt(1), model.selected(TestScene, model.showing(TestScene, .from(1))));
}

test "home with the decks alone leaves the selection where it is, and the decks put up with the first one's panel whole have it on that panel's first part, its mark kept" {
    var model: Model = .{};
    acted(&model, .object_next, 1);
    acted(&model, .object_next, 1);
    const before = model;
    acted(&model, .home, 1);
    try testing.expectEqual(before, model);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 1 }), marked(&model, 1));

    const t = 10 * stay_ns;
    const w = t + pop_ns;
    adjusted(TestScene, &model, 0, .from(t));
    for ([_]Action{ .home, .back, .menu, .view_previous }) |action| {
        model.tab_rows[0] = 2;
        _ = ask(&model, w, .menu, 1);
        // the first turn shows the mark on the tab's row
        _ = ask(&model, w, .next, 1);
        _ = ask(&model, w, action, 1);
        try testing.expectEqual(Showing.Over.none, model.over);
        try testing.expectEqual(@as(?Target, partOf(0, targets.touched[0])), marked(&model, w));
    }
    // the browser closed on its first page, which is what its CLOSE does
    _ = ask(&model, w, .browser, 1);
    listed(&model, sources);
    _ = ask(&model, w, .next, 1);
    _ = ask(&model, w, .back, 1);
    try testing.expectEqual(Showing.Over.none, model.over);
    try testing.expectEqual(@as(?Target, partOf(0, targets.touched[0])), marked(&model, w));
}

test "while the pairing box says why a code ended, back and a page do nothing beneath it, and a code that stands lets no page be asked" {
    const ended: Pairing = .{ .ended = true, .ended_at = .from(1) };
    for ([_]Model{ browsing(folder), browsing(sources), menu(&.{3}) }) |start| {
        var model = start;
        paired(&model, ended);
        const before = model;
        acted(&model, .back, 1);
        if (start.over == .browser) for ([_]Pairing{ ended, .{ .standing = true } }) |pairing| {
            paired(&model, pairing);
            acted(&model, .page_next, 1);
        };
        paired(&model, ended);
        try testing.expectEqual(before, model);
    }
}

test "the views are a ring, the browser, the decks and the menu, and home is the decks from any, with the mark kept" {
    var model = menu(&.{2});
    listed(&model, sources);
    model.over = .none;
    acted(&model, .object_next, 1);
    for ([_]Showing.Over{ .menu, .browser, .none, .menu }) |over| {
        acted(&model, .view_next, 1);
        try testing.expectEqual(over, model.over);
    }
    for ([_]Showing.Over{ .none, .browser, .menu }) |over| {
        acted(&model, .view_previous, 1);
        try testing.expectEqual(over, model.over);
    }
    acted(&model, .home, 1);
    try testing.expectEqual(Showing.Over.none, model.over);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, 1));
}

test "a page on and a page back: the browser's are asked of its holder, the menu's are the rows in sight, and the decks have none" {
    var model = browsing(folder);
    try testing.expectEqualSlices(Effect, &.{.asked(.next, .{ .generation = 4 })}, ask(&model, 1, .page_next, 1).slice());
    var first_page = browsing(folder);
    acted(&first_page, .page_previous, 1);
    var later = folder;
    later.before = true;
    var second_page = browsing(later);
    try testing.expectEqualSlices(Effect, &.{.asked(.previous, .{ .generation = 4 })}, ask(&second_page, 1, .page_previous, 1).slice());
    var tab = menu(&.{30});
    acted(&tab, .next, 1);
    acted(&tab, .page_next, 1);
    try testing.expectEqual(@as(u8, targets.rows_fit), tab.scroll + tab.focus.on.index);
    acted(&tab, .page_previous, 1);
    try testing.expectEqual(@as(u8, 0), tab.scroll + tab.focus.on.index);
    var alone: Model = .{};
    acted(&alone, .page_next, 1);
    try testing.expectEqual(Model{}, alone);
}

test "back is one step: a code given up, the folder above, the browser closed on its first page to where it came from, the menu closed, a panel put away; and nothing with the decks alone" {
    var model = browsing(folder);
    try testing.expectEqualSlices(Effect, &.{.asked(.up, .{ .generation = 4 })}, ask(&model, 1, .back, 1).slice());
    // asked, and not answered yet: the browser is not closed by a second
    acted(&model, .back, 1);
    try testing.expectEqual(Showing.Over.browser, model.over);
    var from_menu = menu(&.{2});
    browsed(&from_menu);
    listed(&from_menu, sources);
    acted(&from_menu, .back, 1);
    try testing.expectEqual(Showing.Over.menu, from_menu.over);
    paired(&from_menu, .{ .standing = true });
    try testing.expectEqualSlices(Effect, &.{.asked(.cancel, .{})}, ask(&from_menu, 1, .back, 1).slice());
    paired(&from_menu, .{});
    acted(&from_menu, .back, 1);
    try testing.expectEqual(Showing.Over.none, from_menu.over);
    acted(&from_menu, .back, 1);
    try testing.expectEqual(Showing.Over.none, from_menu.over);
    // a panel: put away, its deck's block marked as its part was
    const t = 10 * stay_ns;
    var decks: Model = .{};
    _ = ask(&decks, t, .activate, 1);
    _ = ask(&decks, t, .activate, 1);
    const w = t + pop_ns;
    _ = ask(&decks, w, .object_next, 1);
    try testing.expectEqual(@as(?Target, partOf(0, targets.touched[0])), marked(&decks, w));
    _ = ask(&decks, w, .back, 1);
    try testing.expect(!decks.showing(TestScene, .from(w)).panelOf(0));
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&decks, w));
    try testing.expectEqual(@as(u64, 0), decks.panels[0].times(TestScene).grown(w + pop_ns));
}

test "a deck's block pressed opens its panel; the selection is then on the panel's parts, moves by where they are and keeps the panel up, and is on the block again when the panel goes" {
    var model: Model = .{};
    const t = 10 * stay_ns;
    _ = ask(&model, t, .activate, 1);
    try testing.expectEqual(Panel{}, model.panels[0]);
    _ = ask(&model, t, .activate, 1);
    try testing.expectEqual(Panel{ .shown = .from(t), .adjusted = .from(t) }, model.panels[0]);
    // growing, the block; whole, no mark, since nobody put it on a part: the next push
    // shows it on the first a touch acts on, and neither presses it nor keeps the panel up
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, t + pop_ns - 1));
    const w = t + pop_ns;
    try testing.expectEqual(@as(?Target, null), marked(&model, w));
    // nothing touched, the block's mark shows again when the panel has gone; a control that
    // puts a view up while the panel hides it keeps no mark, as none showed
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, w + 2 * stay_ns));
    var other = model;
    other.tab_rows[0] = 2;
    _ = ask(&other, w, .menu, 1);
    try testing.expectEqual(rowAt(0), other.selected(TestScene, other.showing(TestScene, .from(w))));
    try testing.expectEqual(@as(?Target, null), marked(&other, w));
    try testing.expectEqual(@as(usize, 0), ask(&model, w, .activate, 1).count);
    try testing.expectEqual(@as(?Target, partOf(0, .lock)), marked(&model, w));
    try testing.expectEqual(t, model.panels[0].adjusted.value());
    // the lock is in the second column: down is that column's next cell
    roll(&model, w, 0, stride);
    try testing.expectEqual(@as(?Target, partOf(0, .turntable)), marked(&model, w));
    try testing.expectEqual(w, model.panels[0].adjusted.value());
    roll(&model, w + 1, -stride, 0);
    try testing.expectEqual(@as(?Target, partOf(0, .immediate)), marked(&model, w + 1));
    // up from the first column is the lock: the cell above takes no touch
    roll(&model, w + 2, 0, -stride);
    try testing.expectEqual(@as(?Target, partOf(0, .lock)), marked(&model, w + 2));
    // left of the lock, and above it, is nowhere: it stays, and the panel is kept up
    roll(&model, w + 3, -stride, 0);
    roll(&model, w + 4, 0, -stride);
    try testing.expectEqual(@as(?Target, partOf(0, .lock)), marked(&model, w + 4));
    try testing.expectEqual(w + 4, model.panels[0].adjusted.value());
    // on down its own column to the foot
    for ([_]targets.Part{ .turntable, .beat, .quarter, .one, .one }, 5..) |to, n| {
        roll(&model, w + n, 0, stride);
        try testing.expectEqual(@as(?Target, partOf(0, to)), marked(&model, w + n));
    }
    // pressed: its part, by the deck
    try testing.expectEqualSlices(Effect, &.{.asked(.part, .{ .deck = 0, .row = @backingInt(targets.Part.one) })}, ask(&model, w + 10, .activate, 1).slice());
    // past the panel's edge towards the other deck: that deck's block, where up and down are
    // nowhere and open nothing; and back is this deck's panel at its first part
    roll(&model, w + 14, stride, 0);
    roll(&model, w + 14, 0, stride);
    roll(&model, w + 14, 0, -stride);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 1 }), marked(&model, w + 14));
    try testing.expectEqual(Panel{}, model.panels[1]);
    roll(&model, w + 15, -stride, 0);
    try testing.expectEqual(@as(?Target, partOf(0, .lock)), marked(&model, w + 15));
    // the next section from a panel is the other deck
    click(&model, w + 16);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 1 }), marked(&model, w + 16));
    click(&model, w + 17);
    try testing.expectEqual(@as(?Target, partOf(0, .lock)), marked(&model, w + 17));
    // the panel gone by itself, the mark is gone with it, and the next key shows it on that
    // deck's block
    const gone = w + 14 + stay_ns + pop_ns;
    try testing.expectEqual(@as(?Target, null), marked(&model, gone));
    _ = ask(&model, gone, .object_next, 1);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&model, gone));
    // the second deck's panel: its first column's edge is towards the first deck
    var second: Model = .{};
    second.panels[1] = .{ .shown = .from(t), .adjusted = .from(t) };
    second.focus = .{ .on = partOf(1, .turntable), .marked = true };
    roll(&second, w, stride, 0);
    try testing.expectEqual(@as(?Target, partOf(1, .turntable)), marked(&second, w));
    // left of the lock is LIFT's cell, which takes no touch and is no edge: it stays
    roll(&second, w, 0, -stride);
    roll(&second, w, -3 * stride, 0);
    try testing.expectEqual(@as(?Target, partOf(1, .lock)), marked(&second, w));
    roll(&second, w, 0, stride);
    roll(&second, w, -2 * stride, 0);
    try testing.expectEqual(@as(?Target, .{ .kind = .opener, .deck = 0 }), marked(&second, w));
}

test "a part of a panel touched is where the selection is, and a roll goes on down its column" {
    const t = 10 * stay_ns;
    var model: Model = .{};
    model.panels[1] = .{ .shown = .from(t), .adjusted = .from(t) };
    const w = t + pop_ns;
    _ = left(&model, &touch(w, .press, partOf(1, .beat)));
    roll(&model, w, 0, stride);
    try testing.expectEqual(@as(?Target, partOf(1, .beat)), marked(&model, w));
    roll(&model, w, 0, stride);
    try testing.expectEqual(@as(?Target, partOf(1, .quarter)), marked(&model, w));
}

/// What time alone leaves.
fn ticked(model: *Model, at: u64) Effects {
    return left(model, &.tick(.from(at)));
}

const hold_ns = constants.ui.eject_hold_ms * std.time.ns_per_ms;

test "a source's eject kept down lets its drive go once, when its time is up and not before; let go sooner it is nothing" {
    for ([_]Action{ .eject_first, .eject_second }, 0..) |action, source| {
        var model: Model = .{};
        const before = model;
        try testing.expectEqual(0, ask(&model, 5, action, 1).count);
        try testing.expectEqual(0, ticked(&model, 5 + hold_ns - 1).count);
        const out = ticked(&model, 5 + hold_ns);
        try testing.expectEqualSlices(Effect, &.{.asked(.eject_source, .{ .row = @intCast(source) })}, out.slice());
        // kept down longer, and let go, it does no more
        try testing.expectEqual(0, ticked(&model, 5 + 3 * hold_ns).count);
        try testing.expectEqual(0, ask(&model, 6 + 3 * hold_ns, action, 0).count);
        try testing.expectEqual(before, model);

        try testing.expectEqual(0, ask(&model, 7 * hold_ns, action, 1).count);
        try testing.expectEqual(0, ask(&model, 8 * hold_ns - 1, action, 0).count);
        try testing.expectEqual(0, ticked(&model, 9 * hold_ns).count);
    }
}

test "a hold whose time was up before its control came up acts though no tick came between, and each source's is its own" {
    var model: Model = .{};
    try testing.expectEqual(0, ask(&model, 5, .eject_first, 1).count);
    try testing.expectEqual(0, ask(&model, 6, .eject_second, 1).count);
    try testing.expectEqual(0, ask(&model, 7, .eject_second, 0).count);
    const out = ask(&model, 5 + hold_ns, .eject_first, 0);
    try testing.expectEqualSlices(Effect, &.{.asked(.eject_source, .{ .row = 0 })}, out.slice());
    try testing.expectEqual(0, ticked(&model, 9 * hold_ns).count);
}

test "a source's eject let go before its time says on both decks that it is to be kept down, for a while and only while that source has a drive that it would let go; one that acted, or whose control is not known to be down, says nothing" {
    for ([_]Action{ .eject_first, .eject_second }, 0..) |action, source| {
        var model: Model = .{ .over = .browser };
        stands(&model, @intCast(source), .present);
        try testing.expectEqual(0, ask(&model, 5, action, 1).count);
        try testing.expectEqual(Said.none, said(&model, 0, .from(5)));
        try testing.expectEqual(0, ask(&model, 9, action, 0).count);
        for (0..Model.decks) |deck| {
            try testing.expectEqual(Said.keep_stop, said(&model, @intCast(deck), .from(9)));
            try testing.expectEqual(Said.keep_stop, said(&model, @intCast(deck), .from(8 + notice_ns)));
            try testing.expectEqual(Said.none, said(&model, @intCast(deck), .from(9 + notice_ns)));
        }

        // a reader whose time is before the press; and a second press inside the first one's
        // time, told for as long as the first
        try testing.expectEqual(Said.keep_stop, said(&model, 0, .from(8)));
        _ = ask(&model, notice_ns, action, 1);
        _ = ask(&model, 1 + notice_ns, action, 0);
        try testing.expectEqual(Said.keep_stop, said(&model, 0, .from(2 * notice_ns)));
        try testing.expectEqual(Said.none, said(&model, 0, .from(1 + 2 * notice_ns)));

        // kept down for its time, it has acted
        const late = 9 + 2 * notice_ns;
        _ = ask(&model, late, action, 1);
        try testing.expectEqual(1, ask(&model, late + hold_ns, action, 0).count);
        try testing.expectEqual(Said.none, said(&model, 0, .from(late + hold_ns)));

        // a control that was found down began nothing, and one not known to be down ended
        const unknown = late + 2 * hold_ns;
        _ = ask(&model, unknown, action, 0);
        try testing.expectEqual(Said.none, said(&model, 0, .from(unknown)));
        _ = ask(&model, unknown, action, 1);
        unheld(&model, action);
        _ = ask(&model, unknown + 1, action, 0);
        try testing.expectEqual(Said.none, said(&model, 0, .from(unknown + 1)));

        // one that it would not let go, whatever the other source's is
        stands(&model, @intCast(1 - source), .present);
        for ([_]Standing{ .absent, .checking, .refused, .mounting, .leaving, .ejected }) |standing| {
            stands(&model, @intCast(source), standing);
            _ = ask(&model, unknown + 2, action, 1);
            _ = ask(&model, unknown + 3, action, 0);
            try testing.expectEqual(Said.none, said(&model, 0, .from(unknown + 3)));
        }
    }
}

test "a source's eject with its drive stuck says so on both decks: as it is let go before its time, and at its time while it is kept down" {
    for ([_]Action{ .eject_first, .eject_second }, 0..) |action, source| {
        var model: Model = .{};
        stands(&model, @intCast(source), .stuck);
        _ = ask(&model, 5, action, 1);
        try testing.expectEqual(Said.none, said(&model, 0, .from(5)));
        _ = ask(&model, 9, action, 0);
        for (0..Model.decks) |deck| try testing.expectEqual(Said.stuck, said(&model, @intCast(deck), .from(8 + notice_ns)));

        const again = 9 + notice_ns;
        _ = ask(&model, again, action, 1);
        _ = ticked(&model, again + hold_ns - 1);
        try testing.expectEqual(Said.none, said(&model, 0, .from(again + hold_ns - 1)));
        _ = ticked(&model, again + hold_ns);
        for (0..Model.decks) |deck| try testing.expectEqual(Said.stuck, said(&model, @intCast(deck), .from(again + hold_ns + notice_ns - 1)));
        // let go after it, it says nothing more
        _ = ask(&model, again + hold_ns + notice_ns, action, 0);
        try testing.expectEqual(Said.none, said(&model, 0, .from(again + hold_ns + notice_ns)));
    }
}

test "a press that a deck refused says why on that deck alone, in place of what it said before, and moves nothing else, whatever is up" {
    for ([_]Model{ .{}, .{ .over = .menu }, .{ .over = .browser } }) |before| {
        for (std.enums.values(Refused)) |why| {
            var model = before;
            stands(&model, 0, .stuck);
            _ = ask(&model, 1, .eject_first, 1);
            _ = ask(&model, 2, .eject_first, 0);
            var kept = model;
            try testing.expectEqual(0, left(&model, &.happened(.from(7), .deck_refused, .{ .deck = 1, .why = why })).count);
            try testing.expectEqual(Said.stuck, said(&model, 0, .from(7)));
            try testing.expectEqual(Said{ .refused = why }, said(&model, 1, .from(6 + notice_ns)));
            try testing.expectEqual(Said.none, said(&model, 1, .from(7 + notice_ns)));
            kept.notices[1] = model.notices[1];
            try testing.expectEqualSlices(u8, std.mem.asBytes(&kept), std.mem.asBytes(&model));
        }
    }
}

test "a source's eject acts whatever is over the decks, a question's box and a progress too, and moves nothing of them" {
    var asking: Model = .{ .over = .menu };
    questioned(&asking, .{ .number = 1, .came_at = .from(1) });
    var working: Model = .{};
    progressed(&working, .runs, .from(1));
    var ended = asking;
    questioned(&ended, .{ .number = 1, .came_at = .from(1), .ended = true, .ended_at = .from(4) });
    var done = working;
    progressed(&done, .ended, .from(2));
    for ([_]Model{ .{ .over = .menu }, browsing(folder), asking, ended, working, done, .alone }) |was| {
        var model = was;
        try testing.expectEqual(0, ask(&model, 5, .eject_first, 1).count);
        try testing.expectEqual(1, ticked(&model, 5 + hold_ns).count);
        try testing.expectEqual(was, model);
    }
}

test "a hold whose control is not known to be down ends and never acts, though its time was up, and neither the mark nor a roll begun goes with it" {
    for ([_]Action{ .eject_first, .eject_second }) |action| {
        var model = menu(&.{3});
        acted(&model, .next, 1);
        roll(&model, 2, 0, stride - 1);
        const was = model;
        _ = ask(&model, 5, action, 1);
        model.focus = was.focus;
        unheld(&model, action);
        try testing.expectEqual(was, model);
        try testing.expectEqual(0, ticked(&model, 9 * hold_ns).count);
    }
}

test "a tick ends neither the selection's mark nor what a roll has begun" {
    var model = menu(&.{3});
    acted(&model, .next, 1);
    roll(&model, 2, 0, stride - 1);
    const was = model;
    try testing.expect(marked(&model, 3) != null);
    try testing.expectEqual(0, ticked(&model, 3).count);
    try testing.expectEqual(was, model);
    roll(&model, 4, 0, 1);
    try testing.expectEqual(@as(?Target, rowAt(1)), marked(&model, 4));
}

const back_hold_ns = constants.ui.back_hold_ms * std.time.ns_per_ms;

test "BACK kept down in the browser is the folder above and, its time up, the first page, once that folder's page has come; let go sooner it is the folder above alone" {
    const above: Listing = .{ .generation = 5, .count = 3, .ready = true, .inside = true, .up = true };
    var model = browsing(folder);
    try testing.expectEqualSlices(Effect, &.{.asked(.up, .{ .generation = 4, .row = 0 })}, ask(&model, 5, .back, 1).slice());
    // the folder above has not come: nothing more is asked until it has
    try testing.expectEqual(0, ticked(&model, 5 + back_hold_ns).count);
    listed(&model, above);
    try testing.expectEqualSlices(Effect, &.{.asked(.sources, .{ .generation = 5 })}, ticked(&model, 6 + back_hold_ns).slice());
    try testing.expectEqual(0, ticked(&model, 9 * back_hold_ns).count);

    model = browsing(folder);
    _ = ask(&model, 5, .back, 1);
    listed(&model, above);
    try testing.expectEqual(0, ticked(&model, 4 + back_hold_ns).count);
    try testing.expectEqual(0, ask(&model, 4 + back_hold_ns, .back, 0).count);
    try testing.expectEqual(0, ticked(&model, 9 * back_hold_ns).count);
}

test "BACK kept down does nothing more where its press closed the browser, where the folder above was the first page, and where the browser has gone or is covered by its time" {
    var model = browsing(sources);
    try testing.expectEqual(0, ask(&model, 5, .back, 1).count);
    try testing.expectEqual(Showing.Over.none, model.over);
    acted(&model, .browser, 1);
    try testing.expectEqual(0, ticked(&model, 9 * back_hold_ns).count);

    model = browsing(folder);
    _ = ask(&model, 5, .back, 1);
    listed(&model, sources);
    try testing.expectEqual(0, ticked(&model, 9 * back_hold_ns).count);

    for ([_]bool{ false, true }) |covered| {
        model = browsing(folder);
        _ = ask(&model, 5, .back, 1);
        listed(&model, folder);
        model.browser.pending = false;
        if (covered) questioned(&model, .{ .number = 1, .came_at = .from(6) }) else acted(&model, .menu, 1);
        try testing.expectEqual(0, ticked(&model, 6 + back_hold_ns).count);
        // and not later either, with the browser in sight again
        questioned(&model, .{});
        if (!covered) acted(&model, .browser, 1);
        try testing.expectEqual(0, ticked(&model, 9 * back_hold_ns).count);
    }
}

test "BACK not known to be down asks for no first page" {
    var model = browsing(folder);
    _ = ask(&model, 5, .back, 1);
    listed(&model, .{ .generation = 5, .count = 3, .ready = true, .inside = true });
    unheld(&model, .back);
    try testing.expectEqual(0, ticked(&model, 9 * back_hold_ns).count);
}

test "a keyboard's ESCAPE is kept down and let go as BACK is, whatever modifier it is let go with" {
    var model = browsing(folder);
    _ = left(&model, &.happened(.from(5), .key, .{ .key = .escape }));
    listed(&model, .{ .generation = 5, .count = 3, .ready = true, .inside = true });
    var held = model;
    try testing.expectEqualSlices(Effect, &.{.asked(.sources, .{ .generation = 5 })}, ticked(&held, 5 + back_hold_ns).slice());
    given(&model, &.happened(.from(6), .key, .{ .key = .escape, .with = .{ .shift = true }, .down = false }));
    try testing.expectEqual(0, ticked(&model, 9 * back_hold_ns).count);
}

test "a source's key puts up the browser on that source, from the decks, the menu and the browser itself, and asks nothing more while a page is awaited or a question is up" {
    for ([_]Action{ .source_first, .source_second }, 0..) |action, number| {
        const asks: Effect = .asked(.source, .{ .generation = 4, .row = @intCast(number) });
        for ([_]Showing.Over{ .none, .menu, .browser }) |over| {
            var model: Model = .{ .over = over };
            listed(&model, folder);
            try testing.expectEqualSlices(Effect, &.{asks}, ask(&model, 5, action, 1).slice());
            try testing.expectEqual(Showing.Over.browser, model.over);
            try testing.expectEqual(0, ask(&model, 6, action, 1).count);
        }
        var model: Model = .{};
        questioned(&model, .{ .number = 1, .came_at = .from(1) });
        const was = model;
        try testing.expectEqual(0, ask(&model, 5, action, 1).count);
        try testing.expectEqual(was, model);
    }
}
