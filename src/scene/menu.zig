//! The settings menu, while it is open: between the side columns under the decks' bands, its
//! tabs along its top, the one shown marked, and the tab's rows under them, scrolled
//! (docs/spec/scene.md). Where each part is, and how
//! far a tab scrolls, are `targets`'. A row is text: a label and what it says, as the
//! program's side makes them (`threads/screen_model.zig`); the menu knows nothing of what
//! the words are about.
const std = @import("std");
const draw = @import("../root.zig").draw;

pub fn Of(comptime N: type) type {
    return struct {
        const layout = N.layout;
        const palette = N.palette;
        const face = N.face;
        const targets = N.targets;
        const cell = N.cell;
        const List = N.screen.List;

        const whole = draw.cmd.whole;

        /// A row of a tab, as it is drawn.
        pub const Row = struct {
            label: []const u8,
            /// What it says, right of its label; null for a heading, whose label is the whole row,
            /// in the mark's ink.
            value: ?[]const u8 = null,
            /// What could not be had, or cannot be done now: label and value in the dim ink.
            dim: bool = false,
            /// A touch acts on it: drawn as a cell.
            touch: bool = false,
        };

        /// What the menu is drawn from: its tabs' names, left to right, as many as
        /// `layout.menu_tabs`; the tab shown and how far it is scrolled; and that tab's rows,
        /// top to bottom.
        pub const Shown = struct {
            tabs: []const []const u8,
            tab: u16,
            scroll: u16 = 0,
            rows: []const Row,
        };

        /// A row's text stands a character in from each of its ends, as a browser's does.
        const inset = face.advance;
        const text_w = targets.rowBox(0).w - 2 * inset;
        /// The width a row's label has, and its value the rest, right of it.
        const label_w = layout.menu_label_chars * face.advance;
        const value_w = text_w - label_w;
        /// The most characters a value is: the rest of its row.
        pub const value_chars = value_w / face.advance;

        /// The commands and glyphs of the menu at its largest: its ground; each tab's cell, its
        /// name and the mark on the one shown; every row shown a cell, a label and a value, as much
        /// text as its row holds.
        pub const worst = struct {
            pub const commands = 1 + 2 * layout.menu_tabs + 1 + 3 * targets.rows_fit;
            pub const glyphs = layout.menu_tabs * (targets.tabBox(0).w / face.advance) + targets.rows_fit * (text_w / face.advance);
        };

        /// The open menu, written into `list` over the decks' view.
        pub fn build(list: *List, shown: Shown) void {
            std.debug.assert(shown.tabs.len == layout.menu_tabs and shown.tab < shown.tabs.len);
            list.fill(cell.rect(targets.menu), palette.panel, whole);
            for (shown.tabs, 0..) |name, i| {
                const t: u16 = @intCast(i);
                const r = cell.rect(targets.tabBox(t));
                list.fill(r, palette.cell, whole);
                cell.centred(list, r, name, palette.label);
                if (t == shown.tab) cell.mark(list, r);
            }
            const first = @min(shown.scroll, targets.scrollMost(@intCast(shown.rows.len)));
            var n: u16 = 0;
            while (n < targets.rows_fit and first + n < shown.rows.len) : (n += 1) {
                const row = shown.rows[first + n];
                if (row.touch) list.fill(cell.rect(targets.rowBox(n)), palette.cell, whole);
                line(list, n, row);
            }
        }

        /// The row shown `n` from the top: its label, in the label's ink, dim, or for a heading the
        /// mark's; its value, if any, right of it.
        fn line(list: *List, n: u16, row: Row) void {
            const r = cell.rect(targets.rowBox(n));
            const x = r.x + inset;
            const y = r.y + @as(i16, @intCast((r.h - face.line) / 2));
            const ink = if (row.dim) palette.dim else palette.label;
            const heading = row.value == null and !row.dim;
            list.text(&face.face, x, y, row.label, if (row.value == null) text_w else label_w, if (heading) palette.chosen else ink, whole);
            if (row.value) |t| list.text(&face.face, x + label_w, y, t, value_w, ink, whole);
        }

        const testing = std.testing;
        const saidBy = @import("testing.zig").saidBy;

        /// Five tabs as a menu names them, the fourth with nineteen rows, as INFO has.
        const tab_names = [_][]const u8{ "ONE", "TWO", "THREE", "FOUR", "FIVE" };
        const info_tab = 3;
        const info_rows = 19;

        /// A text drawn: what it says and its ink.
        const Text = struct { said: []const u8, ink: draw.Ink };

        /// The texts in the row shown `n` from the top, as they say, left to right, and their inks.
        fn rowTexts(list: *const List, n: u16, out: *[2][draw.text.run_most]u8) [2]?Text {
            var got: [2]?Text = .{ null, null };
            var i: usize = 0;
            const r = targets.rowBox(n);
            for (list.items()) |c| {
                if (c.op != .glyphs or !r.holds(c.rect.x, c.rect.y)) continue;
                got[i] = .{ .said = saidBy(list.placed(), c, &out[i]), .ink = c.ink };
                i += 1;
            }
            return got;
        }

        /// INFO's count of rows, each named by its number: the first a heading, the second dim.
        fn infoRows(store: *[info_rows]Row, names: *[info_rows][3]u8) []const Row {
            for (store, names, 0..) |*row, *name, i| {
                name.* = .{ 'R', '0' + @as(u8, @intCast(i / 10)), '0' + @as(u8, @intCast(i % 10)) };
                row.* = .{ .label = name, .value = if (i == 0) null else "VALUE", .dim = i == 1 };
            }
            return store;
        }

        test "open: its ground, the tabs with the shown one's marked, and its rows from the top; a heading in the mark's ink, a dim row dim" {
            var list: List = .empty;
            var store: [info_rows]Row = undefined;
            var names: [info_rows][3]u8 = undefined;
            build(&list, .{ .tabs = &tab_names, .tab = info_tab, .rows = infoRows(&store, &names) });
            const got = list.items();
            try testing.expectEqual(draw.Rect{ .x = 120, .y = 56, .w = 560, .h = 424 }, got[0].rect);
            // the mark along the INFO tab's foot, and no other
            var marks: usize = 0;
            for (got) |c| {
                if (c.op == .fill and c.ink == palette.chosen) {
                    marks += 1;
                    try testing.expectEqual(draw.Rect{ .x = 458, .y = 102, .w = 102, .h = 2 }, c.rect);
                }
            }
            try testing.expectEqual(@as(usize, 1), marks);
            var buf: [2][draw.text.run_most]u8 = undefined;
            const heading = rowTexts(&list, 0, &buf);
            try testing.expectEqualStrings("R00", heading[0].?.said);
            try testing.expectEqual(palette.chosen, heading[0].?.ink);
            try testing.expect(heading[1] == null);
            const dim = rowTexts(&list, 1, &buf);
            try testing.expectEqual(palette.dim, dim[0].?.ink);
            try testing.expectEqual(palette.dim, dim[1].?.ink);
            const plain = rowTexts(&list, 2, &buf);
            try testing.expectEqualStrings("VALUE", plain[1].?.said);
            try testing.expectEqual(palette.label, plain[1].?.ink);
            // fifteen rows shown
            try testing.expectEqualStrings("R14", rowTexts(&list, 14, &buf)[0].?.said);
        }

        test "scrolled, a tab's rows move up; a scroll past the furthest is held to it" {
            var list: List = .empty;
            var buf: [2][draw.text.run_most]u8 = undefined;
            var store: [info_rows]Row = undefined;
            var names: [info_rows][3]u8 = undefined;
            const rows = infoRows(&store, &names);
            build(&list, .{ .tabs = &tab_names, .tab = info_tab, .scroll = 3, .rows = rows });
            try testing.expectEqualStrings("R03", rowTexts(&list, 0, &buf)[0].?.said);
            list.reset();
            build(&list, .{ .tabs = &tab_names, .tab = info_tab, .scroll = 400, .rows = rows });
            try testing.expectEqualStrings("R04", rowTexts(&list, 0, &buf)[0].?.said);
            try testing.expectEqualStrings("R18", rowTexts(&list, 14, &buf)[0].?.said);
        }

        test "a row's text stands in from the row's ends: a heading's from its left, the longest value's from its right" {
            var list: List = .empty;
            const long: [80]u8 = @splat('W');
            build(&list, .{ .tabs = &tab_names, .tab = 1, .rows = &.{ .{ .label = "HEADING" }, .{ .label = "LABEL", .value = &long } } });
            const r = targets.rowBox(0);
            var starts: [2]i32 = @splat(layout.panel_width);
            var end: i32 = 0;
            for (list.items()) |c| {
                if (c.op != .glyphs) continue;
                for (&starts, 0..) |*start, n| {
                    if (targets.rowBox(@intCast(n)).holds(c.rect.x, c.rect.y)) start.* = @min(start.*, c.rect.x);
                }
                if (targets.rowBox(1).holds(c.rect.x, c.rect.y)) end = @max(end, c.rect.x + @as(i32, c.rect.w));
            }
            try testing.expectEqual([2]i32{ r.x + face.advance, r.x + face.advance }, starts);
            try testing.expectEqual(@as(i32, r.x) + r.w - face.advance, end);
        }

        test "a row a touch acts on is a cell; a value longer than its row is cut to it" {
            var list: List = .empty;
            var buf: [2][draw.text.run_most]u8 = undefined;
            const long: [80]u8 = @splat('W');
            build(&list, .{ .tabs = &tab_names, .tab = 2, .rows = &.{.{ .label = "PAIR", .value = &long, .touch = true }} });
            var touchable = false;
            for (list.items()) |c| {
                if (c.op == .fill and c.ink == palette.cell and std.meta.eql(c.rect, cell.rect(targets.rowBox(0)))) touchable = true;
            }
            try testing.expect(touchable);
            try testing.expectEqual(@as(usize, value_chars), rowTexts(&list, 0, &buf)[1].?.said.len);
        }

        test "the menu at its largest fits the list: every row shown at its longest" {
            var list: List = .empty;
            const long: [80]u8 = @splat('W');
            var store: [info_rows]Row = undefined;
            for (&store) |*row| row.* = .{ .label = &long, .value = &long, .touch = true };
            // a heading's label across the whole row
            store[0].value = null;
            build(&list, .{ .tabs = &tab_names, .tab = info_tab, .rows = &store });
            try testing.expectEqual(@as(u32, 0), list.dropped);
            try testing.expect(list.items().len <= worst.commands);
            try testing.expect(list.placed().len <= worst.glyphs);
        }
    };
}
