//! An MP3 file's header (MPEG Layer III): its length and its delay, from the encoder's tag or
//! its frames counted.
//! docs/spec/audio.md.
//!
//! An MP3 is frames, perhaps after an ID3v2 tag. A frame's header says its version, its
//! rate, its bit rate and how many samples it holds (1,152 in MPEG-1, 576 in MPEG-2 and
//! 2.5). Most encoders' first frame carries no audio: its Xing or Info tag says how many
//! frames follow, and what the encoder writes after it how many samples it put before the
//! audio and after it. So the track's length is exact, and its first decoded samples, the
//! encoder's delay and the decoder's own (`constants.audio.mp3_decoder_delay`), are passed
//! over. Where no tag says how many, the frames are counted by their headers (`Counting`),
//! which reads the file to its end and decodes none of it.
const std = @import("std");
const constants = @import("../constants.zig");
const tags = @import("../tags.zig");

pub const Error = error{
    /// Not frames of MPEG Layer III, after an ID3v2 tag or none.
    NotMp3,
    /// No audio in it.
    Empty,
    /// The source did not supply bytes the walk wanted.
    ReadFailed,
};

/// The most samples a frame holds, each channel: MPEG-1's, the format's own.
pub const max_frame_samples = 1152;

/// An MP3's facts, from its header. A value.
pub const Info = struct {
    /// Where the first frame of audio begins: after the encoder's tag's, where there is one.
    /// The audio key's region begins here, as retagging writes that frame anew.
    audio_offset: u64,
    /// The track's samples, each channel: what was encoded, no more.
    frames: u64,
    rate: u32,
    /// Decoded samples to pass over at the start: the encoder's delay and the decoder's.
    skip: u32,

    /// Its frames from the one at `at` on.
    pub fn walk(info: Info, at: u64) Walk {
        return .{ .rate = info.rate, .at = at };
    }
};

/// A frame's header: its version's samples a frame, its rate, its length in bytes, and the
/// side information's length (where a Xing tag begins), and its channels. A value.
pub const FrameHeader = struct {
    samples: u32,
    rate: u32,
    bytes: u32,
    side: u32,
    channels: u8,

    /// The frames of this one's stream from `at` on.
    fn walk(self: FrameHeader, at: u64) Walk {
        return .{ .rate = self.rate, .at = at };
    }
};

/// The header of the frame whose first four bytes are `b`; null when they are not a
/// Layer III frame's. A decoder that is given whole frames reads their lengths here.
pub fn frameHeader(b: *const [4]u8) ?FrameHeader {
    if (b[0] != 0xFF or b[1] & 0xE0 != 0xE0) return null;
    const version: u2 = @intCast(b[1] >> 3 & 3);
    const layer: u2 = @intCast(b[1] >> 1 & 3);
    // Layer III only, and not the reserved version
    if (layer != 1 or version == 1) return null;
    const mpeg1 = version == 3;
    const bitrate_index = b[2] >> 4;
    const rate_index = b[2] >> 2 & 3;
    if (bitrate_index == 0 or bitrate_index == 15 or rate_index == 3) return null;
    const kbps: u32 = if (mpeg1)
        ([_]u16{ 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320 })[bitrate_index]
    else
        ([_]u16{ 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160 })[bitrate_index];
    const rate: u32 = switch (version) {
        3 => ([_]u32{ 44_100, 48_000, 32_000 })[rate_index],
        2 => ([_]u32{ 22_050, 24_000, 16_000 })[rate_index],
        else => ([_]u32{ 11_025, 12_000, 8_000 })[rate_index],
    };
    const padding: u32 = b[2] >> 1 & 1;
    const mono = b[3] >> 6 == 3;
    return .{
        .samples = if (mpeg1) max_frame_samples else 576,
        .rate = rate,
        .bytes = (if (mpeg1) @as(u32, 144_000) else 72_000) * kbps / rate + padding,
        .side = if (mpeg1) (if (mono) @as(u32, 17) else 32) else (if (mono) @as(u32, 9) else 17),
        .channels = if (mono) 1 else 2,
    };
}

/// What an MP3's start says: all of its header, or all but its length.
pub const Start = union(enum) {
    said: Info,
    /// No tag says how many frames it has: they are to be counted.
    count: Counting,
};

/// Read the start of a file through `source` (`readAt(offset, buffer) error{ReadFailed}!usize`).
pub fn start(source: anytype) Error!Start {
    var tag: [10]u8 = undefined;
    if (try source.readAt(0, &tag) != tag.len) return error.NotMp3;
    const tagged = std.mem.eql(u8, tag[0..3], "ID3");
    var at: u64 = if (tagged) tags.pastTag(&tag) orelse return error.NotMp3 else 0;
    for (1..constants.audio.mp3_front_tags + 1) |passed| {
        if (try headerAt(source, at)) |header| if (try startAt(source, at, header)) |found| return found;
        if (!tagged) return error.NotMp3;
        // a program that did not see the tag there was put its own before it
        if (passed == constants.audio.mp3_front_tags) break;
        if (try source.readAt(at, &tag) != tag.len) break;
        at += tags.pastTag(&tag) orelse break;
    }
    // some taggers leave zeros, or the end of a longer tag, behind theirs
    const end = at + constants.audio.mp3_looked_over;
    const header = try look(source, &at, end, null) orelse return error.NotMp3;
    return try startAt(source, at, header) orelse error.NotMp3;
}

/// The header of the frame at `at`, or null when none is there.
fn headerAt(source: anytype, at: u64) error{ReadFailed}!?FrameHeader {
    var b: [4]u8 = undefined;
    return if (try source.readAt(at, &b) == b.len) frameHeader(&b) else null;
}

/// The first frame from `at` on, before `end`, that has another of its rate after it: of
/// `rate` where one is given. `at` moves to it, past what holds none, or as far as was looked:
/// asked again after a `ReadFailed`, it goes on from there. Null when there is none.
fn look(source: anytype, at: *u64, end: u64, rate: ?u32) error{ReadFailed}!?FrameHeader {
    var b: [256]u8 = undefined;
    while (at.* < end) {
        const got = try source.readAt(at.*, &b);
        if (got < 4) return null;
        const places: usize = @intCast(@min(got - 3, end - at.*));
        for (0..places) |i| {
            const header = frameHeader(b[i..][0..4]) orelse continue;
            if (rate) |r| if (header.rate != r) continue;
            const after = try headerAt(source, at.* + i + header.bytes) orelse continue;
            if (after.rate != header.rate) continue;
            at.* += i;
            return header;
        }
        at.* += places;
    }
    return null;
}

/// What a file whose first frame is at `offset` says; null when that frame has neither an
/// encoder's tag in it nor another frame after it, and so is none.
fn startAt(source: anytype, offset: u64, header: FrameHeader) Error!?Start {
    var count: Counting = .{ .first = header, .audio_offset = offset + header.bytes, .walk = header.walk(offset + header.bytes) };
    // the encoder's tag, after the frame's header and its side information
    var xing: [8 + 4 + 4 + 100 + 4 + 36]u8 = undefined;
    const got = try source.readAt(offset + 4 + header.side, &xing);
    if (got < 12 or !(std.mem.eql(u8, xing[0..4], "Xing") or std.mem.eql(u8, xing[0..4], "Info"))) {
        // the Fraunhofer encoder's tag is a frame of no audio too, always 32 bytes in. Its
        // count is not taken: whether it holds its own frame is the encoder's version's
        var vbri: [4]u8 = undefined;
        if (try source.readAt(offset + 4 + 32, &vbri) == vbri.len and std.mem.eql(u8, &vbri, "VBRI")) return .{ .count = count };
        // no tag: the first frame is audio. One frame's header alone is four bytes that many
        // a file could begin with: another follows it, or it is no frame
        const next = try headerAt(source, offset + header.bytes) orelse return null;
        if (next.rate != header.rate) return null;
        count.audio_offset = offset;
        count.walk.at = offset;
        return .{ .count = count };
    }
    const flags = std.mem.readInt(u32, xing[4..8], .big);
    // past the fields it has, the encoder's own tag: the delay and the padding in twelve bits
    // each, 21 bytes in
    var p: usize = 8;
    for ([_]struct { u32, usize }{ .{ 1, 4 }, .{ 2, 4 }, .{ 4, 100 }, .{ 8, 4 } }) |field| {
        if (flags & field[0] != 0) p += field[1];
    }
    if (got >= p + 24 and isEncoder(xing[p..][0..4])) {
        const d = xing[p + 21 ..][0..3];
        count.padded = .{ .delay = @as(u32, d[0]) << 4 | d[1] >> 4, .padding = @as(u32, d[1] & 0x0F) << 8 | d[2] };
    }
    if (flags & 1 == 0) return .{ .count = count };
    const frames = std.mem.readInt(u32, xing[8..12], .big);
    return .{ .said = try infoOf(header, count.audio_offset, frames, count.padded orelse .{}) };
}

/// The encoders that write their delay and padding where LAME does: LAME, and FFmpeg's two
/// libraries.
fn isEncoder(name: *const [4]u8) bool {
    for ([_]*const [4]u8{ "LAME", "Lavf", "Lavc" }) |known| if (std.mem.eql(u8, name, known)) return true;
    return false;
}

/// Samples the encoder put before the audio and after it.
const Padded = struct { delay: u32 = 0, padding: u32 = 0 };

fn infoOf(first: FrameHeader, audio_offset: u64, frames: u64, padded: Padded) error{Empty}!Info {
    const total = frames * first.samples;
    const around = padded.delay + padded.padding;
    if (total <= around) return error.Empty;
    return .{ .audio_offset = audio_offset, .frames = total - around, .rate = first.rate, .skip = padded.delay + constants.audio.mp3_decoder_delay };
}

/// An MP3's frames one after another, found by their headers: what counts a file's and what
/// decodes them, so a track is as long as its decoding. A frame is of the first one's rate, and
/// so of its version, as no two share one; of any bit rate; and the whole of it is in the
/// file. Bytes that are none, a damaged stretch or a tag at the end, are passed over to the
/// next frame that has another after it. A value: a file that is still arriving is walked as it
/// does, and what lies before `at` is not read again.
pub const Walk = struct {
    /// The stream's rate.
    rate: u32,
    /// Where the next frame is, or is looked for.
    at: u64,
    here: union(enum) {
        /// A frame is to begin at `at`.
        unread,
        /// One does, of this many bytes.
        bytes: u32,
        /// None does: one is looked for.
        none,
    } = .unread,
    /// Bytes that are no frame were passed over since the last frame.
    parted: bool = false,

    /// A frame in the file. `parted`: it does not follow on from the frame before, so nothing
    /// that frame left is its own.
    pub const Place = struct { at: u64, bytes: u32, parted: bool = false };

    /// The next frame, or null when the file has no more. `ReadFailed` when the source did not
    /// supply bytes wanted, a frame's and the four after it: asked again when it has more, it
    /// goes on from there.
    pub fn next(self: *Walk, source: anytype) error{ReadFailed}!?Place {
        while (true) switch (self.here) {
            .unread => {
                var b: [4]u8 = undefined;
                if (try source.readAt(self.at, &b) != b.len) return null;
                self.here = self.of(&b);
            },
            .none => {
                const header = try look(source, &self.at, std.math.maxInt(u64), self.rate) orelse return null;
                self.here = .{ .bytes = header.bytes };
                self.parted = true;
            },
            .bytes => |bytes| {
                // the frame's last byte, and the header after it
                var b: [5]u8 = undefined;
                const got = try source.readAt(self.at + bytes - 1, &b);
                if (got == 0) {
                    // it ends past the file: cut short, or its length is not its own
                    self.at += 1;
                    self.here = .none;
                    continue;
                }
                const place: Place = .{ .at = self.at, .bytes = bytes, .parted = self.parted };
                self.at += bytes;
                self.here = if (got == b.len) self.of(b[1..5]) else .none;
                self.parted = false;
                return place;
            },
        };
    }

    fn of(self: *const Walk, b: *const [4]u8) @FieldType(Walk, "here") {
        const header = frameHeader(b) orelse return .none;
        return if (header.rate == self.rate) .{ .bytes = header.bytes } else .none;
    }
};

/// An MP3's frames being counted, none of them decoded. A value.
pub const Counting = struct {
    first: FrameHeader,
    audio_offset: u64,
    padded: ?Padded = null,
    walk: Walk,
    frames: u64 = 0,

    /// Count on to the file's end, and the whole of its header. `ReadFailed` as `Walk.next`:
    /// called again when the source has more, it goes on from there.
    pub fn run(self: *Counting, source: anytype) error{ ReadFailed, Empty }!Info {
        while (try self.walk.next(source)) |_| self.frames += 1;
        // with no word of the padding the last samples the decoder is given are the track's,
        // and it gives them its own delay late
        return infoOf(self.first, self.audio_offset, self.frames, self.padded orelse .{ .padding = constants.audio.mp3_decoder_delay });
    }
};

/// Where a file's audio ends, its first frame of audio being at `first`: the file's end less the tags
/// there. An ID3v1 tag, an APE tag and an ID3v2 tag with a footer are each taken off once, in
/// that order, where one lies at the end the one before left. A length that would leave no
/// audio is no tag's. At most three short reads.
pub fn endOf(source: anytype, first: u64, file_bytes: u64) error{ReadFailed}!u64 {
    var end = file_bytes;
    for ([_]Tail{ .id3v1, .ape, .id3v2 }) |tail| {
        var b: [32]u8 = undefined;
        const mark = b[0..tail.markBytes()];
        if (end -| first < mark.len) continue;
        // an ID3v1 tag's mark is its first bytes, the others' their last
        const at = if (tail == .id3v1) end -| id3v1_bytes else end - mark.len;
        if (try source.readAt(at, mark) != mark.len) return error.ReadFailed;
        const bytes = tail.bytes(mark) orelse continue;
        if (bytes < end - first) end -= bytes;
    }
    return end;
}

const id3v1_bytes = 128;

/// A tag at a file's end.
const Tail = enum {
    id3v1,
    ape,
    id3v2,

    /// How many of its bytes say that it is there and how long it is.
    fn markBytes(tail: Tail) usize {
        return switch (tail) {
            .id3v1 => 3,
            .ape => 32,
            .id3v2 => 10,
        };
    }

    /// The whole tag's length, or null when `b` is not its mark.
    fn bytes(tail: Tail, b: []const u8) ?u64 {
        switch (tail) {
            .id3v1 => return if (std.mem.eql(u8, b, "TAG")) id3v1_bytes else null,
            .ape => {
                if (!std.mem.eql(u8, b[0..8], "APETAGEX")) return null;
                // the items and this footer; a flag says that a header stands before them
                const size = std.mem.readInt(u32, b[12..16], .little);
                if (size < b.len) return null;
                const headed = std.mem.readInt(u32, b[20..24], .little) >> 31 == 1;
                return @as(u64, size) + (if (headed) b.len else 0);
            },
            .id3v2 => {
                if (!std.mem.eql(u8, b[0..3], "3DI")) return null;
                // what lies between its head and this footer, ten bytes each
                return 10 + @as(u64, tags.syncsafe(b[6..10]) orelse return null) + 10;
            },
        }
    }
};

/// Read the whole header through `source` (`readAt(offset, buffer) error{ReadFailed}!usize`):
/// the reads of its start (docs/spec/audio.md, "Limits and budgets"), and for a file whose tag
/// does not say its length, one a frame to its end.
pub fn parse(source: anytype) Error!Info {
    switch (try start(source)) {
        .said => |info| return info,
        .count => |found| {
            var counting = found;
            return counting.run(source);
        },
    }
}

test "a frame's header: each version's samples, rate and length; a reserved or other layer is none" {
    // MPEG-1, 128 kbit/s, 44,100 Hz, stereo: 417 bytes, 32 of side information
    const one = frameHeader(&.{ 0xFF, 0xFB, 0x90, 0x00 }).?;
    try std.testing.expectEqual(FrameHeader{ .samples = 1152, .rate = 44_100, .bytes = 417, .side = 32, .channels = 2 }, one);
    // joint stereo and two channels of their own are two channels as well
    for ([_]u8{ 0x40, 0x80 }) |mode| try std.testing.expectEqual(one, frameHeader(&.{ 0xFF, 0xFB, 0x90, mode }).?);
    // MPEG-2, 64 kbit/s, 22,050 Hz, mono, padded: 208 bytes and the padding's one
    const two = frameHeader(&.{ 0xFF, 0xF3, 0x82, 0xC0 }).?;
    try std.testing.expectEqual(FrameHeader{ .samples = 576, .rate = 22_050, .bytes = 208 + 1, .side = 9, .channels = 1 }, two);
    try std.testing.expectEqual(@as(?FrameHeader, null), frameHeader(&.{ 0xFF, 0xEB, 0x90, 0x00 }));
    try std.testing.expectEqual(@as(?FrameHeader, null), frameHeader(&.{ 0xFF, 0xFD, 0x90, 0x00 }));
    try std.testing.expectEqual(@as(?FrameHeader, null), frameHeader(&.{ 0xFF, 0xFB, 0xF0, 0x00 }));
}

const testing = std.testing;
const Bytes = tags.Bytes;

/// Frames of MPEG-1 at 44,100 Hz, stereo, all zero but their headers, by their bit rates'
/// places: 9 is 128 kbit/s, 417 bytes; 5 is 64, 208; 14 is 320, 1,044.
fn framesOf(list: *std.ArrayList(u8), rates: []const u8) !void {
    for (rates) |rate| {
        const b: [4]u8 = .{ 0xFF, 0xFB, rate << 4, 0 };
        try list.appendSlice(testing.allocator, &b);
        try list.appendNTimes(testing.allocator, 0, frameHeader(&b).?.bytes - 4);
    }
}

/// What a file of `n` frames that no tag counts is.
fn counted(audio_offset: u64, n: u64) Info {
    return .{ .audio_offset = audio_offset, .frames = n * 1152 - 529, .rate = 44_100, .skip = 529 };
}

test "an MP3 with no tag is counted by its frames, whatever their bit rates, what lies between and after them passed over" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try framesOf(&file, &.{ 9, 5, 14, 9 });
    try testing.expectEqual(counted(0, 4), try parse(Bytes{ .bytes = file.items }));
    // a tag at its end, and one before its start
    try file.appendSlice(testing.allocator, "TAG" ++ @as([125]u8, @splat('x')));
    try testing.expectEqual(counted(0, 4), try parse(Bytes{ .bytes = file.items }));
    try file.insertSlice(testing.allocator, 0, "ID3\x04\x00\x00\x00\x00\x00\x05hello");
    try testing.expectEqual(counted(15, 4), try parse(Bytes{ .bytes = file.items }));
    // a damaged stretch longer than one look, a lone frame's header in it, then more frames
    file.clearRetainingCapacity();
    try framesOf(&file, &.{ 9, 9 });
    try file.appendNTimes(testing.allocator, 0x55, 300);
    try file.appendSlice(testing.allocator, &.{ 0xFF, 0xFB, 0x90, 0 });
    try file.appendNTimes(testing.allocator, 0x55, 700);
    try framesOf(&file, &.{ 5, 9, 9 });
    try testing.expectEqual(counted(0, 5), try parse(Bytes{ .bytes = file.items }));
    // one whose header lies across the end of a look
    for (250..260) |gap| {
        file.clearRetainingCapacity();
        try framesOf(&file, &.{ 9, 9 });
        try file.appendNTimes(testing.allocator, 0x55, gap);
        try framesOf(&file, &.{ 5, 9, 9 });
        try testing.expectEqual(counted(0, 5), try parse(Bytes{ .bytes = file.items }));
        var walk = counted(0, 5).walk(417);
        try testing.expectEqual(Walk.Place{ .at = 417, .bytes = 417 }, (try walk.next(Bytes{ .bytes = file.items })).?);
        try testing.expectEqual(Walk.Place{ .at = 2 * 417 + gap, .bytes = 208, .parted = true }, (try walk.next(Bytes{ .bytes = file.items })).?);
    }
    // a header that gives its frame more than the file has left costs itself, not the rest
    file.clearRetainingCapacity();
    try framesOf(&file, &.{ 9, 9, 9, 5, 5, 5 });
    file.items[2 * 417 + 2] = 14 << 4;
    try testing.expectEqual(counted(0, 5), try parse(Bytes{ .bytes = file.items }));
    // and so does one in a damaged stretch whose next would be past the end
    file.clearRetainingCapacity();
    try framesOf(&file, &.{ 9, 9 });
    try file.appendSlice(testing.allocator, "\x55\x55\xFF\xFB\xE0\x00\x55");
    try framesOf(&file, &.{ 5, 5, 5 });
    try testing.expectEqual(counted(0, 5), try parse(Bytes{ .bytes = file.items }));
    // the last frame cut short is not one
    try testing.expectEqual(counted(0, 4), try parse(Bytes{ .bytes = file.items[0 .. file.items.len - 1] }));
    // two frames of another rate in a damaged stretch are not this stream's
    file.clearRetainingCapacity();
    try framesOf(&file, &.{ 9, 9 });
    try file.appendSlice(testing.allocator, "\x55\x55");
    for (0..2) |_| {
        try file.appendSlice(testing.allocator, &.{ 0xFF, 0xFB, 0x94, 0 });
        try file.appendNTimes(testing.allocator, 0, 384 - 4);
    }
    try framesOf(&file, &.{ 5, 5 });
    try testing.expectEqual(counted(0, 4), try parse(Bytes{ .bytes = file.items }));
}

test "a first frame with no other after it, or one of another rate, is no MP3" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try framesOf(&file, &.{9});
    try testing.expectError(error.NotMp3, parse(Bytes{ .bytes = file.items }));
    try file.appendSlice(testing.allocator, &.{ 0xFF, 0xFB, 0x94, 0 });
    try testing.expectError(error.NotMp3, parse(Bytes{ .bytes = file.items }));
    // frames further on are looked for behind an ID3v2 tag alone
    try framesOf(&file, &.{ 9, 9, 9 });
    try testing.expectError(error.NotMp3, parse(Bytes{ .bytes = file.items }));
}

test "tags one behind the other at the start are passed over, so many and no more" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    // each longer than what is looked over for a first frame behind the last
    const body = constants.audio.mp3_looked_over;
    const tag = "ID3\x04\x00\x00" ++ [_]u8{ 0, body >> 14, body >> 7 & 0x7F, body & 0x7F };
    for (0..constants.audio.mp3_front_tags) |_| {
        try file.appendSlice(testing.allocator, tag);
        try file.appendNTimes(testing.allocator, 0x55, body);
    }
    const at = file.items.len;
    try framesOf(&file, &.{ 9, 9 });
    try testing.expectEqual(counted(at, 2), try parse(Bytes{ .bytes = file.items }));
    var more: std.ArrayList(u8) = .empty;
    defer more.deinit(testing.allocator);
    try more.appendSlice(testing.allocator, file.items[0 .. tag.len + body]);
    try more.appendSlice(testing.allocator, file.items);
    try testing.expectError(error.NotMp3, parse(Bytes{ .bytes = more.items }));
}

test "a tag that does not count its frames is a frame of no audio: the Fraunhofer encoder's, and a Xing tag with no frames, its delay and padding still taken" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try framesOf(&file, &.{ 9, 9, 9 });
    @memcpy(file.items[36..40], "VBRI");
    try testing.expectEqual(counted(417, 2), try parse(Bytes{ .bytes = file.items }));
    @memcpy(file.items[36..44], "Xing\x00\x00\x00\x00");
    try testing.expectEqual(counted(417, 2), try parse(Bytes{ .bytes = file.items }));
    // a delay of 0x240 and a padding of 0x3E8
    @memcpy(file.items[44..][0..24], "Lavf58.76.100" ++ @as([8]u8, @splat(0)) ++ "\x24\x03\xE8");
    try testing.expectEqual(Info{ .audio_offset = 417, .frames = 2 * 1152 - 0x240 - 0x3E8, .rate = 44_100, .skip = 0x240 + 529 }, try parse(Bytes{ .bytes = file.items }));
    // the tag's frame and no other
    try testing.expectError(error.Empty, parse(Bytes{ .bytes = file.items[0..417] }));
}

/// A file of an ID3v2 tag, then `between`, then three frames.
fn behind(file: *std.ArrayList(u8), between: []const u8) !void {
    file.clearRetainingCapacity();
    try file.appendSlice(testing.allocator, "ID3\x04\x00\x00\x00\x00\x00\x05hello");
    try file.appendSlice(testing.allocator, between);
    try framesOf(file, &.{ 9, 5, 9 });
}

test "behind a tag the first frame is the first with another of its rate after it, whatever a tagger left before it, or one with an encoder's tag right at the tag's end" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    const zeros: [300]u8 = @splat(0);
    const junk: [700]u8 = @splat(0x55);
    // a header across the end of a look, at each of its bytes
    for (250..260) |n| {
        try behind(&file, zeros[0..n]);
        try testing.expectEqual(counted(15 + n, 3), try parse(Bytes{ .bytes = file.items }));
    }
    for ([_][]const u8{
        // four bytes that are a header, with no frame after them: at the tag's end and a byte on
        "\xFF\xFB\x90\x00" ++ junk,
        "\x00\xFF\xFB\x90\x00" ++ junk,
        // the frame after them of another rate, 48,000 Hz
        "\x00\xFF\xFB\x90\x00" ++ junk[0..413] ++ "\xFF\xFB\x94\x00" ++ junk,
        // one that says more than the file has left
        "\x00\xFF\xFB\xE0\x00",
    }) |between| {
        try behind(&file, between);
        try testing.expectEqual(counted(15 + between.len, 3), try parse(Bytes{ .bytes = file.items }));
    }
    // an encoder's tag in a frame alone, right behind the tag
    file.clearRetainingCapacity();
    try file.appendSlice(testing.allocator, "ID3\x04\x00\x00\x00\x00\x00\x05hello");
    try framesOf(&file, &.{9});
    @memcpy(file.items[15 + 36 ..][0..12], "Xing\x00\x00\x00\x01\x00\x00\x00\x14");
    try testing.expectEqual(@as(u64, 20 * 1152), (try parse(Bytes{ .bytes = file.items })).frames);
}

test "a first frame is looked for so far behind a tag and no further" {
    const most = constants.audio.mp3_looked_over;
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    const zeros = try testing.allocator.alloc(u8, most);
    defer testing.allocator.free(zeros);
    @memset(zeros, 0);
    try behind(&file, zeros[1..]);
    try testing.expectEqual(counted(15 + most - 1, 3), try parse(Bytes{ .bytes = file.items }));
    try behind(&file, zeros);
    try testing.expectError(error.NotMp3, parse(Bytes{ .bytes = file.items }));
}

test "a start not yet arrived is asked for again, and never another than the whole file's" {
    const Window = @import("decoding.zig").Window;
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    const junk: [500]u8 = @splat(0x55);
    try behind(&file, "\x00\xFF\xFB\x90\x00" ++ junk);
    const whole = try start(Bytes{ .bytes = file.items });
    var said = false;
    for (0..file.items.len) |arrived| {
        const window: Window = .{ .bytes = file.items[0..arrived], .base = 0, .file_bytes = file.items.len, .read_end = false };
        const got = start(window) catch |e| {
            try testing.expectEqual(error.ReadFailed, e);
            try testing.expect(!said);
            continue;
        };
        said = true;
        try testing.expectEqual(whole, got);
    }
    try testing.expect(said);
}

test "the encoders that write a delay and a padding as LAME does are LAME and FFmpeg's" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try framesOf(&file, &.{9});
    @memcpy(file.items[36..48], "Info\x00\x00\x00\x01\x00\x00\x00\x14");
    file.items[48 + 21 ..][0..3].* = .{ 0x24, 0x03, 0xE8 };
    for ([_]struct { *const [4]u8, u32 }{ .{ "LAME", 0x240 }, .{ "Lavf", 0x240 }, .{ "Lavc", 0x240 }, .{ "Gogo", 0 } }) |case| {
        @memcpy(file.items[48..52], case[0]);
        const info = try parse(Bytes{ .bytes = file.items });
        try testing.expectEqual(case[1] + 529, info.skip);
        try testing.expectEqual(20 * 1152 - @as(u64, if (case[1] == 0) 0 else 0x240 + 0x3E8), info.frames);
    }
}

test "a file counted as it arrives, what was counted let go, is counted as if it had all been there" {
    const Window = @import("decoding.zig").Window;
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try framesOf(&file, &.{ 9, 5, 14 });
    try file.appendNTimes(testing.allocator, 0x55, 300);
    try framesOf(&file, &.{ 9, 9, 14 });
    const whole = try parse(Bytes{ .bytes = file.items });
    try testing.expectEqual(counted(0, 6), whole);
    var counting = (try start(Bytes{ .bytes = file.items })).count;
    for (0..file.items.len) |arrived| {
        const base: usize = @intCast(@min(counting.walk.at, arrived));
        const window: Window = .{ .bytes = file.items[base..arrived], .base = base, .file_bytes = file.items.len, .read_end = false };
        try testing.expectError(error.ReadFailed, counting.run(window));
    }
    const base: usize = @intCast(counting.walk.at);
    try testing.expectEqual(whole, try counting.run(Window{ .bytes = file.items[base..], .base = base, .file_bytes = file.items.len, .read_end = true }));
}
