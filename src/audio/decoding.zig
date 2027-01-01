//! A file's frames for a run of them, from the bytes of it that have arrived: unpacked
//! where its samples lie as they are (WAV, AIFF), decoded in order where they do not (FLAC,
//! MP3). The one path from a file's bytes to the frames `audio.convert` makes a chunk of:
//! a deck's loader's, a page at a time as a file arrives, and a desktop's converter's, a
//! file front to back. It reads no file: it is handed a window of the file's bytes, and
//! says when it wants more of them. It reads no clock: a caller with a deadline hands in
//! how many frames a call may decode. docs/spec/decoders.md.
const std = @import("std");
const constants = @import("../constants.zig");
const header_file = @import("header.zig");
const pcm = @import("pcm.zig");
const flac = @import("flac.zig");
const mp3_header = @import("mp3.zig");
const sample = @import("sample.zig");
const Frames = @import("convert.zig").Frames;
const Header = header_file.Header;

/// What has arrived of a file: its bytes from `base`, and whether more will come.
pub const Window = struct {
    bytes: []const u8,
    /// The file's offset `bytes` starts at: what is before it has been let go.
    base: u64 = 0,
    file_bytes: u64,
    /// No more of the file will arrive: all of it has, or its drive left, or its reads
    /// failed to the end of their tries.
    read_end: bool,

    /// The file's next byte to arrive.
    pub fn arrived(self: Window) u64 {
        return self.base + self.bytes.len;
    }

    /// The file's bytes from `offset`, as the header's parser and the picture's finder read
    /// them: a read past what has arrived fails, to be tried again when more has, until no
    /// more will; a read before the window fails.
    pub fn readAt(self: Window, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        if (offset >= self.file_bytes) return 0;
        const want: usize = @intCast(@min(buffer.len, self.file_bytes - offset));
        if (offset < self.base) return error.ReadFailed;
        const at: usize = @intCast(offset - self.base);
        if (at + want > self.bytes.len) {
            if (!self.read_end) return error.ReadFailed;
            if (at >= self.bytes.len) return 0;
            const have = self.bytes.len - at;
            @memcpy(buffer[0..have], self.bytes[at..][0..have]);
            return have;
        }
        @memcpy(buffer[0..want], self.bytes[at..][0..want]);
        return want;
    }
};

/// Whether a page's source frames could be had: had; not until more of the file arrives;
/// not within the frames this call may decode, to go on with at the next; or never, the file's bytes
/// ending before them or a frame not decoding (said in `failed`).
pub const Supply = union(enum) { ready: []const [2]i32, wait, later, lost };

/// Where a compressed file's frames can be had again without the frames before: a frame's
/// first byte, and the first frame of the track it gives. Each fits 32 bits: a file read so
/// far, and an hour at the highest rate, are under 2^32.
pub const Point = struct { byte: u32, frame: u32 };

/// Frames of the track an MP3's decoding is begun before the frame a page needs: eight of
/// the largest frames. A frame's data begins at most 511 bytes back (minimp3's bit
/// reservoir), six of the smallest frames (96 bytes, 32 kbit/s at 48 kHz); two more and the
/// overlap and the synthesis's history are the frames' own again, so what the decoder gives
/// from there is what it gives from the start.
const mp3_preroll = 8 * mp3_header.max_frame_samples;

/// The frames last decoded, kept to note a resume point from: enough to reach back past the
/// preroll and a page's frames at the smallest frames, MPEG-2's of 576.
const recent_most = 64;

/// Why a compressed file's decoding stopped short of its end, and at which byte.
pub const Failed = struct {
    at: u64,
    why: enum { bad_frame, bad_checksum, mismatch, out_of_place, too_many },
};

/// One file's decoding: where its next frame begins, the frames decoded and still held, and
/// the memory they are held in; used for one file at a time. `source_most` is the most of a
/// file's frames one run asks for, a program's number. `Mp3` is the MP3 decoder,
/// `zlktr_mp3.Decoder`, which a program takes beside this library since it links C: its
/// `init()`, its `frame(bytes)` and the samples it leaves in `pcm`.
pub fn Decoding(comptime source_most: u32, comptime Mp3: type) type {
    return struct {
        const Self = @This();

        /// A compressed file's decoded frames held at once: what a run needs and one frame
        /// more, so the frames a run needs are there with what the last frame decoded held
        /// past them.
        const decoded_most = source_most + constants.audio.flac_max_block;

        /// A compressed file's byte its next frame begins at, and the frames decoded and still
        /// held, `decoded_count` of them from the file's frame `decoded_from`.
        cursor: u64 = 0,
        /// An MP3's frames, from the cursor.
        walk: mp3_header.Walk = undefined,
        decoded_from: u64 = 0,
        decoded_count: usize = 0,
        /// Every frame of it has been decoded.
        decoded_end: bool = false,
        /// An MP3's decoded samples still to pass over at its start: the encoder's delay and
        /// the decoder's.
        skip: u32 = 0,
        /// Samples decoded beyond full scale and held to it.
        clipped: u32 = 0,
        /// Frames of a compressed file decoded since `begin`; it wraps. A try that came to no
        /// frame (more of the file wanted, its end, a frame that does not decode) is not
        /// counted. A caller that times a call knows by it whether the call decoded.
        frames_decoded: u32 = 0,
        /// Why decoding stopped short, when it did.
        failed: ?Failed = null,
        /// Where the last frames decoded began, oldest first from `recent_from`, as a ring.
        recent: [recent_most]Point = undefined,
        recent_from: u8 = 0,
        recent_count: u8 = 0,
        /// The resume point of the page whose first frame needed is `noted_for`: noted when its
        /// frames are first asked for. Null for one had from the file's start.
        noted: ?Point = null,
        noted_for: ?u64 = null,
        /// A page's frames unpacked from the window; a compressed file's decoded frames at
        /// 24-bit scale, and the block one frame is decoded into. A page's frames stay where
        /// they are until the next page's are asked for.
        staging: [source_most][2]i32 = undefined,
        decoded: [decoded_most][2]i32 = undefined,
        block: flac.Samples = undefined,
        mp3: Mp3 = .{},

        /// A file whose header is `header` is to be decoded from its start. Sets all that a
        /// decoding reads, so the memory may hold anything before.
        pub fn begin(self: *Self, header: Header) void {
            self.cursor = switch (header) {
                .flac, .mp3 => header.audioOffset(),
                .pcm => 0,
            };
            self.skip = switch (header) {
                .mp3 => |m| m.skip,
                .flac, .pcm => 0,
            };
            if (header == .mp3) {
                self.walk = header.mp3.walk(self.cursor);
                self.mp3.init();
            }
            self.decoded_from = 0;
            self.decoded_count = 0;
            self.decoded_end = false;
            self.clipped = 0;
            self.frames_decoded = 0;
            self.failed = null;
            self.recent_from = 0;
            self.recent_count = 0;
            self.noted = null;
            self.noted_for = null;
        }

        /// The file whose header is `header` is to be decoded again from a page's resume point,
        /// `noted` when the page was first made: from the point's frame, or from the start when
        /// there is none. The window is then to be read from `keepFrom`.
        pub fn resumeAt(self: *Self, header: Header, point: ?Point) void {
            self.begin(header);
            const at = point orelse return;
            switch (header) {
                .pcm => {},
                .flac, .mp3 => {
                    self.cursor = at.byte;
                    self.decoded_from = at.frame;
                    if (header == .mp3) self.walk = header.mp3.walk(at.byte);
                    // a point is noted only where the start's delay has been passed over
                    self.skip = 0;
                },
            }
        }

        /// The first byte of the file any page from `needs` on wants: the first frame's samples,
        /// or a compressed file's next frame to decode. What is before it may be let go.
        pub fn keepFrom(self: *const Self, header: Header, needs: Frames) u64 {
            return switch (header) {
                .pcm => |info| info.bytesOf(needs.first, 0).offset,
                .flac, .mp3 => self.cursor,
            };
        }

        /// A page's source frames, `needs`: unpacked from the window into `staging` for samples
        /// that lie as they are, decoded in order into `decoded` for a compressed file, a frame
        /// at a time, `most` of them at most in this call: with frames still wanted after
        /// that many, `later`, and the next call goes on. A caller with a deadline hands in 1
        /// and looks at its clock between calls; one with none, as many as there are. Never
        /// 0, which would decode nothing for ever. `needs` is of `source_most` frames at most.
        pub fn frames(self: *Self, header: Header, window: Window, needs: Frames, most: u32) Supply {
            std.debug.assert(most != 0 and needs.count <= source_most);
            switch (header) {
                .pcm => |info| {
                    const bytes = info.bytesOf(needs.first, needs.count);
                    const end = bytes.offset + bytes.len;
                    if (end > window.arrived()) {
                        if (!window.read_end) return .wait;
                        // nothing more arrives, and the file had more than this: the drive left,
                        // or its reads failed to the end
                        if (window.arrived() < window.file_bytes) return .lost;
                    }
                    // what the file ends short of its header's word is silence: of a page past
                    // its end, every frame, and nothing of the window is read for it
                    const have: usize = @intCast(@min(end, window.arrived()) -| bytes.offset);
                    const held: []const u8 = if (have == 0) &.{} else window.bytes[@intCast(bytes.offset - window.base)..][0..@intCast(@min(have, bytes.len))];
                    const out = self.staging[0..needs.count];
                    pcm.unpack(info, held, out);
                    return .{ .ready = out };
                },
                .flac, .mp3 => {
                    if (self.noted_for != needs.first) {
                        self.noted = self.pointFor(header, needs.first);
                        self.noted_for = needs.first;
                    }
                    return self.decode(header, window, needs, most);
                },
            }
        }

        /// The latest frame decoded from which the track's frame `first` can be had again: one
        /// that begins at or before it, an MP3's the preroll before it. Null for the file's start:
        /// `first` is within the preroll, or no frame kept reaches back far enough.
        fn pointFor(self: *const Self, header: Header, first: u64) ?Point {
            const preroll: u64 = if (header == .mp3) mp3_preroll else 0;
            if (first < preroll) return null;
            const target = first - preroll;
            var i = self.recent_count;
            while (i > 0) {
                i -= 1;
                const point = self.recent[(@as(usize, self.recent_from) + i) % recent_most];
                if (point.frame <= target) return point;
            }
            return null;
        }

        /// A frame decoded begins at `byte` and gives the track's frame `frame` first: kept,
        /// the oldest given up, when both fit a point.
        fn keep(self: *Self, byte: u64, frame: u64) void {
            if (byte > std.math.maxInt(u32) or frame > std.math.maxInt(u32)) return;
            const point: Point = .{ .byte = @intCast(byte), .frame = @intCast(frame) };
            if (self.recent_count < recent_most) {
                self.recent[(@as(usize, self.recent_from) + self.recent_count) % recent_most] = point;
                self.recent_count += 1;
            } else {
                self.recent[self.recent_from] = point;
                self.recent_from = @intCast((@as(usize, self.recent_from) + 1) % recent_most);
            }
        }

        /// The frames held before `first` let go: no page's from here.
        fn dropBefore(self: *Self, first: u64) void {
            if (first <= self.decoded_from) return;
            const drop: usize = @intCast(@min(first - self.decoded_from, self.decoded_count));
            std.mem.copyForwards([2]i32, self.decoded[0 .. self.decoded_count - drop], self.decoded[drop..self.decoded_count]);
            self.decoded_from += drop;
            self.decoded_count -= drop;
        }

        /// A compressed file's frames for a page: what is held of frames before them let go,
        /// its frames decoded from the window in order until they reach the page's last, and
        /// the page's frames where they are held. A frame not wholly arrived waits for more.
        fn decode(self: *Self, header: Header, window: Window, needs: Frames, most: u32) Supply {
            if (needs.count == 0) return .{ .ready = &.{} };
            self.dropBefore(needs.first);
            const end = @as(u64, needs.first) + needs.count;
            var left = most;
            while (self.decoded_from + self.decoded_count < end and !self.decoded_end) {
                if (left == 0) return .later;
                left -= 1;
                const one = self.decodeOne(header, window);
                // what a frame gave before this page's first is let go as it comes: the frames a
                // resume point is before the page are never all held at once
                self.dropBefore(needs.first);
                switch (one) {
                    .more => self.frames_decoded +%= 1,
                    .wait => return .wait,
                    .lost => return .lost,
                    // the file ends before its header's length: what it does not hold is silence
                    .end => self.decoded_end = true,
                }
            }
            // past the frames the file holds, once no more will come: silence, held as the rest
            if (self.decoded_from + self.decoded_count < end) {
                std.debug.assert(self.decoded_end);
                if (self.decoded_count == 0) self.decoded_from = needs.first;
                const short_by: usize = @intCast(end - (self.decoded_from + self.decoded_count));
                @memset(self.decoded[self.decoded_count..][0..short_by], .{ 0, 0 });
                self.decoded_count += short_by;
            }
            return .{ .ready = self.decoded[@intCast(needs.first - self.decoded_from)..][0..needs.count] };
        }

        /// The next frame of a compressed file decoded from the window, its samples added to
        /// those held, at 24-bit scale.
        fn decodeOne(self: *Self, header: Header, window: Window) One {
            // the audio's start not arrived yet: the bytes before it are read through
            if (self.cursor > window.arrived()) return short(window);
            std.debug.assert(window.base <= self.cursor);
            switch (header) {
                .pcm => unreachable,
                .flac => |info| {
                    const bytes = window.bytes[@intCast(self.cursor - window.base)..];
                    const frame = flac.decode(&info, bytes, &self.block) catch |e| switch (e) {
                        error.Truncated => return short(window),
                        error.BadFrame => return self.fail(.bad_frame),
                        error.BadChecksum => return self.fail(.bad_checksum),
                        error.Mismatch => return self.fail(.mismatch),
                    };
                    // frames come in order, each where the last ended: the first where the
                    // file's frames begin, or at the point decoding was resumed from
                    if (frame.first != self.decoded_from + self.decoded_count) return self.fail(.out_of_place);
                    if (self.decoded_count + frame.samples > self.decoded.len) return self.fail(.too_many);
                    self.keep(self.cursor, frame.first);
                    self.cursor += frame.bytes;
                    const scale: i32 = if (info.depth == .s16) 256 else 1;
                    for (self.decoded[self.decoded_count..][0..frame.samples], self.block[0][0..frame.samples], self.block[1][0..frame.samples]) |*f, on_left, on_right| {
                        f.* = .{ on_left * scale, on_right * scale };
                    }
                    self.decoded_count += frame.samples;
                    if (frame.first + frame.samples >= info.frames) self.decoded_end = true;
                    return .more;
                },
                .mp3 => |info| {
                    const found = self.walk.next(window) catch null;
                    // past the frame, or past bytes that hold none
                    self.cursor = self.walk.at;
                    const place = found orelse return short(window);
                    // the frame's data may begin in bytes the decoder holds of the frames before:
                    // across a damaged stretch those are not its own
                    if (place.parted) self.mp3.init();
                    const frame = self.mp3.frame(window.bytes[@intCast(place.at - window.base)..][0..place.bytes]);
                    // a frame wholly of the track begins here: a point to resume from
                    if (self.skip == 0) self.keep(place.at, self.decoded_from + self.decoded_count);
                    // the encoder's delay and the decoder's, at the start, are no part of the track
                    const skipped = @min(self.skip, frame.samples);
                    self.skip -= skipped;
                    const n = frame.samples - skipped;
                    if (self.decoded_count + n > self.decoded.len) return self.fail(.too_many);
                    for (self.decoded[self.decoded_count..][0..n], skipped..) |*f, i| {
                        // one channel is both
                        const first_channel = self.mp3.pcm[i * frame.channels];
                        const last_channel = self.mp3.pcm[i * frame.channels + frame.channels - 1];
                        f.* = .{ self.toSample(first_channel), self.toSample(last_channel) };
                    }
                    self.decoded_count += n;
                    if (self.decoded_from + self.decoded_count >= info.frames) self.decoded_end = true;
                    return .more;
                },
            }
        }

        fn fail(self: *Self, why: @FieldType(Failed, "why")) One {
            self.failed = .{ .at = self.cursor, .why = why };
            return .lost;
        }

        /// A decoded sample, between -1 and 1, at 24-bit scale: one beyond full scale, or not a
        /// number, is held and counted.
        fn toSample(self: *Self, x: f32) i32 {
            const w, const held = sample.wordOf(x * sample.full_scale);
            self.clipped +|= @intFromBool(held);
            return w;
        }
    };
}

/// What decoding one frame came to: its samples held, or more of the file wanted, or no
/// more to be had (its drive left, or a frame that does not decode), or the file's end.
const One = enum { more, wait, lost, end };

/// The window ends inside a frame: more of the file is wanted, or there is no more of it,
/// or the file ends there.
fn short(window: Window) One {
    if (!window.read_end) return .wait;
    if (window.arrived() < window.file_bytes) return .lost;
    return .end;
}

const testing = std.testing;

/// A decoder for the tests of files that are no MP3, never run. The decoding of an MP3 is tested
/// with the decoder, in `src/mp3.zig`.
pub const NoMp3 = struct {
    pcm: [2]f32 = undefined,
    pub fn init(_: *NoMp3) void {}
    pub fn frame(_: *NoMp3, _: []const u8) struct { samples: u32, channels: u32 } {
        unreachable;
    }
};

/// Too large for a stack.
var plain: Decoding(8, NoMp3) = .{};

/// A 16-bit file's facts: `frames` of them from byte 4 of the file.
fn sixteen(frames: u64) Header {
    return .{ .pcm = .{ .audio_offset = 4, .audio_bytes = frames * 4, .frames = frames, .rate = 44_100, .depth = .s16, .order = .little } };
}

/// A file of four bytes that are not audio and then six 16-bit frames, left 1 to 6 and
/// right their negatives.
const six = "head" ++ [_]u8{ 1, 0, 0xff, 0xff } ++ [_]u8{ 2, 0, 0xfe, 0xff } ++ [_]u8{ 3, 0, 0xfd, 0xff } ++ [_]u8{ 4, 0, 0xfc, 0xff } ++ [_]u8{ 5, 0, 0xfb, 0xff } ++ [_]u8{ 6, 0, 0xfa, 0xff };

test "samples that lie as they are: a run's frames are unpacked from the window at 24-bit scale, wherever the window begins" {
    const header = sixteen(6);
    plain.begin(header);
    const whole: Window = .{ .bytes = six, .file_bytes = six.len, .read_end = true };
    try testing.expectEqualSlices([2]i32, &.{ .{ 256, -256 }, .{ 512, -512 }, .{ 768, -768 } }, plain.frames(header, whole, .{ .first = 0, .count = 3 }, 1).ready);
    // what is before a run's first frame may be let go: the window from there gives the same
    const from = plain.keepFrom(header, .{ .first = 3, .count = 3 });
    try testing.expectEqual(@as(u64, 16), from);
    const rest: Window = .{ .bytes = six[16..], .base = 16, .file_bytes = six.len, .read_end = true };
    try testing.expectEqualSlices([2]i32, &.{ .{ 1024, -1024 }, .{ 1280, -1280 }, .{ 1536, -1536 } }, plain.frames(header, rest, .{ .first = 3, .count = 3 }, 1).ready);
    try testing.expectEqual(@as(u32, 0), plain.frames_decoded);
}

test "samples that lie as they are: frames not arrived wait; with no more to come they are lost, or silence where the file itself ends short" {
    const header = sixteen(6);
    plain.begin(header);
    const run: Frames = .{ .first = 2, .count = 4 };
    // four frames arrived of six, and more coming
    const coming: Window = .{ .bytes = six[0..20], .file_bytes = six.len, .read_end = false };
    try testing.expectEqual(Supply.wait, plain.frames(header, coming, run, 1));
    // the drive left: the file had more than arrived
    const left: Window = .{ .bytes = six[0..20], .file_bytes = six.len, .read_end = true };
    try testing.expectEqual(Supply.lost, plain.frames(header, left, run, 1));
    // the file is those 20 bytes, whatever its header said: what it does not hold is silence
    const short_file: Window = .{ .bytes = six[0..20], .file_bytes = 20, .read_end = true };
    try testing.expectEqualSlices([2]i32, &.{ .{ 768, -768 }, .{ 1024, -1024 }, .{ 0, 0 }, .{ 0, 0 } }, plain.frames(header, short_file, run, 1).ready);
    // and a run wholly past its end is silence, nothing of the window read
    try testing.expectEqualSlices([2]i32, &.{ .{ 0, 0 }, .{ 0, 0 } }, plain.frames(header, short_file, .{ .first = 4, .count = 2 }, 1).ready);
}

test "a window is read as a file's bytes: before it and past what has arrived fail until no more comes" {
    const coming: Window = .{ .bytes = six[8..16], .base = 8, .file_bytes = six.len, .read_end = false };
    var b: [8]u8 = undefined;
    try testing.expectEqual(@as(u64, 16), coming.arrived());
    try testing.expectEqual(@as(usize, 8), try coming.readAt(8, &b));
    try testing.expectEqualSlices(u8, six[8..16], &b);
    try testing.expectError(error.ReadFailed, coming.readAt(4, &b));
    try testing.expectError(error.ReadFailed, coming.readAt(12, &b));
    try testing.expectEqual(@as(usize, 0), try coming.readAt(six.len, &b));
    // no more will come: what there is, then nothing
    const ended: Window = .{ .bytes = six[8..16], .base = 8, .file_bytes = six.len, .read_end = true };
    try testing.expectEqual(@as(usize, 4), try ended.readAt(12, &b));
    try testing.expectEqual(@as(usize, 0), try ended.readAt(16, &b));
    // the file's last bytes are a short read
    const whole: Window = .{ .bytes = six, .file_bytes = six.len, .read_end = true };
    try testing.expectEqual(@as(usize, 4), try whole.readAt(six.len - 4, &b));
}
