//! The file browser, in the same panel as settings: its first page the sources (each USB
//! socket's drive and the desktop), then a source's folders. Rows are selected by the
//! controller; the page is a `browser.Page`, which the program's side makes from what it
//! lists. No file is opened here.
const std = @import("std");
const core = @import("../root.zig");
const draw = core.draw;
const Fault = core.files.Fault;
const limits = core.constants.browser;
const Page = core.browser.Page;
const Row = core.browser.Row;
const Standing = core.browser.Standing;
const What = core.browser.What;

pub fn Of(comptime N: type) type {
    return struct {
        const layout = N.layout;
        const targets = N.targets;
        const palette = N.palette;
        const face = N.face;
        const cell = N.cell;
        const List = N.screen.List;

        const whole = draw.cmd.whole;

        pub const Shown = struct { selection: targets.Browser, page: *const Page };

        /// Each button's word.
        const button_words: std.enums.EnumArray(targets.BrowserPart, []const u8) = .init(.{
            .up = "UP",
            .open = "OPEN",
            .previous = "PREV",
            .next = "NEXT",
            .refresh = "REFRESH",
            .close = "CLOSE",
        });

        /// What a row is, at its right end: a folder or a file; a present drive's `EJECT`,
        /// which is a target; an ejected one's `EJECTED` (it may be pulled); whether the
        /// desktop is reached. The five other states of a drive are drawn as an empty socket
        /// until their words are chosen (docs/spec/browser.md): here alone.
        fn said(what: What) []const u8 {
            return switch (what) {
                .folder => "DIR",
                .file => "FILE",
                .drive => |standing| switch (standing) {
                    .present => "EJECT",
                    .ejected => standing.word(),
                    .absent, .checking, .refused, .mounting, .leaving, .stuck => Standing.absent.word(),
                },
                .desktop => |is| if (is) "PRESENT" else "NO SERVER",
            };
        }

        /// Every word a row's end may have: what each thing a row can be is said by.
        const end_words = every: {
            var all: []const []const u8 = &.{};
            for (std.enums.values(std.meta.Tag(What))) |what| switch (what) {
                .folder => all = all ++ .{said(.folder)},
                .file => all = all ++ .{said(.file)},
                .drive => for (std.enums.values(Standing)) |standing| {
                    all = all ++ .{said(.{ .drive = standing })};
                },
                .desktop => all = all ++ .{ said(.{ .desktop = true }), said(.{ .desktop = false }) },
            };
            break :every all;
        };

        fn ejects(what: What) bool {
            return what == .drive and what.drive == .present;
        }

        /// What the browser says in its first row in place of the rows.
        const reading = "READING FILES";
        const empty = "EMPTY FOLDER";
        const none_shown = "NAMES CANNOT BE SHOWN - RENAME THEM ON A COMPUTER";
        /// Why a folder was not read, and what a person can do.
        const fault_words: std.enums.EnumArray(Fault, []const u8) = .init(.{
            .gone = "NO LONGER THERE - CHECK THE DRIVE OR THE DESKTOP",
            .late = "NO ANSWER IN TIME - PRESS REFRESH TO TRY AGAIN",
            .not_found = "FOLDER NOT FOUND - PRESS UP",
            .not_a_file = "NOT A FOLDER - PRESS UP",
            .no_space = "NO SPACE LEFT - MAKE ROOM ON THE DRIVE",
            .read_only = "THE DRIVE CANNOT BE WRITTEN",
            .refused = "FOLDER CANNOT BE OPENED - PRESS REFRESH OR UP",
            .failing = "READ FAILED - PRESS REFRESH TO TRY AGAIN",
        });

        /// Where the page stands and what is not shown, at the right end of the path's line:
        /// "33-64 OF 900  2 NOT SHOWN". The page's rows are not none where it stands somewhere.
        const beside_most = "65535-65535 OF 65535  65535 NOT SHOWN".len;
        fn beside(page: *const Page, into: *[beside_most]u8) []const u8 {
            var out: std.Io.Writer = .fixed(into);
            if (page.stands) |s| if (page.rows.len != 0) out.print("{d}-{d} OF {d}", .{ s.first + 1, s.first + page.rows.len, s.total }) catch unreachable;
            if (page.passed_over != 0) out.print("{s}{d} NOT SHOWN", .{ if (out.end != 0) "  " else "", page.passed_over }) catch unreachable;
            return out.buffered();
        }

        /// The line saying where the browser is, across the menu inside its space; a row's name,
        /// from a cell in from its left to a cell short of its right end. Each as many characters
        /// as fit, which is what is kept of a longer one.
        const where_w = targets.menu.w - 2 * layout.menu_pad;
        const name_w = targets.browserRow(0).w - layout.browser_row_end - 2 * face.advance;
        const where_chars = where_w / face.advance;
        const name_chars = name_w / face.advance;

        fn longest(words: []const []const u8) usize {
            var most: usize = 0;
            for (words) |w| most = @max(most, w.len);
            return most;
        }

        fn total(words: []const []const u8) usize {
            var sum: usize = 0;
            for (words) |w| sum += w.len;
            return sum;
        }

        comptime {
            std.debug.assert(longest(end_words) * face.advance <= layout.browser_row_end);
            const messages = fault_words.values ++ [_][]const u8{ reading, empty, none_shown };
            std.debug.assert(longest(&messages) <= name_chars + longest(end_words));
            std.debug.assert(beside_most + 2 < where_chars);
        }

        pub const worst = struct {
            /// The panel; each button's cell and word; the line saying where, and what is beside
            /// it in the same width; each row's cell, name, end and what it is; the chosen row's
            /// mark.
            pub const commands = 1 + 2 * button_words.values.len + 2 + 4 * targets.browser_rows_fit + 1;
            pub const glyphs = total(&button_words.values) + where_chars + targets.browser_rows_fit * (name_chars + longest(end_words));
        };

        pub fn build(list: *List, shown: Shown) void {
            const page = shown.page;
            std.debug.assert(page.rows.len <= limits.rows_most);
            list.fill(cell.rect(targets.menu), palette.panel, whole);
            for (std.enums.values(targets.BrowserPart)) |part| {
                const r = cell.rect(targets.browserButton(part));
                list.fill(r, palette.cell, whole);
                cell.centred(list, r, button_words.get(part), if (enabled(part, shown)) palette.label else palette.dim);
            }
            const where = page.path orelse "SOURCES";
            const where_x = targets.menu.x + layout.menu_pad;
            const where_y = targets.browser_rows_top - layout.menu_row;
            var beside_store: [beside_most]u8 = undefined;
            const right = if (page.state == .ready and !shown.selection.pending) beside(page, &beside_store) else "";
            const right_w: u16 = @intCast(right.len * face.advance);
            list.text(&face.face, where_x, where_y, where, if (right_w == 0) where_w else where_w - right_w - 2 * face.advance, palette.dim, whole);
            list.text(&face.face, where_x + @as(i16, @intCast(where_w - right_w)), where_y, right, right_w, palette.dim, whole);
            const message: ?[]const u8 = if (shown.selection.pending) reading else switch (page.state) {
                .reading => reading,
                .failed => |fault| fault_words.get(fault),
                .ready => if (page.rows.len != 0) null else if (page.passed_over != 0) none_shown else empty,
            };
            if (message) |m| {
                cell.centred(list, cell.rect(targets.browserRow(0)), m, palette.dim);
                return;
            }
            const first = if (shown.selection.generation == page.generation) @min(shown.selection.scroll, page.rows.len -| 1) else 0;
            for (0..targets.browser_rows_fit) |n| {
                const index = first + n;
                if (index >= page.rows.len) break;
                const row = &page.rows[index];
                const r = cell.rect(targets.browserRow(@intCast(n)));
                list.fill(r, palette.cell, whole);
                const chosen = chosenAt(shown, @intCast(n));
                const y = r.y + @as(i16, @intCast((r.h - face.line) / 2));
                list.text(&face.face, r.x + face.advance, y, row.name.slice(), name_w, if (chosen) palette.chosen else palette.label, whole);
                // a present stick's EJECT is a target: in a cell of its own, in the label's ink
                const end = cell.rect(targets.browserRowEnd(@intCast(n)));
                const eject = ejects(row.what);
                if (eject) list.fill(end, palette.panel, whole);
                // the whole row's foot, over a stick's own cell too
                if (chosen) cell.mark(list, r);
                cell.centred(list, end, said(row.what), if (eject) palette.label else palette.dim);
            }
        }

        /// Whether the row `n` from the top of those shown is drawn as the one chosen. The
        /// page and the choice are published apart and can arrive in either order, so no row
        /// is while the choice is of another generation's page, and none while the page's
        /// rows are not what is drawn.
        pub fn chosenAt(shown: Shown, n: u8) bool {
            const page = shown.page;
            const choice = shown.selection;
            return page.state == .ready and !choice.pending and choice.generation == page.generation and choice.selected < page.rows.len and choice.scroll +| n == choice.selected;
        }

        /// Whether that row is the one chosen and its right end ejects a stick.
        pub fn ejectsAt(shown: Shown, n: u8) bool {
            return chosenAt(shown, n) and ejects(shown.page.rows[shown.selection.selected].what);
        }

        fn enabled(part: targets.BrowserPart, shown: Shown) bool {
            const page = shown.page;
            if (shown.selection.pending) return part == .close;
            return switch (part) {
                .close => true,
                .refresh => page.path != null,
                .up => page.up,
                .previous => page.state == .ready and page.before,
                .next => page.state == .ready and page.after,
                .open => page.state == .ready and shown.selection.generation == page.generation and shown.selection.selected < page.rows.len and page.rows[shown.selection.selected].opens(),
            };
        }

        const testing = std.testing;

        /// The tests' first page: its rows in the sources' order, two sockets and the desktop.
        const sources = [_]Row{ .{ .name = .cut("USB 1"), .what = .{ .drive = .present } }, .{ .name = .cut("USB 2"), .what = .{ .drive = .absent } }, .{ .name = .cut("DESKTOP"), .what = .{ .desktop = false } } };

        test "OPEN enters a row that opens, in the page selected; UP and REFRESH as the page has them; only CLOSE while a request is pending" {
            const page: Page = .{ .generation = 3, .rows = &sources };
            try testing.expect(enabled(.open, .{ .selection = .{ .generation = 3, .selected = 0 }, .page = &page }));
            try testing.expect(!enabled(.open, .{ .selection = .{ .generation = 3, .selected = 1 }, .page = &page }));
            try testing.expect(!enabled(.open, .{ .selection = .{ .generation = 2, .selected = 0 }, .page = &page }));
            try testing.expect(!enabled(.up, .{ .selection = .{ .generation = 3 }, .page = &page }));
            try testing.expect(!enabled(.refresh, .{ .selection = .{ .generation = 3 }, .page = &page }));
            const folder: Page = .{ .generation = 3, .path = "USB 1/a folder", .up = true, .rows = &sources };
            try testing.expect(enabled(.up, .{ .selection = .{ .generation = 3 }, .page = &folder }));
            try testing.expect(enabled(.refresh, .{ .selection = .{ .generation = 3 }, .page = &folder }));
            try testing.expect(!enabled(.open, .{ .selection = .{ .generation = 3, .selected = 0, .pending = true }, .page = &page }));
            try testing.expect(enabled(.close, .{ .selection = .{ .generation = 3, .pending = true }, .page = &page }));
        }

        test "the first page: SOURCES, each source and what it is at its right, a present stick's EJECT in a cell of its own" {
            var list: List = .empty;
            build(&list, .{ .selection = .{ .generation = 3 }, .page = &.{ .generation = 3, .rows = &sources } });
            try testing.expectEqual(@as(u32, 0), list.dropped);
            const end = cell.rect(targets.browserRowEnd(0));
            var eject_cell = false;
            for (list.items()) |item| {
                if (item.op == .fill and item.ink == palette.panel and std.meta.eql(item.rect, end)) eject_cell = true;
            }
            try testing.expect(eject_cell);
        }

        test "each thing a row can be has its word, and a present drive's EJECT alone a cell of its own in the label's ink" {
            const Case = struct { What, []const u8 };
            const cases = [_]Case{
                .{ .folder, "DIR" },                  .{ .file, "FILE" },
                .{ .{ .desktop = true }, "PRESENT" }, .{ .{ .desktop = false }, "NO SERVER" },
                .{ .{ .drive = .present }, "EJECT" }, .{ .{ .drive = .ejected }, "EJECTED" },
                .{ .{ .drive = .absent }, "EMPTY" },  .{ .{ .drive = .checking }, "EMPTY" },
                .{ .{ .drive = .refused }, "EMPTY" }, .{ .{ .drive = .mounting }, "EMPTY" },
                .{ .{ .drive = .leaving }, "EMPTY" }, .{ .{ .drive = .stuck }, "EMPTY" },
            };
            try testing.expectEqual(end_words.len, cases.len);
            const end = cell.rect(targets.browserRowEnd(0));
            for (cases) |case| {
                var list: List = .empty;
                build(&list, .{ .selection = .{}, .page = &.{ .rows = &.{.{ .name = .cut("a"), .what = case[0] }} } });
                const at = found(&list, case[1]) orelse return error.TestUnexpectedResult;
                var own_cell = false;
                var ink: ?draw.Ink = null;
                for (list.items()) |item| {
                    if (item.op == .fill and std.meta.eql(item.rect, end)) own_cell = item.ink == palette.panel;
                    if (item.op == .glyphs and std.meta.eql(item.rect, at)) ink = item.ink;
                }
                const ejecting = std.meta.eql(case[0], What{ .drive = .present });
                try testing.expectEqual(ejecting, own_cell);
                try testing.expectEqual(if (ejecting) palette.label else palette.dim, ink.?);
            }
        }

        test "a full navigator and both deck overlays fit; a stale page has no highlighted row" {
            const frame = N.screen;
            const overlays = N.overlay;
            const long: [limits.name_bytes]u8 = @splat('W');
            var rows: [limits.rows_most]Row = undefined;
            for (&rows) |*row| row.* = .{ .name = .cut(&long), .what = .file };
            const deep: [200]u8 = @splat('W');
            const most = std.math.maxInt(u16);
            const page: Page = .{ .generation = 8, .path = &deep, .rows = &rows, .stands = .{ .first = most - rows.len, .total = most }, .passed_over = most };
            const t = @import("testing.zig").t0;
            const up: overlays.PanelView = .{ .vinyl = .{ .locked = true }, .overlay = (N.overlay_times.Times{}).adjust(t) };
            var list: List = .empty;
            frame.build(&list, .{ .decks = .{ .views = &.{ .{}, .{} }, .panels = &.{ up, up } }, .browser = .{ .selection = .{ .generation = 8, .selected = 10, .scroll = 7 }, .page = &page }, .selection = .{ .kind = .browser_row_end, .index = 3 } }, .{ .lit_ns = t + std.time.ns_per_s, .refresh = 0 });
            try testing.expectEqual(@as(u32, 0), list.dropped);
            list.reset();
            build(&list, .{ .selection = .{ .generation = 7, .selected = 10, .scroll = 7 }, .page = &page });
            for (list.items()) |item| try testing.expect(item.ink != palette.chosen);
            try testing.expectEqual(@as(u32, 0), list.dropped);
        }

        /// The rectangle of the line saying `line`, or null where the frame says it nowhere.
        fn found(list: *const List, line: []const u8) ?draw.Rect {
            var alone: List = .empty;
            alone.text(&face.face, 0, 0, line, std.math.maxInt(u16), palette.dim, whole);
            for (list.items()) |item| {
                if (item.op != .glyphs) continue;
                const run = item.run();
                if (std.mem.eql(u8, std.mem.sliceAsBytes(list.placed()[run.first..][0..run.count]), std.mem.sliceAsBytes(alone.placed()))) return item.rect;
            }
            return null;
        }

        test "a folder not read says why; one with nothing to show says whether it is empty; each in the rows' place" {
            var list: List = .empty;
            const say = struct {
                fn one(l: *List, page: Page, line: []const u8) !void {
                    l.reset();
                    build(l, .{ .selection = .{}, .page = &page });
                    try testing.expect(found(l, line) != null);
                    try testing.expect(found(l, "a.wav") == null);
                }
            }.one;
            const rows = [_]Row{.{ .name = .cut("a.wav"), .what = .file }};
            try say(&list, .{ .path = "USB 1/", .state = .reading, .rows = &rows }, "READING FILES");
            try say(&list, .{ .path = "USB 1/", .state = .{ .failed = .late }, .rows = &rows }, "NO ANSWER IN TIME - PRESS REFRESH TO TRY AGAIN");
            try say(&list, .{ .path = "USB 1/", .state = .{ .failed = .not_found }, .rows = &rows }, "FOLDER NOT FOUND - PRESS UP");
            try say(&list, .{ .path = "USB 1/" }, "EMPTY FOLDER");
            try say(&list, .{ .path = "USB 1/", .passed_over = 3 }, "NAMES CANNOT BE SHOWN - RENAME THEM ON A COMPUTER");
            try testing.expect(found(&list, "3 NOT SHOWN") != null);
        }

        test "where the page stands and how many names are not shown end the path's line, which is cut short of them; neither while a request is pending" {
            const deep: [200]u8 = @splat('W');
            var rows: [limits.rows_most]Row = undefined;
            for (&rows) |*row| row.* = .{ .name = .cut("a.wav"), .what = .file };
            var page: Page = .{ .path = &deep, .rows = &rows, .stands = .{ .first = 32, .total = 900 } };
            var list: List = .empty;
            const line_end = targets.menu.x + layout.menu_pad + @as(i16, where_w);
            for ([_]struct { u16, []const u8 }{ .{ 0, "33-64 OF 900" }, .{ 2, "33-64 OF 900  2 NOT SHOWN" } }) |case| {
                page.passed_over = case[0];
                list.reset();
                build(&list, .{ .selection = .{}, .page = &page });
                const at = found(&list, case[1]).?;
                try testing.expectEqual(line_end, at.x + @as(i16, @intCast(at.w)));
                for (list.items()) |item| {
                    if (item.op == .glyphs and item.rect.y == at.y and item.rect.x < at.x)
                        try testing.expect(item.rect.x + @as(i16, @intCast(item.rect.w)) + 2 * face.advance <= at.x);
                }
            }
            // the last page's end is its last row
            page.stands = .{ .first = 896, .total = 900 };
            page.passed_over = 0;
            page.rows = rows[0..4];
            list.reset();
            build(&list, .{ .selection = .{}, .page = &page });
            try testing.expect(found(&list, "897-900 OF 900") != null);
            list.reset();
            build(&list, .{ .selection = .{ .pending = true }, .page = &page });
            try testing.expect(found(&list, "897-900 OF 900") == null);
        }

        test "the chosen row has the mark along its foot; a long name stops a cell short of the row's end" {
            const long: [limits.name_bytes]u8 = @splat('W');
            const rows = [_]Row{ .{ .name = .cut(&long), .what = .file }, .{ .name = .cut(&long), .what = .file } };
            var list: List = .empty;
            build(&list, .{ .selection = .{ .generation = 2, .selected = 1 }, .page = &.{ .generation = 2, .path = "DESKTOP", .rows = &rows } });
            const second = cell.rect(targets.browserRow(1));
            const end = targets.browserRowEnd(1);
            var marked = false;
            for (list.items()) |item| {
                if (item.ink == palette.chosen and item.op == .fill) {
                    try testing.expectEqual(second.y + @as(i16, @intCast(second.h)) - 2, item.rect.y);
                    marked = true;
                }
                if (item.op == .glyphs and item.rect.y > second.y and item.rect.y < second.y + @as(i16, @intCast(second.h)) and item.rect.x < end.x)
                    try testing.expect(item.rect.x + @as(i16, @intCast(item.rect.w)) + face.advance <= end.x);
            }
            try testing.expect(marked);
            try testing.expectEqual(@as(u32, 0), list.dropped);
        }
    };
}
