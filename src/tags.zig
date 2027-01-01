//! Where an audio file's tags are and what they hold. Pure: it asks its caller for bytes at
//! an offset (`readAt(offset, buffer) error{ReadFailed}!usize`, as every reader here does)
//! and passes over a body it does not need, so a tag with megabytes of artwork costs a few
//! short reads; but a 2.2 or 2.3 tag unsynchronised whole is read from end to end each time
//! it is walked, since only its bytes say where its frames lie. docs/spec/tags.md.
//!
//! A WAV and an AIFF carry tags as one ID3v2 tag in a chunk of their own: `id3 ` or `ID3 `
//! in a RIFF file, usually after the audio; `ID3 ` in a FORM file. An ID3v2 tag is a
//! header and then frames, each an identifier, a length and a body. A FLAC carries them
//! as comments, `KEY=value`, in one of its metadata blocks. `readObject` and `tempo` give
//! what a zlktr program reads from either. The chunks and the blocks are walked by the
//! audio readers' walks (`audio/chunks.zig`, `audio/flac.zig`), which the picture find
//! shares, as it shares `Frames`.
const std = @import("std");
const builtin = @import("builtin");
const bounds = @import("constants.zig").tags;
const units = @import("units.zig");
const chunks = @import("audio/chunks.zig");
const blocks = @import("audio/flac.zig");

pub const Error = error{
    /// The source could not supply bytes it said it had.
    ReadFailed,
    /// The tag, or what was asked of it, does not hold together.
    Malformed,
};

const Span = @import("units.zig").Span;

/// The body of the file's ID3 chunk, or null when it has none.
pub fn id3Chunk(source: anytype) error{ReadFailed}!?Span {
    var walk = try chunks.Chunks.init(source) orelse return null;
    while (try walk.next(source)) |chunk| if (chunks.isId3(chunk.id)) return chunk.body;
    return null;
}

pub const Frame = struct {
    /// Four letters or digits; a version 2.2 frame's three, then a space.
    id: [4]u8,
    body: Span,
    /// The two flag bytes of a 2.3 or 2.4 frame's header; zeros for 2.2, which has none.
    flags: [2]u8 = .{ 0, 0 },
    /// The body is unsynchronised: a zero was put after an `FF` wherever one was needed for no
    /// two bytes to look like a frame of MPEG audio, and is not the frame's own. `body` is the
    /// bytes as they lie, those zeros among them.
    unsynchronised: bool = false,

    /// Whether the body lies in the file as the frame's own bytes, in a tag of major
    /// `version`: not compressed, encrypted or grouped, not unsynchronised, and in 2.4 not
    /// led by a data length. What the pictures' readers ask, which give a picture as a span
    /// of the file.
    pub fn plain(self: Frame, version: u8) bool {
        return !self.unsynchronised and switch (version) {
            3 => self.flags[1] & 0xE0 == 0,
            4 => self.flags[1] & 0x4F == 0,
            else => true,
        };
    }

    /// The frame's own bytes, to read from, in a tag of major `version`: unsynchronisation
    /// undone, 2.4's data length passed over. Null for a frame compressed, encrypted or
    /// grouped, which every reader here passes over. `Malformed` when the file ends inside
    /// the body, so that no part of one is taken for the whole.
    pub fn open(self: Frame, source: anytype, version: u8) Error!?Body(@TypeOf(source)) {
        const stored: u8 = switch (version) {
            3 => 0xE0,
            4 => 0x4C,
            else => 0,
        };
        if (self.flags[1] & stored != 0) return null;
        var body: Body(@TypeOf(source)) = .{ .source = source, .stored = self.body, .span = self.body };
        if (self.unsynchronised) {
            body.undo = .of(self.body);
            body.span.len = try body.undo.?.take(source, null, self.body.len);
            if (body.undo.?.at != body.undo.?.end) return error.Malformed;
            body.undo = .of(self.body);
            body.before = body.undo.?;
        } else if (self.body.len > 0) {
            var last: [1]u8 = undefined;
            if (try source.readAt(self.body.offset + self.body.len - 1, &last) != 1) return error.Malformed;
        }
        if (version == 4 and self.flags[1] & 0x01 != 0) {
            if (body.span.len < 4) return null;
            body.span = .{ .offset = body.span.offset + 4, .len = body.span.len - 4 };
        }
        return body;
    }
};

/// A frame's own bytes, as a source to read: `span` is where they are in it, from an offset
/// of the file's. Read in order it reads the file once, and a step back to where the last
/// read began or after reads on from there.
fn Body(comptime Source: type) type {
    return struct {
        source: Source,
        /// The frame's bytes as they lie.
        stored: Span,
        span: Span,
        /// Where the undoing stands, and how many bytes it has given; null when there is none.
        undo: ?Undo = null,
        given: u64 = 0,
        /// The same where the last read began.
        before: Undo = undefined,
        given_before: u64 = 0,

        pub fn readAt(self: *@This(), offset: u64, buffer: []u8) Error!usize {
            const undo = if (self.undo) |*u| u else return self.source.readAt(offset, buffer);
            const from = offset - self.stored.offset;
            if (from < self.given) {
                const near = from >= self.given_before;
                undo.* = if (near) self.before else .of(self.stored);
                self.given = if (near) self.given_before else 0;
            }
            self.given += try undo.take(self.source, null, from - self.given);
            self.before = undo.*;
            self.given_before = self.given;
            const n = try undo.take(self.source, buffer, buffer.len);
            self.given += n;
            return @intCast(n);
        }
    };
}

/// Unsynchronised bytes undone in order: the zero after an `FF` is left out.
const Undo = struct {
    /// Where the next byte as it lies is, and where the bytes end.
    at: u64,
    end: u64,
    /// The byte before was an `FF`.
    marked: bool = false,

    fn of(span: Span) Undo {
        return .{ .at = span.offset, .end = span.offset + span.len };
    }

    /// The next `count` bytes undone, into `out` when there is one, or passed over. Gives how
    /// many there were: fewer at the end of the bytes, or of the file.
    fn take(self: *Undo, source: anytype, out: ?[]u8, count: u64) error{ReadFailed}!u64 {
        var raw: [256]u8 = undefined;
        var given: u64 = 0;
        while (given < count and self.at < self.end) {
            const want: usize = @intCast(@min(self.end - self.at, count - given, raw.len));
            const got = try source.readAt(self.at, raw[0..want]);
            for (raw[0..got]) |c| {
                const put_in = self.marked and c == 0;
                self.marked = c == 0xFF;
                if (put_in) continue;
                if (out) |o| o[@intCast(given)] = c;
                given += 1;
            }
            self.at += got;
            if (got != want) break;
        }
        return given;
    }

    /// Pass over the zero put in after the byte before, if one was.
    fn settle(self: *Undo, source: anytype) error{ReadFailed}!void {
        var c: [1]u8 = undefined;
        if (!self.marked or self.at == self.end or try source.readAt(self.at, &c) != 1 or c[0] != 0) return;
        self.at += 1;
        self.marked = false;
    }
};

/// The frames of an ID3v2 tag, one at a time, as far as the tag holds together.
pub const Frames = struct {
    /// Where the next frame's header is, and where the frames end.
    at: u64,
    end: u64,
    /// The tag's major version: 2, 3 or 4. 2.2's frame headers are six bytes, a
    /// three-letter identifier and a 24-bit length; 2.3's and 2.4's ten, which differ in
    /// how the length is written.
    version: u8,
    seen: usize = 0,
    /// A frame's header did not hold together, or its body runs past the tag: the walk ended
    /// there, and what the tag holds after it is not known. What came before stands.
    broken: bool = false,
    /// A 2.2 or 2.3 tag unsynchronised whole, its frames' headers too, their lengths those of
    /// the bytes before: undone as it is walked, so a body is read to be passed over.
    undo: ?Undo = null,
    /// A 2.4 tag that says every frame is unsynchronised. Each says it of itself too, but not
    /// every writer does both.
    unsynchronised: bool = false,

    /// Read the tag's header at `tag`. Null when it is not an ID3v2.2, 2.3 or 2.4 tag.
    pub fn init(source: anytype, tag: Span) Error!?Frames {
        var h: [10]u8 = undefined;
        if (tag.len < h.len or try source.readAt(tag.offset, &h) != h.len) return null;
        if (!std.mem.eql(u8, h[0..3], "ID3")) return null;
        if (h[3] < 2 or h[3] > 4) return null;
        // 2.2's second flag says the tag is compressed, by a scheme never defined
        if (h[3] == 2 and h[5] & 0x40 != 0) return error.Malformed;
        const size = syncsafe(h[6..10]) orelse return error.Malformed;
        var at = tag.offset + 10;
        const end = @min(at + size, tag.offset + tag.len);
        const unsynchronised = h[5] & 0x80 != 0;
        var undo: ?Undo = if (unsynchronised and h[3] < 4) .{ .at = at, .end = end } else null;
        if (h[3] >= 3 and h[5] & 0x40 != 0) {
            // an extended header sits before the frames: its length is written without
            // its own four bytes in 2.3, and with them, syncsafe, in 2.4
            var x: [4]u8 = undefined;
            if (undo) |*u| {
                if (try u.take(source, &x, x.len) != x.len) return error.Malformed;
                const size_after = std.mem.readInt(u32, &x, .big);
                if (try u.take(source, null, size_after) != size_after) return error.Malformed;
                at = u.at;
            } else {
                if (try source.readAt(at, &x) != x.len) return error.Malformed;
                // 2.4's is its length, a count of one and a byte of flags at the least
                const size_whole = if (h[3] == 3) 4 + @as(u64, std.mem.readInt(u32, &x, .big)) else (syncsafe(&x) orelse return error.Malformed);
                if (h[3] == 4 and size_whole < 6) return error.Malformed;
                at += size_whole;
                if (at > end) return error.Malformed;
            }
        }
        return .{ .at = at, .end = end, .version = h[3], .undo = undo, .unsynchronised = unsynchronised };
    }

    /// The next frame; null at the tag's end (its padding, or `bounds.max_frames` looked at),
    /// or where it does not hold together (`broken`). A walk whose read failed is begun again.
    pub fn next(self: *Frames, source: anytype) error{ReadFailed}!?Frame {
        const head_len: usize = if (self.version == 2) 6 else 10;
        const id_len: usize = if (self.version == 2) 3 else 4;
        if (self.broken or self.seen >= bounds.max_frames or self.at + head_len > self.end) return null;
        var h: [10]u8 = undefined;
        const got = if (self.undo) |*u| try u.take(source, h[0..head_len], head_len) else try source.readAt(self.at, h[0..head_len]);
        // fewer are left than the bytes as they lie said: the tag's end
        if (got != head_len and self.undo != null and self.undo.?.at == self.end) return null;
        if (got != head_len) return self.stop();
        // padding is zeros
        if (h[0] == 0) return null;
        if (!named(h[0..id_len])) return self.stop();
        // a 2.2 header ends with its length, which an `FF` may end: the zero put in after it is
        // no byte of the body's, which is opened from where it lies
        if (self.undo) |*u| try u.settle(source);
        const body = if (self.undo) |u| u.at else self.at + head_len;
        const size: u64 = switch (self.version) {
            2 => std.mem.readInt(u24, h[3..6], .big),
            3 => std.mem.readInt(u32, h[4..8], .big),
            else => try self.length(source, h[4..8], body) orelse return self.stop(),
        };
        if (self.undo) |*u| {
            if (try u.take(source, null, size) != size) return self.stop();
            self.at = u.at;
        } else {
            if (body + size > self.end) return self.stop();
            self.at = body + size;
        }
        self.seen += 1;
        var id: [4]u8 = @splat(' ');
        @memcpy(id[0..id_len], h[0..id_len]);
        const flags: [2]u8 = if (self.version == 2) .{ 0, 0 } else h[8..10].*;
        return .{
            .id = id,
            .body = .{ .offset = body, .len = self.at - body },
            .flags = flags,
            .unsynchronised = self.unsynchronised or (self.version == 4 and flags[1] & 0x02 != 0),
        };
    }

    fn stop(self: *Frames) ?Frame {
        self.broken = true;
        return null;
    }

    /// A 2.4 frame's length, its body at `body`: seven bits a byte, or, as some writers have
    /// it, eight, which is taken where only it leads to a frame, to padding or to the tag's
    /// end. Null when it is neither.
    fn length(self: *const Frames, source: anytype, written: *const [4]u8, body: u64) error{ReadFailed}!?u64 {
        const plain: u64 = std.mem.readInt(u32, written, .big);
        const safe: u64 = syncsafe(written) orelse return plain;
        if (safe == plain or try self.leads(source, body + safe) or !try self.leads(source, body + plain)) return safe;
        return plain;
    }

    /// Whether a frame, padding or the tag's end is at `at`. Padding is zeros for as long as a
    /// header, or to the tag's end: a zero alone may be a body's.
    fn leads(self: *const Frames, source: anytype, at: u64) error{ReadFailed}!bool {
        if (at >= self.end) return at == self.end;
        var h: [10]u8 = undefined;
        const want: usize = @intCast(@min(self.end - at, h.len));
        if (try source.readAt(at, h[0..want]) != want) return false;
        return std.mem.allEqual(u8, h[0..want], 0) or (want == h.len and named(h[0..4]));
    }

    fn named(id: []const u8) bool {
        for (id) |c| if (!std.ascii.isUpper(c) and !std.ascii.isDigit(c)) return false;
        return true;
    }
};

/// Where a file keeps the tags read here: an ID3v2 tag's bytes (an MP3's at its first byte,
/// its length the tag's own header's to say; a WAV's or an AIFF's the body of its ID3
/// chunk), or a FLAC's comment block, walked from its blocks.
pub const Place = union(enum) { id3: Span, flac };

/// Where a file's tags are, looked for as the file is read. The source gives
/// `error.ReadFailed` for bytes it does not hold (on a deck: not yet arrived, or let go
/// already): the walk then waits where it stands and is stepped again, so a WAV's or an
/// AIFF's chunk after its audio is found when the file's first bytes are long let go. A
/// value: it holds no pointer. Once it has answered it is not stepped again.
pub const Where = struct {
    /// A WAV's or an AIFF's chunks, from the next; null until the file's first bytes are read.
    walk: ?chunks.Chunks = null,

    pub const Result = union(enum) {
        at: Place,
        /// The file keeps no tags this reader reads.
        none,
        /// Bytes not held: step again when more are.
        wait,
    };

    /// Look on from where the walk stands, in a file `file_bytes` long. The first
    /// step reads the file's first bytes, and the four after an ID3v2 tag there; each then one
    /// header a chunk.
    pub fn step(self: *Where, source: anytype, file_bytes: u64) Result {
        if (self.walk == null) {
            var magic: [4]u8 = undefined;
            const got = source.readAt(0, &magic) catch return .wait;
            if (got != magic.len) return .none;
            if ((blocks.startOf(source) catch return .wait) != null) return .{ .at = .flac };
            if (std.mem.eql(u8, magic[0..3], "ID3")) return .{ .at = .{ .id3 = .{ .offset = 0, .len = file_bytes } } };
            self.walk = (chunks.Chunks.init(source) catch return .wait) orelse return .none;
        }
        const walk = &self.walk.?;
        while (true) {
            if (walk.at > file_bytes -| 8) return .none;
            // the walk moves on only once the chunk's header is read
            var w = walk.*;
            const chunk = (w.next(source) catch return .wait) orelse return .none;
            walk.* = w;
            if (chunks.isId3(chunk.id)) return .{ .at = .{ .id3 = chunk.body } };
        }
    }
};

/// Where the tags of a file held whole are; null when it keeps none.
fn placeOf(source: anytype) Error!?Place {
    var where: Where = .{};
    return switch (where.step(source, std.math.maxInt(u64))) {
        .at => |place| place,
        .none => null,
        .wait => error.ReadFailed,
    };
}

/// A general object (`GEOB`): what it calls itself and where its bytes are in its frame's.
const Object = struct {
    /// Its description, in `buffer`.
    description: []const u8,
    data: Span,
};

/// Read a general object's lead from `body`, a frame's bytes opened (`Frame.open`): an
/// encoding byte, then a type, a file name and a description, each ended by a zero, then the
/// object's bytes. Null when the description does not fit `buffer` or is not in a one-byte
/// encoding, as no object a zlktr program reads is written so, and when the lead does not
/// hold together.
fn object(body: anytype, buffer: []u8) Error!?Object {
    var lead: [160]u8 = undefined;
    const want: usize = @intCast(@min(body.span.len, lead.len));
    if (want < 4 or try body.readAt(body.span.offset, lead[0..want]) != want) return null;
    // Latin-1 or UTF-8: one zero ends a string
    if (lead[0] != 0 and lead[0] != 3) return null;
    var at: usize = 1;
    var description: []const u8 = "";
    for (0..3) |field| {
        const end = std.mem.indexOfScalarPos(u8, lead[0..want], at, 0) orelse return null;
        if (field == 2) description = lead[at..end];
        at = end + 1;
    }
    if (description.len > buffer.len) return null;
    @memcpy(buffer[0..description.len], description);
    return .{ .description = buffer[0..description.len], .data = .{ .offset = body.span.offset + at, .len = body.span.len - at } };
}

/// The objects Serato keeps in a file's tags that a zlktr program reads.
pub const Serato = enum {
    beat_grid,
    markers,
    /// The markers as Serato wrote them before `markers`. No zlktr program reads its
    /// bytes; a page-form file carries it from a source that has no `markers`
    /// (`audio/form_tags.zig`).
    markers_old,

    /// What an ID3 tag's general object is called.
    pub fn id3Name(self: Serato) []const u8 {
        return switch (self) {
            .beat_grid => "Serato BeatGrid",
            .markers => "Serato Markers2",
            .markers_old => "Serato Markers_",
        };
    }

    /// The comment a FLAC keeps it in; none for one a FLAC is not read for.
    fn flacKey(self: Serato) ?[]const u8 {
        return switch (self) {
            .beat_grid => "SERATO_BEATGRID",
            .markers => "SERATO_MARKERS_V2",
            .markers_old => null,
        };
    }
};

/// The bytes of one of Serato's objects from the file's tags, into `out`: as much of it as
/// `out` holds. Null when the file has none. A WAV, an AIFF or an MP3 keeps it as a general
/// object of its ID3 tag; a FLAC as a comment whose value is the same object in base64, behind
/// the type, an empty file name and the object's name, each ended by a zero. `Malformed` when
/// the tags do not hold together before one is found: there may be one in the rest.
pub fn readObject(source: anytype, which: Serato, out: []u8) Error!?[]const u8 {
    return objectAt(source, try placeOf(source) orelse return null, which, out);
}

/// `readObject` for tags whose place is known (`Where`): what a program that reads a file
/// as it arrives calls, the file's first bytes no longer needed for an ID3 tag.
pub fn objectAt(source: anytype, place: Place, which: Serato, out: []u8) Error!?[]const u8 {
    switch (place) {
        .flac => {
            var value_bytes: [bounds.comment_bytes]u8 = undefined;
            const value = try comment(source, which.flacKey() orelse return null, &value_bytes) orelse return null;
            // decoded in place: what comes out is never longer than what went in
            const raw = base64(value, &value_bytes);
            var at: usize = 0;
            for (0..3) |_| at = (std.mem.indexOfScalarPos(u8, raw, at, 0) orelse return error.Malformed) + 1;
            const n = @min(raw.len - at, out.len);
            @memcpy(out[0..n], raw[at..][0..n]);
            return out[0..n];
        },
        .id3 => |tag| {
            var walk = try Frames.init(source, tag) orelse return null;
            var description: [64]u8 = undefined;
            while (try walk.next(source)) |frame| {
                if (!std.mem.eql(u8, &frame.id, "GEOB")) continue;
                var body = try frame.open(source, walk.version) orelse continue;
                const o = try object(&body, &description) orelse continue;
                if (!std.mem.eql(u8, o.description, which.id3Name())) continue;
                const want: usize = @intCast(@min(o.data.len, out.len));
                if (try body.readAt(o.data.offset, out[0..want]) != want) return error.Malformed;
                return out[0..want];
            }
            return if (walk.broken) error.Malformed else null;
        },
    }
}

/// The tempo the file's tags state, as `texts` gives it: of an ID3 tag's `TBPM` (a WAV's, an
/// AIFF's or an MP3's) or a FLAC's `BPM` comments the first that is a decimal number
/// (`microBpm`), as millionths of a beat a minute. Null when there is none; `Malformed` when
/// the tags do not hold together before one. Whether it is a tempo a clock may have
/// (`units.inRange`) is the caller's to judge, so that a tempo out of range is told from no
/// tempo.
pub fn tempo(source: anytype) Error!?units.MicroBpm {
    return tempoAt(source, try placeOf(source) orelse return null);
}

/// `tempo` for tags whose place is known (`Where`).
pub fn tempoAt(source: anytype, place: Place) Error!?units.MicroBpm {
    switch (place) {
        .flac => {
            var walk = try Comments.init(source) orelse return null;
            while (try walk.next(source)) |span| {
                var lead: [4 + short_bytes]u8 = undefined;
                if (span.len > lead.len) continue;
                const n: usize = @intCast(span.len);
                if (try source.readAt(span.offset, lead[0..n]) != n) return error.Malformed;
                const equals = std.mem.indexOfScalar(u8, lead[0..n], '=') orelse continue;
                if (commentNumber(lead[0..equals]) != .tempo) continue;
                if (microBpm(lead[equals + 1 .. n])) |said| return said;
            }
            return null;
        },
        .id3 => |tag| {
            var walk = try Frames.init(source, tag) orelse return null;
            while (try walk.next(source)) |frame| {
                if (frameOther(frame.id) != .tempo) continue;
                var body = try frame.open(source, walk.version) orelse continue;
                if (try tempoOf(&body)) |said| return said;
            }
            return if (walk.broken) error.Malformed else null;
        },
    }
}

/// A tempo frame's number, its body opened; null when it has none.
fn tempoOf(body: anytype) Error!?units.MicroBpm {
    var encoding: [1]u8 = undefined;
    if (body.span.len == 0 or try body.readAt(body.span.offset, &encoding) != 1) return null;
    var short: [short_bytes]u8 = undefined;
    const rest: Span = .{ .offset = body.span.offset + 1, .len = body.span.len - 1 };
    return microBpm(try shortText(body, rest, encoding[0], &short) orelse return null);
}

/// Decimal text as millionths of a beat a minute, with integers only: digits, then an
/// optional point and at most six more digits, with spaces around. "127.98" is exactly
/// 127,980,000. Anything else, or a value a `MicroBpm` cannot hold, is null.
pub fn microBpm(text_value: []const u8) ?units.MicroBpm {
    const trimmed = std.mem.trim(u8, text_value, " ");
    const point = std.mem.indexOfScalar(u8, trimmed, '.');
    const whole = trimmed[0 .. point orelse trimmed.len];
    const fraction = if (point) |at| trimmed[at + 1 ..] else "";
    if (whole.len == 0 or fraction.len > 6) return null;
    if (point != null and fraction.len == 0) return null;
    var value: u64 = 0;
    for (whole) |c| {
        if (!std.ascii.isDigit(c)) return null;
        value = value * 10 + (c - '0');
        if (value > std.math.maxInt(units.MicroBpm)) return null;
    }
    var scale: u64 = 1_000_000;
    value *= scale;
    for (fraction) |c| {
        if (!std.ascii.isDigit(c)) return null;
        scale /= 10;
        value += (c - '0') * scale;
    }
    return if (value > std.math.maxInt(units.MicroBpm)) null else @intCast(value);
}

/// A FLAC's comments, one at a time: its comment block is a vendor's name, a count, then
/// each comment as a length and `KEY=value`; lengths here are little endian, unlike the
/// rest of a FLAC. At most `bounds.max_comments` are given. A value: it holds no pointer.
const Comments = struct {
    /// Where the next comment's length is, where the block ends, and how many are left.
    at: u64,
    end: u64,
    left: u32,

    /// The walk from the first comment; null when the file is no FLAC or has no comment
    /// block.
    fn init(source: anytype) Error!?Comments {
        var walk = try blocks.Blocks.init(source) orelse return null;
        while (try walk.next(source)) |block| {
            if (block.kind != 4) continue;
            const body = block.body.offset;
            var word: [4]u8 = undefined;
            if (try source.readAt(body, &word) != 4) return error.Malformed;
            const at = body + 4 + std.mem.readInt(u32, &word, .little);
            if (try source.readAt(at, &word) != 4) return error.Malformed;
            return .{ .at = at + 4, .end = body + block.body.len, .left = @min(std.mem.readInt(u32, &word, .little), bounds.max_comments) };
        }
        return null;
    }

    /// The next comment's bytes, `KEY=value`; null after the last.
    fn next(self: *Comments, source: anytype) Error!?Span {
        if (self.left == 0) return null;
        var word: [4]u8 = undefined;
        if (self.at + 4 > self.end or try source.readAt(self.at, &word) != 4) return error.Malformed;
        const size: u64 = std.mem.readInt(u32, &word, .little);
        const at = self.at + 4;
        if (at + size > self.end) return error.Malformed;
        self.at = at + size;
        self.left -= 1;
        return .{ .offset = at, .len = size };
    }
};

/// The value of a FLAC's comment `key` (compared without regard to case), into `buffer`:
/// as much of it as `buffer` holds. Null when the file has no such comment.
fn comment(source: anytype, key: []const u8, buffer: []u8) Error!?[]const u8 {
    var walk = try Comments.init(source) orelse return null;
    while (try walk.next(source)) |span| {
        var lead: [40]u8 = undefined;
        const have = try source.readAt(span.offset, lead[0..@intCast(@min(span.len, lead.len))]);
        if (have > key.len and lead[key.len] == '=' and std.ascii.eqlIgnoreCase(lead[0..key.len], key)) {
            const want: usize = @intCast(@min(span.len - key.len - 1, buffer.len));
            if (try source.readAt(span.offset + key.len + 1, buffer[0..want]) != want) return error.Malformed;
            return buffer[0..want];
        }
    }
    return null;
}

/// Base64 as Serato writes it, into `out`, which may be the text's own bytes: characters
/// outside the alphabet (line breaks, padding) are passed over, and the text may end
/// without its padding or with one stray character, which carries no whole byte.
pub fn base64(encoded: []const u8, out: []u8) []const u8 {
    var n: usize = 0;
    var acc: u32 = 0;
    var bits: u5 = 0;
    for (encoded) |c| {
        const v: u32 = switch (c) {
            'A'...'Z' => c - 'A',
            'a'...'z' => c - 'a' + 26,
            '0'...'9' => c - '0' + 52,
            '+' => 62,
            '/' => 63,
            else => continue,
        };
        acc = (acc << 6 | v) & 0xFFFFFF;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            if (n == out.len) break;
            out[n] = @truncate(acc >> bits);
            n += 1;
        }
    }
    return out[0..n];
}

/// Where a file goes on after the ID3v2 tag whose first ten bytes `head` is: its length is
/// after its own ten, and a footer is ten more. Null when it is no such tag, or its length
/// does not hold together.
pub fn pastTag(head: []const u8) ?u64 {
    if (head.len < 10 or !std.mem.eql(u8, head[0..3], "ID3")) return null;
    const size = syncsafe(head[6..10]) orelse return null;
    return 10 + @as(u64, size) + (if (head[5] & 0x10 != 0) @as(u64, 10) else 0);
}

/// A length written seven bits a byte, so that no byte looks like a frame's start; null
/// when a byte has its top bit set. An ID3v2 tag's length, a 2.4 frame's, and the tag the
/// MP3 reader passes over (`audio/mp3.zig`).
pub fn syncsafe(b: *const [4]u8) ?u32 {
    var v: u32 = 0;
    for (b) |c| {
        if (c & 0x80 != 0) return null;
        v = v << 7 | c;
    }
    return v;
}

/// What a track's row takes from a file's tags. A name in `texts` only: never stored and
/// never sent, so its numbers may move.
pub const Field = enum(u8) { title, artist, album, genre, label, remixer, comment, year, key, producer };

const field_names = @typeInfo(Field).@"enum".field_names;
const field_count = field_names.len;

/// The text a file's tags hold for a track's row: where each field's lies in the buffer
/// `texts` was given, and which fields are found, cut or bad. A value: it holds no pointer,
/// and is read against that same buffer, which is the caller's and holds the text for as
/// long as the caller keeps it.
pub const Texts = struct {
    at: [field_count]u32 = @splat(0),
    len: [field_count]u32 = @splat(0),
    /// The file has text for the field.
    found: Set = .empty,
    /// Only part of the field's text is in the buffer: the buffer had no more room, or the
    /// text is longer than `bounds.text_bytes`. A text marked cut is never the source of a
    /// write to a file's own tags. (A page-form file carries it as far as it was read, to
    /// show: `audio/form_tags.zig`.)
    cut: Set = .empty,
    /// A frame or a comment of the field held bytes that are not the text its encoding
    /// says; it was passed over, and a later one may still have filled the field.
    bad: Set = .empty,
    /// The tags do not hold together: what they hold after that is not here, and what came
    /// before it is.
    broken: bool = false,
    /// The bytes of the buffer the texts take, from its start.
    used: u32 = 0,
    /// The tempo the tags state, as `tempo(source)` gives it; null when there is none or it
    /// is not a decimal number. Whether it is a tempo a clock may have is the caller's to
    /// judge.
    tempo: ?units.MicroBpm = null,
    /// The rating the tags state, in stars, 1 to 5; null when there is none, or it says
    /// unrated.
    rating: ?u8 = null,
    /// The count of plays the tags state; one too large is the largest a `u32` holds.
    plays: ?u32 = null,
    /// The count of plays Serato keeps of the track and writes into its file, apart from
    /// `plays`: whoever imports says whose count it takes.
    serato_plays: ?u32 = null,

    pub const Set = std.EnumSet(Field);

    /// The field's text, UTF-8, a slice of `buffer`; null when the file has none.
    pub fn get(self: *const Texts, buffer: []const u8, field: Field) ?[]const u8 {
        if (!self.found.contains(field)) return null;
        const i = @backingInt(field);
        return buffer[self.at[i]..][0..self.len[i]];
    }

    /// The year the tags state: the first four characters of the year's text as a number
    /// (`1999`, `2019-05-01`). Null when there is none, it was cut, or it does not begin
    /// with four digits.
    pub fn year(self: *const Texts, buffer: []const u8) ?u16 {
        const said = self.get(buffer, .year) orelse return null;
        if (said.len < 4) return null;
        var value: u16 = 0;
        for (said[0..4]) |c| {
            if (!std.ascii.isDigit(c)) return null;
            value = value * 10 + (c - '0');
        }
        return value;
    }

    /// Take what `read` found of `field`, written at `buffer[self.used..]`.
    fn take(self: *Texts, field: Field, read: Read) void {
        if (read.bad) return self.bad.insert(field);
        if (!read.any) return;
        const i = @backingInt(field);
        self.at[i] = self.used;
        self.len[i] = @intCast(read.len);
        self.used += @intCast(read.len);
        self.found.insert(field);
        if (read.cut) self.cut.insert(field);
    }
};

/// The text of a track's row from the file's tags (`Field`), as UTF-8 into `buffer`, each
/// field's after the one before: from a FLAC's comments, a WAV's or an AIFF's ID3 chunk,
/// or an ID3v2 tag at the file's first byte, which is an MP3's and which `file_bytes`, the
/// file's length, bounds. docs/spec/tags.md, A track's text.
///
/// `buffer` is the caller's, and the result is read against it (`Texts.get`). A text that
/// does not fit is cut at a code point's boundary and marked so; text that is not what its
/// encoding says is marked bad, and tags that do not hold together are marked `broken` where
/// they end: neither is an error, and each costs only itself. Of
/// several frames or comments for one field, the first in the file that holds text fills
/// it. One walk of the frames or the comments, at most `bounds.text_bytes` read of any one
/// text, and nothing on the stack over 256 bytes.
pub fn texts(source: anytype, file_bytes: u64, buffer: []u8) error{ReadFailed}!Texts {
    const room = buffer[0..@min(buffer.len, std.math.maxInt(u32))];
    var found: Texts = .{};
    var magic: [4]u8 = undefined;
    if (try source.readAt(0, &magic) != magic.len) return found;
    if (try blocks.startOf(source) != null) {
        commentTexts(source, room, &found) catch |e| switch (e) {
            error.ReadFailed => return error.ReadFailed,
            error.Malformed => found.broken = true,
        };
        return found;
    }
    const tag: Span = if (std.mem.eql(u8, magic[0..3], "ID3")) .{ .offset = 0, .len = file_bytes } else try id3Chunk(source) orelse return found;
    frameTexts(source, tag, room, &found) catch |e| switch (e) {
        error.ReadFailed => return error.ReadFailed,
        error.Malformed => found.broken = true,
    };
    return found;
}

/// `texts` of a FLAC's comments.
fn commentTexts(source: anytype, room: []u8, found: *Texts) Error!void {
    var walk = try Comments.init(source) orelse return;
    while (try walk.next(source)) |span| {
        var lead: [40]u8 = undefined;
        const have = try source.readAt(span.offset, lead[0..@intCast(@min(span.len, lead.len))]);
        const equals = std.mem.indexOfScalar(u8, lead[0..have], '=') orelse continue;
        const value: Span = .{ .offset = span.offset + equals + 1, .len = span.len - equals - 1 };
        if (commentField(lead[0..equals])) |field| {
            if (!found.found.contains(field)) found.take(field, try readUtf8(source, value, room[found.used..], false));
        } else if (commentNumber(lead[0..equals])) |number| {
            var digits: [short_bytes]u8 = undefined;
            if (value.len > digits.len) continue;
            const n: usize = @intCast(value.len);
            if (try source.readAt(value.offset, digits[0..n]) != n) return error.Malformed;
            switch (number) {
                .tempo => if (found.tempo == null) {
                    found.tempo = microBpm(digits[0..n]);
                },
                .rating => if (found.rating == null) {
                    found.rating = starsOfNumber(digits[0..n]);
                },
                .plays => if (found.plays == null) {
                    found.plays = wholeNumber(digits[0..n]);
                },
                .serato_plays => if (found.serato_plays == null) {
                    found.serato_plays = wholeNumber(digits[0..n]);
                },
            }
        }
    }
}

/// `texts` of an ID3v2 tag's frames.
fn frameTexts(file: anytype, tag: Span, room: []u8, found: *Texts) Error!void {
    var walk = try Frames.init(file, tag) orelse return;
    while (try walk.next(file)) |frame| {
        const known = frameField(frame.id);
        const other = if (known == null) frameOther(frame.id) orelse continue else null;
        var opened = try frame.open(file, walk.version) orelse continue;
        const source = &opened;
        const body = source.span;
        if (body.len == 0) continue;
        if (known) |field| {
            if (!found.found.contains(field)) try textFrame(source, field, room, found);
            continue;
        }
        switch (other.?) {
            .tempo => if (found.tempo == null) {
                found.tempo = try tempoOf(source);
            },
            .described, .people => {
                var first: [1]u8 = undefined;
                if (try source.readAt(body.offset, &first) != 1) return error.Malformed;
                const encoding = first[0];
                const rest: Span = .{ .offset = body.offset + 1, .len = body.len - 1 };
                var short: [short_bytes]u8 = undefined;
                switch (other.?) {
                    // a text a tagger names itself: an encoding, a description, the value
                    .described => {
                        const description = try shortText(source, rest, encoding, &short) orelse continue;
                        const producer = std.ascii.eqlIgnoreCase(description, "PRODUCER");
                        const serato = std.ascii.eqlIgnoreCase(description, "SERATO_PLAYCOUNT");
                        if (!producer and !serato) continue;
                        const past = try stringEnd(source, rest, encoding);
                        const value: Span = .{ .offset = rest.offset + past, .len = rest.len - past };
                        if (producer) {
                            if (!found.found.contains(.producer)) found.take(.producer, try readText(source, value, encoding, room[found.used..]));
                        } else if (found.serato_plays == null) {
                            if (try shortText(source, value, encoding, &short)) |said| found.serato_plays = wholeNumber(said);
                        }
                    },
                    // the people involved: an encoding, then a role and a name, again and again
                    .people => {
                        if (found.found.contains(.producer)) continue;
                        var at: u64 = 0;
                        var pairs: usize = 0;
                        while (at < rest.len and pairs < bounds.max_people) : (pairs += 1) {
                            const role_at: Span = .{ .offset = rest.offset + at, .len = rest.len - at };
                            const role = try shortText(source, role_at, encoding, &short);
                            at += try stringEnd(source, role_at, encoding);
                            const name_at: Span = .{ .offset = rest.offset + at, .len = rest.len - at };
                            if (role) |r| if (std.ascii.eqlIgnoreCase(r, "producer")) {
                                found.take(.producer, try readText(source, name_at, encoding, room[found.used..]));
                                break;
                            };
                            at += try stringEnd(source, name_at, encoding);
                        }
                    },
                    .tempo, .popularity, .counter => unreachable,
                }
            },
            // whose rating it is, ended by a zero; the rating's byte; then a counter, or none
            .popularity => {
                const past = try stringEnd(source, body, 0);
                if (past >= body.len) continue;
                var bytes: [1 + counter_bytes]u8 = undefined;
                const have: usize = @intCast(@min(body.len - past, bytes.len));
                if (try source.readAt(body.offset + past, bytes[0..have]) != have) return error.Malformed;
                if (found.rating == null) found.rating = starsOfByte(bytes[0]);
                if (found.plays == null and have > 1) found.plays = counter(bytes[1..have], body.len - past > bytes.len);
            },
            .counter => if (found.plays == null) {
                var bytes: [counter_bytes]u8 = undefined;
                const have: usize = @intCast(@min(body.len, bytes.len));
                if (try source.readAt(body.offset, bytes[0..have]) != have) return error.Malformed;
                found.plays = counter(bytes[0..have], body.len > bytes.len);
            },
        }
    }
    found.broken = walk.broken;
}

/// The bytes a description, a role or a number's text is read in: longer is none of them.
const short_bytes = 32;
/// The bytes of a counter looked at; a longer one counts more than a `u32` holds.
const counter_bytes = 16;

/// One of a field's text frames, opened, into the buffer's room, when it holds text: a text
/// frame's body is an encoding and the text; a comment's an encoding, a language, a
/// description ended by a zero, and the text.
fn textFrame(source: anytype, field: Field, room: []u8, found: *Texts) Error!void {
    // the encoding, and of a comment its language and the start of its description
    var lead: [8]u8 = undefined;
    const have: usize = @intCast(@min(source.span.len, lead.len));
    if (try source.readAt(source.span.offset, lead[0..have]) != have) return error.Malformed;
    const encoding = lead[0];
    var skip: usize = 1;
    if (field == .comment) {
        // only a comment whose description is empty is the track's: a player keeps its own
        // values under descriptions of its own
        skip = 4;
        if (encoding == 1 or encoding == 2) {
            if (encoding == 1 and have >= 6 and isMark(lead[4..6])) skip = 6;
            if (have < skip + 2 or lead[skip] != 0 or lead[skip + 1] != 0) return;
            skip += 2;
        } else {
            if (have < 5 or lead[4] != 0) return;
            skip = 5;
        }
    }
    const body: Span = .{ .offset = source.span.offset + skip, .len = source.span.len - skip };
    found.take(field, try readText(source, body, encoding, room[found.used..]));
}

/// What an ID3v2 frame that is not a field's own text frame gives a track's row.
const Other = enum { described, people, tempo, popularity, counter };

fn frameOther(id: [4]u8) ?Other {
    const names = [_]struct { *const [4]u8, Other }{
        .{ "TXXX", .described },  .{ "TXX ", .described },
        .{ "TIPL", .people },     .{ "IPLS", .people },
        .{ "IPL ", .people },     .{ "TBPM", .tempo },
        .{ "TBP ", .tempo },      .{ "POPM", .popularity },
        .{ "POP ", .popularity }, .{ "PCNT", .counter },
        .{ "CNT ", .counter },
    };
    for (names) |name| if (std.mem.eql(u8, &id, name[0])) return name[1];
    return null;
}

/// A number a FLAC's comment of this name gives, compared without regard to case.
const Number = enum { tempo, rating, plays, serato_plays };

fn commentNumber(name: []const u8) ?Number {
    const names = [_]struct { []const u8, Number }{
        .{ "BPM", .tempo },                     .{ "RATING", .rating },
        .{ "PLAYCOUNT", .plays },               .{ "PLAY_COUNT", .plays },
        .{ "SERATO_PLAYCOUNT", .serato_plays },
    };
    for (names) |known| if (std.ascii.eqlIgnoreCase(name, known[0])) return known[1];
    return null;
}

/// The stars a popularity frame's byte is: 0 is unrated; then five ranges,
/// in which the values players write are one to five, both the scale of 51 a
/// star (51, 102, 153, 204, 255) and the other in use (1, 64, 128, 196, 255).
fn starsOfByte(byte: u8) ?u8 {
    return switch (byte) {
        0 => null,
        1...57 => 1,
        58...114 => 2,
        115...174 => 3,
        175...229 => 4,
        230...255 => 5,
    };
}

/// The stars a comment's number is: 1 to 5 as it stands; 6 to 100 a hundredth part, a
/// star to each twenty, to the nearest and never less than one. Anything else is none.
fn starsOfNumber(said: []const u8) ?u8 {
    const n = wholeNumber(said) orelse return null;
    return switch (n) {
        1...5 => @intCast(n),
        6...100 => @intCast(@max(1, (n + 10) / 20)),
        else => null,
    };
}

/// Decimal digits, with spaces around, as a count; one too large is the largest a `u32`
/// holds. Null for anything else.
fn wholeNumber(said: []const u8) ?u32 {
    const digits = std.mem.trim(u8, said, " ");
    if (digits.len == 0) return null;
    var value: u64 = 0;
    for (digits) |c| {
        if (!std.ascii.isDigit(c)) return null;
        value = @min(value * 10 + (c - '0'), std.math.maxInt(u32));
    }
    return @intCast(value);
}

/// A counter's bytes, most significant first, as a count; `more` says bytes lie beyond
/// these. One too large is the largest a `u32` holds.
fn counter(bytes: []const u8, more: bool) u32 {
    if (more) return std.math.maxInt(u32);
    var value: u64 = 0;
    for (bytes) |b| value = @min(value << 8 | b, std.math.maxInt(u32));
    return @intCast(value);
}

/// A short ID3v2 text at `span` (a description, a role, a number), as UTF-8 in `out`; null
/// when it does not fit or is not what its encoding says.
fn shortText(source: anytype, span: Span, encoding: u8, out: []u8) Error!?[]const u8 {
    const read = try readText(source, span, encoding, out);
    return if (read.bad or read.cut) null else out[0..read.len];
}

/// How far into `span` the string at its start runs, the zero that ends it included: the
/// whole span when none ends it within `bounds.text_bytes`. A zero is one byte, or two in
/// the two UTF-16 encodings.
fn stringEnd(source: anytype, span: Span, encoding: u8) Error!u64 {
    const wide = encoding == 1 or encoding == 2;
    const limit: u64 = @min(span.len, bounds.text_bytes);
    var raw: [256]u8 = undefined;
    var at: u64 = 0;
    while (at < limit) {
        const want: usize = @intCast(@min(limit - at, raw.len));
        if (try source.readAt(span.offset + at, raw[0..want]) != want) return error.Malformed;
        if (wide) {
            var i: usize = 0;
            while (i + 2 <= want) : (i += 2) if (raw[i] == 0 and raw[i + 1] == 0) return at + i + 2;
        } else if (std.mem.indexOfScalar(u8, raw[0..want], 0)) |zero| {
            return at + zero + 1;
        }
        at += want;
    }
    return span.len;
}

/// The field an ID3v2 frame fills: 2.3's and 2.4's four letters, 2.2's three and a space.
fn frameField(id: [4]u8) ?Field {
    const names = [_]struct { *const [4]u8, Field }{
        .{ "TIT2", .title },   .{ "TT2 ", .title },
        .{ "TPE1", .artist },  .{ "TP1 ", .artist },
        .{ "TALB", .album },   .{ "TAL ", .album },
        .{ "TCON", .genre },   .{ "TCO ", .genre },
        .{ "TPUB", .label },   .{ "TPB ", .label },
        .{ "TPE4", .remixer }, .{ "TP4 ", .remixer },
        .{ "COMM", .comment }, .{ "COM ", .comment },
        .{ "TYER", .year },    .{ "TDRC", .year },
        .{ "TYE ", .year },    .{ "TKEY", .key },
        .{ "TKE ", .key },
    };
    for (names) |name| if (std.mem.eql(u8, &id, name[0])) return name[1];
    return null;
}

/// The field a FLAC's comment of this name fills, compared without regard to case.
fn commentField(name: []const u8) ?Field {
    const names = [_]struct { []const u8, Field }{
        .{ "TITLE", .title },         .{ "ARTIST", .artist },
        .{ "ALBUM", .album },         .{ "GENRE", .genre },
        .{ "LABEL", .label },         .{ "ORGANIZATION", .label },
        .{ "PUBLISHER", .label },     .{ "REMIXER", .remixer },
        .{ "MIXARTIST", .remixer },   .{ "COMMENT", .comment },
        .{ "DESCRIPTION", .comment }, .{ "DATE", .year },
        .{ "YEAR", .year },           .{ "KEY", .key },
        .{ "INITIALKEY", .key },      .{ "PRODUCER", .producer },
    };
    for (names) |known| if (std.ascii.eqlIgnoreCase(name, known[0])) return known[1];
    return null;
}

/// What one text's reading found: the bytes written, whether the file has any text
/// there, whether only part of it was written, and whether it is not what its encoding
/// says (then nothing written counts).
const Read = struct { len: usize = 0, any: bool = false, cut: bool = false, bad: bool = false };

fn isMark(b: *const [2]u8) bool {
    return (b[0] == 0xFF and b[1] == 0xFE) or (b[0] == 0xFE and b[1] == 0xFF);
}

/// An ID3v2 text at `span`, in the encoding its frame's first byte names, as UTF-8 into
/// `out`: up to its first zero code unit or the span's end.
fn readText(source: anytype, span: Span, encoding: u8, out: []u8) Error!Read {
    var read: Read = .{};
    if (encoding == 3) return readUtf8(source, span, out, true);
    if (encoding > 3) {
        read.bad = true;
        return read;
    }
    const limit: u64 = @min(span.len, bounds.text_bytes);
    // read an even number of bytes at a time, so no UTF-16 unit lies across two reads
    var raw: [256]u8 = undefined;
    var at: u64 = 0;
    var order: std.builtin.Endian = .big;
    var marked = encoding != 1;
    // the first half of a pair, waiting for the second
    var high: ?u16 = null;
    while (at < limit) {
        const want: usize = @intCast(@min(limit - at, raw.len));
        if (try source.readAt(span.offset + at, raw[0..want]) != want) return error.Malformed;
        at += want;
        if (encoding == 0) {
            // ISO-8859-1: a byte is the code point of its number
            for (raw[0..want]) |c| {
                if (c == 0) return read;
                read.any = true;
                const n: usize = if (c < 0x80) 1 else 2;
                if (read.len + n > out.len) {
                    read.cut = true;
                    return read;
                }
                if (n == 1) {
                    out[read.len] = c;
                } else {
                    out[read.len] = 0xC0 | (c >> 6);
                    out[read.len + 1] = 0x80 | (c & 0x3F);
                }
                read.len += n;
            }
            continue;
        }
        var i: usize = 0;
        if (!marked) {
            // UTF-16 with a byte-order mark, which is required
            marked = true;
            if (want < 2 or !isMark(raw[0..2])) {
                read.bad = true;
                return read;
            }
            order = if (raw[0] == 0xFF) .little else .big;
            i = 2;
        }
        while (i + 2 <= want) : (i += 2) {
            const unit = std.mem.readInt(u16, raw[i..][0..2], order);
            var point: u21 = unit;
            if (high) |first| {
                if (unit < 0xDC00 or unit > 0xDFFF) {
                    read.bad = true;
                    return read;
                }
                point = 0x10000 + ((@as(u21, first) - 0xD800) << 10) + (unit - 0xDC00);
                high = null;
            } else if (unit == 0) {
                return read;
            } else if (unit >= 0xD800 and unit <= 0xDBFF) {
                read.any = true;
                high = unit;
                continue;
            } else if (unit >= 0xDC00 and unit <= 0xDFFF) {
                read.bad = true;
                return read;
            }
            read.any = true;
            var utf8: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(point, &utf8) catch unreachable;
            if (read.len + n > out.len) {
                read.cut = true;
                return read;
            }
            @memcpy(out[read.len..][0..n], utf8[0..n]);
            read.len += n;
        }
    }
    if (span.len > limit) {
        read.cut = true;
    } else if (high != null) {
        read.bad = true;
    }
    return read;
}

/// UTF-8 at `span` into `out` as it lies: up to its first zero when `ends_at_zero` (an
/// ID3v2 text), whole otherwise (a FLAC's comment). Cut at a code point's boundary when it
/// is longer than `out` or than `bounds.text_bytes`; bad when what is given is not valid
/// UTF-8.
fn readUtf8(source: anytype, span: Span, out: []u8, ends_at_zero: bool) Error!Read {
    const want: usize = @intCast(@min(@min(span.len, bounds.text_bytes), out.len));
    if (want != 0 and try source.readAt(span.offset, out[0..want]) != want) return error.Malformed;
    var read: Read = .{ .len = want };
    var ended = false;
    if (ends_at_zero) if (std.mem.indexOfScalar(u8, out[0..want], 0)) |zero| {
        read.len = zero;
        ended = true;
    };
    if (!ended and span.len > want) {
        // more lies in the file than was read: text, unless it is the zero that ends it
        var one: [1]u8 = undefined;
        if (try source.readAt(span.offset + want, &one) != 1) return error.Malformed;
        if (!ends_at_zero or one[0] != 0) {
            read.cut = true;
            read.any = true;
            read.len = wholeCharacters(out[0..want]);
        }
    }
    if (read.len != 0) read.any = true;
    if (!std.unicode.utf8ValidateSlice(out[0..read.len])) return .{ .bad = true };
    return read;
}

/// The length of `bytes` without a last character whose bytes are not all there.
fn wholeCharacters(bytes: []const u8) usize {
    var i = bytes.len;
    var back: usize = 0;
    while (i > 0 and back < 4) : (back += 1) {
        i -= 1;
        const c = bytes[i];
        if (c & 0xC0 == 0x80) continue;
        const need: usize = if (c < 0x80) 1 else if (c & 0xE0 == 0xC0) 2 else if (c & 0xF0 == 0xE0) 3 else if (c & 0xF8 == 0xF0) 4 else 1;
        return if (i + need > bytes.len) i else bytes.len;
    }
    return bytes.len;
}

const testing = std.testing;

/// A file held in memory, for tests.
pub const Bytes = struct {
    bytes: []const u8,

    pub fn readAt(self: Bytes, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (offset >= self.bytes.len) return 0;
        const n = @min(buffer.len, self.bytes.len - @as(usize, @intCast(offset)));
        @memcpy(buffer[0..n], self.bytes[@intCast(offset)..][0..n]);
        return n;
    }
};

/// Test files: a container's chunk, an ID3v2.3 tag, its frames. In a test build only: they
/// take the testing allocator, which a program never calls.
pub const build = if (builtin.is_test) struct {
    pub fn chunk(out: *std.ArrayList(u8), id: *const [4]u8, body: []const u8, endian: std.builtin.Endian) !void {
        try out.appendSlice(testing.allocator, id);
        var size: [4]u8 = undefined;
        std.mem.writeInt(u32, &size, @intCast(body.len), endian);
        try out.appendSlice(testing.allocator, &size);
        try out.appendSlice(testing.allocator, body);
        if (body.len % 2 == 1) try out.append(testing.allocator, 0);
    }

    pub fn frame(out: *std.ArrayList(u8), id: *const [4]u8, body: []const u8) !void {
        try out.appendSlice(testing.allocator, id);
        var size: [4]u8 = undefined;
        std.mem.writeInt(u32, &size, @intCast(body.len), .big);
        try out.appendSlice(testing.allocator, &size);
        try out.appendSlice(testing.allocator, &.{ 0, 0 });
        try out.appendSlice(testing.allocator, body);
    }

    pub fn geob(out: *std.ArrayList(u8), description: []const u8, data: []const u8) !void {
        var body: std.ArrayList(u8) = .empty;
        defer body.deinit(testing.allocator);
        try body.appendSlice(testing.allocator, "\x00application/octet-stream\x00\x00");
        try body.appendSlice(testing.allocator, description);
        try body.append(testing.allocator, 0);
        try body.appendSlice(testing.allocator, data);
        try frame(out, "GEOB", body.items);
    }

    /// An ID3v2.3 tag around `frames`, with some padding after them.
    pub fn tag(out: *std.ArrayList(u8), frames: []const u8) !void {
        const padding = 16;
        const size: u32 = @intCast(frames.len + padding);
        try out.appendSlice(testing.allocator, &.{ 'I', 'D', '3', 3, 0, 0, @intCast(size >> 21 & 0x7F), @intCast(size >> 14 & 0x7F), @intCast(size >> 7 & 0x7F), @intCast(size & 0x7F) });
        try out.appendSlice(testing.allocator, frames);
        try out.appendNTimes(testing.allocator, 0, padding);
    }

    /// A FLAC's first bytes: a stream header (zeros, which this reader passes over) and a
    /// comment block holding `comments`, each `KEY=value`.
    pub fn flac(out: *std.ArrayList(u8), comments: []const []const u8) !void {
        try out.appendSlice(testing.allocator, "fLaC");
        try out.appendSlice(testing.allocator, &.{ 0, 0, 0, 34 });
        try out.appendNTimes(testing.allocator, 0, 34);
        var body: std.ArrayList(u8) = .empty;
        defer body.deinit(testing.allocator);
        var word: [4]u8 = undefined;
        std.mem.writeInt(u32, &word, 6, .little);
        try body.appendSlice(testing.allocator, &word);
        try body.appendSlice(testing.allocator, "vendor");
        std.mem.writeInt(u32, &word, @intCast(comments.len), .little);
        try body.appendSlice(testing.allocator, &word);
        for (comments) |c| {
            std.mem.writeInt(u32, &word, @intCast(c.len), .little);
            try body.appendSlice(testing.allocator, &word);
            try body.appendSlice(testing.allocator, c);
        }
        try out.appendSlice(testing.allocator, &.{ 0x84, @intCast(body.items.len >> 16), @intCast(body.items.len >> 8 & 0xFF), @intCast(body.items.len & 0xFF) });
        try out.appendSlice(testing.allocator, body.items);
    }

    /// One of Serato's objects as a FLAC's comment holds it: in base64, behind the type,
    /// an empty file name and the object's name.
    pub fn flacComment(out: *std.ArrayList(u8), key: []const u8, name: []const u8, data: []const u8) !void {
        var raw: std.ArrayList(u8) = .empty;
        defer raw.deinit(testing.allocator);
        try raw.appendSlice(testing.allocator, "application/octet-stream\x00\x00");
        try raw.appendSlice(testing.allocator, name);
        try raw.append(testing.allocator, 0);
        try raw.appendSlice(testing.allocator, data);
        try out.appendSlice(testing.allocator, key);
        try out.append(testing.allocator, '=');
        const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var i: usize = 0;
        var column: usize = 0;
        while (i < raw.items.len) : (i += 3) {
            const a = raw.items[i];
            const b: u8 = if (i + 1 < raw.items.len) raw.items[i + 1] else 0;
            const c: u8 = if (i + 2 < raw.items.len) raw.items[i + 2] else 0;
            const quad = [4]u8{ alphabet[a >> 2], alphabet[(a & 3) << 4 | b >> 4], alphabet[(b & 15) << 2 | c >> 6], alphabet[c & 63] };
            const keep: usize = if (i + 2 < raw.items.len) 4 else if (i + 1 < raw.items.len) 3 else 2;
            for (quad[0..keep]) |q| {
                try out.append(testing.allocator, q);
                column += 1;
                if (column % 72 == 0) try out.append(testing.allocator, '\n');
            }
        }
    }

    /// A RIFF file whose only chunks are a stand-in for the audio and then the tag.
    pub fn wav(out: *std.ArrayList(u8), id3: []const u8) !void {
        try out.appendSlice(testing.allocator, "RIFF\x00\x00\x00\x00WAVE");
        try chunk(out, "data", "audio", .little);
        try chunk(out, "id3 ", id3, .little);
    }
} else struct {};

test "the tag is the id3 chunk, wherever it is among the chunks; a file with none has none" {
    var f: std.ArrayList(u8) = .empty;
    defer f.deinit(testing.allocator);
    try build.wav(&f, "the tag");
    const found = (try id3Chunk(Bytes{ .bytes = f.items })).?;
    try testing.expectEqualStrings("the tag", f.items[@intCast(found.offset)..][0..@intCast(found.len)]);

    var aiff: std.ArrayList(u8) = .empty;
    defer aiff.deinit(testing.allocator);
    try aiff.appendSlice(testing.allocator, "FORM\x00\x00\x00\x00AIFF");
    try build.chunk(&aiff, "ID3 ", "big", .big);
    try testing.expectEqual(@as(u64, 3), (try id3Chunk(Bytes{ .bytes = aiff.items })).?.len);

    try testing.expectEqual(@as(?Span, null), try id3Chunk(Bytes{ .bytes = "RIFF\x00\x00\x00\x00WAVEdata\x00\x00\x00\x00" }));
    try testing.expectEqual(@as(?Span, null), try id3Chunk(Bytes{ .bytes = "fLaC not a container of ours" }));
}

test "frames are walked by their lengths to the padding; an object says its description and its bytes" {
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.frame(&frames, "TBPM", "\x00128.5");
    try build.geob(&frames, "Serato BeatGrid", "grid bytes");
    var t: std.ArrayList(u8) = .empty;
    defer t.deinit(testing.allocator);
    try build.tag(&t, frames.items);
    const source: Bytes = .{ .bytes = t.items };

    var walk = (try Frames.init(source, .{ .offset = 0, .len = t.items.len })).?;
    const bpm = (try walk.next(source)).?;
    try testing.expectEqualStrings("TBPM", &bpm.id);
    var buffer: [32]u8 = undefined;
    var said = (try bpm.open(source, 3)).?;
    try testing.expectEqual(@as(?units.MicroBpm, 128_500_000), try tempoOf(&said));

    const geob = (try walk.next(source)).?;
    try testing.expectEqualStrings("GEOB", &geob.id);
    var body = (try geob.open(source, 3)).?;
    const o = (try object(&body, &buffer)).?;
    try testing.expectEqualStrings("Serato BeatGrid", o.description);
    try testing.expectEqualStrings("grid bytes", t.items[@intCast(o.data.offset)..][0..@intCast(o.data.len)]);

    try testing.expectEqual(@as(?Frame, null), try walk.next(source));
}

test "a tag of another version is no tag of ours; a compressed 2.2 one is malformed, and a frame past the end ends the walk and is said" {
    try testing.expectEqual(@as(?Frames, null), try Frames.init(Bytes{ .bytes = "ID3\x05\x00\x00\x00\x00\x00\x10" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" }, .{ .offset = 0, .len = 26 }));
    try testing.expectEqual(@as(?Frames, null), try Frames.init(Bytes{ .bytes = "ID3\x01\x00\x00\x00\x00\x00\x10" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" }, .{ .offset = 0, .len = 26 }));
    try testing.expectError(error.Malformed, Frames.init(Bytes{ .bytes = "ID3\x02\x00\x40\x00\x00\x00\x10" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00" }, .{ .offset = 0, .len = 26 }));
    const long = "ID3\x03\x00\x00\x00\x00\x00\x14" ++ "TBPM\x00\x00\x01\x00\x00\x00" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00";
    var walk = (try Frames.init(Bytes{ .bytes = long }, .{ .offset = 0, .len = long.len })).?;
    for (0..2) |_| {
        try testing.expectEqual(@as(?Frame, null), try walk.next(Bytes{ .bytes = long }));
        try testing.expect(walk.broken);
    }
}

test "a 2.2 tag's frames: six-byte headers, three letters and a space, a 24-bit length" {
    const t = "ID3\x02\x00\x00\x00\x00\x00\x14" ++ "TBP\x00\x00\x04\x00128" ++ "PIC\x00\x00\x02ab" ++ "\x00\x00";
    const source: Bytes = .{ .bytes = t };
    var walk = (try Frames.init(source, .{ .offset = 0, .len = t.len })).?;
    try testing.expectEqual(@as(u8, 2), walk.version);
    const a = (try walk.next(source)).?;
    try testing.expectEqualStrings("TBP ", &a.id);
    try testing.expectEqual(Span{ .offset = 16, .len = 4 }, a.body);
    const b = (try walk.next(source)).?;
    try testing.expectEqualStrings("PIC ", &b.id);
    try testing.expectEqual(Span{ .offset = 26, .len = 2 }, b.body);
    try testing.expectEqual(@as(?Frame, null), try walk.next(source));
}

test "an object is found behind one that does not hold together, and one in tags that break before it is not said to be missing" {
    var out: [64]u8 = undefined;
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.frame(&frames, "GEOB", "\x00a");
    try build.frame(&frames, "GEOB", "\x00no zero ends this");
    try build.geob(&frames, "Serato BeatGrid", "grid");
    try frames.appendSlice(testing.allocator, "TIT2\x00\x01\x00\x00\x00\x00");
    var t: std.ArrayList(u8) = .empty;
    defer t.deinit(testing.allocator);
    try build.tag(&t, frames.items);
    const source: Bytes = .{ .bytes = t.items };
    try testing.expectEqualStrings("grid", (try readObject(source, .beat_grid, &out)).?);
    try testing.expectError(error.Malformed, readObject(source, .markers, &out));
    try testing.expectError(error.Malformed, tempo(source));
}

test "an unsynchronised tag's object is its own bytes, in order and from any place, and a tag of 2.4 says it frame by frame" {
    // what the object holds, and the same with the zeros unsynchronisation puts in
    const data = "\xFF\x00\x01\xFF\xFF\x00\xFF\xE0\xFF";
    const stored = "\xFF\x00\x00\x01\xFF\x00\xFF\x00\x00\xFF\x00\xE0\xFF\x00";
    const lead = "\x00t\x00\x00Serato BeatGrid\x00";
    var out: [64]u8 = undefined;
    // 2.3: the length is the object's own, and the frame after it is found
    const three = "ID3\x03\x00\x80\x00\x00\x00\x41" ++ "GEOB\x00\x00\x00\x1D\x00\x00" ++ lead ++ stored ++ "TBPM\x00\x00\x00\x04\x00\x00" ++ "\x00128";
    const v3: Bytes = .{ .bytes = three };
    try testing.expectEqualSlices(u8, data, (try readObject(v3, .beat_grid, &out)).?);
    try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), try tempo(v3));
    // 2.4: the length is that of what is stored
    const four = "ID3\x04\x00\x00\x00\x00\x00\x2C" ++ "GEOB\x00\x00\x00\x22\x00\x02" ++ lead ++ stored;
    try testing.expectEqualSlices(u8, data, (try readObject(Bytes{ .bytes = four }, .beat_grid, &out)).?);

    // the undone bytes are read at any place, before the last read too
    var walk = (try Frames.init(v3, .{ .offset = 0, .len = three.len })).?;
    const frame = (try walk.next(v3)).?;
    try testing.expect(!frame.plain(3));
    var body = (try frame.open(v3, 3)).?;
    try testing.expectEqual(@as(u64, lead.len + data.len), body.span.len);
    for ([_]usize{ 5, 2, 8, 0, 7, 3 }) |from| {
        const at = body.span.offset + lead.len + from;
        try testing.expectEqual(data.len - from, try body.readAt(at, &out));
        try testing.expectEqualSlices(u8, data[from..], out[0 .. data.len - from]);
    }
    try testing.expectEqual(@as(usize, 0), try body.readAt(body.span.offset + body.span.len + 1, &out));
}

test "an object the file ends inside is malformed, not a shorter one and not missing" {
    const lead = "\x00t\x00\x00Serato BeatGrid\x00";
    var out: [64]u8 = undefined;
    for ([_][]const u8{
        "ID3\x04\x00\x00\x00\x00\x00\x22" ++ "GEOB\x00\x00\x00\x18\x00\x00" ++ lead ++ "grid",
        "ID3\x04\x00\x00\x00\x00\x00\x22" ++ "GEOB\x00\x00\x00\x18\x00\x02" ++ lead ++ "grid",
        "ID3\x03\x00\x80\x00\x00\x00\x22" ++ "GEOB\x00\x00\x00\x18\x00\x00" ++ lead ++ "grid",
    }) |whole| {
        try testing.expectEqualStrings("grid", (try readObject(Bytes{ .bytes = whole }, .beat_grid, &out)).?);
        // the chunk or the tag says more than the file has: a place whose length is what was said
        const cut: Bytes = .{ .bytes = whole[0 .. whole.len - 1] };
        try testing.expectError(error.Malformed, objectAt(cut, .{ .id3 = .{ .offset = 0, .len = whole.len } }, .beat_grid, &out));
    }
}

test "undone bytes stepped back over are not read again from the frame's start" {
    const Counted = struct {
        bytes: []const u8,
        read: *usize,
        pub fn readAt(self: @This(), offset: u64, buffer: []u8) error{ReadFailed}!usize {
            const n = try (Bytes{ .bytes = self.bytes }).readAt(offset, buffer);
            self.read.* += n;
            return n;
        }
    };
    const stored: [40_000]u8 = @splat('a');
    var read: usize = 0;
    const source: Counted = .{ .bytes = &stored, .read = &read };
    const frame: Frame = .{ .id = "IPLS".*, .body = .{ .offset = 0, .len = stored.len }, .unsynchronised = true };
    var body = (try frame.open(source, 4)).?;
    read = 0;
    var out: [200]u8 = undefined;
    // each place read twice, as a role is for its text and then for its end
    var at: u64 = 0;
    while (at < stored.len) : (at += 2000) for (0..2) |_| {
        _ = try body.readAt(at, &out);
    };
    try testing.expect(read < stored.len + 20 * 2 * out.len);
}

test "an extended header is passed over, in a tag unsynchronised whole too" {
    const frame = "TBPM\x00\x00\x00\x04\x00\x00" ++ "\x00128";
    for ([_][]const u8{
        "ID3\x03\x00\x40\x00\x00\x00\x18" ++ "\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00" ++ frame,
        // its padding's length holds an FF and a zero
        "ID3\x03\x00\xC0\x00\x00\x00\x19" ++ "\x00\x00\x00\x06\x00\x00\x00\x00\xFF\x00\x00" ++ frame,
        "ID3\x04\x00\x40\x00\x00\x00\x14" ++ "\x00\x00\x00\x06\x01\x00" ++ frame,
    }) |t| try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), try tempo(Bytes{ .bytes = t }));
}

test "an object is the same bytes from an ID3 tag and from a FLAC's comment; a file with none has none" {
    var out: [64]u8 = undefined;

    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.geob(&frames, "Serato Overview", "not it");
    try build.geob(&frames, "Serato BeatGrid", "the grid's bytes");
    var t: std.ArrayList(u8) = .empty;
    defer t.deinit(testing.allocator);
    try build.tag(&t, frames.items);
    var wav: std.ArrayList(u8) = .empty;
    defer wav.deinit(testing.allocator);
    try build.wav(&wav, t.items);
    try testing.expectEqualStrings("the grid's bytes", (try readObject(Bytes{ .bytes = wav.items }, .beat_grid, &out)).?);
    try testing.expectEqual(@as(?[]const u8, null), try readObject(Bytes{ .bytes = wav.items }, .markers, &out));

    var grid_comment: std.ArrayList(u8) = .empty;
    defer grid_comment.deinit(testing.allocator);
    try build.flacComment(&grid_comment, "SERATO_BEATGRID", "Serato BeatGrid", "the grid's bytes");
    var flac: std.ArrayList(u8) = .empty;
    defer flac.deinit(testing.allocator);
    try build.flac(&flac, &.{ "TITLE=a song", grid_comment.items, "bpm=128.5" });
    try testing.expectEqualStrings("the grid's bytes", (try readObject(Bytes{ .bytes = flac.items }, .beat_grid, &out)).?);
    try testing.expectEqual(@as(?[]const u8, null), try readObject(Bytes{ .bytes = flac.items }, .markers, &out));
    // an object longer than the caller's room is given as far as the room goes
    var small: [8]u8 = undefined;
    try testing.expectEqualStrings("the grid", (try readObject(Bytes{ .bytes = flac.items }, .beat_grid, &small)).?);

    // the tempo: an ID3 tag's TBPM, a FLAC's BPM comment whatever its case
    try testing.expectEqual(@as(?units.MicroBpm, 128_500_000), try tempo(Bytes{ .bytes = flac.items }));
    try testing.expectEqual(@as(?units.MicroBpm, null), try tempo(Bytes{ .bytes = wav.items }));
    try testing.expectEqual(@as(?[]const u8, null), try readObject(Bytes{ .bytes = "fLaC\x80\x00\x00\x00" }, .beat_grid, &out));
}

/// A file of which the bytes from `from` up to `to` are held: a read outside them fails, as
/// a deck's load window fails a read before what it has let go or past what has arrived.
const Held = struct {
    bytes: []const u8,
    from: usize,
    to: usize,

    pub fn readAt(self: Held, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (offset >= self.bytes.len) return 0;
        const at: usize = @intCast(offset);
        const want = @min(buffer.len, self.bytes.len - at);
        if (at < self.from or at + want > self.to) return error.ReadFailed;
        @memcpy(buffer[0..want], self.bytes[at..][0..want]);
        return want;
    }
};

test "a file's tags are found as it arrives: a chunk after the audio by a walk that waits and goes on, the file's start let go" {
    var out: [64]u8 = undefined;
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.geob(&frames, "Serato BeatGrid", "the grid's bytes");
    try build.frame(&frames, "TBPM", "\x00120");
    var id3: std.ArrayList(u8) = .empty;
    defer id3.deinit(testing.allocator);
    try build.tag(&id3, frames.items);
    var f: std.ArrayList(u8) = .empty;
    defer f.deinit(testing.allocator);
    try f.appendSlice(testing.allocator, "RIFF\x00\x00\x00\x00WAVE");
    const audio: [600]u8 = @splat(0x55);
    try build.chunk(&f, "data", &audio, .little);
    const after_audio = f.items.len;
    try build.chunk(&f, "id3 ", id3.items, .little);
    const file = f.items;

    var where: Where = .{};
    // nothing arrived
    try testing.expectEqual(Where.Result.wait, where.step(Held{ .bytes = file, .from = 0, .to = 0 }, file.len));
    // the first bytes and the audio chunk's header: the walk passes the audio and waits at
    // the header after it
    try testing.expectEqual(Where.Result.wait, where.step(Held{ .bytes = file, .from = 0, .to = 64 }, file.len));
    try testing.expectEqual(@as(u64, after_audio), where.walk.?.at);
    // the window moved on: the file's start is let go, and the chunk's header has arrived
    const late = Held{ .bytes = file, .from = 500, .to = after_audio + 8 };
    const place = where.step(late, file.len).at;
    try testing.expectEqual(@as(u64, after_audio + 8), place.id3.offset);
    try testing.expectEqual(@as(u64, id3.items.len), place.id3.len);
    // the tag's own bytes not yet there: the read fails, to be made again
    try testing.expectError(error.ReadFailed, objectAt(late, place, .beat_grid, &out));
    const whole = Held{ .bytes = file, .from = 500, .to = file.len };
    try testing.expectEqualStrings("the grid's bytes", (try objectAt(whole, place, .beat_grid, &out)).?);
    try testing.expectEqual(@as(?[]const u8, null), try objectAt(whole, place, .markers, &out));
    try testing.expectEqual(@as(?units.MicroBpm, 120_000_000), try tempoAt(whole, place));

    // a FLAC's and an MP3's are at the file's start; a file of neither kind, and one with no
    // tag's chunk, have none
    var fresh: Where = .{};
    try testing.expectEqual(Where.Result{ .at = .flac }, fresh.step(Bytes{ .bytes = "fLaC\x80\x00\x00\x00" }, 8));
    fresh = .{};
    try testing.expectEqual(Where.Result{ .at = .{ .id3 = .{ .offset = 0, .len = id3.items.len } } }, fresh.step(Bytes{ .bytes = id3.items }, id3.items.len));
    fresh = .{};
    try testing.expectEqual(Where.Result.none, fresh.step(Bytes{ .bytes = "\xFF\xFB\x90\x00\x00\x00\x00\x00" }, 8));
    fresh = .{};
    try testing.expectEqual(Where.Result.none, fresh.step(Bytes{ .bytes = file[0..after_audio] }, after_audio));
}

test "an MP3's tag is at its first byte: its objects and its tempo are read from there, and a file with no tag has none" {
    var out: [64]u8 = undefined;
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.geob(&frames, "Serato Markers2", "the markers' bytes");
    try build.frame(&frames, "TBPM", "\x00127.98");
    try build.geob(&frames, "Serato BeatGrid", "the grid's bytes");
    var mp3: std.ArrayList(u8) = .empty;
    defer mp3.deinit(testing.allocator);
    try build.tag(&mp3, frames.items);
    // the audio after the tag: a frame's sync and whatever follows
    try mp3.appendSlice(testing.allocator, "\xFF\xFB\x90\x00");
    try mp3.appendNTimes(testing.allocator, 0x55, 400);
    try testing.expectEqualStrings("the grid's bytes", (try readObject(Bytes{ .bytes = mp3.items }, .beat_grid, &out)).?);
    try testing.expectEqualStrings("the markers' bytes", (try readObject(Bytes{ .bytes = mp3.items }, .markers, &out)).?);
    try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), try tempo(Bytes{ .bytes = mp3.items }));

    // an MP3 that begins at its audio
    const bare = "\xFF\xFB\x90\x00" ++ @as([64]u8, @splat(0x55));
    try testing.expectEqual(@as(?[]const u8, null), try readObject(Bytes{ .bytes = bare }, .beat_grid, &out));
    try testing.expectEqual(@as(?units.MicroBpm, null), try tempo(Bytes{ .bytes = bare }));
}

test "a FLAC's comment block that does not hold together is malformed" {
    var out: [64]u8 = undefined;
    // a comment said to be longer than its block
    const bad = "fLaC" ++ "\x84\x00\x00\x10" ++ "\x00\x00\x00\x00" ++ "\x01\x00\x00\x00" ++ "\xff\x00\x00\x00" ++ "KEY=";
    try testing.expectError(error.Malformed, readObject(Bytes{ .bytes = bad }, .beat_grid, &out));
}

test "a stated tempo is read as millionths of a beat a minute with integers only, and anything else is none" {
    try testing.expectEqual(@as(?units.MicroBpm, 127_980_000), microBpm("127.98"));
    try testing.expectEqual(@as(?units.MicroBpm, 128_000_000), microBpm(" 128 "));
    try testing.expectEqual(@as(?units.MicroBpm, 99_999_999), microBpm("99.999999"));
    for ([_][]const u8{ "", ".5", "128.", "12a", "1.2.3", "99.9999999", "-120", "5000" }) |bad|
        try testing.expectEqual(@as(?units.MicroBpm, null), microBpm(bad));
}

/// What `texts` gave, written as the vectors write it.
fn writtenTexts(found: Texts, buffer: []const u8, out: []u8) []const u8 {
    var n: usize = 0;
    const put = struct {
        fn f(into: []u8, at: *usize, bytes: []const u8) void {
            @memcpy(into[at.*..][0..bytes.len], bytes);
            at.* += bytes.len;
        }
    }.f;
    inline for (field_names) |name| {
        if (found.get(buffer, @field(Field, name))) |said| {
            if (n != 0) put(out, &n, ";");
            put(out, &n, name ++ "=");
            for (said) |c| {
                put(out, &n, &.{ "0123456789abcdef"[c >> 4], "0123456789abcdef"[c & 15] });
            }
        }
    }
    const numbers = [_]struct { []const u8, ?u64 }{
        .{ "#tempo=", if (found.tempo) |v| v else null },
        .{ "#rating=", if (found.rating) |v| v else null },
        .{ "#plays=", if (found.plays) |v| v else null },
        .{ "#serato_plays=", if (found.serato_plays) |v| v else null },
    };
    for (numbers) |number| {
        if (number[1]) |value| {
            if (n != 0) put(out, &n, ";");
            put(out, &n, number[0]);
            n += (std.fmt.bufPrint(out[n..], "{d}", .{value}) catch unreachable).len;
        }
    }
    inline for (.{ .{ "cut:", found.cut }, .{ "bad:", found.bad } }) |set| {
        inline for (field_names) |name| {
            if (set[1].contains(@field(Field, name))) {
                if (n != 0) put(out, &n, ";");
                put(out, &n, set[0] ++ name);
            }
        }
    }
    if (found.broken) put(out, &n, if (n == 0) "broken" else ";broken");
    return if (n == 0) "none" else out[0..n];
}

test "the text vectors: each file's fields, cut and bad, as testdata/tag_text.txt says" {
    const vectors = @embedFile("testdata/tag_text.txt");
    var lines = std.mem.tokenizeScalar(u8, vectors, '\n');
    var count: usize = 0;
    const store = struct {
        var file: [8192]u8 = undefined;
        var buffer: [8192]u8 = undefined;
        var said: [20_000]u8 = undefined;
    };
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        const name = fields.next().?;
        const room = try std.fmt.parseInt(usize, fields.next().?, 10);
        const bytes = try std.fmt.hexToBytes(&store.file, fields.next().?);
        const expected = fields.next().?;
        const found = try texts(Bytes{ .bytes = bytes }, bytes.len, store.buffer[0..room]);
        try testing.expect(found.used <= room);
        const said = writtenTexts(found, &store.buffer, &store.said);
        testing.expectEqualStrings(expected, said) catch |e| {
            std.debug.print("vector {s}\n", .{name});
            return e;
        };
        // a deck's read of the tempo is the row's
        const alone = tempo(Bytes{ .bytes = bytes }) catch |e| switch (e) {
            error.Malformed => null,
            error.ReadFailed => return e,
        };
        try testing.expectEqual(found.tempo, alone);
        count += 1;
    }
    try testing.expectEqual(@as(usize, 131), count);
}

test "a year is the first four digits of the year's text" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(testing.allocator);
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try build.frame(&frames, "TYER", "\x002019-05-01");
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(testing.allocator);
    try build.tag(&tag, frames.items);
    try build.wav(&out, tag.items);
    var buffer: [32]u8 = undefined;
    const found = try texts(Bytes{ .bytes = out.items }, out.items.len, &buffer);
    try testing.expectEqualStrings("2019-05-01", found.get(&buffer, .year).?);
    try testing.expectEqual(@as(?u16, 2019), found.year(&buffer));
    try testing.expectEqual(@as(?[]const u8, null), found.get(&buffer, .title));
    // cut short of four digits, or not digits, is no year
    var small: [3]u8 = undefined;
    const cut = try texts(Bytes{ .bytes = out.items }, out.items.len, &small);
    try testing.expect(cut.cut.contains(.year));
    try testing.expectEqual(@as(?u16, null), cut.year(&small));
}

test "a frame says whether its body lies as its own bytes" {
    const body: Span = .{ .offset = 0, .len = 0 };
    try testing.expect((Frame{ .id = "TIT2".*, .body = body }).plain(3));
    try testing.expect(!(Frame{ .id = "TIT2".*, .body = body, .flags = .{ 0, 0x80 } }).plain(3));
    try testing.expect(!(Frame{ .id = "TIT2".*, .body = body, .flags = .{ 0, 0x40 } }).plain(3));
    try testing.expect(!(Frame{ .id = "TIT2".*, .body = body, .flags = .{ 0, 0x20 } }).plain(3));
    // the first flag byte says what to do with the frame when the tag is altered, not how it is stored
    try testing.expect((Frame{ .id = "TIT2".*, .body = body, .flags = .{ 0xE0, 0 } }).plain(3));
    try testing.expect(!(Frame{ .id = "TIT2".*, .body = body, .unsynchronised = true }).plain(3));
    for ([_]u8{ 0x40, 0x08, 0x04, 0x02, 0x01 }) |flag| try testing.expect(!(Frame{ .id = "TIT2".*, .body = body, .flags = .{ 0, flag } }).plain(4));
    try testing.expect((Frame{ .id = "TIT2".*, .body = body, .flags = .{ 0x70, 0 } }).plain(4));
    try testing.expect((Frame{ .id = "TT2 ".*, .body = body }).plain(2));
}
