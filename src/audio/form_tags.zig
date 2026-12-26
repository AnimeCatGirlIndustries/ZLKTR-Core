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

/// The room `write` reads the source's text into: every field at its longest.
pub const texts_bytes = fields.len * bounds.text_bytes;

/// The most `write` makes: what its `out` must hold. Never more than the chunk's bound, so
/// nothing is ever cut to fit: a mark is carried as far as the readers read it, a text as
/// far as `tags.texts` does.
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
/// that has only that) and its beat grid, each as far as the readers read one; the tempo,
/// as the number `tags.tempo` gives, written as a decimal that reads back the same; every
/// text `tags.texts` gives (`tags.Field`), as UTF-8, up to a zero byte where a FLAC's
/// comment holds one. Nothing else: no picture, no rating or count, no other object.
/// Tags that do not hold together carry nothing of the part that does not.
pub fn write(source: anytype, file_bytes: u64, texts_room: []u8, out: []u8) error{ReadFailed}![]const u8 {
    std.debug.assert(texts_room.len >= texts_bytes and out.len >= bytes_most);
    var tag: Tag = .{ .out = out };

    if (!try carryObject(&tag, source, .markers)) _ = try carryObject(&tag, source, .markers_old);
    _ = try carryObject(&tag, source, .beat_grid);

    if (try held(units.MicroBpm, tags.tempo(source))) |tempo| {
        const began = tag.begin("TBPM", "\x03");
        const fraction = tempo % 1_000_000;
        var digits: [17]u8 = undefined;
        var said: []const u8 = std.fmt.bufPrint(&digits, "{d}.{d:0>6}", .{ tempo / 1_000_000, fraction }) catch unreachable;
        said = std.mem.trimEnd(u8, said, "0");
        tag.put(std.mem.trimEnd(u8, said, "."));
        tag.end(began);
    }

    const found: tags.Texts = tags.texts(source, file_bytes, texts_room) catch |e| switch (e) {
        error.ReadFailed => return error.ReadFailed,
        error.Malformed => .{},
    };
    for (fields) |field| {
        const whole = found.get(texts_room, field) orelse continue;
        const text = whole[0 .. std.mem.indexOfScalar(u8, whole, 0) orelse whole.len];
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
/// bytes run past the file's end or that would take the tag past what an ID3v2.4 length
/// says is passed over, as is a tag that does not hold together, from the frame that does
/// not. A value: it holds no pointer.
///
/// A writer walks them twice with the same source: once for `chunkBytes`, which a file's
/// size needs, and once to write, `tagHead` and then each picture's `head` and bytes.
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
                if (std.mem.eql(u8, &magic, "fLaC")) {
                    self.where = .{ .flac = .{} };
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
                const frame = try held(tags.Frame, tag.frames.next(source)) orelse {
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

    /// The first bytes of the chunk's body, after a walk that gave a picture.
    pub fn tagHead(self: *const Pictures) [tag_head]u8 {
        std.debug.assert(self.body != 0);
        return form_tags.tagHead(self.body);
    }
};

const form_tags = @This();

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

    try out.appendSlice(a, &layout.head(.{ .converter = 1, .version = 2, .rate = 44_100, .frames = 4 }));
    if (tag.len != 0) {
        try out.appendSlice(a, &layout.tagsHead());
        try out.appendSlice(a, tag);
        if (tag.len & 1 == 1) try out.append(a, 0);
    }
    try out.appendSlice(a, &layout.dataHead());
    try out.appendNTimes(a, 0, 4 * form.frame_bytes);
    if (count.chunkBytes() != 0) {
        try out.appendSlice(a, &layout.picturesHead());
        try out.appendSlice(a, &count.tagHead());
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
        _ = try header.parse(to);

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

        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), try tags.tempo(from));
        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), try tags.tempo(to));

        var source_text: [1024]u8 = undefined;
        var served_text: [1024]u8 = undefined;
        const want = try tags.texts(from, source.items.len, &source_text);
        const got = try tags.texts(to, file.items.len, &served_text);
        for (fields) |field| {
            errdefer std.debug.print("field {t}\n", .{field});
            try testing.expectEqualStrings(want.get(&source_text, field).?, got.get(&served_text, field).?);
        }
        try testing.expectEqualStrings(title_8, got.get(&served_text, .title).?);
        try testing.expectEqual(@as(?u16, 1999), got.year(&served_text));
        try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), got.tempo);
        try testing.expect(got.cut.eql(.empty) and got.bad.eql(.empty));
        // a rating is not carried
        try testing.expectEqual(@as(?u8, 5), want.rating);
        try testing.expectEqual(@as(?u8, null), got.rating);

        // the picture a jog shows: the front cover, the second in the file, from both
        var picture_one: [64]u8 = undefined;
        var picture_other: [64]u8 = undefined;
        var find: picture.Find = .{ .where = switch (container) {
            .flac => .{ .flac = .{} },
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

test "a source with only the old markers has them carried; one with no tags, or tags that do not hold together, has no chunk" {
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

    // an unsynchronised tag is one the readers refuse: nothing carried, and no error
    var bad: std.ArrayList(u8) = .empty;
    defer bad.deinit(a);
    try build.wav(&bad, "ID3\x03\x00\x80\x00\x00\x00\x10" ++ "TBPM\x00\x00\x00\x04\x00\x00\x00120" ++ "\x00\x00");
    try testing.expectEqual(@as(usize, 0), (try write(Bytes{ .bytes = bad.items }, bad.items.len, &room_texts, &room_tag)).len);
    var bad_pictures: Pictures = .{};
    try testing.expectEqual(@as(?Picture, null), try bad_pictures.next(Bytes{ .bytes = bad.items }, bad.items.len));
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
    try testing.expectEqualSlices(u8, "ID3\x04\x00\x00\x00\x00\x00\x1a", &walk.tagHead());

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
