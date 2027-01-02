//! The whole screen: the decks' view, the settings menu over it while it is open, the pairing
//! code's box over that while it is up, and each deck's brake and start overlay over those;
//! and the selection's mark over what it is on.
//! The frame's list is made to hold all of them at their largest. And the frame's place in time: when
//! it is lit, and which of the panel's refreshes it is, which the screen's one blink counts.
const std = @import("std");
const draw = @import("../root.zig").draw;

pub fn Of(comptime N: type) type {
    return struct {
        const layout = N.layout;
        const decks = N.decks;
        const overlay = N.overlay;
        const menu = N.menu;
        const browser = N.browser;
        const pairing = N.pairing;
        const cell = N.cell;
        const targets = N.targets;
        const Target = @import("../ui/target.zig").Target;
        const palette = N.palette;

        pub const List = draw.List(.{
            .commands = decks.worst.commands + @max(menu.worst.commands, browser.worst.commands) + pairing.worst.commands + overlay.worst.commands + cell.focus_commands,
            .glyphs = decks.worst.glyphs + @max(menu.worst.glyphs, browser.worst.glyphs) + pairing.worst.glyphs + overlay.worst.glyphs,
        });

        /// A frame's place in time.
        pub const Frame = struct {
            /// When the frame is lit, on the monotonic clock.
            lit_ns: u64,
            /// Which of the panel's refreshes it is lit on (`refreshOf`).
            refresh: u64,

            /// Whether the screen's blink is on in this frame: on for `layout.blink_frames`
            /// refreshes, off for as many. Everything that blinks asks this, so all of it turns on
            /// and off on the same refresh.
            pub fn blinkOn(self: Frame) bool {
                return self.refresh / layout.blink_frames % 2 == 0;
            }
        };

        /// The refresh a time falls on, counted as the display counts them: from the last one it
        /// said it showed a frame on, a period a refresh, to the nearest. Before it has said one,
        /// the first.
        pub fn refreshOf(shown: ?draw.display.Shown, period_ns: u64, t_ns: u64) u64 {
            const last = shown orelse return 0;
            const ahead = (t_ns -| last.at_ns + period_ns / 2) / period_ns;
            return @as(u64, last.count) + ahead;
        }

        /// The frame for these decks, the browser or else the menu if one is open, the pairing code's
        /// box if it is up, and the decks' panels, written into `list` from nothing: in that
        /// order, each over the last. The selection's mark is on the target `selection` while it
        /// shows (`ui.focused`), drawn with what it is on: a row or a button under the code's box
        /// and the panels, CANCEL under the panels, a deck's block or a part of its panel over all.
        pub fn build(list: *List, deck_views: *const [N.deck_count]decks.DeckView, open: ?menu.Shown, files: ?browser.Shown, code: ?*const pairing.Pairing, overlays: *const [N.deck_count]overlay.PanelView, selection: ?Target, frame: Frame) void {
            decks.build(list, deck_views, frame.blinkOn());
            const on = selection orelse Target{};
            const barred = markOf(on, open, files, code, overlays, frame);
            if (files) |f| browser.build(list, f) else if (open) |m| menu.build(list, m);
            switch (on.kind) {
                .menu_row, .browser_row, .browser_row_end, .browser_button => mark(list, on, barred),
                else => {},
            }
            if (code) |p| pairing.build(list, p, frame.lit_ns);
            if (on.kind == .pairing) mark(list, on, barred);
            overlay.build(list, overlays, frame);
            if (on.kind == .opener or on.kind == .part) mark(list, on, barred);
        }

        /// The mark on a target, where `markOf` says there is one.
        fn mark(list: *List, on: Target, barred: ?bool) void {
            if (barred) |b| cell.focus(list, cell.rect(targets.boxOf(on)), b);
        }

        /// Whether the mark on a target has the chosen bar for its foot; null where this frame
        /// does not show the target, which then has no mark: the selection is published apart
        /// from a page's rows, the pairing's code and the time the frame is lit at.
        fn markOf(on: Target, open: ?menu.Shown, files: ?browser.Shown, code: ?*const pairing.Pairing, overlays: *const [N.deck_count]overlay.PanelView, frame: Frame) ?bool {
            return switch (on.kind) {
                // the selection is never on these
                .none, .panel, .menu_tab => null,
                .opener => false,
                .part => if (overlays[on.deck].overlay.whole(frame.lit_ns)) overlay.barred(&overlays[on.deck], @fromBackingInt(@intCast(on.index))) else null,
                .menu_row => if (files == null and open != null) false else null,
                .browser_button => if (files != null) false else null,
                .browser_row => if (files != null and browser.chosenAt(files.?, on.index)) true else null,
                .browser_row_end => if (files != null and browser.ejectsAt(files.?, on.index)) false else null,
                .pairing => if (code != null and code.?.code != null) false else null,
            };
        }

        /// The frame while the panel is dark: the ground alone, behind it.
        pub fn ground(list: *List) void {
            list.reset();
            list.fill(.{ .x = 0, .y = 0, .w = layout.panel_width, .h = layout.panel_height }, palette.background, draw.cmd.whole);
        }

        const testing = std.testing;

        test "while the panel is dark the frame is the ground alone" {
            var list: List = .empty;
            const name: [8]u8 = @splat('W');
            build(&list, &.{ .{ .name = &name }, .{} }, null, null, null, &.{ .{}, .{} }, null, .{ .lit_ns = 0, .refresh = 0 });
            ground(&list);
            try testing.expectEqual(@as(usize, 1), list.items().len);
            try testing.expectEqual(draw.Rect{ .x = 0, .y = 0, .w = 800, .h = 480 }, list.items()[0].rect);
            try testing.expectEqual(palette.background, list.items()[0].ink);
            try testing.expectEqual(@as(usize, 0), list.placed().len);
        }

        test "every frame begins with the ground over the whole panel, so a picture holds nothing of the frame before" {
            const t = @import("testing.zig").t0;
            const frame: Frame = .{ .lit_ns = t + std.time.ns_per_s, .refresh = 0 };
            const name: [8]u8 = @splat('W');
            const deck: decks.DeckView = .{ .name = &name, .overview = true, .detail = true, .at = 1, .frames = 2 };
            const none: [N.deck_count]overlay.PanelView = .{ .{}, .{} };
            const up: overlay.PanelView = .{ .vinyl = .{ .locked = true, .knob = .{ .place = 0, .caught = false } }, .overlay = (N.overlay_times.Times{}).adjust(t) };
            const open: menu.Shown = .{ .tabs = &.{ "DECK", "MIXER", "SYSTEM", "INFO", "NETWORK" }, .tab = 0, .rows = &.{} };
            const files: browser.Shown = .{ .selection = .{}, .page = &.{ .rows = &.{} } };
            const code: pairing.Pairing = .{ .code = .{ 1, 2, 3, 4, 5, 6 }, .until_ns = t + 30 * std.time.ns_per_s, .tries = 3 };
            const whole_panel: draw.Cmd = .{ .op = .fill, .ink = palette.background, .cover = draw.cmd.whole, .source = 0, .rect = .{ .x = 0, .y = 0, .w = layout.panel_width, .h = layout.panel_height }, .arg = 0 };

            var list: List = .empty;
            // empty decks; decks with a track; the menu; the browser; the pairing box over the menu;
            // both panels
            build(&list, &.{ .{}, .{} }, null, null, null, &none, null, frame);
            try testing.expectEqual(whole_panel, list.items()[0]);
            build(&list, &.{ deck, deck }, null, null, null, &none, null, frame);
            try testing.expectEqual(whole_panel, list.items()[0]);
            build(&list, &.{ deck, deck }, open, null, null, &none, null, frame);
            try testing.expectEqual(whole_panel, list.items()[0]);
            build(&list, &.{ deck, deck }, null, files, null, &none, null, frame);
            try testing.expectEqual(whole_panel, list.items()[0]);
            build(&list, &.{ deck, deck }, open, null, &code, &none, null, frame);
            try testing.expectEqual(whole_panel, list.items()[0]);
            build(&list, &.{ deck, deck }, null, null, null, &.{ up, up }, null, frame);
            try testing.expectEqual(whole_panel, list.items()[0]);
        }

        test "the blink is on for its count of refreshes and off for as many, from the first" {
            const n = layout.blink_frames;
            try testing.expect((Frame{ .lit_ns = 0, .refresh = 0 }).blinkOn());
            try testing.expect((Frame{ .lit_ns = 0, .refresh = n - 1 }).blinkOn());
            try testing.expect(!(Frame{ .lit_ns = 0, .refresh = n }).blinkOn());
            try testing.expect(!(Frame{ .lit_ns = 0, .refresh = 2 * n - 1 }).blinkOn());
            try testing.expect((Frame{ .lit_ns = 0, .refresh = 2 * n }).blinkOn());
        }

        test "a time's refresh: the last shown, and a refresh a period on, to the nearest" {
            const period = 16_666_667;
            const last: draw.display.Shown = .{ .at_ns = 5_000_000_000, .count = 300 };
            try testing.expectEqual(@as(u64, 0), refreshOf(null, period, 5_000_000_000));
            try testing.expectEqual(@as(u64, 300), refreshOf(last, period, last.at_ns));
            try testing.expectEqual(@as(u64, 301), refreshOf(last, period, last.at_ns + period));
            // a little off the refresh either way is still it
            try testing.expectEqual(@as(u64, 302), refreshOf(last, period, last.at_ns + 2 * period - 1_000_000));
            try testing.expectEqual(@as(u64, 302), refreshOf(last, period, last.at_ns + 2 * period + 1_000_000));
            // a time before the last is the last
            try testing.expectEqual(@as(u64, 300), refreshOf(last, period, last.at_ns - period));
        }

        test "the frame at its largest, both decks, the menu open on INFO, a code standing, both overlays and the selection's mark, fits the list: nothing is dropped, and the mark is drawn last" {
            var list: List = .empty;
            const name: [64]u8 = @splat('W');
            const full: decks.DeckView = .{ .name = &name, .playing = false, .tempo_ppm = -150_000, .overview = true, .detail = true, .at = 1, .frames = 2 };
            // locked, whole, at the IMMEDIATE preset (both values "INSTANT"), the knob not caught
            const t = @import("testing.zig").t0;
            const up: overlay.PanelView = .{ .vinyl = .{ .locked = true, .knob = .{ .place = 0, .caught = false } }, .overlay = (N.overlay_times.Times{}).adjust(t) };
            // INFO with every row at its longest, a cell to touch
            const long: [80]u8 = @splat('W');
            var rows: [19]menu.Row = undefined;
            for (&rows) |*row| row.* = .{ .label = &long, .value = &long, .touch = true };
            const code: pairing.Pairing = .{ .code = .{ 8, 8, 8, 8, 8, 8 }, .until_ns = t + 30 * std.time.ns_per_s, .tries = 3 };
            const shown: menu.Shown = .{ .tabs = &.{ "DECK", "MIXER", "SYSTEM", "INFO", "NETWORK" }, .tab = 3, .rows = &rows };
            const frame: Frame = .{ .lit_ns = t + std.time.ns_per_s, .refresh = 0 };
            // on a deck's block, which has no bar along its foot: the whole frame
            const on: Target = .{ .kind = .opener, .deck = 1 };
            build(&list, &.{ full, full }, shown, null, &code, &.{ up, up }, on, frame);
            try testing.expectEqual(@as(u32, 0), list.dropped);
            // within every view's largest; and the menu and the code's box are there, over these
            // decks and the overlays at their largest
            try testing.expect(list.items().len <= decks.worst.commands + menu.worst.commands + pairing.worst.commands + overlay.worst.commands + cell.focus_commands);
            var alone: List = .empty;
            decks.build(&alone, &.{ full, full }, true);
            try testing.expect(list.items().len > alone.items().len + overlay.worst.commands + cell.focus_commands);
            // the frame with no mark showing, then the mark's four sides, in the mark's ink
            var unmarked: List = .empty;
            build(&unmarked, &.{ full, full }, shown, null, &code, &.{ up, up }, null, frame);
            try testing.expectEqual(unmarked.items().len + cell.focus_commands, list.items().len);
            try testing.expectEqualSlices(draw.Cmd, unmarked.items(), list.items()[0..unmarked.items().len]);
            try testing.expectEqualSlices(draw.text.Placed, unmarked.placed(), list.placed());
            const box = targets.boxOf(on);
            const sides = list.items()[unmarked.items().len..];
            for (sides) |side| try testing.expectEqual(palette.focus, side.ink);
            try testing.expectEqual(draw.Rect{ .x = box.x, .y = box.y, .w = box.w, .h = cell.bar }, sides[0].rect);
            try testing.expectEqual(draw.Rect{ .x = box.x, .y = box.y + cell.bar, .w = cell.bar, .h = box.h - 2 * cell.bar }, sides[1].rect);
            try testing.expectEqual(draw.Rect{ .x = box.x + @as(i16, @intCast(box.w)) - cell.bar, .y = box.y + cell.bar, .w = cell.bar, .h = box.h - 2 * cell.bar }, sides[2].rect);
            try testing.expectEqual(draw.Rect{ .x = box.x, .y = box.y + @as(i16, @intCast(box.h)) - cell.bar, .w = box.w, .h = cell.bar }, sides[3].rect);
        }

        /// The frame with the mark on `on`, and the fills in the mark's ink.
        fn marks(list: *List, open: ?menu.Shown, files: ?browser.Shown, code: ?*const pairing.Pairing, panels: *const [N.deck_count]overlay.PanelView, on: Target, frame: Frame) usize {
            build(list, &.{ .{}, .{} }, open, files, code, panels, on, frame);
            var n: usize = 0;
            for (list.items()) |item| n += @intFromBool(item.ink == palette.focus);
            return n;
        }

        /// The ink on top at a pixel.
        fn inkAt(list: *const List, x: i32, y: i32) ?draw.Ink {
            var ink: ?draw.Ink = null;
            for (list.items()) |item| {
                const r = item.rect;
                if (item.op == .fill and x >= r.x and x < @as(i32, r.x) + r.w and y >= r.y and y < @as(i32, r.y) + r.h) ink = item.ink;
            }
            return ink;
        }

        const begun = @import("testing.zig").t0;
        const late: Frame = .{ .lit_ns = begun + std.time.ns_per_s, .refresh = 0 };
        const no_panels: [N.deck_count]overlay.PanelView = .{ .{}, .{} };

        test "on a target with the chosen bar along its foot the mark is three sides and the bar: a panel's preset in force, and its lock while it holds" {
            const whole: N.overlay_times.Times = (N.overlay_times.Times{}).adjust(begun);
            for ([_]struct { targets.Part, bool, bool }{
                .{ .lock, false, false },
                .{ .lock, true, true },
                // BRAKE and START at 0, as IMMEDIATE sets them
                .{ .immediate, false, true },
                .{ .turntable, false, false },
                .{ .half, false, false },
            }) |case| {
                const panels: [N.deck_count]overlay.PanelView = .{ .{}, .{ .vinyl = .{ .locked = case[1], .times = .{ .brake_ms = 0, .start_ms = 0 } }, .overlay = whole } };
                var list: List = .empty;
                const on: Target = .{ .kind = .part, .deck = 1, .index = @backingInt(case[0]) };
                try testing.expectEqual(@as(usize, if (case[2]) 3 else 4), marks(&list, null, null, null, &panels, on, late));
                const box = targets.boxOf(on);
                const middle = @as(i32, box.x) + box.w / 2;
                try testing.expectEqual(@as(?draw.Ink, palette.focus), inkAt(&list, middle, box.y));
                try testing.expectEqual(@as(?draw.Ink, if (case[2]) palette.chosen else palette.focus), inkAt(&list, middle, @as(i32, box.y) + box.h - 1));
            }
        }

        test "the browser's chosen row is marked with its bar along the whole of its foot, a stick's own cell too; the stick's cell has four sides; and neither is marked where the page drawn is not the one the choice is of" {
            const core_browser = @import("../browser.zig");
            const rows = [_]core_browser.Row{ .{ .name = .cut("USB 1"), .what = .{ .drive = .present } }, .{ .name = .cut("USB 2"), .what = .{ .drive = .absent } } };
            var page: core_browser.Page = .{ .generation = 3, .rows = &rows };
            const shown: browser.Shown = .{ .selection = .{ .generation = 3 }, .page = &page };
            const on: Target = .{ .kind = .browser_row, .index = 0 };
            const end: Target = .{ .kind = .browser_row_end, .index = 0 };
            const up: Target = .{ .kind = .browser_button, .index = 0 };
            var list: List = .empty;
            try testing.expectEqual(@as(usize, 3), marks(&list, null, shown, null, &no_panels, on, late));
            const box = targets.boxOf(on);
            const foot = @as(i32, box.y) + box.h - 1;
            var x: i32 = @as(i32, box.x);
            while (x < @as(i32, box.x) + box.w) : (x += 1) try testing.expectEqual(@as(?draw.Ink, palette.chosen), inkAt(&list, x, foot));
            try testing.expectEqual(@as(usize, 4), marks(&list, null, shown, null, &no_panels, end, late));
            // a row that is not the one chosen; one with no stick in it; another page's; one
            // being read; one asked for; no browser
            try testing.expectEqual(@as(usize, 0), marks(&list, null, shown, null, &no_panels, .{ .kind = .browser_row, .index = 1 }, late));
            var second = shown;
            second.selection.selected = 1;
            try testing.expectEqual(@as(usize, 0), marks(&list, null, second, null, &no_panels, .{ .kind = .browser_row_end, .index = 1 }, late));
            var asked = shown;
            asked.selection.pending = true;
            for ([_]Target{ on, end }) |target| {
                try testing.expectEqual(@as(usize, 0), marks(&list, null, asked, null, &no_panels, target, late));
                page = .{ .generation = 4, .rows = &rows };
                try testing.expectEqual(@as(usize, 0), marks(&list, null, shown, null, &no_panels, target, late));
                page = .{ .generation = 3, .rows = &rows, .state = .reading };
                try testing.expectEqual(@as(usize, 0), marks(&list, null, shown, null, &no_panels, target, late));
                try testing.expectEqual(@as(usize, 0), marks(&list, null, null, null, &no_panels, target, late));
            }
            // a button is there whatever the page is
            try testing.expectEqual(@as(usize, 4), marks(&list, null, shown, null, &no_panels, up, late));
        }

        test "a part is marked only while its panel is whole at the frame's time, CANCEL only while a code stands, and a menu's row only while the menu is drawn" {
            const panels: [N.deck_count]overlay.PanelView = .{ .{ .overlay = (N.overlay_times.Times{}).adjust(begun) }, .{} };
            const lock: Target = .{ .kind = .part, .deck = 0, .index = @backingInt(targets.Part.lock) };
            var list: List = .empty;
            const pop = N.overlay_times.pop_ns;
            try testing.expectEqual(@as(usize, 0), marks(&list, null, null, null, &panels, lock, .{ .lit_ns = begun + pop - 1, .refresh = 0 }));
            try testing.expectEqual(@as(usize, 4), marks(&list, null, null, null, &panels, lock, .{ .lit_ns = begun + pop, .refresh = 0 }));
            const cancel: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) };
            const standing: pairing.Pairing = .{ .code = .{ 1, 2, 3, 4, 5, 6 }, .until_ns = begun + 30 * std.time.ns_per_s, .tries = 3 };
            const ended: pairing.Pairing = .{ .ended = .cancelled, .ended_ns = late.lit_ns };
            try testing.expectEqual(@as(usize, 4), marks(&list, null, null, &standing, &no_panels, cancel, late));
            try testing.expectEqual(@as(usize, 0), marks(&list, null, null, &ended, &no_panels, cancel, late));
            const on: Target = .{ .kind = .menu_row, .index = 1 };
            const rows = [_]menu.Row{ .{ .label = "A" }, .{ .label = "B" } };
            const open: menu.Shown = .{ .tabs = &.{ "DECK", "MIXER", "SYSTEM", "INFO", "NETWORK" }, .tab = 0, .rows = &rows };
            try testing.expectEqual(@as(usize, 4), marks(&list, open, null, null, &no_panels, on, late));
            try testing.expectEqual(@as(usize, 0), marks(&list, null, null, null, &no_panels, on, late));
        }

        test "a deck's panel covers the mark of what is beneath it in the browser and on the code's box, and the code's box that of the menu and the browser" {
            const core_browser = @import("../browser.zig");
            const files: [9]core_browser.Row = @splat(.{ .name = .cut("USB 1"), .what = .{ .drive = .present } });
            const page: core_browser.Page = .{ .generation = 3, .rows = &files };
            const shown: browser.Shown = .{ .selection = .{ .generation = 3, .selected = 5 }, .page = &page };
            const rows: [5]menu.Row = @splat(.{ .label = "A" });
            const open: menu.Shown = .{ .tabs = &.{ "DECK", "MIXER", "SYSTEM", "INFO", "NETWORK" }, .tab = 0, .rows = &rows };
            const out = (N.overlay_times.Times{}).adjust(begun);
            const both: [N.deck_count]overlay.PanelView = .{ .{ .overlay = out }, .{ .overlay = out } };
            const standing: pairing.Pairing = .{ .code = .{ 1, 2, 3, 4, 5, 6 }, .until_ns = begun + 30 * std.time.ns_per_s, .tries = 3 };
            const row: Target = .{ .kind = .browser_row, .index = 5 };
            const button: Target = .{ .kind = .browser_button, .index = @backingInt(targets.BrowserPart.open) };
            const cancel: Target = .{ .kind = .pairing, .index = @backingInt(targets.PairingPart.cancel) };
            for ([_]struct { Target, ?menu.Shown, ?browser.Shown, bool, bool }{
                // the target, what is up, whether the code stands, whether the panels are out
                .{ row, null, shown, false, true },
                .{ button, null, shown, false, true },
                .{ cancel, null, null, true, true },
                .{ row, null, shown, true, false },
                .{ .{ .kind = .menu_row, .index = 4 }, open, null, true, false },
            }) |case| {
                const box = targets.boxOf(case[0]);
                var list: List = .empty;
                const code: ?*const pairing.Pairing = if (case[3]) &standing else null;
                try testing.expect(marks(&list, case[1], case[2], code, if (case[4]) &both else &no_panels, case[0], late) != 0);
                // along the mark's top edge: under what covers it, and the mark everywhere else
                var covered: usize = 0;
                var x: i32 = box.x;
                while (x < @as(i32, box.x) + box.w) : (x += 1) {
                    const under = if (case[4]) targets.panel(.left).holds(x, box.y) or targets.panel(.right).holds(x, box.y) else targets.pairingBox(.box).holds(x, box.y);
                    covered += @intFromBool(under);
                    const top = inkAt(&list, x, box.y).?;
                    try testing.expectEqual(!under, top == palette.focus);
                }
                try testing.expect(covered != 0);
            }
        }

        test "a deck's panel out over the menu covers the mark of the row beneath it" {
            const panels: [N.deck_count]overlay.PanelView = .{ .{ .overlay = (N.overlay_times.Times{}).adjust(begun) }, .{} };
            const rows = [_]menu.Row{ .{ .label = "A" }, .{ .label = "B" } };
            const open: menu.Shown = .{ .tabs = &.{ "DECK", "MIXER", "SYSTEM", "INFO", "NETWORK" }, .tab = 0, .rows = &rows };
            const on: Target = .{ .kind = .menu_row, .index = 1 };
            const box = targets.boxOf(on);
            const over = targets.panel(.left);
            try testing.expect(over.holds(box.x, box.y) and !over.holds(@as(i32, box.x) + box.w - 1, box.y));
            var list: List = .empty;
            try testing.expectEqual(@as(usize, 4), marks(&list, open, null, null, &panels, on, late));
            try testing.expect(inkAt(&list, box.x, box.y).? != palette.focus);
            try testing.expectEqual(@as(?draw.Ink, palette.focus), inkAt(&list, @as(i32, box.x) + box.w - 1, box.y));
        }
    };
}
