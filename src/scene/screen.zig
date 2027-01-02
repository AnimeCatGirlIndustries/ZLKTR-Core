//! The whole screen: the decks' view, the settings menu over it while it is open, the pairing
//! code's box over that while it is up, each deck's brake and start overlay over those, and a
//! pointing device's cursor over all.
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
        const cursor = N.cursor;
        const palette = N.palette;

        pub const List = draw.List(.{
            .commands = decks.worst.commands + @max(menu.worst.commands, browser.worst.commands) + pairing.worst.commands + overlay.worst.commands + cursor.worst.commands,
            .glyphs = decks.worst.glyphs + @max(menu.worst.glyphs, browser.worst.glyphs) + pairing.worst.glyphs + overlay.worst.glyphs + cursor.worst.glyphs,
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
        /// box if it is up, the decks' panels, and the cursor at `pointer` while one is shown
        /// (`ui.cursor`), written into `list` from nothing: in that order, each over the last.
        pub fn build(list: *List, deck_views: *const [N.deck_count]decks.DeckView, open: ?menu.Shown, files: ?browser.Shown, code: ?*const pairing.Pairing, overlays: *const [N.deck_count]overlay.PanelView, pointer: ?cursor.Place, frame: Frame) void {
            decks.build(list, deck_views, frame.blinkOn());
            if (files) |f| browser.build(list, f) else if (open) |m| menu.build(list, m);
            if (code) |p| pairing.build(list, p, frame.lit_ns);
            overlay.build(list, overlays, frame);
            if (pointer) |place| cursor.build(list, place);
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
            // and the frame while the panel is dark is that one command
            ground(&list);
            try testing.expectEqualSlices(draw.Cmd, &.{whole_panel}, list.items());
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

        test "the frame at its largest, both decks, the menu open on INFO, a code standing, both overlays and the cursor, fits the list: nothing is dropped, and the cursor is drawn last" {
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
            // on the code's box, with all of the arrow on the panel
            const place: cursor.Place = .{ .x = layout.panel_width / 2, .y = layout.panel_height / 2 };
            build(&list, &.{ full, full }, shown, null, &code, &.{ up, up }, place, frame);
            try testing.expectEqual(@as(u32, 0), list.dropped);
            // within every view's largest; and the menu and the code's box are there, over these
            // decks and the overlays at their largest
            try testing.expect(list.items().len <= decks.worst.commands + menu.worst.commands + pairing.worst.commands + overlay.worst.commands + cursor.worst.commands);
            var alone: List = .empty;
            decks.build(&alone, &.{ full, full }, true);
            try testing.expect(list.items().len > alone.items().len + overlay.worst.commands + cursor.worst.commands);
            // the frame with no cursor shown, then the arrow by itself
            var hidden: List = .empty;
            build(&hidden, &.{ full, full }, shown, null, &code, &.{ up, up }, null, frame);
            var arrow: List = .empty;
            cursor.build(&arrow, place);
            try testing.expectEqual(@as(usize, cursor.worst.commands), arrow.items().len);
            try testing.expectEqual(hidden.items().len + arrow.items().len, list.items().len);
            try testing.expectEqualSlices(draw.Cmd, hidden.items(), list.items()[0..hidden.items().len]);
            try testing.expectEqualSlices(draw.Cmd, arrow.items(), list.items()[hidden.items().len..]);
            try testing.expectEqualSlices(draw.text.Placed, hidden.placed(), list.placed());
        }
    };
}
