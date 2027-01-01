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

    /// Every field at its longest, so that no text is cut or lost for want of room: a text as
    /// UTF-8 is at most twice the bytes read of it.
    const texts_bytes = std.enums.values(tags.Field).len * 2 * constants.tags.text_bytes;
};

/// What a file says of itself. A value with no pointer in it; its texts lie in the `Room` it
/// was read with.
pub const Facts = struct {
    /// The length it was read as.
    file_bytes: u64,
    header: audio.Header,
    container: enums.Container,
    /// The file's audio by name, and the bytes the name was made of. Null where there is none: an
    /// MP3, whose region is not defined (docs/spec/audio-key.md, Gaps), and a file with no byte of
    /// audio, which would share its key with every other such file.
    named: ?struct { key: ids.AudioKey, region: units.Span },
    /// The mark of a file in a deck's page form, made from another file: null for any other. Its
    /// depth says nothing of the source's, and its key names this copy.
    made: ?audio.form.Mark,
    /// Why no deck plays it, though its header is read (`form_file.refusalOf`). Null when its
    /// header says nothing against it: a FLAC or an MP3 cut short may not be known for one.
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

    /// Frames a second, and how many, as a row holds them: a file `made` from another has its
    /// source's, by its mark, which every place in the track is counted in.
    pub fn rate(self: *const Facts) u32 {
        return if (self.made) |mark| mark.source_rate else self.header.rate();
    }

    pub fn frames(self: *const Facts) u64 {
        return if (self.made) |mark| mark.source_frames else self.header.frames();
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
    const header = audio.parse(source, file_bytes) catch |err| return switch (err) {
        error.ReadFailed => error.ReadFailed,
        else => |fault| .{ .refused = audio.refusal(fault) },
    };
    // no place in such a file is a time, nor a time a place
    if (header.rate() == 0) return .{ .refused = .unsupported_rate };

    var facts: Facts = .{
        .file_bytes = file_bytes,
        .header = header,
        .container = switch (header) {
            .pcm => if (std.mem.eql(u8, &magic, "RIFF")) .wav else .aiff,
            .flac => .flac,
            .mp3 => .mp3,
        },
        .named = null,
        .made = try form_file.markOf(source, file_bytes),
        .unplayable = form_file.refusalOf(header, file_bytes),
        .texts = .{},
        .unread = false,
        .marks_left_out = 0,
        .bitrate_kbps = bitrateOf(header, file_bytes),
    };

    if (header.region(file_bytes)) |region| if (region.len != 0) {
        const key = audio_key.compute(source, region, &room.window) catch return error.ReadFailed;
        facts.named = .{ .key = key, .region = region };
    };

    facts.texts = try tags.texts(source, file_bytes, &room.texts);
    facts.unread = facts.texts.broken;
    for (std.enums.values(tags.Field)) |field| fit(&facts.texts, &room.texts, field);

    if (marks) |out| {
        out.* = .{};
        var where: tags.Where = .{};
        switch (where.step(source, file_bytes)) {
            .at => |place| {
                const said = try model.marks.read(source, place, facts.rate(), facts.frames(), &room.marks, out);
                facts.marks_left_out = said.left_out;
                facts.unread = facts.unread or said.unread;
            },
            .none => {},
            .wait => return error.ReadFailed,
        }
    }
    return .{ .audio = facts };
}

/// An MP3's mean bit rate: its bytes from the first frame to the file's end over its length, and
/// no more than an MP3 can have, as tags at its end are among those bytes.
fn bitrateOf(header: audio.Header, file_bytes: u64) ?u16 {
    const info = switch (header) {
        .mp3 => |info| info,
        .pcm, .flac => return null,
    };
    const bits = @as(u128, file_bytes -| info.audio_offset) * 8 * info.rate;
    const per = @as(u128, info.frames) * 1000;
    return @intCast(@min((bits + per / 2) / per, mp3_kbps_most));
}

const mp3_kbps_most = 320;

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
        .frames = facts.frames(),
        .rate_hz = facts.rate(),
        .colour = null,
        .rating = if (t.rating) |stars| enums.fromStored(enums.Rating, stars) orelse .unrated else .unrated,
        .added_ms = given.added_ms,
        .content = .unknown,
        .quality = if (facts.made != null) 0 else library.qualityOf(facts.encoding(), facts.header.bits() orelse 0, facts.header.rate(), facts.bitrate_kbps),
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

/// What a file's row holds that its bytes do not say.
pub const GivenFile = struct {
    root: ids.Uid,
    /// Relative to its root, as the file system gave it. Borrowed: the row holds this slice.
    path: []const u8,
    /// Taken with the length `read` was given, before the read.
    mtime_ms: units.WallMs,
};

/// A file's row from its facts. One with no audio key has no row, as every row names its audio.
pub fn fileRow(facts: *const Facts, given: GivenFile) error{NoAudioKey}!library.File {
    const named = facts.named orelse return error.NoAudioKey;
    return .{
        .audio_key = named.key,
        .root = given.root,
        .path = given.path,
        .size_bytes = facts.file_bytes,
        .mtime_ms = given.mtime_ms,
        .container = facts.container,
        .encoding = facts.encoding(),
        .rate_hz = facts.rate(),
        .channels = facts.header.channels(),
        .depth_bits = facts.header.bits() orelse 0,
        .bitrate_kbps = facts.bitrate_kbps,
        .frames = facts.frames(),
        .region_offset = named.region.offset,
        .region_bytes = named.region.len,
        .analysis = .none,
        .missing = false,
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
            try out.appendSlice(gpa, "data");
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
    try build.tag(&tag, frames.items);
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
        try testing.expect(facts.made == null and !facts.unread and facts.unplayable == null);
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
            try testing.expect(facts.named == null);
        } else {
            const region = facts.header.region(file.items.len).?;
            try testing.expectEqual(try audio_key.compute(source, region, &test_room.window), facts.named.?.key);
        }
        try testing.expectEqual(@as(?units.Frames, 44_100), test_marks.points.hotCue(2));
        try testing.expect(test_marks.grid == .grid);
        try testing.expectEqual(@as(u32, 0), facts.marks_left_out);
    }
}

test "a file's row is its header's facts, its key and its region, and what is given; without a key there is none" {
    for (kinds) |container| {
        errdefer std.debug.print("a {t}\n", .{container});
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try wholeOf(&file, container);
        const source: tags.Bytes = .{ .bytes = file.items };
        const facts = (try read(source, file.items.len, &test_room, null)).audio;
        const given: GivenFile = .{ .root = .from(3), .path = "a/b", .mtime_ms = .from(5) };
        if (container == .mp3) {
            try testing.expectError(error.NoAudioKey, fileRow(&facts, given));
            continue;
        }
        const row = try fileRow(&facts, given);
        try testing.expectEqual(given.root, row.root);
        try testing.expectEqualStrings("a/b", row.path);
        try testing.expectEqual(file.items.len, row.size_bytes);
        try testing.expectEqual(given.mtime_ms, row.mtime_ms);
        try testing.expectEqual(container, row.container);
        try testing.expectEqual(@as(enums.Encoding, if (container == .flac) .flac else .pcm), row.encoding);
        try testing.expectEqual(@as(u32, 44_100), row.rate_hz);
        try testing.expectEqual(@as(u8, 2), row.channels);
        try testing.expectEqual(@as(u8, 16), row.depth_bits);
        try testing.expectEqual(@as(?u16, null), row.bitrate_kbps);
        try testing.expectEqual(@as(units.Frames, frames_each), row.frames);
        // the region stated is the one the key names
        try testing.expect(row.region_bytes >= 200_000);
        try testing.expectEqual(row.audio_key, try audio_key.compute(source, .{ .offset = row.region_offset, .len = row.region_bytes }, &test_room.window));
        try testing.expect(row.analysis == .none and !row.missing);
        try testing.expectEqual(trackRow(&facts, &test_room, given_all).quality, row.quality());
    }
}

test "a file's row has its own depth and rate" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .wav, "", &.{});
    file.items[24..28].* = "\x80\xbb\x00\x00".*; // 48,000 Hz
    file.items[34] = 24;
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    const row = try fileRow(&facts, .{ .root = .from(3), .path = "", .mtime_ms = .from(5) });
    try testing.expectEqual(@as(u8, 24), row.depth_bits);
    try testing.expectEqual(@as(u32, 48_000), row.rate_hz);
}

test "an MP3's channels are its first frame's" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .mp3, "", &.{});
    const two = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    try testing.expectEqual(@as(u8, 2), two.header.channels());
    // one channel: less side information, so the encoder's tag is nearer
    file.items[3] = 0xC0;
    file.items[4 + 17 ..][0..12].* = "Info\x00\x00\x00\x01\x00\x00\x00\x99".*;
    const one = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    try testing.expectEqual(@as(u8, 1), one.header.channels());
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

test "tags that do not hold together refuse nothing: the audio's facts, its key and what the tags say before the fault stand" {
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try build.tag(&tag, "TPE1\x00\x00\x00\x05\x00\x00\x00Name" ++ "TIT2\x00\x7f\xff\xff\x00\x00\x00A title");
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .wav, tag.items, &.{});
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, &test_marks)).audio;
    try testing.expect(facts.unread and facts.named != null);
    try testing.expectEqualStrings("", trackRow(&facts, &test_room, given_all).title);
    try testing.expectEqualStrings("Name", trackRow(&facts, &test_room, given_all).artist);
    try testing.expect(test_marks.points.defined == 0 and test_marks.grid == .none);
    // said by the texts' own read too, when no marks are asked for
    try testing.expect((try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio.unread);
}

/// A WAV with a tag of `frames`.
fn taggedOf(out: *std.ArrayList(u8), frames: []const u8) !void {
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try build.tag(&tag, frames);
    try fileOf(out, .wav, tag.items, &.{});
}

test "what Serato's objects say of themselves is said: one that does not hold together, and points with no place" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try build.geob(&frames, "Serato Markers2", "\x07\x07");
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try taggedOf(&file, frames.items);
    try testing.expect((try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, &test_marks)).audio.unread);

    // the cue at one second, in a file that is shorter
    frames.clearRetainingCapacity();
    file.clearRetainingCapacity();
    try build.geob(&frames, "Serato Markers2", markers);
    try taggedOf(&file, frames.items);
    file.items[24..28].* = "\x00\x77\x01\x00".*; // 96,000 Hz: the cue is past the 88,200 frames
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, &test_marks)).audio;
    try testing.expectEqual(@as(u32, 1), facts.marks_left_out);
}

test "marks are the file's own: at its rate, and none left from the file before" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try wholeOf(&file, .wav);
    file.items[24..28].* = "\x80\xbb\x00\x00".*; // 48,000 Hz
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, &test_marks)).audio;
    try testing.expectEqual(@as(?units.Frames, 48_000), test_marks.points.hotCue(2));
    try testing.expectEqual(@as(?u32, 48_000), trackRow(&facts, &test_room, given_all).rate_hz);
    file.clearRetainingCapacity();
    try fileOf(&file, .wav, "", &.{});
    _ = try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, &test_marks);
    try testing.expect(test_marks.points.defined == 0 and test_marks.grid == .none);
}

test "a rate of 0 is refused, whether or not marks are asked for" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try wholeOf(&file, .wav);
    file.items[24..28].* = @splat(0);
    for ([_]?*Marks{ null, &test_marks }) |marks| {
        try testing.expectEqual(Read{ .refused = .unsupported_rate }, try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, marks));
    }
}

test "every text at its longest is there whole, the last as the first" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    // é in ISO-8859-1, a byte read and two written
    const long = "\x00" ++ &@as([constants.tags.text_bytes - 1]u8, @splat(0xE9));
    for ([_]*const [4]u8{ "TALB", "TCON", "TPUB", "TPE4", "TYER", "TKEY", "TPE1", "TIT2" }) |id| try build.frame(&frames, id, long);
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try taggedOf(&file, frames.items);
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    const row = trackRow(&facts, &test_room, given_all);
    for ([_][]const u8{ row.album, row.genre, row.label, row.remixer, row.artist, row.title }) |text| {
        try testing.expectEqual(@as(usize, 2 * (long.len - 1)), text.len);
    }
}

test "a rating is its stars; a depth and a rate are the file's in its quality; a bit rate is one an MP3 can have" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try build.frame(&frames, "POPM", "someone\x00\x80");
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try taggedOf(&file, frames.items);
    file.items[24..28].* = "\x80\xbb\x00\x00".*;
    file.items[34] = 24;
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    const row = trackRow(&facts, &test_room, given_all);
    try testing.expectEqual(enums.Rating.three, row.rating);
    try testing.expectEqual(@as(u32, 1_024_048), row.quality);

    file.clearRetainingCapacity();
    try fileOf(&file, .mp3, "", &.{});
    file.items[36 + 11] = 1; // one frame, by the encoder's tag
    const odd = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    try testing.expectEqual(@as(?u16, 320), odd.bitrate_kbps);
}

test "a file with a header and no audio has no key" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .wav, "", &.{});
    const facts = (try read(tags.Bytes{ .bytes = file.items[0..44] }, 44, &test_room, null)).audio;
    try testing.expect(facts.named == null and facts.unplayable == .incomplete);
}

test "a tag's edges: a tempo out of range is none, a count of the tag's own is taken where Serato has none, a text of nothing to see is none" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try build.frame(&frames, "TBPM", "\x000.5");
    try build.frame(&frames, "PCNT", "\x00\x00\x00\x09");
    try build.frame(&frames, "TIT2", "\x03 \xe2\x80\x8b\xc2\x85 ");
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try build.tag(&tag, frames.items);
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
    // a length not known when the head was written is the file's rest
    const length = file.items[40..44].*;
    @memset(file.items[40..44], 0xFF);
    const open = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, null)).audio;
    try testing.expectEqual(@as(?Refusal, null), open.unplayable);
    try testing.expectEqual(@as(u64, file.items.len - 44), open.named.?.region.len);
    file.items[40..44].* = length;
    // cut short: keyed by what is there, and not to be played
    const short = file.items[0 .. file.items.len - 1000];
    const facts = (try read(tags.Bytes{ .bytes = short }, short.len, &test_room, null)).audio;
    try testing.expectEqual(@as(?Refusal, .incomplete), facts.unplayable);
    try testing.expectEqual(try audio_key.compute(tags.Bytes{ .bytes = short }, .{ .offset = 44, .len = short.len - 44 }, &test_room.window), facts.named.?.key);
}

test "a file in the page form is known for one made from another: its rate and frames are its source's, its key is of its own audio, its track's quality none" {
    const form = audio.form;
    // two seconds at 48,000 Hz, with a hot cue at one
    const from = 2 * 48_000;
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try build.geob(&frames, "Serato Markers2", markers);
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try build.tag(&tag, frames.items);
    const layout: form.Layout = .{ .frames = frames_each, .tags = @intCast(tag.items.len), .waveform = false };
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try file.appendSlice(gpa, &layout.head(.{ .converter = 1, .version = 1, .rate = 48_000, .frames = from }));
    try build.chunk(&file, "id3 ", tag.items, .little);
    try file.appendSlice(gpa, &layout.dataHead());
    try file.appendNTimes(gpa, 0, @intCast(layout.size() - file.items.len));
    const facts = (try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room, &test_marks)).audio;
    try testing.expect(facts.made != null and facts.unplayable == null);
    const data: units.Span = .{ .offset = facts.header.audioOffset(), .len = frames_each * 6 };
    try testing.expectEqual(data, facts.named.?.region);
    try testing.expectEqual(try audio_key.compute(tags.Bytes{ .bytes = file.items }, data, &test_room.window), facts.named.?.key);
    const track = trackRow(&facts, &test_room, given_all);
    const row = try fileRow(&facts, .{ .root = .from(3), .path = "", .mtime_ms = .from(5) });
    try testing.expectEqual(@as(u32, 0), track.quality);
    try testing.expectEqual(@as(?u32, 48_000), track.rate_hz);
    try testing.expectEqual(@as(?units.Frames, from), track.frames);
    try testing.expectEqual(@as(u32, 48_000), row.rate_hz);
    try testing.expectEqual(@as(units.Frames, from), row.frames);
    try testing.expectEqual(@as(?units.Frames, 48_000), test_marks.points.hotCue(2));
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
