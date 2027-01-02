//! A picture of each screen: `zig build pictures` builds every case below with the scene, at
//! the layout its tests are made at, draws it by the reference painter and writes it as a PNG
//! to zig-out/pictures. A program of the host's, for looking at the design; no display and no
//! machine is asked. docs/spec/scene.md, Pictures.
const std = @import("std");
const core = @import("zlktr_core");

const draw = core.draw;
const Scene = core.scene.TestScene;
const layout = Scene.layout;
const screen = Scene.screen;
const Frames = u32;

/// What one picture is of: what `screen.build` is given.
const Case = struct {
    /// The file's name, without its end.
    name: []const u8,
    decks: [2]Scene.decks.DeckView = .{ .{}, .{} },
    menu: ?Scene.menu.Shown = null,
    browser: ?Scene.browser.Shown = null,
    pairing: ?Scene.pairing.Pairing = null,
    question: ?Scene.question.Shown = null,
    progress: ?Scene.progress.Shown = null,
    /// A program's that has no decks.
    alone: bool = false,
    panels: [2]Scene.overlay.PanelView = .{ .{}, .{} },
    /// What the selection's mark is on, while it shows.
    mark: ?core.ui.Target = null,
    /// The ground alone.
    dark: bool = false,
    /// The beat pulse in each of its states, on no screen: none shows it yet.
    pulses: bool = false,
};

const second = layout.rate;
/// The made-up track: three minutes at 128 beats a minute, its first beat a quarter second in.
const track_frames: Frames = 180 * second;
const beats_a_minute = 128;
const beat = second * 60 / beats_a_minute;
const first_beat = second / 4;
const grid: core.model.grid.Grid = .{ .grid = core.model.grid.Anchors.of(&.{first_beat}, &.{0}, core.units.beatFramesFromMicroBpm(second, beats_a_minute * 1_000_000)) catch unreachable };

/// Where beat `n` is: the grid's own whole frame, rounded up, since a beat is no whole number
/// of them.
fn onBeat(n: Frames) Frames {
    return first_beat + (n * (second * 60) + beats_a_minute - 1) / beats_a_minute;
}

/// The pictures' colours: the palette's, and after them the design's dark ones for the pulse,
/// which the palette has not: the ring's, the first segment's and the edge's.
const built_in = Scene.palette.built_in;
const inks = built_in ++ [_]core.units.Colour{ .rgb(0x41, 0xE8, 0xCA), .rgb(0xFF, 0xBE, 0x3D), .rgb(0x0F, 0x0F, 0x0F) };

/// When every frame is lit, and what came before it.
const lit_ns = 100 * std.time.ns_per_s;
const frame: screen.Frame = .{ .lit_ns = lit_ns, .refresh = 0 };
const whole_panel = (Scene.overlay_times.Times{}).adjust(lit_ns - Scene.overlay_times.pop_ns);

const format: Scene.question.Words = .{
    .what = "FORMAT THE DRIVE IN USB 2",
    .means = &.{ "EVERYTHING ON IT IS LOST", "SUMMER SETS", "15,931,539,456 BYTES, TABLE 5A3C91E0", "IT IS THEN EMPTY AND MADE READY FOR THE PLAYER" },
    .act = "FORMAT",
    .ended = "THE DRIVE WAS PULLED",
};

const playing: Scene.decks.DeckView = .{
    .name = "FIRST TRACK",
    .playing = true,
    .tempo_ppm = 12_500,
    .overview = true,
    .detail = true,
    .at = onBeat(130) + beat / 3,
    .frames = track_frames,
    .cue = onBeat(128),
    .grid = &grid,
    .pads = .hot_cue,
    .quantize = true,
};
const paused: Scene.decks.DeckView = .{
    .name = "SECOND TRACK WITH A NAME TOO LONG FOR ITS ROOM",
    .tempo_ppm = -31_000,
    .overview = true,
    .detail = true,
    .at = onBeat(32),
    .frames = track_frames,
    .cue = onBeat(32),
    .grid = &grid,
    .slip = true,
};

fn with(deck: Scene.decks.DeckView, change: anytype) Scene.decks.DeckView {
    var it = deck;
    for (std.meta.fieldNames(@TypeOf(change))) |name| @field(it, name) = @field(change, name);
    return it;
}

const marked = with(playing, .{
    .loop = @as(@FieldType(Scene.decks.DeckView, "loop"), .{ .state = .looping, .in = onBeat(128), .out = onBeat(132) }),
    .loop_beats = @as(?i8, 2),
    .hot = [_]?Frames{ onBeat(127), onBeat(131), null, onBeat(200), null, null, null, null },
    .pads = @as(?@typeInfo(@FieldType(Scene.decks.DeckView, "pads")).optional.child, .beat_loop),
});

const tabs = [_][]const u8{ "DECK", "MIXER", "SYSTEM", "INFO", "NETWORK" };
const mixer_rows = [_]Scene.menu.Row{
    .{ .label = "OUTPUT" },
    .{ .label = "LIMITER", .value = "ON", .touch = true },
    .{ .label = "MASTER", .value = "0DB", .touch = true },
    .{ .label = "NOT HAD", .value = "--", .dim = true },
};

/// A folder's first page: as many rows as a page holds.
const folder_rows = named_rows ++ more_rows;
const named_rows = [_]core.browser.Row{
    .{ .name = .cut("A FOLDER"), .what = .folder },
    .{ .name = .cut("ANOTHER FOLDER"), .what = .folder },
    .{ .name = .cut("first track.wav"), .what = .file },
    .{ .name = .cut("second track.flac"), .what = .file },
    .{ .name = .cut("a track whose name is longer than the room a row of the browser has for it.mp3"), .what = .file },
    .{ .name = .cut("third track.wav"), .what = .file },
};
const more_rows = blk: {
    var rows: [core.constants.browser.rows_most - named_rows.len]core.browser.Row = undefined;
    for (&rows, named_rows.len + 1..) |*row, n| row.* = .{ .name = .cut(std.fmt.comptimePrint("track {d}.wav", .{n})), .what = .file };
    break :blk rows;
};
const device_rows = [_]core.browser.Row{
    .{ .name = .cut("USB 1"), .what = .{ .drive = .present } },
    .{ .name = .cut("USB 2"), .what = .{ .drive = .absent } },
    .{ .name = .cut("DESKTOP"), .what = .{ .desktop = true } },
};

const both: [2]Scene.decks.DeckView = .{ playing, paused };

const cases = [_]Case{
    .{ .name = "decks-empty" },
    .{ .name = "decks", .decks = both },
    .{ .name = "decks-loop-and-hot-cues", .decks = .{ marked, paused } },
    .{ .name = "decks-loading-and-refused", .decks = .{ with(playing, .{ .next = @as(Scene.decks.Next, .{ .loading = "third track.wav" }) }), .{ .next = .{ .refused = .no_stick } } } },
    .{ .name = "decks-refused", .decks = .{ with(playing, .{ .said = @as(core.ui.Said, .{ .refused = .full }) }), with(paused, .{ .said = @as(core.ui.Said, .{ .refused = .out_of_track }) }) } },
    .{ .name = "browser-stop-let-go", .decks = .{ with(playing, .{ .said = .keep_stop }), with(paused, .{ .said = .keep_stop }) }, .browser = .{ .selection = .{}, .page = &.{ .rows = &device_rows } } },
    .{ .name = "panel", .decks = both, .panels = .{ .{ .overlay = whole_panel }, .{} } },
    .{ .name = "panel-mark", .decks = both, .panels = .{ .{ .overlay = whole_panel }, .{} }, .mark = .{ .kind = .part, .index = @backingInt(Scene.targets.Part.turntable) } },
    .{ .name = "block-mark", .decks = both, .mark = .{ .kind = .opener } },
    .{ .name = "panel-locked", .decks = both, .panels = .{ .{}, .{ .vinyl = .{ .locked = true }, .overlay = whole_panel } } },
    .{ .name = "menu", .decks = both, .menu = .{ .tabs = &tabs, .tab = 1, .rows = &mixer_rows } },
    .{ .name = "menu-mark", .decks = both, .menu = .{ .tabs = &tabs, .tab = 1, .rows = &mixer_rows }, .mark = .{ .kind = .menu_row, .index = 1 } },
    .{ .name = "browser-devices", .decks = both, .browser = .{ .selection = .{}, .page = &.{ .rows = &device_rows } } },
    .{ .name = "browser-devices-mark", .decks = both, .browser = .{ .selection = .{}, .page = &.{ .rows = &device_rows } }, .mark = .{ .kind = .browser_row_end } },
    .{ .name = "browser-folder", .decks = both, .browser = .{ .selection = .{ .selected = 2 }, .page = &.{ .path = "USB 1/MUSIC", .up = true, .after = true, .rows = &folder_rows, .stands = .{ .first = 0, .total = 120 } } } },
    .{ .name = "browser-folder-mark", .decks = both, .browser = .{ .selection = .{ .selected = 2 }, .page = &.{ .path = "USB 1/MUSIC", .up = true, .after = true, .rows = &folder_rows, .stands = .{ .first = 0, .total = 120 } } }, .mark = .{ .kind = .browser_row, .index = 2 } },
    .{ .name = "browser-empty", .decks = both, .browser = .{ .selection = .{}, .page = &.{ .path = "USB 1/NOTHING", .up = true } } },
    .{ .name = "browser-reading", .decks = both, .browser = .{ .selection = .{}, .page = &.{ .state = .reading, .path = "USB 1/MUSIC", .up = true } } },
    .{ .name = "pairing", .decks = both, .pairing = .{ .code = .{ 1, 2, 3, 4, 5, 6 }, .until_ns = lit_ns + 30 * std.time.ns_per_s, .tries = 3 } },
    .{ .name = "pairing-mark", .decks = both, .pairing = .{ .code = .{ 1, 2, 3, 4, 5, 6 }, .until_ns = lit_ns + 30 * std.time.ns_per_s, .tries = 3 }, .mark = .{ .kind = .pairing } },
    .{ .name = "pairing-ended", .decks = both, .pairing = .{ .ended = .expired, .ended_ns = lit_ns } },
    .{ .name = "question", .decks = both, .menu = .{ .tabs = &tabs, .tab = 1, .rows = &mixer_rows }, .question = .{ .words = &format, .takes = true }, .mark = .{ .kind = .question } },
    .{ .name = "question-guarded", .decks = both, .question = .{ .words = &format } },
    .{ .name = "question-under-a-panel", .decks = both, .panels = .{ .{ .overlay = whole_panel }, .{} }, .question = .{ .words = &format } },
    .{ .name = "question-ended", .decks = both, .question = .{ .words = &format, .ended = true } },
    .{ .name = "menu-alone", .alone = true, .menu = .{ .tabs = &tabs, .tab = 1, .rows = &mixer_rows } },
    .{ .name = "progress", .alone = true, .progress = .{
        .heading = "INITIALISE THE DRIVE IN USB 2",
        .keep = "KEEP THE UNIT ON AND THE DRIVE IN",
        .step = "STEP 3 OF 3  READS THE FILES",
        .bar = .{ .done = 1_204, .of = 4_096 },
        .figures = "1,204 OF 4,096 FILES, 3 COULD NOT BE READ",
        .said = &.{"NOTHING NEW FOR 12 S"},
        .is = .stoppable,
        .takes = true,
    }, .mark = .{ .kind = .progress, .index = @backingInt(Scene.targets.ProgressPart.stop) } },
    .{ .name = "progress-stopping", .alone = true, .progress = .{ .heading = "INITIALISE THE DRIVE IN USB 2", .keep = "KEEP THE UNIT ON AND THE DRIVE IN", .step = "STEP 3 OF 3  READS THE FILES", .bar = .{ .done = 1_204, .of = 4_096 }, .figures = "1,204 OF 4,096 FILES", .is = .stopping } },
    .{ .name = "progress-ended", .alone = true, .progress = .{
        .heading = "UPDATE",
        .said = &.{ "STOPPED. THE UNIT WAS CHANGED", "THE STICK WAS PULLED", "START THE UPDATE AGAIN HERE. IT GOES ON FROM WHAT THE UNIT HOLDS", "UNTIL IT IS DONE THE UNIT MAY START THIS MENU AND NOT THE PLAYER" },
        .is = .ended,
        .takes = true,
    } },
    .{ .name = "dark", .dark = true },
    .{ .name = "beat-pulse", .pulses = true },
};

/// The beat pulse: a row for each signature, and along it five places round its bar,
/// then the one as it is taken and not said, lit and not, a speed too fast to see, and no
/// beats. The lower half of each row lies over a lane's colour. Beside them one of each
/// signature at four times the size.
fn pulses(list: *screen.List) void {
    const of: Scene.pulse.Inks = .{ .segment = built_in.len, .one = built_in.len + 1, .edge = built_in.len + 2 };
    const signature = core.timing.Signature;
    const all = [_]signature{
        .{ .count = 3, .unit = 4, .units_a_beat = 1 },
        .common,
        .{ .count = 6, .unit = 8, .units_a_beat = 3, .groups = .{ 3, 3, 0, 0, 0, 0, 0, 0 } },
        .{ .count = 7, .unit = 8, .units_a_beat = 2, .groups = .{ 2, 2, 3, 0, 0, 0, 0, 0 } },
    };
    list.fill(.{ .x = 0, .y = 0, .w = layout.panel_width, .h = layout.panel_height }, Scene.palette.column, draw.cmd.whole);
    for (all, 0..) |s, row| {
        const y: i16 = @intCast(10 + 58 * row);
        list.fill(.{ .x = 0, .y = y + 24, .w = 560, .h = 24 }, Scene.palette.lane, draw.cmd.whole);
        for (0..9) |n| {
            const in_bar: core.units.Beats = switch (n) {
                0...4 => @divFloor(s.bar() * @as(core.units.Beats, @intCast(n)), 5),
                6 => @divFloor(s.bar(), 2),
                else => 0,
            };
            const heard: ?Scene.pulse.Heard = if (n == 8) null else .{
                .bar = .{ .number = 0, .place = s.place(in_bar), .signature = s, .one = if (n == 5 or n == 6) .taken else .set },
                .travel = if (n == 7) core.units.beat else 0,
            };
            Scene.pulse.build(list, .{ .x = @intCast(10 + 60 * n), .y = y, .w = 48, .h = 48 }, heard, of, .{});
        }
        Scene.pulse.build(list, .{ .x = @intCast(4 + 198 * row), .y = 262, .w = 192, .h = 192 }, .{
            .bar = .{ .number = 0, .place = s.place(@divFloor(s.bar() * @as(core.units.Beats, @intCast(2 * row + 1)), 9)), .signature = s, .one = if (row == 1) .taken else .set },
        }, of, .{});
    }
}

/// A made-up track's waveform: a hit on each beat that dies away, a lighter one between two,
/// and in each 128 beats the last 32 with no low sound. `covers` frames from `from`.
fn sound(from: Frames, covers: Frames) draw.wave.Column {
    if (from + covers <= first_beat) return .{ .peak = 0, .low = 0, .mid = 0, .high = 0 };
    const at = from -| first_beat;
    const n = at * beats_a_minute / (second * 60);
    const in_beat = sinceHit(at, covers, beats_a_minute);
    const in_half = sinceHit(at, covers, 2 * beats_a_minute);
    const quiet = n / 32 % 4 == 3;
    const low: Frames = if (quiet) 0 else 255 - @min(255, in_beat * 400 / beat);
    const high: Frames = 200 - @min(200, in_half * 900 / beat);
    const mid: Frames = 60 + n % 8 * 12;
    return .{ .peak = @intCast(@max(low * 15 / 16, high * 5 / 8, mid)), .low = @intCast(low), .mid = @intCast(mid), .high = @intCast(high) };
}

/// How long before `at` the last of `a_minute` even hits was, or none where one falls in the
/// `covers` frames from it: a stretch is as loud as its loudest frame.
fn sinceHit(at: Frames, covers: Frames, a_minute: Frames) Frames {
    const n = at * a_minute / (second * 60);
    const next = (n + 1) * (second * 60) / a_minute;
    return if (at + covers > next) 0 else at - n * (second * 60) / a_minute;
}

const overview_columns = core.constants.waveform.overview_columns;
const rows_per_second = core.constants.waveform.detail_rows_per_second;
const track_rows = core.model.waveform.rowAt(track_frames - 1, second, rows_per_second) + 1;

/// The track's waveforms, each row and column of them made.
const Track = struct {
    overview: [overview_columns]draw.wave.Column,
    rows: [track_rows]draw.wave.Column,
    made: [std.math.divCeil(usize, track_rows, @bitSizeOf(usize)) catch unreachable]usize,

    fn make(track: *Track) void {
        for (&track.overview, 0..) |*column, i| {
            const from: u64 = @as(u64, i) * track_frames / overview_columns;
            column.* = sound(@intCast(from), track_frames / overview_columns);
        }
        for (&track.rows, 0..) |*row, i| {
            const from = core.model.waveform.rowFrame(@intCast(i), second, rows_per_second);
            const to = core.model.waveform.rowFrame(@intCast(i + 1), second, rows_per_second);
            row.* = sound(@intCast(from), @intCast(to - from));
        }
        @memset(&track.made, std.math.maxInt(usize));
    }

    /// The frame's waveforms by their numbers: each deck has this track.
    fn sources(track: *const Track) [Scene.decks.sources]draw.wave.Source {
        var all: [Scene.decks.sources]draw.wave.Source = undefined;
        for (std.enums.values(layout.Deck)) |deck| {
            all[Scene.decks.overviewSource(deck)] = .{ .whole = .{ .filled = overview_columns, .columns = &track.overview } };
            all[Scene.decks.scrollSource(deck)] = .{ .window = .{ .key = 0, .first = 0, .group = Scene.decks.lane_group, .columns = &track.rows, .made = &track.made } };
        }
        return all;
    }
};

const Picture = draw.reference.Picture;

/// A case as pixels, over whatever `picture` held.
fn paint(picture: Picture, case: Case, track: *const Track) void {
    var list: screen.List = .empty;
    if (case.pulses) pulses(&list) else if (case.dark) screen.ground(&list) else screen.build(&list, .{
        .decks = if (case.alone) null else .{ .views = &case.decks, .panels = &case.panels },
        .menu = case.menu,
        .browser = case.browser,
        .pairing = if (case.pairing) |*p| p else null,
        .question = case.question,
        .progress = case.progress,
        .selection = case.mark,
    }, frame);
    std.debug.assert(list.dropped == 0);
    draw.reference.paint(picture, .{ .face = &Scene.face.face, .page = Scene.face.page, .palette = &inks }, list.items(), list.placed(), &track.sources());
}

/// A picture as a PNG: red, green and blue a byte each, its rows stored and not packed, so
/// the writer is this and no more.
fn png(out: *std.Io.Writer, picture: Picture) std.Io.Writer.Error!void {
    try out.writeAll("\x89PNG\r\n\x1a\n");
    var head: [13]u8 = undefined;
    std.mem.writeInt(u32, head[0..4], picture.w, .big);
    std.mem.writeInt(u32, head[4..8], picture.h, .big);
    head[8..13].* = .{ 8, 2, 0, 0, 0 };
    var chunk: Chunk = try .begin(out, "IHDR", head.len);
    try chunk.add(&head);
    try chunk.end();

    // a row is its filter's number, none, and its pixels; each is a stored block of its own
    const row_bytes: u16 = 1 + 3 * picture.w;
    chunk = try .begin(out, "IDAT", 2 + @as(u32, picture.h) * (5 + @as(u32, row_bytes)) + 4);
    try chunk.add(&.{ 0x78, 0x01 });
    var sum: std.hash.Adler32 = .{};
    for (0..picture.h) |y| {
        var block: [5]u8 = undefined;
        block[0] = @intFromBool(y + 1 == picture.h);
        std.mem.writeInt(u16, block[1..3], row_bytes, .little);
        std.mem.writeInt(u16, block[3..5], ~row_bytes, .little);
        try chunk.add(&block);
        try chunk.add(&.{0});
        sum.update(&.{0});
        for (picture.pixels[y * picture.w ..][0..picture.w]) |pixel| {
            const rgb: [3]u8 = .{ @truncate(pixel >> 16), @truncate(pixel >> 8), @truncate(pixel) };
            try chunk.add(&rgb);
            sum.update(&rgb);
        }
    }
    var end: [4]u8 = undefined;
    std.mem.writeInt(u32, &end, sum.adler, .big);
    try chunk.add(&end);
    try chunk.end();
    chunk = try .begin(out, "IEND", 0);
    try chunk.end();
}

const Chunk = struct {
    out: *std.Io.Writer,
    crc: std.hash.Crc32,

    fn begin(out: *std.Io.Writer, kind: *const [4]u8, length: u32) !Chunk {
        try out.writeInt(u32, length, .big);
        var chunk: Chunk = .{ .out = out, .crc = .init() };
        try chunk.add(kind);
        return chunk;
    }

    fn add(chunk: *Chunk, bytes: []const u8) !void {
        chunk.crc.update(bytes);
        try chunk.out.writeAll(bytes);
    }

    fn end(chunk: *Chunk) !void {
        try chunk.out.writeInt(u32, chunk.crc.final(), .big);
    }
};

/// Writes every case's picture into the directory named, which is made if it is not there.
pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var into = try std.Io.Dir.cwd().createDirPathOpen(init.io, args[1], .{});
    defer into.close(init.io);
    const track = try arena.create(Track);
    track.make();
    const picture: Picture = .{ .w = layout.panel_width, .h = layout.panel_height, .pixels = try arena.alloc(u32, layout.panel_width * layout.panel_height) };
    for (cases) |case| {
        paint(picture, case, track);
        var bytes: std.Io.Writer.Allocating = .init(arena);
        try png(&bytes.writer, picture);
        try into.writeFile(init.io, .{ .sub_path = try std.fmt.allocPrint(arena, "{s}.png", .{case.name}), .data = bytes.written() });
    }
}

test "a picture as a PNG: its header, each row a stored block, and the sums over them" {
    // made by Python's struct and zlib, whose own reader gives the rows back
    const expected = "89504e470d0a1a0a0000000d4948445200000002000000020802000000fdd49a730000001e494441547801000700f8ff00123456ff0080010700f8ff00000000010203151a0222fed2ce770000000049454e44ae426082";
    var bytes: [expected.len / 2]u8 = undefined;
    // the top byte of a pixel is no part of it
    var pixels = [_]u32{ 0xAA123456, 0x00FF0080, 0x00000000, 0x00010203 };
    var out: [bytes.len]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&out);
    try png(&writer, .{ .w = 2, .h = 2, .pixels = &pixels });
    try std.testing.expectEqualSlices(u8, try std.fmt.hexToBytes(&bytes, expected), writer.buffered());
}

test "every case is drawn, and no two are one picture or one file" {
    const gpa = std.testing.allocator;
    const track = try gpa.create(Track);
    defer gpa.destroy(track);
    track.make();
    const pixels = try gpa.alloc(u32, layout.panel_width * layout.panel_height);
    defer gpa.free(pixels);
    var seen: [cases.len]u64 = undefined;
    for (cases, &seen, 0..) |case, *hash, i| {
        paint(.{ .w = layout.panel_width, .h = layout.panel_height, .pixels = pixels }, case, track);
        hash.* = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(pixels));
        for (cases[0..i], seen[0..i]) |before, other| {
            try std.testing.expect(hash.* != other);
            try std.testing.expect(!std.mem.eql(u8, case.name, before.name));
        }
    }
}

test "a deck's two waveforms are in its picture" {
    const gpa = std.testing.allocator;
    const track = try gpa.create(Track);
    defer gpa.destroy(track);
    const size = layout.panel_width * layout.panel_height;
    const pixels = try gpa.alloc(u32, 2 * size);
    defer gpa.free(pixels);
    const shown: Picture = .{ .w = layout.panel_width, .h = layout.panel_height, .pixels = pixels[0..size] };
    const without: Picture = .{ .w = layout.panel_width, .h = layout.panel_height, .pixels = pixels[size..] };
    const case = for (cases) |case| {
        if (std.mem.eql(u8, case.name, "decks")) break case;
    } else unreachable;
    track.make();
    paint(shown, case, track);
    // the strip's columns gone, then the lane's rows: each changes the picture
    @memset(&track.overview, .{ .peak = 0, .low = 0, .mid = 0, .high = 0 });
    paint(without, case, track);
    try std.testing.expect(!std.mem.eql(u32, shown.pixels, without.pixels));
    track.make();
    @memset(&track.made, 0);
    paint(without, case, track);
    try std.testing.expect(!std.mem.eql(u32, shown.pixels, without.pixels));
}
