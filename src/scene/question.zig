//! The question box: asked before something that cannot be undone, in the pairing box's place
//! (docs/spec/scene.md). What will be done, what that means, CANCEL and the act; and for a
//! few seconds after it ended by itself, why. Every word but CANCEL is the asker's; when it is
//! up, and when its act takes a press, are the interface's (`ui.Question`).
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

        /// The characters a line of the box has room for, the most lines that say what the act
        /// means, and the characters of the act's word. `Words.fit` counts bytes of UTF-8: a
        /// character past ASCII takes more than one, so what it passes has room.
        pub const line_chars = 56;
        pub const means_most = 5;
        pub const act_chars = 18;

        /// A question's words, which its asker keeps while it is asked.
        pub const Words = struct {
            /// What will be done: the act and its object.
            what: []const u8,
            /// What that means, a line each.
            means: []const []const u8 = &.{},
            /// The act's word, on its button.
            act: []const u8,
            /// Why it ended by itself, once it has.
            ended: []const u8 = "",

            /// Whether every line has room. None is cut, so an asker's words are made to fit
            /// and its test says so.
            pub fn fit(words: *const Words) bool {
                if (words.means.len > means_most) return false;
                for (words.means) |line| if (line.len > line_chars) return false;
                return words.what.len <= line_chars and words.act.len <= act_chars and words.ended.len <= line_chars;
            }
        };

        /// What a frame shows of it.
        pub const Shown = struct {
            words: *const Words,
            /// It ended by itself, and the box says why.
            ended: bool = false,
            /// Its act takes a press at the frame's time (`ui.questionTakes`).
            takes: bool = false,
        };

        const cancel = "CANCEL";

        /// The commands and glyphs of the box at its largest: its ground, what will be done and
        /// what it means, two cells and their words.
        pub const worst = struct {
            pub const commands = 1 + 1 + means_most + 2 * 2;
            pub const glyphs = (1 + means_most) * line_chars + cancel.len + act_chars;
        };

        comptime {
            // the last line ends above the buttons
            std.debug.assert(lineTop(means_most) + face.line <= targets.questionBox(.cancel).y);
            std.debug.assert(@as(u32, line_chars) * face.advance <= targets.pairing.w);
        }

        /// The top of the `n`th line of the box: what will be done, then what that means.
        fn lineTop(n: u8) i16 {
            if (n == 0) return targets.pairing.y + layout.pairing_prompt_top;
            return targets.pairing.y + layout.pairing_figures_top + (@as(i16, n) - 1) * layout.menu_row;
        }

        pub fn build(list: *List, shown: Shown) void {
            const words = shown.words;
            std.debug.assert(words.fit());
            const b = cell.rect(targets.questionBox(.box));
            list.fill(b, palette.panel, whole);
            if (shown.ended) return cell.centred(list, b, words.ended, palette.label);
            cell.centredAt(list, b, lineTop(0), words.what, palette.chosen);
            for (words.means, 1..) |line, n| cell.centredAt(list, b, lineTop(@intCast(n)), line, palette.label);
            button(list, .cancel, cancel, palette.label);
            button(list, .act, words.act, if (shown.takes) palette.label else palette.dim);
        }

        fn button(list: *List, part: targets.QuestionPart, word: []const u8, ink: draw.Ink) void {
            const r = cell.rect(targets.questionBox(part));
            list.fill(r, palette.cell, whole);
            cell.centred(list, r, word, ink);
        }

        const testing = std.testing;
        const saidBy = @import("testing.zig").saidBy;

        const asking: Words = .{ .what = "FORMAT THE DRIVE IN USB 2", .means = &.{ "EVERYTHING ON IT IS LOST", "MY DRIVE" }, .act = "FORMAT", .ended = "THE DRIVE WAS PULLED" };

        /// What a command says, and in which ink.
        fn expectSaid(list: *const List, n: usize, said: []const u8, ink: draw.Ink) !void {
            var buf: [draw.text.run_most]u8 = undefined;
            const c = list.items()[n];
            try testing.expectEqualStrings(said, saidBy(list.placed(), c, &buf));
            try testing.expectEqual(ink, c.ink);
        }

        test "a question standing: the box, what will be done in the chosen ink, what it means under it a menu row apart, CANCEL and the act on their cells" {
            var list: List = .empty;
            build(&list, .{ .words = &asking, .takes = true });
            const got = list.items();
            try testing.expectEqual(@as(usize, 8), got.len);
            try testing.expectEqual(draw.Rect{ .x = 160, .y = 156, .w = 480, .h = 224 }, got[0].rect);
            try testing.expectEqual(palette.panel, got[0].ink);
            try expectSaid(&list, 1, "FORMATTHEDRIVEINUSB2", palette.chosen);
            try expectSaid(&list, 2, "EVERYTHINGONITISLOST", palette.label);
            try expectSaid(&list, 3, "MYDRIVE", palette.label);
            for (got[1..4], [_]i16{ 168, 196, 220 }) |line, y| try testing.expectEqual(y, line.rect.y);
            try testing.expectEqual(draw.Rect{ .x = 220, .y = 332, .w = 160, .h = 40 }, got[4].rect);
            try expectSaid(&list, 5, "CANCEL", palette.label);
            try testing.expectEqual(draw.Rect{ .x = 420, .y = 332, .w = 160, .h = 40 }, got[6].rect);
            try expectSaid(&list, 7, "FORMAT", palette.label);
        }

        test "an act that takes no press now has its word dim, and CANCEL has not" {
            var list: List = .empty;
            build(&list, .{ .words = &asking });
            try expectSaid(&list, 5, "CANCEL", palette.label);
            try expectSaid(&list, 7, "FORMAT", palette.dim);
        }

        test "ended by itself: the box says why across its middle, and has no button" {
            var list: List = .empty;
            build(&list, .{ .words = &asking, .ended = true });
            try testing.expectEqual(@as(usize, 2), list.items().len);
            try expectSaid(&list, 1, "THEDRIVEWASPULLED", palette.label);
        }

        test "every line at its longest is the box's largest, and one character or one line more does not fit" {
            const long: [line_chars + 1]u8 = @splat('W');
            const lines: [means_most + 1][]const u8 = @splat(long[0..line_chars]);
            const most: Words = .{ .what = long[0..line_chars], .means = lines[0..means_most], .act = long[0..act_chars], .ended = long[0..line_chars] };
            var list: List = .empty;
            build(&list, .{ .words = &most, .takes = true });
            try testing.expectEqual(@as(usize, worst.commands), list.items().len);
            try testing.expectEqual(@as(usize, worst.glyphs), list.placed().len);
            for ([_]Words{
                .{ .what = &long, .act = "A" },
                .{ .what = "A", .act = long[0 .. act_chars + 1] },
                .{ .what = "A", .act = "A", .ended = &long },
                .{ .what = "A", .act = "A", .means = &.{&long} },
                .{ .what = "A", .act = "A", .means = &lines },
            }) |words| try testing.expect(!words.fit());
        }
    };
}
