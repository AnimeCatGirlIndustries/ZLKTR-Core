//! The JPEG embedded in a file, found as the file is read: its bytes copied as they lie.
//! Nothing here reads a JPEG; whether it is in the form a caller takes is the caller's to
//! check. docs/spec/audio.md.
//!
//! Where a picture is:
//!   FLAC  a PICTURE block (kind 6), among the metadata blocks
//!   MP3   the ID3v2 tag at the file's start: an `APIC` frame (2.3, 2.4) or `PIC` (2.2)
//!   WAV   an `id3 ` or `ID3 ` chunk holding an ID3v2 tag, anywhere among the chunks
//!   AIFF  an `ID3 ` chunk, the same
//! A front cover (picture type 3) is taken over any other; else the first. Only a JPEG
//! (`image/jpeg`, `image/jpg`, 2.2's `JPG`) whose bytes fit the caller's buffer whole.
//!
//! The source gives bytes at an offset and `error.ReadFailed` for bytes it does not hold
//! (on the deck, not yet arrived): the find then waits where it stands and is stepped again.
const std = @import("std");
const tags = @import("../tags.zig");
const Span = @import("../units.zig").Span;
const chunks = @import("chunks.zig");
const flac = @import("flac.zig");
const Header = @import("header.zig").Header;

pub const Result = union(enum) {
    /// A JPEG's bytes were copied to the front of `out`: how many.
    jpeg: usize,
    /// The file holds none that is taken.
    none,
    /// Bytes not held: step again when more are.
    wait,
};

/// A picture found and not yet copied: where its bytes are, and whether it is a front cover.
const Found = struct { offset: u64, len: u32, front: bool };

/// Where the find stands in a file. A value: it holds no pointer; the caller keeps it
/// between steps.
pub const Find = struct {
    where: union(enum) {
        /// The FLAC's blocks, from the next; null before the walk has begun.
        flac: ?flac.Blocks,
        /// The ID3v2 tag at an MP3's start.
        mp3,
        /// A WAV's or an AIFF's chunks, from the next; null before the walk has begun.
        chunks: ?chunks.Chunks,
        /// A picture found, its bytes to copy.
        copy: Found,
        done,
    },
    /// A FLAC's first picture that is not a front cover, kept while the blocks are walked.
    first: ?Found = null,

    /// Where to look in a file of this header.
    pub fn of(header: Header) Find {
        return .{ .where = switch (header) {
            .flac => .{ .flac = null },
            .mp3 => .mp3,
            .pcm => .{ .chunks = null },
        } };
    }

    /// Look on from where the find stands: a JPEG copied into `out`, none, or wait. Changes
    /// only the find and `out`. Each step reads at most a walk's headers, two reads a
    /// picture frame or block, and the copy.
    pub fn step(self: *Find, source: anytype, file_bytes: u64, out: []u8) Result {
        while (true) switch (self.where) {
            .done => return .none,
            .copy => |f| {
                if (f.len > out.len) {
                    self.where = .done;
                    return .none;
                }
                const got = source.readAt(f.offset, out[0..f.len]) catch return .wait;
                self.where = .done;
                return if (got == f.len) .{ .jpeg = f.len } else .none;
            },
            .mp3 => self.end(id3(source, .{ .offset = 0, .len = file_bytes }, out.len) catch return .wait),
            .flac => |*begun| {
                const walk = if (begun.*) |*w| w else {
                    begun.* = (flac.Blocks.init(source) catch return .wait) orelse {
                        self.end(null);
                        continue;
                    };
                    continue;
                };
                // the walk moves on only once the block is read through
                var w = walk.*;
                const block = (w.next(source) catch return .wait) orelse {
                    self.end(self.first);
                    continue;
                };
                if (block.kind == 6) {
                    if (flacPicture(source, block.body.offset, out.len) catch return .wait) |f| {
                        if (f.front) {
                            self.end(f);
                            continue;
                        }
                        if (self.first == null) self.first = f;
                    }
                }
                walk.* = w;
            },
            .chunks => |*begun| {
                const walk = if (begun.*) |*w| w else {
                    begun.* = (chunks.Chunks.init(source) catch return .wait) orelse {
                        self.end(null);
                        continue;
                    };
                    continue;
                };
                if (walk.at + 8 > file_bytes) {
                    self.end(null);
                    continue;
                }
                var w = walk.*;
                const chunk = (w.next(source) catch return .wait) orelse {
                    self.end(null);
                    continue;
                };
                if (chunks.isId3(chunk.id)) {
                    if (id3(source, chunk.body, out.len) catch return .wait) |f| {
                        self.end(f);
                        continue;
                    }
                }
                walk.* = w;
            },
        };
    }

    /// The walk is over: a picture found to copy, or none.
    fn end(self: *Find, found: ?Found) void {
        self.where = if (found) |f| .{ .copy = f } else .done;
    }
};

fn jpeg(mime: []const u8) bool {
    return std.ascii.eqlIgnoreCase(mime, "image/jpeg") or std.ascii.eqlIgnoreCase(mime, "image/jpg");
}

/// A picture's lead as a file holds it: what it says it is, its kind (3 a front cover) and
/// where its bytes are. The picture find's and the page form's carrying of pictures
/// (`form_tags.zig`) read it here.
pub const Lead = struct {
    mime_bytes: [mime_most]u8 = undefined,
    mime_len: u8 = 0,
    kind: u8,
    bytes: Span,

    pub const mime_most = @import("../constants.zig").tags.picture_mime_bytes;

    pub fn mime(self: *const Lead) []const u8 {
        return self.mime_bytes[0..self.mime_len];
    }

    fn found(self: *const Lead, most: usize) ?Found {
        if (!jpeg(self.mime()) or self.bytes.len == 0 or self.bytes.len > most or self.bytes.len > std.math.maxInt(u32)) return null;
        return .{ .offset = self.bytes.offset, .len = @intCast(self.bytes.len), .front = self.kind == 3 };
    }
};

/// A FLAC PICTURE block's body at `at`: its lead, or none when it does not hold together.
/// A kind past a byte is kind 0, another.
pub fn flacLead(source: anytype, at: u64) error{ReadFailed}!?Lead {
    var word: [4]u8 = undefined;
    if (try source.readAt(at, &word) != 4) return null;
    const kind = std.mem.readInt(u32, &word, .big);
    if (try source.readAt(at + 4, &word) != 4) return null;
    const mime_len = std.mem.readInt(u32, &word, .big);
    var lead: Lead = .{ .kind = if (kind > 255) 0 else @intCast(kind), .bytes = undefined };
    if (mime_len > Lead.mime_most or try source.readAt(at + 8, lead.mime_bytes[0..mime_len]) != mime_len) return null;
    lead.mime_len = @intCast(mime_len);
    var p = at + 8 + mime_len;
    if (try source.readAt(p, &word) != 4) return null;
    // the description, then width, height, depth and colours
    p += 4 + @as(u64, std.mem.readInt(u32, &word, .big)) + 16;
    if (try source.readAt(p, &word) != 4) return null;
    lead.bytes = .{ .offset = p + 4, .len = std.mem.readInt(u32, &word, .big) };
    return lead;
}

/// A FLAC PICTURE block's body at `at`: a JPEG of at most `most` bytes, or none.
fn flacPicture(source: anytype, at: u64, most: usize) error{ReadFailed}!?Found {
    const lead = try flacLead(source, at) orelse return null;
    return lead.found(most);
}

/// The ID3v2 tag in `tag`: its JPEG of at most `most` bytes, a front cover over the first,
/// or none. A frame whose body is not its own bytes (`tags.Frame.plain`) is passed over, and
/// so is a tag unsynchronised whole; a frame that does not hold together ends the walk with
/// what was found before it.
fn id3(source: anytype, tag: Span, most: usize) error{ReadFailed}!?Found {
    var walk = (tags.Frames.init(source, tag) catch |e| switch (e) {
        error.ReadFailed => return error.ReadFailed,
        error.Malformed => return null,
    }) orelse return null;
    // no frame of it would be plain, and to walk it is to read it all
    if (walk.undo != null) return null;
    var first: ?Found = null;
    while (try walk.next(source)) |frame| {
        const picture_frame = if (walk.version == 2) std.mem.eql(u8, &frame.id, "PIC ") else std.mem.eql(u8, &frame.id, "APIC");
        // a body compressed, encrypted, grouped, unsynchronised or led by a data length
        // does not lie as its picture's bytes
        if (!picture_frame or !frame.plain(walk.version)) continue;
        if (try apic(source, walk.version, frame.body, most)) |f| {
            if (f.front) return f;
            if (first == null) first = f;
        }
    }
    return first;
}

/// An `APIC` (or 2.2 `PIC`) frame's body: its JPEG, or none.
fn apic(source: anytype, version: u8, body: Span, most: usize) error{ReadFailed}!?Found {
    const lead = try apicLead(source, version, body) orelse return null;
    return lead.found(most);
}

/// An `APIC` (or 2.2 `PIC`) frame's body in a tag of major `version`: its lead, or none
/// when it does not hold together. 2.2's three-letter format is given as the MIME type it
/// stands for: `JPG` is `image/jpeg`, any other `image/` and its letters in lower case.
pub fn apicLead(source: anytype, version: u8, body: Span) error{ReadFailed}!?Lead {
    // the frame's start: its encoding, its MIME type (or 2.2's three-letter format), its
    // kind, its description; the picture after
    var start: [256]u8 = undefined;
    const n = try source.readAt(body.offset, start[0..@intCast(@min(body.len, start.len))]);
    const b = start[0..n];
    if (b.len < 4) return null;
    const encoding = b[0];
    var lead: Lead = .{ .kind = 0, .bytes = undefined };
    var i: usize = 1;
    if (version == 2) {
        if (std.ascii.eqlIgnoreCase(b[1..4], "JPG")) {
            lead.mime_len = "image/jpeg".len;
            @memcpy(lead.mime_bytes[0..lead.mime_len], "image/jpeg");
        } else {
            lead.mime_len = "image/".len + 3;
            @memcpy(lead.mime_bytes[0.."image/".len], "image/");
            for (lead.mime_bytes["image/".len..][0..3], b[1..4]) |*to, c| to.* = std.ascii.toLower(c);
        }
        i = 4;
    } else {
        const nul = std.mem.indexOfScalarPos(u8, b, 1, 0) orelse return null;
        if (nul - 1 > Lead.mime_most) return null;
        lead.mime_len = @intCast(nul - 1);
        @memcpy(lead.mime_bytes[0..lead.mime_len], b[1..nul]);
        i = nul + 1;
    }
    if (i >= b.len) return null;
    lead.kind = b[i];
    i += 1;
    // the description, ended by one zero byte, or two in UTF-16 (encodings 1 and 2)
    if (encoding == 1 or encoding == 2) {
        while (i + 1 < b.len and !(b[i] == 0 and b[i + 1] == 0)) i += 2;
        i += 2;
    } else {
        while (i < b.len and b[i] != 0) i += 1;
        i += 1;
    }
    if (i > b.len) return null;
    lead.bytes = .{ .offset = body.offset + i, .len = body.len - i };
    return lead;
}

const testing = std.testing;

/// A file of which only the first `held` bytes have arrived: a read past them fails, as a
/// deck's load window fails a read past what has arrived.
const Held = struct {
    bytes: []const u8,
    held: usize,

    pub fn readAt(self: Held, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (offset >= self.bytes.len) return 0;
        const at: usize = @intCast(offset);
        const want = @min(buffer.len, self.bytes.len - at);
        if (at + want > self.held) return error.ReadFailed;
        @memcpy(buffer[0..want], self.bytes[at..][0..want]);
        return want;
    }
};

/// What a step gives, written as the vectors write it, checking a JPEG's bytes against the
/// file's at the place it names.
fn said(result: Result, out: []const u8, file: []const u8, expected: []const u8) !void {
    switch (result) {
        .none => try testing.expectEqualStrings(expected, "none"),
        .wait => try testing.expectEqualStrings(expected, "wait"),
        .jpeg => |n| {
            try testing.expect(std.mem.startsWith(u8, expected, "jpeg="));
            const plus = std.mem.indexOfScalar(u8, expected, '+').?;
            const offset = try std.fmt.parseInt(usize, expected["jpeg=".len..plus], 10);
            const len = try std.fmt.parseInt(usize, expected[plus + 1 ..], 10);
            try testing.expectEqual(len, n);
            try testing.expectEqualSlices(u8, file[offset..][0..len], out[0..n]);
        },
    }
}

test "the picture vectors: found over part of a file and over all of it, as testdata/pictures.txt says" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/pictures.txt"), '\n');
    var count: usize = 0;
    var buffer: [4096]u8 = undefined;
    var out: [512]u8 = undefined;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        const room = try std.fmt.parseInt(usize, fields.next().?, 10);
        const held = try std.fmt.parseInt(usize, fields.next().?, 10);
        const file = try std.fmt.hexToBytes(&buffer, fields.next().?);
        const at_held = fields.next().?;
        const whole = fields.next().?;
        errdefer std.debug.print("vector {s}\n", .{name});
        const header = try @import("header.zig").parse(tags.Bytes{ .bytes = file }, file.len);

        var find = Find.of(header);
        const first = find.step(Held{ .bytes = file, .held = held }, file.len, out[0..room]);
        try said(first, &out, file, at_held);
        if (first == .wait) try said(find.step(tags.Bytes{ .bytes = file }, file.len, out[0..room]), &out, file, whole);
        var fresh = Find.of(header);
        try said(fresh.step(tags.Bytes{ .bytes = file }, file.len, out[0..room]), &out, file, whole);
        // and once it has answered, it answers none
        try testing.expectEqual(Result.none, fresh.step(tags.Bytes{ .bytes = file }, file.len, out[0..room]));
        count += 1;
    }
    try testing.expectEqual(@as(usize, 19), count);
}

/// A RIFF chunk appended to `list`: its name, its size, its body and the pad byte an odd
/// body takes.
fn appendChunk(list: *std.ArrayList(u8), name: *const [4]u8, body: []const u8) !void {
    try list.appendSlice(testing.allocator, name);
    try list.appendSlice(testing.allocator, &std.mem.toBytes(std.mem.nativeToLittle(u32, @intCast(body.len))));
    try list.appendSlice(testing.allocator, body);
    if (body.len & 1 == 1) try list.append(testing.allocator, 0);
}

/// An ID3v2.3 tag of `frames` (a name and a body each), into `out`: its bytes.
fn tagOf(out: []u8, frames: []const struct { *const [4]u8, []const u8 }) []u8 {
    var at: usize = 10;
    for (frames) |frame| {
        @memcpy(out[at..][0..4], frame[0]);
        std.mem.writeInt(u32, out[at + 4 ..][0..4], @intCast(frame[1].len), .big);
        out[at + 8 ..][0..2].* = .{ 0, 0 };
        @memcpy(out[at + 10 ..][0..frame[1].len], frame[1]);
        at += 10 + frame[1].len;
    }
    const size = at - 10;
    @memcpy(out[0..6], "ID3\x03\x00\x00");
    out[6..10].* = .{ @intCast(size >> 21 & 0x7f), @intCast(size >> 14 & 0x7f), @intCast(size >> 7 & 0x7f), @intCast(size & 0x7f) };
    return out[0..at];
}

test "a WAV with a tag of marks before its audio and a tag of pictures after it: the picture is found, and the tags read are the first chunk's" {
    // docs/spec/audio-form.md, "The picture": the form a converted file takes
    const cover = [_]u8{ 0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 0xff, 0xd9 };
    const grid = [_]u8{ 1, 0, 0, 0, 0, 0, 9 };
    var marks_buffer: [160]u8 = undefined;
    const marks = tagOf(&marks_buffer, &.{
        .{ "TBPM", "\x00120" },
        .{ "TIT2", "\x00A title" },
        .{ "GEOB", "\x00application/octet-stream\x00\x00Serato BeatGrid\x00" ++ grid },
    });
    var pictures_buffer: [64]u8 = undefined;
    const pictures = tagOf(&pictures_buffer, &.{.{ "APIC", "\x00image/jpeg\x00\x03\x00" ++ cover }});

    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try file.appendSlice(testing.allocator, "RIFF\x00\x00\x00\x00WAVE");
    // PCM, 2 channels, 44,100 Hz, byte rate 264,600, block align 6, 24 bits
    try appendChunk(&file, "fmt ", "\x01\x00\x02\x00\x44\xac\x00\x00\x98\x09\x04\x00\x06\x00\x18\x00");
    try appendChunk(&file, "id3 ", marks);
    try appendChunk(&file, "data", &@as([4 * 6]u8, @splat(0)));
    try appendChunk(&file, "id3 ", pictures);
    std.mem.writeInt(u32, file.items[4..8], @intCast(file.items.len - 8), .little);

    const source = tags.Bytes{ .bytes = file.items };
    const header = try @import("header.zig").parse(source, file.items.len);

    // the picture: the first tag has none, so the find goes on to the one after the audio
    var out: [64]u8 = undefined;
    var find = Find.of(header);
    const found = find.step(source, file.items.len, &out);
    try testing.expectEqual(Result{ .jpeg = cover.len }, found);
    try testing.expectEqualSlices(u8, &cover, out[0..cover.len]);

    // the tags: the chunk before the audio, whose tempo, text and Serato object are read; the pictures' chunk is not
    // taken for it
    const chunk = (try tags.id3Chunk(source)).?;
    try testing.expectEqualSlices(u8, marks, file.items[@intCast(chunk.offset)..][0..@intCast(chunk.len)]);
    try testing.expectEqual(@as(?u32, 120_000_000), try tags.tempo(source));
    // and as a deck finds them while the file arrives
    var where: tags.Where = .{};
    const place = where.step(source, file.items.len).at;
    try testing.expectEqual(chunk, place.id3);
    try testing.expectEqual(@as(?u32, 120_000_000), try tags.tempoAt(source, place));
    // its text and its Serato object too, with the pictures' chunk in the file
    var text: [64]u8 = undefined;
    const found_text = try tags.texts(source, file.items.len, &text);
    try testing.expectEqualStrings("A title", found_text.get(&text, .title).?);
    var object: [16]u8 = undefined;
    try testing.expectEqualSlices(u8, &grid, (try tags.readObject(source, .beat_grid, &object)).?);
    try testing.expectEqualSlices(u8, &grid, (try tags.objectAt(source, place, .beat_grid, &object)).?);
}
