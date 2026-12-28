//! From a music file to a library's rows: what one open file says of itself, as a value, and
//! the row made of it. docs/spec/import.md.
//!
//! Nothing here opens a file, waits, reads a clock or allocates. The bytes come through the
//! caller's source (`readAt(offset, buffer) error{ReadFailed}!usize`, fewer than asked only at
//! the file's end), one read at a time and none longer than the audio key's window: a caller
//! that is to stop answers `ReadFailed`, and `read` returns at once.
const std = @import("std");
const audio = @import("audio.zig");
const audio_key = @import("audio_key.zig");
const constants = @import("constants.zig");
const form_file = @import("audio/form_file.zig");
const ids = @import("ids.zig");
const model = @import("model.zig");
const tags = @import("tags.zig");
const units = @import("units.zig");
const Refusal = @import("refusal.zig").Refusal;

const enums = model.enums;
const library = model.library;
const Marks = model.marks.Marks;

/// The memory a read works in, the caller's: one is enough for a scan, whatever it reads. A
/// file's texts lie in it until the next read.
pub const Room = struct {
    texts: [texts_bytes]u8 = undefined,
    window: [audio_key.window_bytes]u8 = undefined,
    marks: model.marks.Room = .{},

    /// Every field at its longest: no text is cut for want of room.
    const texts_bytes = std.enums.values(tags.Field).len * constants.tags.text_bytes;
};

/// What a file says of itself. A value with no pointer in it; its texts lie in the `Room` it
/// was read with.
pub const Facts = struct {
    header: audio.Header,
    container: enums.Container,
    /// The file's audio by name. Null where there is none: an MP3, whose region is not defined
    /// (docs/spec/audio-key.md, Gaps), and a file `made` from another.
    key: ?ids.AudioKey,
    /// The file is in a deck's page form, made from another file: a key of its audio would name
    /// the copy, and its depth says nothing of the source's.
    made: bool,
    /// Why no deck plays it, though its header is read: a rate none takes, more audio than the
    /// file holds, a track too long. Null when nothing is known against it.
    unplayable: ?Refusal,
    texts: tags.Texts,
    /// The file's tags did not hold together. What could be read is here.
    unread: bool,
    /// Entries of Serato's markers the model has no place for. 0 when no marks were asked for.
    marks_left_out: u32,
    bitrate_kbps: ?u16,

    /// A text of the file's, fit to store and to show; null when it has none.
    pub fn text(self: *const Facts, room: *const Room, field: tags.Field) ?[]const u8 {
        return self.texts.get(&room.texts, field);
    }

    pub fn encoding(self: *const Facts) enums.Encoding {
        return switch (self.header) {
            .pcm => .pcm,
            .flac => .flac,
            .mp3 => .mp3,
        };
    }
};

pub const Read = union(enum) {
    audio: Facts,
    /// No header a program here reads, and which.
    refused: Refusal,
};

/// Read the facts of a file `file_bytes` long. `marks`, when given, takes its points and its
/// beat grid, in the file's own frames; nothing is looked for when it is null.
///
/// Tags that do not hold together are said (`Facts.unread`) and refuse nothing. `ReadFailed` is
/// the source's, or a file shorter than `file_bytes`: nothing is then to be read of `room` or
/// `marks`, and nothing more has been asked of the source.
pub fn read(source: anytype, file_bytes: u64, room: *Room, marks: ?*Marks) error{ReadFailed}!Read {
    var magic: [4]u8 = @splat(0);
    _ = try source.readAt(0, &magic); // one too short is `parse`'s to refuse
    const header = audio.parse(source) catch |err| return switch (err) {
        error.ReadFailed => error.ReadFailed,
        else => |fault| .{ .refused = audio.refusal(fault) },
    };

    var facts: Facts = .{
        .header = header,
        .container = switch (header) {
            .pcm => if (std.mem.eql(u8, &magic, "RIFF")) .wav else .aiff,
            .flac => .flac,
            .mp3 => .mp3,
        },
        .key = null,
        .made = try form_file.markOf(source, file_bytes) != null,
        .unplayable = form_file.refusalOf(header, file_bytes),
        .texts = .{},
        .unread = false,
        .marks_left_out = 0,
        .bitrate_kbps = bitrateOf(header, file_bytes),
    };

    if (!facts.made) if (header.region(file_bytes)) |region| {
        facts.key = audio_key.compute(source, region, &room.window) catch return error.ReadFailed;
    };

    if (tags.texts(source, file_bytes, &room.texts)) |found| {
        facts.texts = found;
        for (std.enums.values(tags.Field)) |field| fit(&facts.texts, &room.texts, field);
    } else |err| switch (err) {
        error.ReadFailed => return error.ReadFailed,
        error.Malformed => facts.unread = true,
    }

    if (marks) |out| {
        out.* = .{};
        var where: tags.Where = .{};
        switch (where.step(source, file_bytes)) {
            .at => |place| {
                const said = try model.marks.read(source, place, header.rate(), header.frames(), &room.marks, out);
                facts.marks_left_out = said.left_out;
                facts.unread = facts.unread or said.unread;
            },
            .none => {},
            .wait => return error.ReadFailed,
        }
    }
    return .{ .audio = facts };
}

/// An MP3's mean bit rate: its bytes from the first frame to the file's end over its length.
fn bitrateOf(header: audio.Header, file_bytes: u64) ?u16 {
    const info = switch (header) {
        .mp3 => |info| info,
        .pcm, .flac => return null,
    };
    const bits = @as(u128, file_bytes -| info.audio_offset) * 8 * info.rate;
    const per = @as(u128, info.frames) * 1000;
    return @intCast(@min((bits + per / 2) / per, std.math.maxInt(u16)));
}

/// A text made fit to store, in its place: a control character is a space; a byte-order mark, a
/// zero-width space and a soft hyphen, which nobody sees and every order would trip on, are
/// dropped; so are the spaces at either end. It only gets shorter. One left with nothing is none.
fn fit(texts: *tags.Texts, buffer: []u8, field: tags.Field) void {
    if (!texts.found.contains(field)) return;
    const i = @backingInt(field);
    const whole = buffer[texts.at[i]..][0..texts.len[i]];
    var from: usize = 0;
    var kept: usize = 0;
    while (from < whole.len) {
        const len = std.unicode.utf8ByteSequenceLength(whole[from]) catch unreachable; // `texts` gives valid UTF-8
        const point = std.unicode.utf8Decode(whole[from..][0..len]) catch unreachable;
        switch (point) {
            0...0x1F, 0x7F...0x9F => {
                whole[kept] = ' ';
                kept += 1;
            },
            0xAD, 0x200B, 0xFEFF => {},
            else => {
                std.mem.copyForwards(u8, whole[kept..][0..len], whole[from..][0..len]);
                kept += len;
            },
        }
        from += len;
    }
    const trimmed = std.mem.trim(u8, whole[0..kept], " ");
    if (trimmed.len == 0) return texts.found.remove(field);
    texts.at[i] += @intCast(trimmed.ptr - whole.ptr);
    texts.len[i] = @intCast(trimmed.len);
}

/// What a track's row holds that its file does not say.
pub const Given = struct {
    uid: ids.Uid,
    added_ms: ?units.WallMs,
};

/// A new track's row from its file's facts. A VIEW: its texts are slices of `room`, good until
/// the next `read` with it. A file that says no title gives an empty one.
pub fn trackRow(facts: *const Facts, room: *const Room, given: Given) library.Track {
    const t = &facts.texts;
    return .{
        .uid = given.uid,
        .kind = .stem_set,
        .title = facts.text(room, .title) orelse "",
        .artist = facts.text(room, .artist) orelse "",
        .album = facts.text(room, .album) orelse "",
        .genre = facts.text(room, .genre) orelse "",
        .label = facts.text(room, .label) orelse "",
        .remixer = facts.text(room, .remixer) orelse "",
        .comment = facts.text(room, .comment) orelse "",
        .year = t.year(&room.texts),
        .tempo_micro_bpm = if (t.tempo) |tempo| if (units.inRange(tempo)) tempo else null else null,
        .key = null,
        .gain_mdb = null,
        .frames = facts.header.frames(),
        .rate_hz = facts.header.rate(),
        .colour = null,
        .rating = if (t.rating) |stars| enums.fromStored(enums.Rating, stars) orelse .unrated else .unrated,
        .added_ms = given.added_ms,
        .content = .unknown,
        .quality = if (facts.made) 0 else library.qualityOf(facts.encoding(), facts.header.bits() orelse 0, facts.header.rate(), facts.bitrate_kbps),
        .variation_group = null,
        .variation_kind = .original,
        .variation_label = null,
        .variation_rank = 0,
        .variation_pinned = false,
        .play_count = t.serato_plays orelse t.plays orelse 0,
        .last_played_rev = null,
        .last_played_ms = null,
        .rotation = .cold,
    };
}

/// Whether a file of this name is worth opening: by its extension, whatever its case. `m4a` is
/// among them so that such a file is listed with why it is refused.
pub fn isAudioName(name: []const u8) bool {
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return false;
    if (dot == 0) return false;
    for ([_][]const u8{ "wav", "wave", "aif", "aiff", "aifc", "flac", "mp3", "m4a" }) |known| {
        if (std.ascii.eqlIgnoreCase(name[dot + 1 ..], known)) return true;
    }
    return false;
}

const testing = std.testing;
const build = tags.build;
const gpa = testing.allocator;

const markers = "\x01\x01AQFDVUUAAAAAEQACAAAD6ADMAAAAAERyb3AAAA"; // hot cue 2 at one second, "Drop"
const beat_grid = "\x01\x00\x00\x00\x00\x01\x3f\x00\x00\x00\x42\xf0\x00\x00\x00"; // half a second in, 120 beats a minute

fn id3Of(out: *std.ArrayList(u8), frames: []const u8) !void {
    try build.tag(out, frames);
}

/// Every field a row takes.
fn allFrames(out: *std.ArrayList(u8)) !void {
    try build.frame(out, "TIT2", "\x00 A title\x09");
    try build.frame(out, "TPE1", "\x03\xef\xbb\xbfAn ar\xc2\xadtist");
    try build.frame(out, "TALB", "\x00An album");
    try build.frame(out, "TCON", "\x00House");
    try build.frame(out, "TPUB", "\x00A label");
    try build.frame(out, "TPE4", "\x00A remixer");
    try build.frame(out, "COMM", "\x00eng\x00one\ntwo");
    try build.frame(out, "TYER", "\x001999");
    try build.frame(out, "TKEY", "\x00Abm");
    try build.frame(out, "TBPM", "\x00127.98");
    try build.frame(out, "POPM", "someone\x00\xff\x00\x00\x00\x07");
    try build.frame(out, "TXXX", "\x00SERATO_PLAYCOUNT\x0012");
    try build.geob(out, "Serato Markers2", markers);
    try build.geob(out, "Serato BeatGrid", beat_grid);
}

const frames_each = 2 * 44_100;

/// A file of `container`, two seconds at 44,100 Hz, with the tag `id3` or, in a FLAC,
/// `comments`. An MP3's is 153 frames of 128 kbit/s, their audio zeros.
fn fileOf(out: *std.ArrayList(u8), container: enums.Container, id3: []const u8, comments: []const []const u8) !void {
    var word: [4]u8 = undefined;
    switch (container) {
        .wav => {
            try out.appendSlice(gpa, "RIFF\x00\x00\x00\x00WAVE");
            try build.chunk(out, "fmt ", "\x01\x00\x02\x00\x44\xac\x00\x00\x10\xb1\x02\x00\x04\x00\x10\x00", .little);
            std.mem.writeInt(u32, &word, frames_each * 4, .little);
            try out.appendSlice(gpa, "data" ++ "");
            try out.appendSlice(gpa, &word);
            try out.appendNTimes(gpa, 1, frames_each * 4);
            if (id3.len != 0) try build.chunk(out, "id3 ", id3, .little);
        },
        .aiff => {
            try out.appendSlice(gpa, "FORM\x00\x00\x00\x00AIFF");
            std.mem.writeInt(u32, &word, frames_each, .big);
            var comm: [18]u8 = "\x00\x02....\x00\x10\x40\x0e\xac\x44\x00\x00\x00\x00\x00\x00".*;
            comm[2..6].* = word;
            try build.chunk(out, "COMM", &comm, .big);
            std.mem.writeInt(u32, &word, 8 + frames_each * 4, .big);
            try out.appendSlice(gpa, "SSND");
            try out.appendSlice(gpa, &word);
            try out.appendNTimes(gpa, 0, 8);
            try out.appendNTimes(gpa, 2, frames_each * 4);
            if (id3.len != 0) try build.chunk(out, "ID3 ", id3, .big);
        },
        .flac => {
            try build.flac(out, comments);
            // the stream's header: blocks of 4,096, 44,100 Hz, stereo, 16 bits
            out.items[8..12].* = "\x10\x00\x10\x00".*;
            std.mem.writeInt(u64, out.items[18..26], @as(u64, 44_100) << 44 | 1 << 41 | 15 << 36 | frames_each, .big);
            try out.appendNTimes(gpa, 3, 200_000);
        },
        .mp3 => {
            try out.appendSlice(gpa, id3);
            for (0..154) |i| {
                const at = out.items.len;
                try out.appendNTimes(gpa, 0, 417);
                out.items[at..][0..4].* = "\xff\xfb\x90\x00".*;
                // the first is the encoder's tag: the frames after it
                if (i == 0) out.items[at + 36 ..][0..12].* = "Info\x00\x00\x00\x01\x00\x00\x00\x99".*;
            }
        },
        .m4a => try out.appendSlice(gpa, "\x00\x00\x00\x20ftypM4A \x00\x00\x00\x00"),
    }
}

const kinds = [_]enums.Container{ .wav, .aiff, .flac, .mp3 };

/// A file of `container` with every field in its tags.
fn wholeOf(out: *std.ArrayList(u8), container: enums.Container) !void {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try allFrames(&frames);
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try id3Of(&tag, frames.items);
    var points: std.ArrayList(u8) = .empty;
    defer points.deinit(gpa);
    try build.flacComment(&points, "SERATO_MARKERS_V2", "Serato Markers2", markers);
    var grid: std.ArrayList(u8) = .empty;
    defer grid.deinit(gpa);
    try build.flacComment(&grid, "SERATO_BEATGRID", "Serato BeatGrid", beat_grid);
    try fileOf(out, container, tag.items, &.{
        "TITLE= A title\x09",  "ARTIST=\xef\xbb\xbfAn ar\xc2\xadtist", "ALBUM=An album",   "GENRE=House",
        "LABEL=A label",       "REMIXER=A remixer",                    "COMMENT=one\ntwo", "DATE=1999",
        "KEY=Abm",             "BPM=127.98",                           "RATING=5",         "PLAYCOUNT=7",
        "SERATO_PLAYCOUNT=12", points.items,                           grid.items,
    });
}

/// A source that counts what is asked of it, and can fail at its `fails_at`th read and after.
const Counted = struct {
    bytes: []const u8,
    fails_at: usize = std.math.maxInt(usize),
    reads: usize = 0,
    asked_after: usize = 0,
    given: u64 = 0,
    longest: usize = 0,

    pub fn readAt(self: *Counted, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        defer self.reads += 1;
        if (self.reads > self.fails_at) self.asked_after += 1;
        if (self.reads >= self.fails_at) return error.ReadFailed;
        const n = try (tags.Bytes{ .bytes = self.bytes }).readAt(offset, buffer);
        self.given += n;
        self.longest = @max(self.longest, buffer.len);
        return n;
    }
};

var test_room: Room = .{};
var test_marks: Marks = .{};
const given_all: Given = .{ .uid = .from(7), .added_ms = .from(1_700_000_000_000) };

test "a file of each kind with every field gives a whole row, its text fit to store, its key and its marks" {
    for (kinds) |container| {
        errdefer std.debug.print("a {t}\n", .{container});
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try wholeOf(&file, container);
        const source: tags.Bytes = .{ .bytes = file.items };
        const facts = (try read(source, file.items.len, &test_room, &test_marks)).audio;
        try testing.expectEqual(container, facts.container);
        try testing.expect(!facts.made and !facts.unread and facts.unplayable == null);
        try testing.expectEqualStrings("Abm", facts.text(&test_room, .key).?);

        const row = trackRow(&facts, &test_room, given_all);
        try testing.expectEqual(given_all.uid, row.uid);
        try testing.expectEqual(given_all.added_ms, row.added_ms);
        try testing.expectEqualStrings("A title", row.title);
        try testing.expectEqualStrings("An artist", row.artist);
        try testing.expectEqualStrings("An album", row.album);
        try testing.expectEqualStrings("House", row.genre);
        try testing.expectEqualStrings("A label", row.label);
        try testing.expectEqualStrings("A remixer", row.remixer);
        try testing.expectEqualStrings("one two", row.comment);
        try testing.expectEqual(@as(?u16, 1999), row.year);
        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), row.tempo_micro_bpm);
        try testing.expectEqual(@as(?u8, null), row.key);
        try testing.expectEqual(enums.Rating.five, row.rating);
        try testing.expectEqual(@as(u32, 12), row.play_count); // Serato's, not the 7 beside it
        try testing.expectEqual(@as(?u32, 44_100), row.rate_hz);

        const mp3 = container == .mp3;
        try testing.expectEqual(@as(?units.Frames, if (mp3) 153 * 1152 else frames_each), row.frames);
        try testing.expectEqual(@as(?u16, if (mp3) 128 else null), facts.bitrate_kbps);
        try testing.expectEqual(@as(u32, if (mp3) 128 else 1_016_044), row.quality);
        if (mp3) {
            try testing.expectEqual(@as(?ids.AudioKey, null), facts.key);
        } else {
            const region = facts.header.region(file.items.len).?;
            try testing.expectEqual(try audio_key.compute(source, region, &test_room.window), facts.key.?);
        }
        try testing.expectEqual(@as(?units.Frames, 44_100), test_marks.points.hotCue(2));
        try testing.expect(test_marks.grid == .grid or test_marks.grid == .tempo);
    }
}

test "a file with no tags gives a row of its audio alone; no marks are looked for unless asked" {
    for (kinds) |container| {
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try fileOf(&file, container, "", &.{});
        const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
        const row = trackRow(&facts, &test_room, .{ .uid = .from(1), .added_ms = null });
        try testing.expect(!facts.unread);
        for ([_][]const u8{ row.title, row.artist, row.album, row.genre, row.label, row.remixer, row.comment }) |text| try testing.expectEqualStrings("", text);
        try testing.expectEqual(enums.Rating.unrated, row.rating);
        try testing.expectEqual(@as(u32, 0), row.play_count);
        try testing.expectEqual(@as(?u16, null), row.year);
        try testing.expectEqual(@as(?units.MicroBpm, null), row.tempo_micro_bpm);
        try testing.expect(row.frames.? > 0);
    }
}

test "tags that do not hold together refuse nothing: the audio's facts and its key stand" {
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try id3Of(&tag, "TIT2\x00\x7f\xff\xff\x00\x00\x00A title");
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .wav, tag.items, &.{});
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, &test_marks)).audio;
    try testing.expect(facts.unread and facts.key != null);
    try testing.expectEqualStrings("", trackRow(&facts, &test_room, given_all).title);
    try testing.expect(test_marks.points.defined == 0 and test_marks.grid == .none);
}

test "a tag's edges: a tempo out of range is none, a count of the tag's own is taken where Serato has none, a text of nothing to see is none" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try build.frame(&frames, "TBPM", "\x000.5");
    try build.frame(&frames, "PCNT", "\x00\x00\x00\x09");
    try build.frame(&frames, "TIT2", "\x03 \xe2\x80\x8b\xc2\x85 ");
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try id3Of(&tag, frames.items);
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .aiff, tag.items, &.{});
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    const row = trackRow(&facts, &test_room, given_all);
    try testing.expectEqual(@as(?units.MicroBpm, null), row.tempo_micro_bpm);
    try testing.expectEqual(@as(u32, 9), row.play_count);
    try testing.expectEqual(@as(?[]const u8, null), facts.text(&test_room, .title));
}

test "a file no header reader takes is refused by its word; one read but not playable says why" {
    for ([_][]const u8{ "", "abc", "not a music file at all" }) |bytes| {
        try testing.expectEqual(Read{ .refused = .unknown_format }, try read(tags.Bytes{ .bytes = bytes }, bytes.len, &test_room, null));
    }
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .m4a, "", &.{});
    try testing.expectEqual(Read{ .refused = .unknown_format }, try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null));
    file.clearRetainingCapacity();
    try fileOf(&file, .wav, "", &.{});
    file.items[22] = 1; // mono
    try testing.expectEqual(Read{ .refused = .unsupported_channels }, try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null));
    file.items[22] = 2;
    // cut short: keyed by what is there, and not to be played
    const short = file.items[0 .. file.items.len - 1000];
    const facts = (try read(tags.Bytes{ .bytes = short }, short.len, &test_room, null)).audio;
    try testing.expectEqual(@as(?Refusal, .incomplete), facts.unplayable);
    try testing.expectEqual(try audio_key.compute(tags.Bytes{ .bytes = short }, .{ .offset = 44, .len = short.len - 44 }, &test_room.window), facts.key.?);
}

test "a file in the page form is known for one made from another: no key, and no claim to its source's quality" {
    const form = audio.form;
    const layout: form.Layout = .{ .frames = 4000, .waveform = false };
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try file.appendSlice(gpa, &layout.head(.{ .converter = 1, .version = 1, .rate = 44_100, .frames = 4000 }));
    try file.appendSlice(gpa, &layout.dataHead());
    try file.appendNTimes(gpa, 0, @intCast(layout.size() - file.items.len));
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    try testing.expect(facts.made and facts.key == null and facts.unplayable == null);
    try testing.expectEqual(@as(u32, 0), trackRow(&facts, &test_room, given_all).quality);
}

test "a read stopped at any of its reads fails at once and asks for nothing more" {
    for (kinds) |container| {
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try wholeOf(&file, container);
        var whole: Counted = .{ .bytes = file.items };
        _ = try read(&whole, file.items.len, &test_room, &test_marks);
        for (0..whole.reads) |n| {
            var source: Counted = .{ .bytes = file.items, .fails_at = n };
            try testing.expectError(error.ReadFailed, read(&source, file.items.len, &test_room, &test_marks));
            try testing.expectEqual(@as(usize, 0), source.asked_after);
        }
    }
}

test "an ordinary file costs its key's windows and little more, no read longer than one" {
    for (kinds) |container| {
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try wholeOf(&file, container);
        var source: Counted = .{ .bytes = file.items };
        _ = try read(&source, file.items.len, &test_room, null);
        try testing.expect(source.longest <= audio_key.window_bytes);
        try testing.expect(source.given <= 3 * audio_key.window_bytes + 8 * 1024);
    }
}

test "a file's name says whether it is worth opening" {
    for ([_][]const u8{ "a.wav", "A.WAV", "a.b.flac", "a.Mp3", "a.m4a", "a.aifc" }) |name| try testing.expect(isAudioName(name));
    for ([_][]const u8{ "", ".wav", "wav", "a.wav.txt", "a.", "a.jpg", "a.wavx" }) |name| try testing.expect(!isAudioName(name));
}
