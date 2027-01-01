//! The cursor a pointing device moves: an arrow, its tip at the cursor's place, drawn last,
//! over everything. It is fills alone, a row of pixels each: the whole arrow in the ground's
//! ink, then over it, in the text's ink, the arrow less its outermost pixels. So an edge a
//! pixel wide stands round it, and it shows on light and on dark.
const std = @import("std");
const draw = @import("../root.zig").draw;

pub fn Of(comptime N: type) type {
    return struct {
        const layout = N.layout;
        const palette = N.palette;
        const List = N.screen.List;

        /// The pixel the arrow's tip is on, a pixel of the panel (`ui.cursor`).
        pub const Place = @import("../ui/input.zig").Input.Place;

        /// The arrow's rows from its tip down, each from the tip's column: how many pixels.
        /// Its left side is upright; its right widens a pixel a row, then closes two a row.
        const edge = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 10, 8, 6, 4, 2 };

        /// The rows inside the edge, each from the column after the tip's: the pixels whose
        /// four neighbours are all the arrow's.
        const inside = made: {
            var widths: [edge.len]u8 = @splat(0);
            for (1..edge.len - 1) |j| widths[j] = @min(edge[j] - 1, edge[j - 1], edge[j + 1]) -| 1;
            break :made widths;
        };

        /// The commands of the arrow when none of it is past the panel's edge: a fill a row
        /// of the edge's, and one a row of the inside's that has a pixel.
        pub const worst = struct {
            pub const commands = edge.len + edge.len - std.mem.count(u8, &inside, &.{0});
            pub const glyphs = 0;
        };

        /// The arrow with its tip at `at`, written into `list` over what it holds. What of
        /// it is past the panel's right or bottom edge is not drawn.
        pub fn build(list: *List, at: Place) void {
            rows(list, at.x, at.y, &edge, palette.background);
            rows(list, @as(i32, at.x) + 1, at.y, &inside, palette.label);
        }

        /// A row of pixels for each of `widths`, down from x, y, cut at the panel's right and
        /// bottom edges.
        fn rows(list: *List, x: i32, y: i32, widths: []const u8, ink: draw.Ink) void {
            if (x >= layout.panel_width) return;
            for (widths, 0..) |w, j| {
                const row = y + @as(i32, @intCast(j));
                if (row >= layout.panel_height) return;
                list.fill(.{ .x = @intCast(x), .y = @intCast(row), .w = @intCast(@min(w, layout.panel_width - x)), .h = 1 }, ink, draw.cmd.whole);
            }
        }

        const testing = std.testing;

        /// The ink of each pixel of a list's fills, in a box of pixels from `from`; null
        /// where none is.
        fn Painted(comptime w: usize, comptime h: usize) type {
            return [h][w]?draw.Ink;
        }
        fn painted(comptime w: usize, comptime h: usize, list: *const List, from: Place) Painted(w, h) {
            var pixels: Painted(w, h) = @splat(@splat(null));
            for (list.items()) |item| {
                std.debug.assert(item.op == .fill and item.cover == draw.cmd.whole);
                for (0..item.rect.h) |dy| for (0..item.rect.w) |dx| {
                    const x: usize = @intCast(@as(i32, item.rect.x) + @as(i32, @intCast(dx)) - from.x);
                    const y: usize = @intCast(@as(i32, item.rect.y) + @as(i32, @intCast(dy)) - from.y);
                    pixels[y][x] = item.ink;
                };
            }
            return pixels;
        }

        test "the arrow's tip is at the place; its edge is a pixel of the ground's ink round the text's, and nothing is left of the tip or above it" {
            const at: Place = .{ .x = 100, .y = 50 };
            var list: List = .empty;
            build(&list, at);
            try testing.expectEqual(@as(usize, worst.commands), list.items().len);
            try testing.expectEqual(@as(usize, 0), list.placed().len);
            try testing.expectEqual(draw.Rect{ .x = 100, .y = 50, .w = 1, .h = 1 }, list.items()[0].rect);
            // the arrow as docs/spec/scene.md states it: 31 fills, 12 pixels wide and 17 high
            try testing.expectEqual(@as(usize, 31), worst.commands);
            var wide: i32 = 0;
            var high: i32 = 0;
            for (list.items()) |item| {
                wide = @max(wide, @as(i32, item.rect.x) + item.rect.w - at.x);
                high = @max(high, @as(i32, item.rect.y) + item.rect.h - at.y);
            }
            try testing.expectEqual(@as(i32, 12), wide);
            try testing.expectEqual(@as(i32, 17), high);
            // a box a pixel wider than the arrow each way: a fill outside it fails the cast
            const w = comptime std.mem.max(u8, &edge) + 2;
            const h = edge.len + 2;
            const pixels = painted(w, h, &list, .{ .x = at.x - 1, .y = at.y - 1 });
            try testing.expectEqual(@as(?draw.Ink, palette.background), pixels[1][1]);
            // nothing is left of the tip or above it, and the box's own edge is clear all round
            for (0..h) |y| try testing.expect(pixels[y][0] == null and pixels[y][w - 1] == null);
            for (0..w) |x| try testing.expect(pixels[0][x] == null and pixels[h - 1][x] == null);
            var light: usize = 0;
            for (0..h) |y| for (0..w) |x| {
                const ink = pixels[y][x] orelse continue;
                const round = [_]?draw.Ink{ pixels[y - 1][x], pixels[y + 1][x], pixels[y][x - 1], pixels[y][x + 1] };
                const open = std.mem.indexOfScalar(?draw.Ink, &round, null) != null;
                // the text's ink touches nothing outside the arrow; the ground's ink does
                try testing.expect(ink == palette.background or ink == palette.label);
                try testing.expectEqual(ink == palette.background, open);
                light += @intFromBool(ink == palette.label);
            };
            try testing.expect(light > 0);
        }

        test "at the panel's right and bottom edges what is past them is not drawn" {
            var list: List = .empty;
            build(&list, .{ .x = layout.panel_width - 1, .y = layout.panel_height - 1 });
            try testing.expectEqual(@as(usize, 1), list.items().len);
            try testing.expectEqual(draw.Rect{ .x = layout.panel_width - 1, .y = layout.panel_height - 1, .w = 1, .h = 1 }, list.items()[0].rect);
            list.reset();
            build(&list, .{ .x = layout.panel_width - 5, .y = layout.panel_height - 9 });
            try testing.expect(list.items().len > 1 and list.items().len < worst.commands);
            for (list.items()) |item| {
                try testing.expect(@as(i32, item.rect.x) + item.rect.w <= layout.panel_width);
                try testing.expect(@as(i32, item.rect.y) + item.rect.h <= layout.panel_height);
            }
            try testing.expectEqual(@as(u32, 0), list.dropped);
        }
    };
}
