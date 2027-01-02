//! The progress of a tool at work, in the menu's place: what was begun, that the unit must
//! stay on, the step and how far it is, what is waited for or how it ended, and the one button
//! there is (docs/spec/scene.md). Every word but the button's is the caller's, which knows the
//! tools; here are lines, a bar and their places.
const std = @import("std");
const draw = @import("../root.zig").draw;
const Progress = @import("../ui/target.zig").Showing.Progress;

pub fn Of(comptime N: type) type {
    return struct {
        const layout = N.layout;
        const palette = N.palette;
        const face = N.face;
        const targets = N.targets;
        const cell = N.cell;
        const List = N.screen.List;
        const whole = draw.cmd.whole;

        const inner = targets.progress_bar;
        /// The characters a line has room for; of them `draw.text.run_most` may be other than
        /// spaces, which draw nothing. `Shown.fit` counts bytes of UTF-8: a character past
        /// ASCII takes more than one, so what it passes has room.
        pub const line_chars = inner.w / face.advance;
        /// The most lines of what is waited for, or of how it ended.
        pub const said_most = 4;

        /// What a frame shows of it. A line left empty is not drawn.
        pub const Shown = struct {
            /// What was begun.
            heading: []const u8,
            /// That the unit must stay on.
            keep: []const u8 = "",
            /// The step, and what it does to what.
            step: []const u8 = "",
            bar: ?Bar = null,
            /// The same in figures.
            figures: []const u8 = "",
            said: []const []const u8 = &.{},
            /// How the interface's model has it, which says the button (`ui.Model.progress`).
            is: Progress,
            /// The button takes a press at the frame's time (`ui.progressTakes`).
            takes: bool = false,

            /// How much is done, of how much. With none to do there is no bar.
            pub const Bar = struct { done: u64, of: u64 };

            /// Whether every line has room. None is cut, so its caller makes them fit, and its
            /// test says so.
            pub fn fit(shown: *const Shown) bool {
                if (shown.said.len > said_most) return false;
                for (shown.said) |said| if (!fits(said)) return false;
                return fits(shown.heading) and fits(shown.keep) and fits(shown.step) and fits(shown.figures);
            }

            fn fits(bytes: []const u8) bool {
                return bytes.len <= line_chars and bytes.len - std.mem.countScalar(u8, bytes, ' ') <= draw.text.run_most;
            }
        };

        const stop = "STOP";
        const stopping = "STOPPING";
        const leave = "BACK TO THE MENU";

        /// The commands and glyphs of it at its largest: its surface, four lines and those said,
        /// the bar's two, a button's cell and word.
        pub const worst = struct {
            pub const commands = 1 + 4 + said_most + 2 + 2;
            pub const glyphs = (4 + said_most) * draw.text.run_most + leave.len;
        };

        comptime {
            std.debug.assert(lineTop(layout.progress_said_top) + (said_most - 1) * layout.menu_row + face.line <= targets.progressBox(.leave).y);
        }

        fn lineTop(top: u16) i16 {
            return targets.menu.y + @as(i16, @intCast(top));
        }

        pub fn build(list: *List, shown: Shown) void {
            std.debug.assert(shown.fit());
            list.fill(cell.rect(targets.menu), palette.panel, whole);
            line(list, layout.progress_heading_top, shown.heading, palette.chosen);
            line(list, layout.progress_keep_top, shown.keep, palette.label);
            line(list, layout.progress_step_top, shown.step, palette.label);
            if (shown.bar) |bar| if (bar.of != 0) {
                var r = cell.rect(inner);
                list.fill(r, palette.cell, whole);
                // rounded down, so it is full only when all of it is done
                r.w = @intCast(@as(u128, @min(bar.done, bar.of)) * inner.w / bar.of);
                if (r.w != 0) list.fill(r, palette.chosen, whole);
            };
            line(list, layout.progress_figures_top, shown.figures, palette.label);
            for (shown.said, 0..) |said, n| line(list, layout.progress_said_top + @as(u16, @intCast(n)) * layout.menu_row, said, palette.label);
            switch (shown.is) {
                .none, .runs => {},
                .stoppable => button(list, .stop, stop, shown.takes),
                .stopping => cell.centred(list, cell.rect(targets.progressBox(.stop)), stopping, palette.dim),
                .ended => button(list, .leave, leave, shown.takes),
            }
        }

        fn line(list: *List, top: u16, bytes: []const u8, ink: draw.Ink) void {
            list.text(&face.face, inner.x, lineTop(top), bytes, inner.w, ink, whole);
        }

        fn button(list: *List, part: targets.ProgressPart, word: []const u8, takes: bool) void {
            const r = cell.rect(targets.progressBox(part));
            list.fill(r, palette.cell, whole);
            cell.centred(list, r, word, if (takes) palette.label else palette.dim);
        }

        const testing = std.testing;
        const saidBy = @import("testing.zig").saidBy;

        fn expectSaid(list: *const List, n: usize, said: []const u8, ink: draw.Ink) !void {
            var buf: [draw.text.run_most]u8 = undefined;
            const c = list.items()[n];
            try testing.expectEqualStrings(said, saidBy(list.placed(), c, &buf));
            try testing.expectEqual(ink, c.ink);
        }

        test "a scan at work: the surface in the menu's place, its lines at their heights, the bar's part that is done, and STOP at the far end" {
            var list: List = .empty;
            build(&list, .{
                .heading = "INITIALISE THE DRIVE IN USB 2",
                .keep = "KEEP THE UNIT ON AND THE DRIVE IN",
                .step = "STEP 3 OF 3 READS THE FILES",
                .bar = .{ .done = 1, .of = 4 },
                .figures = "1,024 OF 4,096 FILES",
                .said = &.{ "NOTHING NEW FOR 12 S", "A SECOND" },
                .is = .stoppable,
                .takes = true,
            });
            const got = list.items();
            try testing.expectEqual(@as(usize, 11), got.len);
            try testing.expectEqual(draw.Rect{ .x = 120, .y = 56, .w = 560, .h = 424 }, got[0].rect);
            try expectSaid(&list, 1, "INITIALISETHEDRIVEINUSB2", palette.chosen);
            try expectSaid(&list, 2, "KEEPTHEUNITONANDTHEDRIVEIN", palette.label);
            try expectSaid(&list, 3, "STEP3OF3READSTHEFILES", palette.label);
            try testing.expectEqual(draw.Rect{ .x = 128, .y = 176, .w = 544, .h = 16 }, got[4].rect);
            try testing.expectEqual(palette.cell, got[4].ink);
            try testing.expectEqual(draw.Rect{ .x = 128, .y = 176, .w = 136, .h = 16 }, got[5].rect);
            try testing.expectEqual(palette.chosen, got[5].ink);
            try expectSaid(&list, 6, "1,024OF4,096FILES", palette.label);
            for ([_]usize{ 1, 2, 3, 6, 7, 8 }, [_]i16{ 72, 104, 152, 200, 248, 272 }) |n, y| {
                try testing.expectEqual(@as(i16, 128), got[n].rect.x);
                try testing.expectEqual(y, got[n].rect.y);
            }
            try testing.expectEqual(draw.Rect{ .x = 512, .y = 432, .w = 160, .h = 40 }, got[9].rect);
            try expectSaid(&list, 10, "STOP", palette.label);
        }

        test "the button is what the progress has: none at work, STOPPING dim with no ground, the way out at the near end, dim while it takes no press" {
            var list: List = .empty;
            build(&list, .{ .heading = "A", .is = .runs });
            try testing.expectEqual(@as(usize, 2), list.items().len);
            list.reset();
            build(&list, .{ .heading = "A", .is = .stopping });
            try testing.expectEqual(@as(usize, 3), list.items().len);
            try expectSaid(&list, 2, "STOPPING", palette.dim);
            list.reset();
            for ([_]bool{ true, false }, [_]draw.Ink{ palette.label, palette.dim }) |takes, ink| {
                list.reset();
                build(&list, .{ .heading = "A", .is = .ended, .takes = takes });
                try testing.expectEqual(draw.Rect{ .x = 128, .y = 432, .w = 160, .h = 40 }, list.items()[2].rect);
                try expectSaid(&list, 3, "BACKTOTHEMENU", ink);
            }
        }

        test "the bar is full only when all is done, is empty for too little to see, holds the largest counts, and is not there with nothing to do" {
            const big = std.math.maxInt(u64);
            for ([_]struct { Shown.Bar, ?u16 }{
                .{ .{ .done = 0, .of = 10 }, 0 },
                .{ .{ .done = 1, .of = 545 }, 0 },
                .{ .{ .done = 9_999, .of = 10_000 }, 543 },
                .{ .{ .done = 10, .of = 10 }, 544 },
                .{ .{ .done = 11, .of = 10 }, 544 },
                .{ .{ .done = big - 1, .of = big }, 543 },
                .{ .{ .done = big, .of = big }, 544 },
                .{ .{ .done = 0, .of = 0 }, null },
            }) |case| {
                var list: List = .empty;
                build(&list, .{ .heading = "A", .bar = case[0], .is = .runs });
                const w: u16 = if (list.items().len == 4) list.items()[3].rect.w else 0;
                try testing.expectEqual(case[1] != null, list.items().len > 2);
                try testing.expectEqual(case[1] orelse 0, w);
            }
        }

        test "every line at its longest is its largest, and one character, one glyph or one line more does not fit" {
            const words: [line_chars + 1]u8 = @as([draw.text.run_most]u8, @splat('W')) ++ @as([line_chars + 1 - draw.text.run_most]u8, @splat(' '));
            const long = words[0..line_chars];
            const lines: [said_most + 1][]const u8 = @splat(long);
            var list: List = .empty;
            build(&list, .{ .heading = long, .keep = long, .step = long, .bar = .{ .done = 1, .of = 1 }, .figures = long, .said = lines[0..said_most], .is = .ended });
            try testing.expectEqual(@as(usize, worst.commands), list.items().len);
            // the way out's three spaces draw nothing
            try testing.expectEqual(@as(usize, worst.glyphs - 3), list.placed().len);
            const solid: [draw.text.run_most + 1]u8 = @splat('W');
            for ([_]Shown{
                .{ .heading = &words, .is = .runs },
                .{ .heading = &solid, .is = .runs },
                .{ .heading = "A", .keep = &words, .is = .runs },
                .{ .heading = "A", .step = &words, .is = .runs },
                .{ .heading = "A", .figures = &words, .is = .runs },
                .{ .heading = "A", .said = &.{&words}, .is = .runs },
                .{ .heading = "A", .said = &lines, .is = .runs },
            }) |shown| try testing.expect(!shown.fit());
        }
    };
}
