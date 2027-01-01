//! What a music file says of itself, for a list of tracks: its header's facts and its tags'
//! text, as a value. docs/spec/import.md.
//!
//! Nothing here opens a file, waits, reads a clock or allocates. The bytes come through the
//! caller's source (`readAt(offset, buffer) error{ReadFailed}!usize`, fewer than asked only at
//! the file's end), one read at a time: a caller that is to stop answers `ReadFailed`, and
//! `read` returns at once.
const std = @import("std");
const audio = @import("audio.zig");
const constants = @import("constants.zig");
const form_file = @import("audio/form_file.zig");
const tags = @import("tags.zig");
const units = @import("units.zig");
const Refusal = @import("refusal.zig").Refusal;

/// A kind of file `read` takes.
pub const Container = enum { wav, aiff, flac, mp3 };

/// The memory a file's texts lie in until the next read, the caller's: one is enough for a
/// scan, whatever it reads.
pub const Room = struct {
    texts: [texts_bytes]u8 = undefined,

    /// Every field at its longest, so that no text is cut or lost for want of room: a text as
    /// UTF-8 is at most twice the bytes read of it.
    const texts_bytes = std.enums.values(tags.Field).len * 2 * constants.tags.text_bytes;
};

/// What a file says of itself. A value with no pointer in it; its texts lie in the `Room` it
/// was read with.
pub const Facts = struct {
    header: audio.Header,
    container: Container,
    /// The mark of a file in a deck's page form, made from another file: null for any other.
    made: ?audio.form.Mark,
    /// Why no deck plays it, though its header is read (`form_file.refusalOf`). Null when its
    /// header says nothing against it: a FLAC or an MP3 cut short may not be known for one.
    unplayable: ?Refusal,
    texts: tags.Texts,

    /// A text of the file's, fit to store and to show; null when it has none.
    pub fn text(self: *const Facts, room: *const Room, field: tags.Field) ?[]const u8 {
        return self.texts.get(&room.texts, field);
    }

    /// Frames a second, and how many: a file `made` from another has its source's, by its
    /// mark, which every place in the track is counted in.
    pub fn rate(self: *const Facts) u32 {
        return if (self.made) |mark| mark.source_rate else self.header.rate();
    }

    pub fn frames(self: *const Facts) u64 {
        return if (self.made) |mark| mark.source_frames else self.header.frames();
    }

    /// The tempo its tags state, where it is one a clock may have.
    pub fn tempo(self: *const Facts) ?units.MicroBpm {
        const said = self.texts.tempo orelse return null;
        return if (units.inRange(said)) said else null;
    }

    /// The stars its tags give it, 1 to 5; 0 for none.
    pub fn rating(self: *const Facts) u8 {
        return self.texts.rating orelse 0;
    }
};

pub const Read = union(enum) {
    audio: Facts,
    /// No header a program here reads, and which.
    refused: Refusal,
};

/// Read the facts of a file `file_bytes` long.
///
/// Tags that do not hold together refuse nothing (`Facts.texts.broken`). `ReadFailed` is the
/// source's, or a file shorter than `file_bytes`: nothing is then to be read of `room`, and
/// nothing more has been asked of the source.
pub fn read(source: anytype, file_bytes: u64, room: *Room) error{ReadFailed}!Read {
    var magic: [4]u8 = @splat(0);
    _ = try source.readAt(0, &magic); // one too short is `parse`'s to refuse
    const header = audio.parse(source, file_bytes) catch |err| return switch (err) {
        error.ReadFailed => error.ReadFailed,
        else => |fault| .{ .refused = audio.refusal(fault) },
    };
    // no place in such a file is a time, nor a time a place
    if (header.rate() == 0) return .{ .refused = .unsupported_rate };

    var facts: Facts = .{
        .header = header,
        .container = switch (header) {
            .pcm => if (std.mem.eql(u8, &magic, "RIFF")) .wav else .aiff,
            .flac => .flac,
            .mp3 => .mp3,
        },
        .made = try form_file.markOf(source, file_bytes),
        .unplayable = form_file.refusalOf(header, file_bytes),
        .texts = try tags.texts(source, file_bytes, &room.texts),
    };
    for (std.enums.values(tags.Field)) |field| fit(&facts.texts, &room.texts, field);
    return .{ .audio = facts };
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

/// Every field a file's tags have a place for, and some that are not a text.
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
}

const frames_each = 2 * 44_100;

/// A file of `container`, two seconds at 44,100 Hz, with the tag `id3` or, in a FLAC,
/// `comments`. An MP3's is 153 frames of 128 kbit/s, their audio zeros.
fn fileOf(out: *std.ArrayList(u8), container: Container, id3: []const u8, comments: []const []const u8) !void {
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
    }
}

const kinds = std.enums.values(Container);

/// A file of `container` with every field in its tags.
fn wholeOf(out: *std.ArrayList(u8), container: Container) !void {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try allFrames(&frames);
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try build.tag(&tag, frames.items);
    try fileOf(out, container, tag.items, &.{
        "TITLE= A title\x09",  "ARTIST=\xef\xbb\xbfAn ar\xc2\xadtist", "ALBUM=An album",   "GENRE=House",
        "LABEL=A label",       "REMIXER=A remixer",                    "COMMENT=one\ntwo", "DATE=1999",
        "KEY=Abm",             "BPM=127.98",                           "RATING=5",         "PLAYCOUNT=7",
        "SERATO_PLAYCOUNT=12",
    });
}

/// A source that counts what is asked of it, and can fail at its `fails_at`th read and after.
const Counted = struct {
    bytes: []const u8,
    fails_at: usize = std.math.maxInt(usize),
    reads: usize = 0,
    asked_after: usize = 0,
    given: u64 = 0,

    pub fn readAt(self: *Counted, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        defer self.reads += 1;
        if (self.reads > self.fails_at) self.asked_after += 1;
        if (self.reads >= self.fails_at) return error.ReadFailed;
        const n = try (tags.Bytes{ .bytes = self.bytes }).readAt(offset, buffer);
        self.given += n;
        return n;
    }
};

var test_room: Room = .{};

fn factsOf(bytes: []const u8) !Facts {
    return (try read(tags.Bytes{ .bytes = bytes }, bytes.len, &test_room)).audio;
}

fn expectTexts(facts: *const Facts, want: std.enums.EnumFieldStruct(tags.Field, ?[]const u8, @as(?[]const u8, null))) !void {
    inline for (@typeInfo(tags.Field).@"enum".field_names) |field| {
        errdefer std.debug.print("field {s}\n", .{field});
        const got = facts.text(&test_room, @field(tags.Field, field));
        if (@field(want, field)) |text| try testing.expectEqualStrings(text, got orelse "") else try testing.expectEqual(null, got);
    }
}

test "a file of each kind with every field: its texts fit to store, its tempo, its stars and its audio's facts" {
    for (kinds) |container| {
        errdefer std.debug.print("a {t}\n", .{container});
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try wholeOf(&file, container);
        const facts = try factsOf(file.items);
        try testing.expectEqual(container, facts.container);
        try testing.expect(facts.made == null and !facts.texts.broken and facts.unplayable == null);
        try expectTexts(&facts, .{ .title = "A title", .artist = "An artist", .album = "An album", .genre = "House", .label = "A label", .remixer = "A remixer", .comment = "one two", .year = "1999", .key = "Abm" });
        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), facts.tempo());
        try testing.expectEqual(@as(u8, 5), facts.rating());
        try testing.expectEqual(@as(u32, 44_100), facts.rate());
        try testing.expectEqual(@as(u64, if (container == .mp3) 153 * 1152 else frames_each), facts.frames());
    }
}

test "a file's depth and rate are its own" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .wav, "", &.{});
    file.items[24..28].* = "\x80\xbb\x00\x00".*; // 48,000 Hz
    file.items[34] = 24;
    const facts = try factsOf(file.items);
    try testing.expectEqual(@as(?u8, 24), facts.header.bits());
    try testing.expectEqual(@as(u32, 48_000), facts.rate());
}

test "a file with no tags gives its audio's facts alone" {
    for (kinds) |container| {
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try fileOf(&file, container, "", &.{});
        const facts = try factsOf(file.items);
        try testing.expect(!facts.texts.broken and facts.frames() > 0);
        try expectTexts(&facts, .{});
        try testing.expectEqual(@as(u8, 0), facts.rating());
        try testing.expectEqual(@as(?units.MicroBpm, null), facts.tempo());
    }
}

test "tags that do not hold together refuse nothing: the audio's facts and what the tags say before the fault stand" {
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try build.tag(&tag, "TPE1\x00\x00\x00\x05\x00\x00\x00Name" ++ "TIT2\x00\x7f\xff\xff\x00\x00\x00A title");
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .wav, tag.items, &.{});
    const facts = try factsOf(file.items);
    try testing.expect(facts.texts.broken);
    try testing.expectEqual(@as(u64, frames_each), facts.frames());
    try expectTexts(&facts, .{ .artist = "Name" });
}

/// A WAV with a tag of `frames`.
fn taggedOf(out: *std.ArrayList(u8), frames: []const u8) !void {
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(gpa);
    try build.tag(&tag, frames);
    try fileOf(out, .wav, tag.items, &.{});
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
    const facts = try factsOf(file.items);
    for ([_]tags.Field{ .album, .genre, .label, .remixer, .year, .key, .artist, .title }) |field| {
        try testing.expectEqual(@as(usize, 2 * (long.len - 1)), facts.text(&test_room, field).?.len);
    }
}

test "a tag's edges: a tempo out of range is none, a rating is its stars, a text of nothing to see is none" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(gpa);
    try build.frame(&frames, "TBPM", "\x000.5");
    try build.frame(&frames, "POPM", "someone\x00\x80");
    try build.frame(&frames, "TIT2", "\x03 \xe2\x80\x8b\xc2\x85 ");
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try taggedOf(&file, frames.items);
    const facts = try factsOf(file.items);
    try testing.expectEqual(@as(?units.MicroBpm, null), facts.tempo());
    try testing.expectEqual(@as(u8, 3), facts.rating());
    try testing.expectEqual(@as(?[]const u8, null), facts.text(&test_room, .title));
}

test "a file no header reader takes is refused by its word; one read but not playable says why" {
    for ([_][]const u8{ "", "abc", "not a music file at all", "\x00\x00\x00\x20ftypM4A \x00\x00\x00\x00" }) |bytes| {
        try testing.expectEqual(Read{ .refused = .unknown_format }, try read(tags.Bytes{ .bytes = bytes }, bytes.len, &test_room));
    }
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try fileOf(&file, .wav, "", &.{});
    const rate = file.items[24..28].*;
    file.items[24..28].* = @splat(0);
    try testing.expectEqual(Read{ .refused = .unsupported_rate }, try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room));
    file.items[24..28].* = rate;
    file.items[22] = 1; // mono
    try testing.expectEqual(Read{ .refused = .unsupported_channels }, try read(tags.Bytes{ .bytes = file.items }, file.items.len, &test_room));
    file.items[22] = 2;
    // a length not known when the head was written is the file's rest
    const length = file.items[40..44].*;
    @memset(file.items[40..44], 0xFF);
    try testing.expectEqual(@as(?Refusal, null), (try factsOf(file.items)).unplayable);
    file.items[40..44].* = length;
    try testing.expectEqual(@as(?Refusal, .incomplete), (try factsOf(file.items[0 .. file.items.len - 1000])).unplayable);
    try testing.expectEqual(@as(?Refusal, .incomplete), (try factsOf(file.items[0..44])).unplayable);
}

test "a file in the page form is known for one made from another: its rate and frames are its source's" {
    const form = audio.form;
    // two seconds at 48,000 Hz
    const from = 2 * 48_000;
    const layout: form.Layout = .{ .frames = frames_each, .tags = 0, .waveform = false };
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try file.appendSlice(gpa, &layout.head(.{ .converter = 1, .version = 1, .rate = 48_000, .frames = from }));
    try file.appendSlice(gpa, &layout.dataHead());
    try file.appendNTimes(gpa, 0, @intCast(layout.size() - file.items.len));
    const facts = try factsOf(file.items);
    try testing.expect(facts.made != null and facts.unplayable == null);
    try testing.expectEqual(@as(u32, 48_000), facts.rate());
    try testing.expectEqual(@as(u64, from), facts.frames());
}

test "a read stopped at any of its reads fails at once and asks for nothing more" {
    for (kinds) |container| {
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try wholeOf(&file, container);
        var whole: Counted = .{ .bytes = file.items };
        _ = try read(&whole, file.items.len, &test_room);
        for (0..whole.reads) |n| {
            var source: Counted = .{ .bytes = file.items, .fails_at = n };
            try testing.expectError(error.ReadFailed, read(&source, file.items.len, &test_room));
            try testing.expectEqual(@as(usize, 0), source.asked_after);
        }
    }
}

test "an ordinary file costs a few KiB read, its audio none" {
    for (kinds) |container| {
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(gpa);
        try wholeOf(&file, container);
        var source: Counted = .{ .bytes = file.items };
        _ = try read(&source, file.items.len, &test_room);
        try testing.expect(source.given <= 8 * 1024);
    }
}

test "a file's name says whether it is worth opening" {
    for ([_][]const u8{ "a.wav", "A.WAV", "a.b.flac", "a.Mp3", "a.m4a", "a.aifc" }) |name| try testing.expect(isAudioName(name));
    for ([_][]const u8{ "", ".wav", "wav", "a.wav.txt", "a.", "a.jpg", "a.wavx" }) |name| try testing.expect(!isAudioName(name));
}
