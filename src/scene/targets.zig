//! Where each touch target of the screen is: each deck's brake, start and lift panel and its
//! parts, its flank block, the settings menu, the browser, the pairing box, the question's and a progress. The
//! scene draws from it and the interface's step finds what is at a place by it (`at`), so a
//! target is where it is drawn and the panel's size is worked out once (docs/spec/scene.md).
//! Pure data and arithmetic: nothing of drawing is imported; a target's name is the
//! interface's (`ui/target.zig`).
//!
//! And the settings menu's: where its tabs and rows are, and how far each tab scrolls.
//!
//! Places are in the panel's pixels from its top left, which is what the scene draws in and
//! what a touch's point is (`links.touch.Point`).
const std = @import("std");
const target = @import("../ui/target.zig");
const Target = target.Target;
const Showing = target.Showing;

pub fn Of(comptime N: type) type {
    return struct {
        const layout = N.layout;

        /// A rectangle of the screen.
        pub const Box = struct {
            x: i16,
            y: i16,
            w: u16,
            h: u16,

            /// Whether the pixel at x, y is in it.
            pub fn holds(self: Box, x: i32, y: i32) bool {
                return x >= self.x and x < @as(i32, self.x) + self.w and y >= self.y and y < @as(i32, self.y) + self.h;
            }
        };

        /// The parts of a panel. BRAKE and START side by side, and under them LIFT, which the knob
        /// sets (LIFT with JOG MODE held) and a touch does nothing to; beside LIFT the
        /// lock; the time presets two by two, BEAT in the bank's fourth place; the beat fractions two
        /// by two. The lift's row is the screen's choice of where it goes (the rule says only that
        /// the panel shows it), made because a third value does not fit beside BRAKE and START.
        pub const Part = enum { brake, start, lift, lock, immediate, turntable, power, beat, eighth, quarter, half, one };

        /// The parts a touch acts on.
        pub const touched = [_]Part{ .lock, .immediate, .turntable, .power, .beat, .eighth, .quarter, .half, .one };

        /// Where a part is on the panel: its row, and its column of two.
        fn place(part: Part) struct { row: u16, column: u16 } {
            return switch (part) {
                .brake => .{ .row = 0, .column = 0 },
                .start => .{ .row = 0, .column = 1 },
                .lift => .{ .row = 1, .column = 0 },
                .lock => .{ .row = 1, .column = 1 },
                .immediate => .{ .row = 2, .column = 0 },
                .turntable => .{ .row = 2, .column = 1 },
                .power => .{ .row = 3, .column = 0 },
                .beat => .{ .row = 3, .column = 1 },
                .eighth => .{ .row = 4, .column = 0 },
                .quarter => .{ .row = 4, .column = 1 },
                .half => .{ .row = 5, .column = 0 },
                .one => .{ .row = 5, .column = 1 },
            };
        }

        /// The panel: six rows of two cells, the space round and between them.
        const panel_rows = 6;
        const width = layout.overlay_width;
        const height = panel_rows * layout.overlay_row + (panel_rows + 1) * layout.overlay_pad;
        const cell_w = (width - 3 * layout.overlay_pad) / 2;

        comptime {
            // inside the deck's half, and above the playhead's line, which stays in sight
            std.debug.assert(width <= (layout.panel_width - 2 * layout.flank_width) / N.deck_count);
            std.debug.assert(layout.overlay_top + height <= layout.header_height + layout.playhead_row);
        }

        /// A deck's panel when whole: against the deck's outer edge, the left deck's on its left.
        pub fn panel(deck: layout.Deck) Box {
            return .{
                .x = switch (deck) {
                    .left => layout.flank_width,
                    .right => layout.panel_width - layout.flank_width - width,
                },
                .y = layout.overlay_top,
                .w = width,
                .h = height,
            };
        }

        /// A part of a deck's panel when whole.
        pub fn box(deck: layout.Deck, part: Part) Box {
            const p = panel(deck);
            const cell = place(part);
            return .{
                .x = p.x + @as(i16, @intCast(layout.overlay_pad + cell.column * (cell_w + layout.overlay_pad))),
                .y = p.y + @as(i16, @intCast(layout.overlay_pad + cell.row * (layout.overlay_row + layout.overlay_pad))),
                .w = cell_w,
                .h = layout.overlay_row,
            };
        }

        /// The part a touch at x, y on a whole panel is on, of those a touch acts on: none off them.
        fn hit(deck: layout.Deck, x: i32, y: i32) ?Part {
            for (touched) |part| {
                if (box(deck, part).holds(x, y)) return part;
            }
            return null;
        }

        /// The part one cell `way` from `from`, of those a touch acts on: null past the panel's
        /// edge. Up or down into a row whose cell of this column takes no touch is that row's
        /// other cell; with no cell that way that takes one, it is `from` itself.
        pub fn partBeside(from: Part, way: target.Way) ?Part {
            const here = place(from);
            const row = @as(i32, here.row) + @as(i32, switch (way) {
                .up => -1,
                .down => 1,
                .left, .right => 0,
            });
            const column = @as(i32, here.column) + @as(i32, switch (way) {
                .left => -1,
                .right => 1,
                .up, .down => 0,
            });
            if (row < 0 or row >= panel_rows or column < 0 or column > 1) return null;
            var other = from;
            for (touched) |part| {
                const there = place(part);
                if (there.row != row) continue;
                if (there.column == column) return part;
                if (way == .up or way == .down) other = part;
            }
            return other;
        }

        /// The block on a deck's flank, the column down its side of the main screen, that shows its
        /// brake, start and lift and opens its panel: level with the panel's top, three rows tall but
        /// for the space under the last.
        pub fn opener(deck: layout.Deck) Box {
            return .{
                .x = switch (deck) {
                    .left => layout.overlay_pad,
                    .right => layout.panel_width - layout.flank_width + layout.overlay_pad,
                },
                .y = layout.overlay_top,
                .w = layout.flank_width - 2 * layout.overlay_pad,
                .h = 3 * layout.overlay_row - layout.overlay_pad,
            };
        }

        /// The menu when open: between the side columns, under the decks' bands.
        pub const menu: Box = .{
            .x = layout.flank_width,
            .y = layout.header_height,
            .w = layout.panel_width - 2 * layout.flank_width,
            .h = layout.panel_height - layout.header_height,
        };

        /// The `i`th of `n` cells along the menu's top, the space round them: the tabs, and the
        /// browser's buttons in their place.
        fn topCell(i: u16, comptime n: u16) Box {
            const w = (menu.w - (n + 1) * layout.menu_pad) / n;
            return .{
                .x = menu.x + @as(i16, @intCast(layout.menu_pad + i * (w + layout.menu_pad))),
                .y = menu.y + layout.menu_pad,
                .w = w,
                .h = layout.menu_tab,
            };
        }

        /// The `n`th row `h` high down the menu from `top`, across it inside its space: a tab's
        /// rows, and the browser's.
        fn rowIn(top: i16, n: u16, h: u16) Box {
            return .{
                .x = menu.x + layout.menu_pad,
                .y = top + @as(i16, @intCast(n * h)),
                .w = menu.w - 2 * layout.menu_pad,
                .h = h,
            };
        }

        /// Where the rows are: under the tabs to the menu's foot, the space round them.
        const rows_top = menu.y + layout.menu_pad + layout.menu_tab + layout.menu_pad;
        const rows_h = menu.y + menu.h - layout.menu_pad - rows_top;

        /// The rows a tab shows at once.
        pub const rows_fit: u16 = rows_h / layout.menu_row;

        /// The `i`th tab's place along the menu's top, of `layout.menu_tabs`: the program
        /// names the tabs and says what each holds.
        pub fn tabBox(i: u16) Box {
            std.debug.assert(i < layout.menu_tabs);
            return topCell(i, layout.menu_tabs);
        }

        /// The tab a touch at x, y on the open menu is on, by its place: none off them.
        fn tabAt(x: i32, y: i32) ?u16 {
            for (0..layout.menu_tabs) |i| {
                if (tabBox(@intCast(i)).holds(x, y)) return @intCast(i);
            }
            return null;
        }

        /// The place of the row shown `n` rows from the top, of `rows_fit`.
        pub fn rowBox(n: u16) Box {
            std.debug.assert(n < rows_fit);
            return rowIn(rows_top, n, layout.menu_row);
        }

        /// The row shown a touch at x, y on the open menu is on, counted from the top: none off
        /// them.
        fn rowAt(x: i32, y: i32) ?u16 {
            for (0..rows_fit) |n| {
                if (rowBox(@intCast(n)).holds(x, y)) return @intCast(n);
            }
            return null;
        }

        /// The furthest a tab of `rows` rows scrolls: its rows less those that fit, and none for a
        /// tab that fits.
        pub fn scrollMost(rows: u16) u16 {
            return rows -| rows_fit;
        }

        /// The browser's choice as the scene draws it: the row chosen on a page of one
        /// generation, the first row shown, and whether a page is asked for.
        pub const Browser = struct { generation: u32 = 0, selected: u8 = 0, scroll: u8 = 0, pending: bool = false };
        /// The browser's buttons, along the menu's top where the tabs are.
        pub const BrowserPart = enum { up, open, previous, next, refresh, close };
        /// The browser's rows: under the line saying where it is, which takes a tab's row; a touch
        /// target's height each, to the menu's foot.
        pub const browser_rows_top = rows_top + layout.menu_row;
        pub const browser_rows_fit: u8 = (menu.y + menu.h - layout.menu_pad - browser_rows_top) / layout.overlay_row;

        /// A button's place.
        pub fn browserButton(part: BrowserPart) Box {
            return topCell(@backingInt(part), std.enums.values(BrowserPart).len);
        }

        /// The place of the row shown `n` rows from the top, of `browser_rows_fit`.
        pub fn browserRow(n: u8) Box {
            std.debug.assert(n < browser_rows_fit);
            return rowIn(browser_rows_top, n, layout.overlay_row);
        }

        /// A row's right end, where what it is is drawn: on the browser's first page a present
        /// stick's `EJECT`, a target of its own.
        pub fn browserRowEnd(n: u8) Box {
            const row = browserRow(n);
            return .{ .x = row.x + @as(i16, @intCast(row.w - layout.browser_row_end)), .y = row.y, .w = layout.browser_row_end, .h = row.h };
        }

        /// A touch on the browser: a toolbar button, a row's right end, or the rest of a row.
        const BrowserHit = union(enum) { button: BrowserPart, row: u8, row_end: u8 };
        fn browserHit(x: i32, y: i32) ?BrowserHit {
            for (std.enums.values(BrowserPart)) |part| if (browserButton(part).holds(x, y)) return .{ .button = part };
            for (0..browser_rows_fit) |n| {
                if (browserRowEnd(@intCast(n)).holds(x, y)) return .{ .row_end = @intCast(n) };
                if (browserRow(@intCast(n)).holds(x, y)) return .{ .row = @intCast(n) };
            }
            return null;
        }

        /// The pairing code's box, while a code stands: centred across both decks under the bands.
        pub const pairing: Box = .{
            .x = (layout.panel_width - layout.pairing_width) / 2,
            .y = layout.header_height + (layout.panel_height - layout.header_height - layout.pairing_height) / 2,
            .w = layout.pairing_width,
            .h = layout.pairing_height,
        };

        /// What a touch on the code's box acts on: its CANCEL; or the box, which takes a touch that
        /// is not on CANCEL and does nothing with it, so that it never reaches what is beneath.
        pub const PairingPart = enum(u8) { cancel, box };

        /// A part's place: CANCEL across the box's middle at its foot, the menu's space below it;
        /// the box, the whole of it.
        pub fn pairingBox(part: PairingPart) Box {
            return switch (part) {
                .box => pairing,
                .cancel => .{
                    .x = pairing.x + (pairing.w - layout.pairing_cancel_width) / 2,
                    .y = pairing.y + @as(i16, @intCast(pairing.h - layout.menu_pad - layout.menu_tab)),
                    .w = layout.pairing_cancel_width,
                    .h = layout.menu_tab,
                },
            };
        }

        /// The part of the code's box a touch at x, y is on, while the box is up (`pairingUp`): CANCEL,
        /// the rest of the box, or null off it, when the touch goes on to what is beneath.
        fn pairingHit(x: i32, y: i32) ?PairingPart {
            if (pairingBox(.cancel).holds(x, y)) return .cancel;
            if (pairing.holds(x, y)) return .box;
            return null;
        }

        /// How long the box stays saying why a code ended.
        pub const pairing_said_ns: u64 = layout.pairing_said_ns;

        /// Whether the code's box is up at `t_ns`: while a code stands, and for `pairing_said_ns`
        /// after one ended at `ended_ns` (null when none has). The scene draws it then, and a
        /// place on it is the box's then; CANCEL is live only while a code stands.
        /// An end later than `t_ns` counts as just come: the two times may be two threads'.
        pub fn pairingUp(standing: bool, ended_ns: ?u64, t_ns: u64) bool {
            if (standing) return true;
            const ended = ended_ns orelse return false;
            return t_ns -| ended < pairing_said_ns;
        }

        /// What a touch on the question's box acts on: CANCEL, the act, or the box, which takes a
        /// touch off both and does nothing with it. The box is the pairing's place and size.
        pub const QuestionPart = enum(u8) { cancel, act, box };

        /// A part's place: the two buttons side by side about the box's middle, as wide as the
        /// pairing's CANCEL and at its height.
        pub fn questionBox(part: QuestionPart) Box {
            var button = pairingBox(.cancel);
            const aside: i16 = (layout.pairing_cancel_width + layout.question_button_gap) / 2;
            switch (part) {
                .cancel => button.x -= aside,
                .act => button.x += aside,
                .box => return pairing,
            }
            return button;
        }

        /// What a place is with the question's box up: one of its buttons while it asks, the
        /// rest of the box, or nothing, as what is beside it takes no touch.
        fn questionAt(x: i32, y: i32, question: Showing.Question) Target {
            if (!pairing.holds(x, y)) return .{};
            const part: QuestionPart = for ([_]QuestionPart{ .cancel, .act }) |button| {
                if (question == .stands and questionBox(button).holds(x, y)) break button;
            } else .box;
            return .{ .kind = .question, .index = @backingInt(part) };
        }

        /// A progress's bar, whose width its lines have too: the menu's, inside its space.
        pub const progress_bar: Box = .{
            .x = menu.x + layout.menu_pad,
            .y = menu.y + layout.progress_bar_top,
            .w = menu.w - 2 * layout.menu_pad,
            .h = layout.progress_bar_height,
        };

        /// A progress's buttons, of which at most one is there: the tool stopped, and the way out.
        pub const ProgressPart = enum(u8) { stop, leave };

        /// A button's place: at the menu's foot, the way out at the near end and the stop at the
        /// far one, so that a press meant for a stop that has just gone is on nothing.
        pub fn progressBox(part: ProgressPart) Box {
            const w = layout.pairing_cancel_width;
            return .{
                .x = switch (part) {
                    .leave => menu.x + layout.menu_pad,
                    .stop => menu.x + menu.w - layout.menu_pad - w,
                },
                .y = menu.y + menu.h - layout.menu_pad - layout.menu_tab,
                .w = w,
                .h = layout.menu_tab,
            };
        }

        /// The button a progress has, if any.
        pub fn progressButton(progress: Showing.Progress) ?ProgressPart {
            return switch (progress) {
                .none, .runs, .stopping => null,
                .stoppable => .stop,
                .ended => .leave,
            };
        }

        /// Where a target is while it is shown: a row by its count from the top of those shown.
        pub fn boxOf(of: Target) Box {
            return switch (of.kind) {
                .none => unreachable,
                .opener => opener(@fromBackingInt(@intCast(of.deck))),
                .part => box(@fromBackingInt(@intCast(of.deck)), @fromBackingInt(@intCast(of.index))),
                .panel => panel(@fromBackingInt(@intCast(of.deck))),
                .pairing => pairingBox(@fromBackingInt(of.index)),
                .question => questionBox(@fromBackingInt(of.index)),
                .progress => progressBox(@fromBackingInt(of.index)),
                .browser_button => browserButton(@fromBackingInt(@intCast(of.index))),
                .browser_row => browserRow(of.index),
                .browser_row_end => browserRowEnd(of.index),
                .menu_tab => tabBox(of.index),
                .menu_row => rowBox(of.index),
            };
        }

        /// What is at a place, from what is drawn last down: a progress's button, and nothing
        /// else while it is up; where there are decks the flanks' blocks and the decks'
        /// panels, the question's box, under which nothing else is found, the pairing box, then
        /// the browser or the menu. A panel and a box take a place off their parts themselves,
        /// so it never reaches what is beneath.
        pub fn at(x: i32, y: i32, showing: Showing) Target {
            if (showing.progress != .none) {
                const part = progressButton(showing.progress) orelse return .{};
                return if (progressBox(part).holds(x, y)) .{ .kind = .progress, .index = @backingInt(part) } else .{};
            }
            if (showing.decks) for (std.enums.values(layout.Deck)) |which| {
                const deck: u8 = @backingInt(which);
                if (opener(which).holds(x, y)) return .{ .kind = .opener, .deck = deck };
                if (!showing.panelOf(deck) or !panel(which).holds(x, y)) continue;
                const part = hit(which, x, y) orelse return .{ .kind = .panel, .deck = deck };
                return .{ .kind = .part, .deck = deck, .index = @backingInt(part) };
            };
            if (showing.question != .none) return questionAt(x, y, showing.question);
            if (showing.pairing) if (pairingHit(x, y)) |part| return .{ .kind = .pairing, .index = @backingInt(part) };
            switch (showing.over) {
                .none => {},
                .browser => if (browserHit(x, y)) |found| return switch (found) {
                    .button => |button| .{ .kind = .browser_button, .index = @backingInt(button) },
                    .row => |n| .{ .kind = .browser_row, .index = n },
                    .row_end => |n| .{ .kind = .browser_row_end, .index = n },
                },
                .menu => {
                    if (tabAt(x, y)) |i| return .{ .kind = .menu_tab, .index = @intCast(i) };
                    if (rowAt(x, y)) |n| return .{ .kind = .menu_row, .index = @intCast(n) };
                },
            }
            return .{};
        }

        const testing = std.testing;

        /// The middle of a target's place `b` is that target again.
        fn expectFound(of: Target, b: Box, showing: Showing) !void {
            const found = at(@as(i32, b.x) + b.w / 2, @as(i32, b.y) + b.h / 2, showing);
            try testing.expectEqual(of, found);
        }

        test "every target is found at the middle of its own place while it is shown" {
            for (std.enums.values(layout.Deck)) |which| {
                const deck: u8 = @backingInt(which);
                const whole: Showing = .{ .panels = @as(u8, 1) << @intCast(deck) };
                try expectFound(.{ .kind = .opener, .deck = deck }, opener(which), .{});
                for (touched) |part| try expectFound(.{ .kind = .part, .deck = deck, .index = @backingInt(part) }, box(which, part), whole);
            }
            for (std.enums.values(PairingPart)) |part| try expectFound(.{ .kind = .pairing, .index = @backingInt(part) }, pairingBox(part), .{ .pairing = true });
            for (std.enums.values(QuestionPart)) |part| try expectFound(.{ .kind = .question, .index = @backingInt(part) }, questionBox(part), .{ .question = .stands });
            for (std.enums.values(BrowserPart)) |part| try expectFound(.{ .kind = .browser_button, .index = @backingInt(part) }, browserButton(part), .{ .over = .browser });
            for (0..browser_rows_fit) |n| {
                try expectFound(.{ .kind = .browser_row, .index = @intCast(n) }, browserRow(@intCast(n)), .{ .over = .browser });
                try expectFound(.{ .kind = .browser_row_end, .index = @intCast(n) }, browserRowEnd(@intCast(n)), .{ .over = .browser });
            }
            for (0..layout.menu_tabs) |i| try expectFound(.{ .kind = .menu_tab, .index = @intCast(i) }, tabBox(@intCast(i)), .{ .over = .menu });
            for (0..rows_fit) |n| try expectFound(.{ .kind = .menu_row, .index = @intCast(n) }, rowBox(@intCast(n)), .{ .over = .menu });
        }

        test "what is on top takes the place: a deck's panel over the pairing box, the box over the browser and the menu; what is not shown is not found" {
            const all: Showing = .{ .panels = 1, .pairing = true, .over = .browser };
            // under the left panel's lock, off its parts, where the panel lies over the box and the rows
            const lock = box(.left, .lock);
            const x = @as(i32, lock.x) + 1;
            const y = @as(i32, pairing.y) + 4;
            try testing.expect(panel(.left).holds(x, y) and pairing.holds(x, y));
            try testing.expectEqual(Target{ .kind = .panel }, at(x, y, all));
            try testing.expectEqual(Target{ .kind = .pairing, .index = @backingInt(PairingPart.box) }, at(x, y, .{ .pairing = true, .over = .browser }));
            try testing.expectEqual(Target.Kind.menu_row, at(x, y, .{ .over = .menu }).kind);
            try testing.expectEqual(Target{}, at(x, y, .{}));
            // off its parts a panel still takes the place
            const brake = box(.left, .brake);
            try testing.expectEqual(Target{ .kind = .panel }, at(brake.x, brake.y, .{ .panels = 1, .over = .browser }));
        }

        test "the question's box: its buttons either side of its middle; with it up nothing beside it is found but a deck's block and its panel, and ended it has no button" {
            try testing.expectEqual(pairing, questionBox(.box));
            try testing.expectEqual(Box{ .x = 220, .y = 332, .w = 160, .h = 40 }, questionBox(.cancel));
            try testing.expectEqual(Box{ .x = 420, .y = 332, .w = 160, .h = 40 }, questionBox(.act));
            const over: Showing = .{ .question = .stands, .pairing = true, .over = .browser };
            const row = browserRow(0);
            try testing.expectEqual(Target.Kind.browser_row, at(row.x, row.y, .{ .over = .browser }).kind);
            try testing.expectEqual(Target{}, at(row.x, row.y, over));
            const block = opener(.right);
            try testing.expectEqual(Target{ .kind = .opener, .deck = 1 }, at(block.x, block.y, over));
            const out: Showing = .{ .question = .stands, .panels = 1 };
            const lock = box(.left, .lock);
            try testing.expectEqual(Target{ .kind = .part, .index = @backingInt(Part.lock) }, at(lock.x, lock.y, out));
            const rest: Target = .{ .kind = .question, .index = @backingInt(QuestionPart.box) };
            for ([_]QuestionPart{ .cancel, .act }) |part| {
                const b = questionBox(part);
                try testing.expectEqual(rest, at(b.x, b.y, .{ .question = .ended }));
            }
        }

        test "under a progress nothing is found but the button it has; with no decks there is no block and no panel" {
            const under: Showing = .{ .question = .stands, .pairing = true, .over = .menu, .panels = 3 };
            for (std.enums.values(Showing.Progress)) |progress| {
                var showing = under;
                showing.progress = progress;
                if (progress == .none) continue;
                for (std.enums.values(ProgressPart)) |part| {
                    const b = progressBox(part);
                    const want: Target = if (progressButton(progress) == part) .{ .kind = .progress, .index = @backingInt(part) } else .{};
                    try testing.expectEqual(want, at(b.x, b.y, showing));
                }
                for ([_]Box{ opener(.left), panel(.right), questionBox(.act), tabBox(0), rowBox(3) }) |b| try testing.expectEqual(Target{}, at(b.x + 1, b.y + 1, showing));
            }
            const b = opener(.left);
            try testing.expectEqual(Target{}, at(b.x, b.y, .{ .over = .menu, .decks = false }));
            const row = rowBox(3);
            try testing.expectEqual(Target{ .kind = .menu_row, .index = 3 }, at(row.x, row.y, .{ .over = .menu, .decks = false, .panels = 3 }));
        }

        test "each deck's panel is against its outer edge, under its band, clear of the playhead's line" {
            try testing.expectEqual(Box{ .x = 120, .y = 60, .w = 264, .h = 296 }, panel(.left));
            try testing.expectEqual(Box{ .x = 800 - 120 - 264, .y = 60, .w = 264, .h = 296 }, panel(.right));
            try testing.expect(@as(i32, panel(.left).y) + panel(.left).h < 56 + 304);
        }

        test "a panel's six rows of two: BRAKE and START, LIFT and the lock, the presets and BEAT, the fractions; each in the panel and none overlapping" {
            try testing.expectEqual(Box{ .x = 128, .y = 68, .w = 120, .h = 40 }, box(.left, .brake));
            try testing.expectEqual(Box{ .x = 256, .y = 68, .w = 120, .h = 40 }, box(.left, .start));
            try testing.expectEqual(Box{ .x = 128, .y = 116, .w = 120, .h = 40 }, box(.left, .lift));
            try testing.expectEqual(Box{ .x = 256, .y = 116, .w = 120, .h = 40 }, box(.left, .lock));
            try testing.expectEqual(Box{ .x = 128, .y = 164, .w = 120, .h = 40 }, box(.left, .immediate));
            try testing.expectEqual(Box{ .x = 256, .y = 164, .w = 120, .h = 40 }, box(.left, .turntable));
            try testing.expectEqual(Box{ .x = 128, .y = 212, .w = 120, .h = 40 }, box(.left, .power));
            try testing.expectEqual(Box{ .x = 256, .y = 212, .w = 120, .h = 40 }, box(.left, .beat));
            try testing.expectEqual(Box{ .x = 128, .y = 260, .w = 120, .h = 40 }, box(.left, .eighth));
            try testing.expectEqual(Box{ .x = 256, .y = 260, .w = 120, .h = 40 }, box(.left, .quarter));
            try testing.expectEqual(Box{ .x = 128, .y = 308, .w = 120, .h = 40 }, box(.left, .half));
            try testing.expectEqual(Box{ .x = 256, .y = 308, .w = 120, .h = 40 }, box(.left, .one));
            for (std.enums.values(layout.Deck)) |deck| {
                const p = panel(deck);
                for (std.enums.values(Part)) |a| {
                    const b = box(deck, a);
                    try testing.expect(b.x >= p.x and b.y >= p.y);
                    try testing.expect(@as(i32, b.x) + b.w <= @as(i32, p.x) + p.w and @as(i32, b.y) + b.h <= @as(i32, p.y) + p.h);
                    for (std.enums.values(Part)) |c| {
                        if (a == c) continue;
                        const d = box(deck, c);
                        const apart = @as(i32, b.x) + b.w <= d.x or @as(i32, d.x) + d.w <= b.x or @as(i32, b.y) + b.h <= d.y or @as(i32, d.y) + d.h <= b.y;
                        try testing.expect(apart);
                    }
                }
            }
        }

        test "the right deck's parts are the left's, moved with its panel" {
            const by: i16 = panel(.right).x - panel(.left).x;
            for (std.enums.values(Part)) |part| {
                var moved = box(.left, part);
                moved.x += by;
                try testing.expectEqual(moved, box(.right, part));
            }
        }

        test "a touch is on the part it falls in, of those a touch acts on; on BRAKE, START or LIFT, the space or another deck's panel it is on none" {
            try testing.expectEqual(@as(?Part, .lock), hit(.left, 256, 116));
            try testing.expectEqual(@as(?Part, .lock), hit(.left, 256 + 119, 116 + 39));
            try testing.expectEqual(@as(?Part, .beat), hit(.left, 300, 220));
            try testing.expectEqual(@as(?Part, .eighth), hit(.left, 200, 270));
            try testing.expectEqual(@as(?Part, .one), hit(.right, 300 + 296, 320));
            try testing.expectEqual(@as(?Part, .power), hit(.right, 200 + 296, 220));
            // BRAKE, START and LIFT: the knob sets them, a touch does not
            try testing.expectEqual(@as(?Part, null), hit(.left, 200, 80));
            try testing.expectEqual(@as(?Part, null), hit(.left, 300, 80));
            try testing.expectEqual(@as(?Part, null), hit(.left, 200, 130));
            // the space between two cells, past the lock's edge
            try testing.expectEqual(@as(?Part, null), hit(.left, 252, 230));
            try testing.expectEqual(@as(?Part, null), hit(.left, 256 + 120, 130));
            // the left deck's lock is not the right deck's
            try testing.expectEqual(@as(?Part, null), hit(.right, 300, 130));
        }

        test "each deck's flank block is in its column, level with its panel, beside the edge the panel pops from" {
            try testing.expectEqual(Box{ .x = 8, .y = 60, .w = 104, .h = 112 }, opener(.left));
            try testing.expectEqual(Box{ .x = 688, .y = 60, .w = 104, .h = 112 }, opener(.right));
            try testing.expect(@as(i32, opener(.left).x) + opener(.left).w < panel(.left).x);
            try testing.expect(opener(.right).x > @as(i32, panel(.right).x) + panel(.right).w);
        }

        test "the menu is between the side columns under the bands; its tabs along its top, none overlapping" {
            try testing.expectEqual(Box{ .x = 120, .y = 56, .w = 560, .h = 424 }, menu);
            try testing.expectEqual(Box{ .x = 128, .y = 64, .w = 102, .h = 40 }, tabBox(0));
            try testing.expectEqual(Box{ .x = 568, .y = 64, .w = 102, .h = 40 }, tabBox(layout.menu_tabs - 1));
            try testing.expect(@as(i32, tabBox(layout.menu_tabs - 1).x) + tabBox(layout.menu_tabs - 1).w <= @as(i32, menu.x) + menu.w);
            try testing.expectEqual(@as(?u16, 1), tabAt(300, 80));
            try testing.expectEqual(@as(?u16, null), tabAt(234, 80));
            try testing.expectEqual(@as(?u16, null), tabAt(60, 80));
        }

        test "the rows under the tabs, fifteen at once; a touch on the row it falls in; a tab scrolls by its rows beyond them" {
            try testing.expectEqual(@as(u16, 15), rows_fit);
            try testing.expectEqual(Box{ .x = 128, .y = 112, .w = 544, .h = 24 }, rowBox(0));
            try testing.expectEqual(Box{ .x = 128, .y = 112 + 14 * 24, .w = 544, .h = 24 }, rowBox(14));
            // the last row ends inside the menu, the space at its foot
            try testing.expect(@as(i32, rowBox(rows_fit - 1).y) + layout.menu_row <= @as(i32, menu.y) + menu.h - layout.menu_pad);
            try testing.expectEqual(@as(?u16, 0), rowAt(128, 112));
            try testing.expectEqual(@as(?u16, 14), rowAt(671, 112 + 15 * 24 - 1));
            try testing.expectEqual(@as(?u16, null), rowAt(128, 111));
            try testing.expectEqual(@as(u16, 4), scrollMost(19));
            try testing.expectEqual(@as(u16, 0), scrollMost(7));
        }

        test "the code's box is centred across both decks under the bands, its CANCEL at its foot" {
            try testing.expectEqual(Box{ .x = 160, .y = 156, .w = 480, .h = 224 }, pairing);
            try testing.expectEqual(Box{ .x = 320, .y = 156 + 224 - 8 - 40, .w = 160, .h = 40 }, pairingBox(.cancel));
            try testing.expectEqual(@as(?PairingPart, .cancel), pairingHit(320, 332));
            try testing.expectEqual(@as(?PairingPart, .cancel), pairingHit(479, 371));
            // the rest of the box takes the touch and does nothing; off it, nothing of the box
            try testing.expectEqual(@as(?PairingPart, .box), pairingHit(319, 340));
            try testing.expectEqual(@as(?PairingPart, .box), pairingHit(400, 200));
            try testing.expectEqual(@as(?PairingPart, .box), pairingHit(160, 156));
            try testing.expectEqual(@as(?PairingPart, null), pairingHit(159, 200));
            try testing.expectEqual(@as(?PairingPart, null), pairingHit(400, 380));
        }

        test "the box is up while a code stands, and for a few seconds after one ends, saying why" {
            const t = @import("testing.zig").t0;
            try testing.expect(pairingUp(true, null, t));
            try testing.expect(!pairingUp(false, null, t));
            try testing.expect(pairingUp(false, t, t));
            try testing.expect(pairingUp(false, t, t - 1));
            try testing.expect(pairingUp(false, t, t + pairing_said_ns - 1));
            try testing.expect(!pairingUp(false, t, t + pairing_said_ns));
            // a new code stands whatever ended before it
            try testing.expect(pairingUp(true, t - 60 * std.time.ns_per_s, t));
        }
    };
}
