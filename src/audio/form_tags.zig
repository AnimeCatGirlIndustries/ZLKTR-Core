//! What a page-form file carries of its source's tags, written from the source whatever its
//! container: the body of the `id3 ` chunk before the audio (`write`), and the pictures of
//! the `id3 ` chunk after it (`Pictures`). Both are ID3v2.4 tags, so the readers a deck
//! already has (`tags.zig`, `picture.zig`) give from the served file what they give from
//! the source. docs/spec/audio-form.md, "The desktop's side".
//!
//! Pure: it asks its caller for the source's bytes at an offset, as the tag readers do, and
//! allocates nothing.
const std = @import("std");
const constants = @import("../constants.zig");
const tags = @import("../tags.zig");
const units = @import("../units.zig");
const chunks = @import("chunks.zig");
const flac = @import("flac.zig");
const picture = @import("picture.zig");

const bounds = constants.tags;

const fields = std.enums.values(tags.Field);

/// The room `write` reads the source's text into: every field at the longest `tags.texts`
/// gives one, which is its bound of the file's bytes twice over, a one-byte character
/// being two as UTF-8. With it no field's text is cut for another's.
pub const texts_bytes = fields.len * 2 * bounds.text_bytes;

/// The most `write` makes: what its `out` must hold. Never more than the chunk's bound, so
/// nothing is ever cut to fit the chunk: a mark is carried as far as the readers read it,
/// a text for `bounds.text_bytes` of UTF-8.
pub const bytes_most = most: {
    const object_lead = 1 + "application/octet-stream".len + 1 + 1 + "Serato Markers2".len + 1;
    const objects = 2 * (frame_head + object_lead + bounds.object_bytes);
    // a number as text: ten digits, a point and six more at most
    const tempo = frame_head + 1 + 17;
    // a text's longest lead is the comment's (an encoding, a language, an empty
    // description) or the producer's (an encoding, its name, a zero)
    const text = frame_head + 1 + "PRODUCER".len + 1 + bounds.text_bytes;
    break :most tag_head + objects + tempo + fields.len * text;
};

comptime {
    std.debug.assert(bytes_most <= constants.audio_form.tags_bytes_max);
}

const tag_head = 10;
const frame_head = 10;
/// The most an ID3v2.4 length says, a tag's or a frame's: 28 bits.
const length_most = (1 << 28) - 1;

fn syncsafe(n: u32) [4]u8 {
    std.debug.assert(n <= length_most);
    return .{ @intCast(n >> 21 & 0x7F), @intCast(n >> 14 & 0x7F), @intCast(n >> 7 & 0x7F), @intCast(n & 0x7F) };
}

/// An ID3v2.4 tag's header for frames `body` bytes long: no flags, no padding.
fn tagHead(body: u32) [tag_head]u8 {
    return "ID3\x04\x00\x00".* ++ syncsafe(body);
}

/// The tag being written into `out`.
const Tag = struct {
    out: []u8,
    at: usize = tag_head,

    /// A frame begun: its header, the length to be said at its end. Where it began.
    fn begin(self: *Tag, id: *const [4]u8, lead: []const u8) usize {
        const began = self.at;
        @memcpy(self.out[began..][0..4], id);
        self.out[began + 8 ..][0..2].* = .{ 0, 0 };
        self.at += frame_head;
        self.put(lead);
        return began;
    }

    fn put(self: *Tag, bytes: []const u8) void {
        @memcpy(self.out[self.at..][0..bytes.len], bytes);
        self.at += bytes.len;
    }

    fn end(self: *Tag, began: usize) void {
        self.out[began + 4 ..][0..4].* = syncsafe(@intCast(self.at - began - frame_head));
    }

    /// A frame begun and found to hold nothing: as if never begun.
    fn drop(self: *Tag, began: usize) void {
        self.at = began;
    }
};

/// What a reading of the source's tags that does not hold together gives: nothing carried
/// of it. Only bytes the source could not supply fail the writing.
fn held(comptime T: type, read: tags.Error!?T) error{ReadFailed}!?T {
    return read catch |e| switch (e) {
        error.ReadFailed => error.ReadFailed,
        error.Malformed => null,
    };
}

/// One of Serato's objects as a general object, its bytes as far as the readers read them
/// (`bounds.object_bytes`). False when the source has none.
fn carryObject(tag: *Tag, source: anytype, which: tags.Serato) error{ReadFailed}!bool {
    const began = tag.begin("GEOB", "\x00application/octet-stream\x00\x00");
    tag.put(which.id3Name());
    tag.put("\x00");
    const got = try held([]const u8, tags.readObject(source, which, tag.out[tag.at..][0..bounds.object_bytes])) orelse "";
    if (got.len == 0) {
        tag.drop(began);
        return false;
    }
    tag.at += got.len;
    tag.end(began);
    return true;
}

/// The frame a field's text is written as, and what stands before the text in it: UTF-8
/// (encoding 3); a comment of no language and no description; a producer as the described
/// text `tags.texts` reads one from.
fn frameOf(field: tags.Field) struct { *const [4]u8, []const u8 } {
    return switch (field) {
        .title => .{ "TIT2", "\x03" },
        .artist => .{ "TPE1", "\x03" },
        .album => .{ "TALB", "\x03" },
        .genre => .{ "TCON", "\x03" },
        .label => .{ "TPUB", "\x03" },
        .remixer => .{ "TPE4", "\x03" },
        .comment => .{ "COMM", "\x03XXX\x00" },
        .year => .{ "TDRC", "\x03" },
        .key => .{ "TKEY", "\x03" },
        .producer => .{ "TXXX", "\x03PRODUCER\x00" },
    };
}

/// The body of the `id3 ` chunk a page-form file has before its audio, from the tags of
/// `source`, a file `file_bytes` long of any container the tag readers read: an ID3v2.4 tag
/// in `out` (`bytes_most` of room), or nothing when the source has nothing carried, and
/// the file then has no such chunk. `texts_room` is `texts_bytes` of the caller's memory.
///
/// Carried, in this order: Serato's markers (`Markers2`; the older `Markers_` from a source
/// that has only that) and its beat grid, each as far as the readers read one; the tempo
/// (`tags.tempoAt`, which `tags.texts` gives too), written as a decimal that reads back the same;
/// every text `tags.texts` gives (`tags.Field`), as UTF-8, up to a zero byte where a
/// FLAC's comment holds one and for `bounds.text_bytes` at most, cut at a character's
/// edge. Nothing else: no picture, no rating or count, no other object.
///
/// A text cut, by `tags.texts` or here, reads back from the served file as whole: the
/// served text is to show, and never the source of a write, which goes to the source's
/// own tags. Of tags that do not hold together what stands before the fault is carried.
pub fn write(source: anytype, file_bytes: u64, texts_room: []u8, out: []u8) error{ReadFailed}![]const u8 {
    std.debug.assert(texts_room.len >= texts_bytes and out.len >= bytes_most);
    const room = texts_room[0..texts_bytes];
    var tag: Tag = .{ .out = out };

    if (!try carryObject(&tag, source, .markers)) _ = try carryObject(&tag, source, .markers_old);
    _ = try carryObject(&tag, source, .beat_grid);

    const found = try tags.texts(source, file_bytes, room);

    if (found.tempo) |tempo| {
        const began = tag.begin("TBPM", "\x03");
        const fraction = tempo % 1_000_000;
        var digits: [17]u8 = undefined;
        var said: []const u8 = std.fmt.bufPrint(&digits, "{d}.{d:0>6}", .{ tempo / 1_000_000, fraction }) catch unreachable;
        said = std.mem.trimEnd(u8, said, "0");
        tag.put(std.mem.trimEnd(u8, said, "."));
        tag.end(began);
    }

    for (fields) |field| {
        const whole = found.get(room, field) orelse continue;
        var len = std.mem.indexOfScalar(u8, whole, 0) orelse whole.len;
        if (len > bounds.text_bytes) {
            // the text is UTF-8: back to the first byte of the character that lies across
            len = bounds.text_bytes;
            while (whole[len] & 0xC0 == 0x80) len -= 1;
        }
        const text = whole[0..len];
        if (text.len == 0) continue;
        const frame = frameOf(field);
        const began = tag.begin(frame[0], frame[1]);
        tag.put(text);
        tag.end(began);
    }

    if (tag.at == tag_head) return out[0..0];
    out[0..tag_head].* = tagHead(@intCast(tag.at - tag_head));
    return out[0..tag.at];
}

/// One picture of a source, as the pictures' chunk carries it: an `APIC` frame of the
/// source's MIME type and kind, no description, and the picture's bytes as they lie.
pub const Picture = struct {
    lead: picture.Lead,

    /// The most `head` makes.
    pub const head_most = frame_head + 1 + picture.Lead.mime_most + 3;

    fn leadBytes(self: *const Picture) u32 {
        return 1 + @as(u32, self.lead.mime_len) + 3;
    }

    /// The frame whole: its header, its lead and the picture.
    pub fn frameBytes(self: *const Picture) u64 {
        return frame_head + self.leadBytes() + self.lead.bytes.len;
    }

    /// What is written before the picture's bytes, into `out`.
    pub fn head(self: *const Picture, out: *[head_most]u8) []const u8 {
        const mime = self.lead.mime();
        @memcpy(out[0..4], "APIC");
        out[4..8].* = syncsafe(@intCast(self.leadBytes() + self.lead.bytes.len));
        out[8..11].* = .{ 0, 0, 0 };
        @memcpy(out[11..][0..mime.len], mime);
        out[11 + mime.len ..][0..3].* = .{ 0, self.lead.kind, 0 };
        return out[0 .. frame_head + self.leadBytes()];
    }

    /// Where the picture's bytes are in the source.
    pub fn bytes(self: *const Picture) units.Span {
        return self.lead.bytes;
    }
};

/// The pictures of a source, in the source's order, each once: a FLAC's PICTURE blocks, the
/// picture frames of an MP3's tag, those of every ID3 chunk of a WAV or an AIFF. A picture
/// whose frame's body is not its own bytes (`tags.Frame.plain`), that has no bytes, whose
/// type's text holds a zero byte, whose bytes run past the file's end or that would take
/// the tag past what an ID3v2.4 length says is passed over, as is a tag that does not
/// hold together, from the frame that does not. A value: it holds no pointer.
///
/// A writer walks them twice with the same source: once for `chunkBytes`, which a file's
/// size needs, and once to write, `picturesTagHead` and then each picture's `head` and bytes. A
/// walk that failed (`error.ReadFailed`) is not gone on with: it is begun again from a new
/// value, since what it had passed when the read failed is not given again.
pub const Pictures = struct {
    where: union(enum) {
        start,
        flac: flac.Blocks,
        /// A tag's frames; of a WAV or an AIFF, the chunks after its chunk too.
        tag: struct { frames: tags.Frames, chunks: ?chunks.Chunks },
        chunks: chunks.Chunks,
        done,
    } = .start,
    /// The frames given so far, whole.
    body: u32 = 0,

    pub fn next(self: *Pictures, source: anytype, file_bytes: u64) error{ReadFailed}!?Picture {
        while (true) switch (self.where) {
            .done => return null,
            .start => {
                var magic: [4]u8 = undefined;
                self.where = .done;
                if (try source.readAt(0, &magic) != magic.len) continue;
                if (try flac.Blocks.init(source)) |walk| {
                    self.where = .{ .flac = walk };
                } else if (std.mem.eql(u8, magic[0..3], "ID3")) {
                    if (try held(tags.Frames, tags.Frames.init(source, .{ .offset = 0, .len = file_bytes }))) |frames| self.where = .{ .tag = .{ .frames = frames, .chunks = null } };
                } else if (try chunks.Chunks.init(source)) |walk| {
                    self.where = .{ .chunks = walk };
                }
            },
            .flac => |*walk| {
                const block = try walk.next(source) orelse {
                    self.where = .done;
                    continue;
                };
                if (block.kind != 6) continue;
                if (self.taken(try picture.flacLead(source, block.body.offset), file_bytes)) |p| return p;
            },
            .chunks => |*walk| {
                const chunk = (if (walk.at + 8 > file_bytes) null else try walk.next(source)) orelse {
                    self.where = .done;
                    continue;
                };
                if (!chunks.isId3(chunk.id)) continue;
                const frames = try held(tags.Frames, tags.Frames.init(source, chunk.body)) orelse continue;
                const after = walk.*;
                self.where = .{ .tag = .{ .frames = frames, .chunks = after } };
            },
            .tag => |*tag| {
                // a tag unsynchronised whole has no picture that lies as its own bytes
                const frame = (if (tag.frames.undo != null) null else try tag.frames.next(source)) orelse {
                    const after = tag.chunks;
                    self.where = if (after) |walk| .{ .chunks = walk } else .done;
                    continue;
                };
                const version = tag.frames.version;
                const picture_frame = std.mem.eql(u8, &frame.id, if (version == 2) "PIC " else "APIC");
                if (!picture_frame or !frame.plain(version)) continue;
                if (self.taken(try picture.apicLead(source, version, frame.body), file_bytes)) |p| return p;
            },
        };
    }

    /// The picture of a lead read, counted, when it is one carried.
    fn taken(self: *Pictures, read: ?picture.Lead, file_bytes: u64) ?Picture {
        const lead = read orelse return null;
        if (lead.bytes.len == 0 or lead.bytes.offset > file_bytes or lead.bytes.len > file_bytes - lead.bytes.offset) return null;
        // a zero would end the type early in the frame written, and what follows be misread
        if (std.mem.indexOfScalar(u8, lead.mime(), 0) != null) return null;
        const p: Picture = .{ .lead = lead };
        if (p.frameBytes() > length_most - self.body) return null;
        self.body += @intCast(p.frameBytes());
        return p;
    }

    /// The pictures' chunk's body after the walk's end, a tag's header and the frames given:
    /// nothing when no picture was, and the file then has no such chunk.
    pub fn chunkBytes(self: *const Pictures) u32 {
        return if (self.body == 0) 0 else tag_head + self.body;
    }
};

/// The first bytes of the pictures' chunk's body, `chunk_bytes` whole as a walk counted it
/// (`Pictures.chunkBytes`), for a file with a picture.
pub fn picturesTagHead(chunk_bytes: u32) [tag_head]u8 {
    return tagHead(chunk_bytes - tag_head);
}

const testing = std.testing;
const form = @import("form.zig");
const header = @import("header.zig");
const build = tags.build;
const Bytes = tags.Bytes;

const a = testing.allocator;

const markers = "\x01\x01markers two: cues and loops" ++ "\x00\xff\x7f";
const grid = "\x01\x00\x00\x00\x00\x01grid\x00";
const jpeg = "\xff\xd8\xff\xe0 a front cover \xff\xd9";
const png = "\x89PNG a back cover";
/// "Añejo" twice: as UTF-16 with its mark, and as UTF-8.
const title_16 = "\x01\xff\xfeA\x00\xf1\x00e\x00j\x00o\x00";
const title_8 = "A\xc3\xb1ejo";

/// The frames of an ID3v2.3 tag that holds everything carried and things that are not.
fn id3Frames(out: *std.ArrayList(u8)) !void {
    try build.geob(out, "Serato Overview", "an overview of the source's bytes");
    try build.frame(out, "APIC", "\x00image/png\x00\x04a back\x00" ++ png);
    try build.geob(out, "Serato Markers_", "the old markers");
    try build.geob(out, "Serato Markers2", markers);
    try build.frame(out, "TIT2", title_16);
    try build.frame(out, "TPE1", "\x00An artist");
    try build.frame(out, "TALB", "\x00An album");
    try build.frame(out, "TCON", "\x00House");
    try build.frame(out, "TPUB", "\x00A label");
    try build.frame(out, "TPE4", "\x00A remixer");
    try build.frame(out, "COMM", "\x00eng\x00A comment");
    try build.frame(out, "TYER", "\x001999");
    try build.frame(out, "TKEY", "\x00Abm");
    try build.frame(out, "TXXX", "\x00PRODUCER\x00A producer");
    try build.frame(out, "TBPM", "\x00127.98");
    try build.frame(out, "POPM", "someone\x00\xff\x00\x00\x00\x07");
    try build.geob(out, "Serato BeatGrid", grid);
    try build.frame(out, "APIC", "\x00image/jpeg\x00\x03\x00" ++ jpeg);
}

const Container = enum { wav, aiff, mp3, flac };

/// A source of each container, holding the same tags.
fn sourceOf(container: Container, out: *std.ArrayList(u8)) !void {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    if (container != .flac) {
        try id3Frames(&frames);
        try build.tag(&tag, frames.items);
    }
    switch (container) {
        .wav => try build.wav(out, tag.items),
        .aiff => {
            try out.appendSlice(a, "FORM\x00\x00\x00\x00AIFF");
            try build.chunk(out, "SSND", "audio", .big);
            try build.chunk(out, "ID3 ", tag.items, .big);
        },
        .mp3 => {
            try out.appendSlice(a, tag.items);
            try out.appendSlice(a, "\xff\xfb the audio");
        },
        .flac => {
            var markers_comment: std.ArrayList(u8) = .empty;
            defer markers_comment.deinit(a);
            try build.flacComment(&markers_comment, "SERATO_MARKERS_V2", "Serato Markers2", markers);
            var grid_comment: std.ArrayList(u8) = .empty;
            defer grid_comment.deinit(a);
            try build.flacComment(&grid_comment, "SERATO_BEATGRID", "Serato BeatGrid", grid);
            try build.flac(out, &.{
                "SERATO_OVERVIEW=bm90IGNhcnJpZWQ=", markers_comment.items, "TITLE=" ++ title_8,
                "ARTIST=An artist",                 "ALBUM=An album",      "GENRE=House",
                "LABEL=A label",                    "REMIXER=A remixer",   "COMMENT=A comment",
                "DATE=1999",                        "KEY=Abm",             "PRODUCER=A producer",
                "BPM=127.98",                       "RATING=5",            grid_comment.items,
            });
            // the comments' block is no longer the last: two pictures follow it
            out.items[42] = 0x04;
            try flacPicture(out, false, 4, "image/png", "a back", png);
            try flacPicture(out, true, 3, "image/jpeg", "", jpeg);
        },
    }
}

fn flacPicture(out: *std.ArrayList(u8), last: bool, kind: u32, mime: []const u8, description: []const u8, bytes: []const u8) !void {
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(a);
    var word: [4]u8 = undefined;
    for ([_]struct { u32, []const u8 }{ .{ kind, "" }, .{ @intCast(mime.len), mime }, .{ @intCast(description.len), description } }) |part| {
        std.mem.writeInt(u32, &word, part[0], .big);
        try body.appendSlice(a, &word);
        try body.appendSlice(a, part[1]);
    }
    try body.appendNTimes(a, 0, 16);
    std.mem.writeInt(u32, &word, @intCast(bytes.len), .big);
    try body.appendSlice(a, &word);
    try body.appendSlice(a, bytes);
    try out.appendSlice(a, &.{ if (last) 0x86 else 0x06, @intCast(body.items.len >> 16), @intCast(body.items.len >> 8 & 0xFF), @intCast(body.items.len & 0xFF) });
    try out.appendSlice(a, body.items);
}

var room_texts: [texts_bytes]u8 = undefined;
var room_tag: [bytes_most]u8 = undefined;

/// The page-form file a writer makes of `source`: four frames of silence, the tags before
/// them, the pictures after; no waveform. By `form.Layout`, as a converter writes one.
fn served(source: []const u8, out: *std.ArrayList(u8)) !void {
    const from: Bytes = .{ .bytes = source };
    const tag = try write(from, source.len, &room_texts, &room_tag);
    var count: Pictures = .{};
    while (try count.next(from, source.len)) |_| {}
    const layout: form.Layout = .{ .frames = 4, .tags = @intCast(tag.len), .waveform = false, .pictures = count.chunkBytes() };
    try testing.expect(layout.fits());

    try out.appendSlice(a, &layout.head(.{ .converter = constants.audio_form.converter_version, .version = 2, .rate = 44_100, .frames = 4 }));
    if (tag.len != 0) {
        try out.appendSlice(a, &layout.tagsHead());
        try out.appendSlice(a, tag);
        if (tag.len & 1 == 1) try out.append(a, 0);
    }
    try out.appendSlice(a, &layout.dataHead());
    try out.appendNTimes(a, 0, 4 * form.frame_bytes);
    if (count.chunkBytes() != 0) {
        try out.appendSlice(a, &layout.picturesHead());
        try out.appendSlice(a, &picturesTagHead(count.chunkBytes()));
        var walk: Pictures = .{};
        var head: [Picture.head_most]u8 = undefined;
        while (try walk.next(from, source.len)) |p| {
            try out.appendSlice(a, p.head(&head));
            const span = p.bytes();
            try out.appendSlice(a, source[@intCast(span.offset)..][0..@intCast(span.len)]);
        }
        try testing.expectEqual(count.chunkBytes(), walk.chunkBytes());
        if (count.chunkBytes() & 1 == 1) try out.append(a, 0);
    }
    try testing.expectEqual(layout.size(), out.items.len);
}

/// The tempo a deck reads of a file whole in memory.
fn tempoIn(source: Bytes) !?units.MicroBpm {
    var where: tags.Where = .{};
    return tags.tempoAt(source, where.step(source, source.bytes.len).at);
}

test "from each container the served file's marks, grid, tempo, text and picture are the source's" {
    for (std.enums.values(Container)) |container| {
        errdefer std.debug.print("container {t}\n", .{container});
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(a);
        try sourceOf(container, &source);
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(a);
        try served(source.items, &file);
        const from: Bytes = .{ .bytes = source.items };
        const to: Bytes = .{ .bytes = file.items };

        // the served file is a WAV today's reader takes, its audio where the layout says
        _ = try header.parse(to, file.items.len);

        var one: [64]u8 = undefined;
        var other: [64]u8 = undefined;
        for ([_]tags.Serato{ .markers, .beat_grid }) |which| {
            const want = (try tags.readObject(from, which, &one)).?;
            try testing.expectEqualSlices(u8, want, (try tags.readObject(to, which, &other)).?);
        }
        try testing.expectEqualSlices(u8, markers, (try tags.readObject(to, .markers, &other)).?);
        try testing.expectEqualSlices(u8, grid, (try tags.readObject(to, .beat_grid, &other)).?);
        // the old markers are not carried beside the new
        try testing.expectEqual(@as(?[]const u8, null), try tags.readObject(to, .markers_old, &other));

        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), try tempoIn(from));
        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), try tempoIn(to));

        var source_text: [1024]u8 = undefined;
        var served_text: [1024]u8 = undefined;
        const want = try tags.texts(from, source.items.len, &source_text);
        const got = try tags.texts(to, file.items.len, &served_text);
        for (fields) |field| {
            errdefer std.debug.print("field {t}\n", .{field});
            try testing.expectEqualStrings(want.get(&source_text, field).?, got.get(&served_text, field).?);
        }
        try testing.expectEqualStrings(title_8, got.get(&served_text, .title).?);
        try testing.expectEqualStrings("1999", got.get(&served_text, .year).?);
        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), got.tempo);
        try testing.expect(got.cut.eql(.empty) and got.bad.eql(.empty));
        // a rating is not carried, nor a count of plays, which the ID3 sources' popularity
        // frame holds
        try testing.expectEqual(@as(?u8, 5), want.rating);
        try testing.expectEqual(@as(?u8, null), got.rating);
        try testing.expectEqual(@as(?u32, if (container == .flac) null else 7), want.plays);
        try testing.expectEqual(@as(?u32, null), got.plays);

        // the picture a jog shows: the front cover, the second in the file, from both
        var picture_one: [64]u8 = undefined;
        var picture_other: [64]u8 = undefined;
        var find: picture.Find = .{ .where = switch (container) {
            .flac => .{ .flac = null },
            .mp3 => .mp3,
            .wav, .aiff => .{ .chunks = null },
        } };
        try testing.expectEqual(picture.Result{ .jpeg = jpeg.len }, find.step(from, source.items.len, &picture_one));
        var find_served: picture.Find = .{ .where = .{ .chunks = null } };
        try testing.expectEqual(picture.Result{ .jpeg = jpeg.len }, find_served.step(to, file.items.len, &picture_other));
        try testing.expectEqualSlices(u8, jpeg, picture_other[0..jpeg.len]);

        // both pictures are carried, in the source's order, their kinds the source's
        var walk: Pictures = .{};
        const first = (try walk.next(to, file.items.len)).?;
        try testing.expectEqualStrings("image/png", first.lead.mime());
        try testing.expectEqual(@as(u8, 4), first.lead.kind);
        try testing.expectEqualSlices(u8, png, file.items[@intCast(first.bytes().offset)..][0..@intCast(first.bytes().len)]);
        const second = (try walk.next(to, file.items.len)).?;
        try testing.expectEqualStrings("image/jpeg", second.lead.mime());
        try testing.expectEqual(@as(u8, 3), second.lead.kind);
        try testing.expectEqual(@as(?Picture, null), try walk.next(to, file.items.len));

        // Serato's overview, of the source's bytes, is nowhere in the served file
        try testing.expect(std.mem.indexOf(u8, file.items, "Overview") == null);
        try testing.expect(std.mem.indexOf(u8, file.items, "OVERVIEW") == null);
    }
}

test "the tag written, byte for byte: a 2.4 tag of plain frames, lengths seven bits a byte" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    try build.frame(&frames, "TBPM", "\x00120.50");
    try build.frame(&frames, "COMM", "\x00eng\x00Hi");
    const long: [200]u8 = @splat('g');
    try build.geob(&frames, "Serato BeatGrid", &long);
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try build.tag(&tag, frames.items);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try build.wav(&source, tag.items);

    const written = try write(Bytes{ .bytes = source.items }, source.items.len, &room_texts, &room_tag);
    // the grid's frame: 43 bytes of lead and 200 of the object, 243 = 1 x 128 + 115; the
    // frames together 253 + 16 + 17 = 286 = 2 x 128 + 30
    const expected = "ID3\x04\x00\x00\x00\x00\x02\x1e" ++
        "GEOB\x00\x00\x01\x73\x00\x00" ++ "\x00application/octet-stream\x00\x00Serato BeatGrid\x00" ++ long ++
        "TBPM\x00\x00\x00\x06\x00\x00" ++ "\x03120.5" ++
        "COMM\x00\x00\x00\x07\x00\x00" ++ "\x03XXX\x00Hi";
    try testing.expectEqualSlices(u8, expected, written);
}

test "a source with only the old markers has them carried; one with no tags, or a tag that cannot be read at all, has no chunk" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    try build.geob(&frames, "Serato Markers_", "the old markers");
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try build.tag(&tag, frames.items);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try build.wav(&source, tag.items);
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(a);
    try served(source.items, &file);
    var out: [32]u8 = undefined;
    try testing.expectEqualStrings("the old markers", (try tags.readObject(Bytes{ .bytes = file.items }, .markers_old, &out)).?);
    try testing.expectEqual(@as(?[]const u8, null), try tags.readObject(Bytes{ .bytes = file.items }, .markers, &out));

    // no tags: nothing written, no picture, and the file is the head, `data` and no more
    const bare = "RIFF\x00\x00\x00\x00WAVEdata\x00\x00\x00\x00";
    try testing.expectEqual(@as(usize, 0), (try write(Bytes{ .bytes = bare }, bare.len, &room_texts, &room_tag)).len);
    var none: Pictures = .{};
    try testing.expectEqual(@as(?Picture, null), try none.next(Bytes{ .bytes = bare }, bare.len));
    try testing.expectEqual(@as(u32, 0), none.chunkBytes());
    var plain: std.ArrayList(u8) = .empty;
    defer plain.deinit(a);
    try served(bare, &plain);
    try testing.expectEqual(@as(usize, form.head_bytes + 8 + 4 * form.frame_bytes), plain.items.len);

    // a compressed 2.2 tag is one the readers refuse: nothing carried, and no error
    var bad: std.ArrayList(u8) = .empty;
    defer bad.deinit(a);
    try build.wav(&bad, "ID3\x02\x00\x40\x00\x00\x00\x0c" ++ "TBP\x00\x00\x04\x00120" ++ "\x00\x00");
    try testing.expectEqual(@as(usize, 0), (try write(Bytes{ .bytes = bad.items }, bad.items.len, &room_texts, &room_tag)).len);
    var bad_pictures: Pictures = .{};
    try testing.expectEqual(@as(?Picture, null), try bad_pictures.next(Bytes{ .bytes = bad.items }, bad.items.len));
    // an unsynchronised one is carried undone, without its pictures
    bad.clearRetainingCapacity();
    try build.wav(&bad, "ID3\x03\x00\x80\x00\x00\x00\x39" ++ "TIT2\x00\x00\x00\x05\x00\x00\x01\xFF\x00\xFEa\x00" ++ "APIC\x00\x00\x00\x0F\x00\x00\x00image/jpeg\x00\x03\x00x" ++ "TBPM\x00\x00\x00\x04\x00\x00\x00120" ++ "\x00\x00");
    const undone = try write(Bytes{ .bytes = bad.items }, bad.items.len, &room_texts, &room_tag);
    try testing.expectEqual(@as(?units.MicroBpm, 120_000_000), try tempoIn(Bytes{ .bytes = undone }));
    try testing.expectEqualStrings("a", (try tags.texts(Bytes{ .bytes = undone }, undone.len, &out)).get(&out, .title).?);
    var undone_pictures: Pictures = .{};
    try testing.expectEqual(@as(?Picture, null), try undone_pictures.next(Bytes{ .bytes = bad.items }, bad.items.len));
    // not a file of any container read
    try testing.expectEqual(@as(usize, 0), (try write(Bytes{ .bytes = "what" }, 4, &room_texts, &room_tag)).len);
    try testing.expectEqual(@as(usize, 0), (try write(Bytes{ .bytes = "" }, 0, &room_texts, &room_tag)).len);
}

test "every text at its longest and both objects at theirs fit, the objects whole" {
    var comments: std.ArrayList(u8) = .empty;
    defer comments.deinit(a);
    var list: [12][]const u8 = undefined;
    var ends: [13]usize = undefined;
    ends[0] = 0;
    const keys = [_][]const u8{ "TITLE", "ARTIST", "ALBUM", "GENRE", "LABEL", "REMIXER", "COMMENT", "DATE", "KEY", "PRODUCER" };
    for (keys, 0..) |key, i| {
        try comments.appendSlice(a, key);
        try comments.append(a, '=');
        // longer than is read: cut at the readers' bound
        try comments.appendNTimes(a, 'a' + @as(u8, @intCast(i)), bounds.text_bytes + 100);
        ends[i + 1] = comments.items.len;
    }
    const object = try a.alloc(u8, bounds.object_bytes + 500);
    defer a.free(object);
    for (object, 0..) |*b, i| b.* = @truncate(i * 7 + 1);
    try build.flacComment(&comments, "SERATO_MARKERS_V2", "Serato Markers2", object);
    ends[11] = comments.items.len;
    try build.flacComment(&comments, "SERATO_BEATGRID", "Serato BeatGrid", object);
    ends[12] = comments.items.len;
    for (&list, 0..) |*c, i| c.* = comments.items[ends[i]..ends[i + 1]];
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try build.flac(&source, &list);
    const from: Bytes = .{ .bytes = source.items };

    const written = try write(from, source.items.len, &room_texts, &room_tag);
    try testing.expect(written.len <= bytes_most);
    // short of the most by 315: the tempo, which this source has none of (28); the texts'
    // leads shorter than the longest (eight of 1 byte and the comment's 5 against 10: 77);
    // and each object 105 short of the readers' bound, a comment's 6,144 bytes being 6,060
    // of base64 in lines of 72 and so 4,545 bytes, 42 of them the object's own lead (210)
    try testing.expectEqual(@as(usize, bytes_most - 315), written.len);

    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(a);
    try served(source.items, &file);
    const to: Bytes = .{ .bytes = file.items };
    // the first sample is within the form's bound
    try testing.expect((try form.markOf(file.items[0..form.head_bytes])).?.audio_offset <= 65_636);

    const one = try a.alloc(u8, 2 * bounds.object_bytes);
    defer a.free(one);
    const other = try a.alloc(u8, 2 * bounds.object_bytes);
    defer a.free(other);
    for ([_]tags.Serato{ .markers, .beat_grid }) |which| {
        const want = (try tags.readObject(from, which, one)).?;
        // as far as a FLAC's comment is read, less the object's own lead
        try testing.expectEqual(@as(usize, bounds.object_bytes - 105), want.len);
        try testing.expectEqualSlices(u8, want, (try tags.readObject(to, which, other)).?);
    }
    const got = try tags.texts(to, file.items.len, &room_texts);
    for (fields, 0..) |field, i| {
        const text = got.get(&room_texts, field).?;
        try testing.expectEqual(@as(usize, bounds.text_bytes), text.len);
        try testing.expectEqual('a' + @as(u8, @intCast(i)), text[text.len - 1]);
    }
}

test "pictures passed over: one with no bytes, one past the file's end, a frame not plain; a picture's frame byte for byte" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    try build.frame(&frames, "APIC", "\x00image/png\x00\x00\x00");
    // compressed: its second flag byte says so
    try frames.appendSlice(a, "APIC\x00\x00\x00\x10\x00\x80" ++ "\x00image/png\x00\x00\x00zip");
    try build.frame(&frames, "APIC", "\x01image/gif\x00\x12\xff\xfed\x00\x00\x00GIF");
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try build.tag(&tag, frames.items);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try source.appendSlice(a, tag.items);
    const from: Bytes = .{ .bytes = source.items };

    var walk: Pictures = .{};
    const only = (try walk.next(from, source.items.len)).?;
    try testing.expectEqual(@as(?Picture, null), try walk.next(from, source.items.len));
    var head: [Picture.head_most]u8 = undefined;
    // the description is not carried; the kind is
    try testing.expectEqualSlices(u8, "APIC\x00\x00\x00\x10\x00\x00" ++ "\x00image/gif\x00\x12\x00", only.head(&head));
    try testing.expectEqual(@as(u64, 26), only.frameBytes());
    try testing.expectEqual(@as(u32, 36), walk.chunkBytes());
    try testing.expectEqualSlices(u8, "ID3\x04\x00\x00\x00\x00\x00\x1a", &picturesTagHead(walk.chunkBytes()));

    // the file cut short of the picture's last byte: no picture
    var short: Pictures = .{};
    const cut = source.items.len - 16 - 1;
    try testing.expectEqualStrings("GIF", source.items[cut - 2 ..][0..3]);
    try testing.expectEqual(@as(?Picture, null), try short.next(from, cut));

    // a 2.2 tag's picture: three letters for its format
    const old = "ID3\x02\x00\x00\x00\x00\x00\x0e" ++ "PIC\x00\x00\x08\x00PNG\x05\x00ab";
    var two: Pictures = .{};
    const p = (try two.next(Bytes{ .bytes = old }, old.len)).?;
    try testing.expectEqualStrings("image/png", p.lead.mime());
    try testing.expectEqual(@as(u8, 5), p.lead.kind);
    try testing.expectEqual(units.Span{ .offset = 22, .len = 2 }, p.bytes());
}

/// A WAV whose tag is `frames`, written through `write`: the tag written.
fn writtenOf(frames: []const u8) ![]const u8 {
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try build.tag(&tag, frames);
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try build.wav(&source, tag.items);
    return write(Bytes{ .bytes = source.items }, source.items.len, &room_texts, &room_tag);
}

test "a text that is longer as UTF-8 than the readers' bound is cut at a character's edge, and no text is cut for another's" {
    // eight texts of 4,096 one-byte characters that are two bytes each as UTF-8: each is
    // read whole, 8,192 bytes, and carried for 4,096
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    var body: [1 + bounds.text_bytes]u8 = @splat(0xE9);
    body[0] = 0;
    for ([_]*const [4]u8{ "TIT2", "TPE1", "TALB", "TCON", "TPUB", "TPE4", "TYER", "TKEY" }) |id| try build.frame(&frames, id, &body);
    const eight = try writtenOf(frames.items);
    try testing.expect(eight.len <= bytes_most);
    const read = try tags.texts(Bytes{ .bytes = eight }, eight.len, &room_texts);
    for ([_]tags.Field{ .title, .artist, .album, .genre, .label, .remixer, .year, .key }) |field| {
        const text = read.get(&room_texts, field).?;
        try testing.expectEqual(@as(usize, bounds.text_bytes), text.len);
        try testing.expectEqualSlices(u8, "\xc3\xa9", text[text.len - 2 ..]);
    }
    // read back as whole: the served text is to show
    try testing.expect(read.cut.eql(.empty));

    // 1,500 characters of three bytes each, written as UTF-16: 4,500 bytes, carried for
    // 1,365 of them, 4,095 bytes, the bound lying across the next
    frames.clearRetainingCapacity();
    var wide: [3 + 2 * 1500]u8 = undefined;
    wide[0..3].* = .{ 1, 0xFF, 0xFE };
    for (0..1500) |i| wide[3 + 2 * i ..][0..2].* = .{ 0xAC, 0x20 };
    try build.frame(&frames, "TIT2", &wide);
    const one = try writtenOf(frames.items);
    const title = (try tags.texts(Bytes{ .bytes = one }, one.len, &room_texts)).get(&room_texts, .title).?;
    try testing.expectEqual(@as(usize, 4095), title.len);
    try testing.expectEqualSlices(u8, "\xe2\x82\xac", title[title.len - 3 ..]);

    // a text cut in the source is carried as far as it was read
    frames.clearRetainingCapacity();
    var long: [1 + bounds.text_bytes + 904]u8 = @splat('x');
    long[0] = 0;
    try build.frame(&frames, "TIT2", &long);
    const cut = try writtenOf(frames.items);
    try testing.expectEqual(@as(usize, bounds.text_bytes), (try tags.texts(Bytes{ .bytes = cut }, cut.len, &room_texts)).get(&room_texts, .title).?.len);
}

test "the tempo is one number to a deck and to a row: a 2.2 tag's, and one behind a frame that is no number" {
    var out: [64]u8 = undefined;
    const old = "ID3\x02\x00\x00\x00\x00\x00\x17" ++ "TBP\x00\x00\x04\x00128" ++ "TT2\x00\x00\x07\x00A song";
    try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), try tempoIn(Bytes{ .bytes = old }));
    const from_old = try write(Bytes{ .bytes = old }, old.len, &room_texts, &room_tag);
    try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), try tempoIn(Bytes{ .bytes = from_old }));
    const read = try tags.texts(Bytes{ .bytes = from_old }, from_old.len, &out);
    try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), read.tempo);
    try testing.expectEqualStrings("A song", read.get(&out, .title).?);

    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    try build.frame(&frames, "TBPM", "\x00abc");
    try build.frame(&frames, "TBPM", "\x00120");
    const second = try writtenOf(frames.items);
    try testing.expectEqual(@as(?units.MicroBpm, 120_000_000), try tempoIn(Bytes{ .bytes = second }));
}

test "a FLAC's text is carried up to a zero byte; a FLAC gives no old markers" {
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try build.flac(&source, &.{ "TITLE=ab\x00cd", "ARTIST=\x00x", "SERATO_MARKERS=bm90IHJlYWQ=" });
    const from: Bytes = .{ .bytes = source.items };
    var out: [64]u8 = undefined;
    try testing.expectEqual(@as(?[]const u8, null), try tags.readObject(from, .markers_old, &out));
    const written = try write(from, source.items.len, &room_texts, &room_tag);
    try testing.expectEqualSlices(u8, "ID3\x04\x00\x00\x00\x00\x00\x0d" ++ "TIT2\x00\x00\x00\x03\x00\x00" ++ "\x03ab", written);
}

test "a frame that does not hold together costs what follows it: the texts and the pictures before it are carried" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    try build.frame(&frames, "TIT2", "\x00A song");
    try build.frame(&frames, "APIC", "\x00image/png\x00\x03\x00" ++ png);
    // a frame that says it is longer than the tag
    try frames.appendSlice(a, "TALB\x00\x00\x10\x00\x00\x00");
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try build.tag(&tag, frames.items);
    const from: Bytes = .{ .bytes = tag.items };
    var out: [64]u8 = undefined;
    try testing.expect((try tags.texts(from, tag.items.len, &out)).broken);
    const written = try write(from, tag.items.len, &room_texts, &room_tag);
    const back = try tags.texts(Bytes{ .bytes = written }, written.len, &out);
    try testing.expectEqualStrings("A song", back.get(&out, .title).?);
    try testing.expect(!back.broken and back.get(&out, .album) == null);
    var walk: Pictures = .{};
    try testing.expectEqualStrings("image/png", (try walk.next(from, tag.items.len)).?.lead.mime());
    try testing.expectEqual(@as(?Picture, null), try walk.next(from, tag.items.len));
}

test "the pictures of every ID3 chunk of a WAV are carried, in the file's order" {
    var before: [64]u8 = undefined;
    var after: [64]u8 = undefined;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try source.appendSlice(a, "RIFF\x00\x00\x00\x00WAVE");
    var one: std.ArrayList(u8) = .empty;
    defer one.deinit(a);
    try build.frame(&one, "APIC", "\x00image/jpeg\x00\x04\x00" ++ "a back");
    var two: std.ArrayList(u8) = .empty;
    defer two.deinit(a);
    try build.frame(&two, "APIC", "\x00image/jpeg\x00\x03\x00" ++ jpeg);
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try build.tag(&tag, one.items);
    try build.chunk(&source, "id3 ", tag.items, .little);
    try build.chunk(&source, "data", "audio", .little);
    tag.clearRetainingCapacity();
    try build.tag(&tag, two.items);
    try build.chunk(&source, "ID3 ", tag.items, .little);
    const from: Bytes = .{ .bytes = source.items };

    var walk: Pictures = .{};
    try testing.expectEqual(@as(u8, 4), (try walk.next(from, source.items.len)).?.lead.kind);
    try testing.expectEqual(@as(u8, 3), (try walk.next(from, source.items.len)).?.lead.kind);
    try testing.expectEqual(@as(?Picture, null), try walk.next(from, source.items.len));

    // the one difference from the source the find sees: over the source it takes the first
    // chunk that has a JPEG, over the served file, whose pictures are one tag, a front
    // cover first
    var find: picture.Find = .{ .where = .{ .chunks = null } };
    try testing.expectEqual(picture.Result{ .jpeg = 6 }, find.step(from, source.items.len, &before));
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(a);
    try served(source.items, &file);
    var find_served: picture.Find = .{ .where = .{ .chunks = null } };
    try testing.expectEqual(picture.Result{ .jpeg = jpeg.len }, find_served.step(Bytes{ .bytes = file.items }, file.items.len, &after));
}

test "a FLAC's pictures passed over: a type with a zero byte in it, a type too long; a kind past a byte is kind 0; a picture past what a tag's length says" {
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try source.appendSlice(a, "fLaC");
    try source.appendSlice(a, &.{ 0, 0, 0, 34 });
    try source.appendNTimes(a, 0, 34);
    try flacPicture(&source, false, 3, "image/jpeg\x00xx", "", jpeg);
    const long_type: [bounds.picture_mime_bytes + 1]u8 = @splat('t');
    try flacPicture(&source, false, 3, &long_type, "", jpeg);
    try flacPicture(&source, false, 300, "image/png", "", png);
    // three whose lengths are said and whose bytes are not there: the first all but 77
    // bytes of what a tag's length says with its frame's 23, the second 83 with its, the
    // third 73
    const most = length_most;
    for ([_]u32{ most - 100 - png.len - 23, 60, 50 }, 0..) |len, i| {
        try flacPicture(&source, i == 2, 0, "image/png", "", "");
        std.mem.writeInt(u32, source.items[source.items.len - 4 ..][0..4], len, .big);
    }
    const from: Bytes = .{ .bytes = source.items };
    // a file as long as its pictures say
    const file_bytes: u64 = 1 << 29;

    var walk: Pictures = .{};
    const first = (try walk.next(from, file_bytes)).?;
    try testing.expectEqual(@as(u8, 0), first.lead.kind);
    try testing.expectEqual(@as(u64, png.len), first.bytes().len);
    try testing.expectEqual(@as(u64, most - 100 - png.len - 23), (try walk.next(from, file_bytes)).?.bytes().len);
    try testing.expectEqual(@as(u64, 50), (try walk.next(from, file_bytes)).?.bytes().len);
    try testing.expectEqual(@as(?Picture, null), try walk.next(from, file_bytes));
    try testing.expectEqual(@as(u32, 10 + most - 4), walk.chunkBytes());

    // and the find, over the source, takes none of the first two either
    var out: [64]u8 = undefined;
    var find: picture.Find = .{ .where = .{ .flac = null } };
    try testing.expectEqual(picture.Result.none, find.step(from, source.items.len, &out));
}

test "a text the reader calls bad is not carried; a front cover cut off by the file's end is not, and the find takes another" {
    var flac_source: std.ArrayList(u8) = .empty;
    defer flac_source.deinit(a);
    try build.flac(&flac_source, &.{ "ALBUM=\xff\xfe", "TITLE=A song" });
    var out: [64]u8 = undefined;
    const from_source = try tags.texts(Bytes{ .bytes = flac_source.items }, flac_source.items.len, &out);
    try testing.expect(from_source.bad.contains(.album));
    const written = try write(Bytes{ .bytes = flac_source.items }, flac_source.items.len, &room_texts, &room_tag);
    const from_served = try tags.texts(Bytes{ .bytes = written }, written.len, &out);
    try testing.expect(from_served.bad.eql(.empty));
    try testing.expectEqual(@as(?[]const u8, null), from_served.get(&out, .album));
    try testing.expectEqualStrings("A song", from_served.get(&out, .title).?);

    // a WAV's tag after its audio: a whole JPEG, then a front cover the file ends inside.
    // (An MP3's tag is bounded by the file, so there the frame does not hold together and
    // the find takes the picture before it from both.)
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    try build.frame(&frames, "APIC", "\x00image/jpeg\x00\x04\x00" ++ "a back");
    try build.frame(&frames, "APIC", "\x00image/jpeg\x00\x03\x00" ++ jpeg);
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try build.tag(&tag, frames.items);
    var wav: std.ArrayList(u8) = .empty;
    defer wav.deinit(a);
    try build.wav(&wav, tag.items);
    // the chunk's pad, the tag's padding and the cover's last four bytes are not in the file
    const source = wav.items[0 .. wav.items.len - (tag.items.len & 1) - 16 - 4];
    try testing.expectEqualSlices(u8, jpeg[0 .. jpeg.len - 4], source[source.len - (jpeg.len - 4) ..]);
    var picture_bytes: [64]u8 = undefined;
    var find: picture.Find = .{ .where = .{ .chunks = null } };
    try testing.expectEqual(picture.Result.none, find.step(Bytes{ .bytes = source }, source.len, &picture_bytes));
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(a);
    try served(source, &file);
    var find_served: picture.Find = .{ .where = .{ .chunks = null } };
    try testing.expectEqual(picture.Result{ .jpeg = 6 }, find_served.step(Bytes{ .bytes = file.items }, file.items.len, &picture_bytes));
    try testing.expectEqualStrings("a back", picture_bytes[0..6]);

    // the same frames as an MP3's tag cut the same way: the tag is bounded by the file, the
    // frame does not hold together, and both finds take the picture before it
    const mp3 = tag.items[0 .. tag.items.len - 16 - 4];
    var find_mp3: picture.Find = .{ .where = .mp3 };
    try testing.expectEqual(picture.Result{ .jpeg = 6 }, find_mp3.step(Bytes{ .bytes = mp3 }, mp3.len, &picture_bytes));
    file.clearRetainingCapacity();
    try served(mp3, &file);
    find_served = .{ .where = .{ .chunks = null } };
    try testing.expectEqual(picture.Result{ .jpeg = 6 }, find_served.step(Bytes{ .bytes = file.items }, file.items.len, &picture_bytes));

    // a FLAC's blocks: the cover's block is found, its bytes are not all there
    var flac_cut: std.ArrayList(u8) = .empty;
    defer flac_cut.deinit(a);
    try build.flac(&flac_cut, &.{"TITLE=A song"});
    flac_cut.items[42] = 0x04;
    try flacPicture(&flac_cut, false, 4, "image/jpeg", "", "a back");
    try flacPicture(&flac_cut, true, 3, "image/jpeg", "", jpeg);
    const cut = flac_cut.items[0 .. flac_cut.items.len - 4];
    var find_flac: picture.Find = .{ .where = .{ .flac = null } };
    try testing.expectEqual(picture.Result.none, find_flac.step(Bytes{ .bytes = cut }, cut.len, &picture_bytes));
    file.clearRetainingCapacity();
    try served(cut, &file);
    find_served = .{ .where = .{ .chunks = null } };
    try testing.expectEqual(picture.Result{ .jpeg = 6 }, find_served.step(Bytes{ .bytes = file.items }, file.items.len, &picture_bytes));
    try testing.expectEqualStrings("a back", picture_bytes[0..6]);
}
