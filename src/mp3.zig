//! MP3 (MPEG Layer III): its frames decoded one after another by the vendored minimp3
//! (`third_party/minimp3/`), which this file alone calls. A frame is decoded from bytes its
//! caller holds, into this decoder's own buffer of samples. The file's header (its length,
//! where its audio begins, the delay to pass over) is this library's `audio.mp3`, and so is
//! a frame header's length, which says when a whole frame has arrived. docs/spec/decoders.md.
//!
//! The module `zlktr_mp3`, apart from `zlktr_core`'s root because it links C: a program
//! takes it beside `zlktr_core`.
const std = @import("std");
const core = @import("zlktr_core");

const frameHeader = core.audio.mp3.frameHeader;
const max_frame_samples = core.audio.mp3.max_frame_samples;
const max_frame_bytes = core.audio.mp3.max_frame_bytes;

/// minimp3's own two structs, as minimp3.h has them.
const FrameInfo = extern struct {
    frame_bytes: c_int,
    frame_offset: c_int,
    channels: c_int,
    hz: c_int,
    layer: c_int,
    bitrate_kbps: c_int,
};

const State = extern struct {
    mdct_overlap: [2][9 * 32]f32,
    qmf_state: [15 * 2 * 32]f32,
    reserv: c_int,
    free_format_bytes: c_int,
    header: [4]u8,
    reserv_buf: [511]u8,
};

extern fn mp3dec_init(dec: *State) void;
extern fn mp3dec_decode_frame(dec: *State, mp3: [*]const u8, mp3_bytes: c_int, pcm: [*]f32, info: *FrameInfo) c_int;

/// One file's decoding, from its first frame of audio.
pub const Decoder = struct {
    state: State = undefined,
    /// The last frame's samples, interleaved, each between -1 and 1 or a little beyond.
    pcm: [2 * max_frame_samples]f32 = undefined,

    pub fn init(self: *Decoder) void {
        mp3dec_init(&self.state);
    }

    pub const Frame = struct {
        /// Samples a channel in `pcm`; 0 for bytes passed over that held no frame. A frame
        /// found whose bit reservoir is not whole (the first frames after a decoding begins
        /// mid-file) is silence of its length, so frames are counted as from the start.
        samples: u32,
        /// One channel, or two.
        channels: u32,
        /// The bytes it took.
        bytes: usize,
    };

    /// The frame at the start of `bytes`. Null when they do not hold a whole frame: more of
    /// the file is needed, or, `at_end` (no more of the file will come), there is none.
    /// minimp3 passes over bytes that hold no whole frame as if they were no audio, so short
    /// of the file's end it is given a frame only when the whole of it has arrived, and bytes
    /// that are no frame only when enough have arrived to tell.
    pub fn frame(self: *Decoder, bytes: []const u8, at_end: bool) ?Frame {
        if (!at_end) {
            if (bytes.len < 4) return null;
            if (frameHeader(bytes[0..4])) |h| {
                if (bytes.len < h.bytes) return null;
            } else if (bytes.len < 2 * max_frame_bytes) return null;
        }
        // what minimp3 sets of it says what it found: `channels` only for a frame
        var info = std.mem.zeroes(FrameInfo);
        const n = mp3dec_decode_frame(&self.state, bytes.ptr, @intCast(@min(bytes.len, std.math.maxInt(c_int))), &self.pcm, &info);
        if (info.frame_bytes <= 0) return null;
        const channels: u32 = @intCast(@max(info.channels, 1));
        if (n == 0 and info.channels != 0) {
            // a frame, not made: its samples are silence
            const offset: usize = @intCast(info.frame_offset);
            const header = frameHeader(bytes[offset..][0..4]) orelse return .{ .samples = 0, .channels = channels, .bytes = @intCast(info.frame_bytes) };
            @memset(self.pcm[0 .. header.samples * channels], 0);
            return .{ .samples = header.samples, .channels = channels, .bytes = @intCast(info.frame_bytes) };
        }
        return .{ .samples = @intCast(n), .channels = channels, .bytes = @intCast(info.frame_bytes) };
    }
};

const testing = std.testing;

/// A frame of MPEG-1 Layer III at 44,100 Hz and 128 kbit/s, two channels, that holds
/// nothing: its side information and its data all zero, which decodes to silence. 417 bytes.
fn silentFrame(out: []u8) []const u8 {
    const frame = out[0..417];
    @memset(frame, 0);
    // the sync, MPEG-1, Layer III, no check; 128 kbit/s, 44,100 Hz, no padding; stereo
    frame[0..4].* = .{ 0xFF, 0xFB, 0x90, 0x00 };
    return frame;
}

/// An MP3 of `count` silent frames after the encoder's tag frame, its Info tag saying so and
/// its LAME tag the delay and padding given; after an ID3v2 tag of `id3` bytes when not 0.
fn silentMp3(buf: []u8, count: u32, delay: u12, padding: u12, id3: u32) []const u8 {
    var at: usize = 0;
    if (id3 != 0) {
        @memcpy(buf[0..5], "ID3\x04\x00");
        buf[5] = 0;
        buf[6] = @intCast(id3 >> 21 & 0x7F);
        buf[7] = @intCast(id3 >> 14 & 0x7F);
        buf[8] = @intCast(id3 >> 7 & 0x7F);
        buf[9] = @intCast(id3 & 0x7F);
        @memset(buf[10..][0..id3], 0);
        at = 10 + id3;
    }
    const tag_frame = buf[at..][0..417];
    _ = silentFrame(tag_frame);
    // after the header (4) and the side information (32): "Info", the frames flag, the count
    @memcpy(tag_frame[36..40], "Info");
    std.mem.writeInt(u32, tag_frame[40..44], 1, .big);
    std.mem.writeInt(u32, tag_frame[44..48], count, .big);
    // the LAME tag: its name, and 21 bytes in, the delay and the padding
    @memcpy(tag_frame[48..57], "LAME3.100");
    tag_frame[48 + 21] = @intCast(delay >> 4);
    tag_frame[48 + 22] = @intCast((@as(u16, delay) & 0x0F) << 4 | padding >> 8);
    tag_frame[48 + 23] = @intCast(padding & 0xFF);
    at += 417;
    for (0..count) |_| {
        _ = silentFrame(buf[at..]);
        at += 417;
    }
    return buf[0..at];
}

test "frames decoded one after another: silence decodes to silence, 1,152 samples a channel, and bytes short of a frame ask for more" {
    var buf: [40 * 417 + 64]u8 = undefined;
    const file = silentMp3(&buf, 20, 576, 1000, 0);
    var d: Decoder = .{};
    d.init();
    var at: usize = 417;
    var decoded: u32 = 0;
    while (at < file.len) {
        const f = d.frame(file[at..], true) orelse break;
        at += f.bytes;
        decoded += f.samples;
        for (d.pcm[0 .. 2 * f.samples]) |s| try testing.expectEqual(@as(f32, 0), s);
    }
    try testing.expectEqual(@as(u32, 20 * 1152), decoded);
    // half a frame: not a whole one
    var e: Decoder = .{};
    e.init();
    try testing.expectEqual(@as(?Decoder.Frame, null), e.frame(file[417..][0..200], false));
    // and a frame and a half: the whole frame, and then a wait for the rest
    const first = e.frame(file[417..][0..600], false).?;
    try testing.expectEqual(@as(usize, 417), first.bytes);
    try testing.expectEqual(@as(?Decoder.Frame, null), e.frame(file[417 + 417 ..][0..183], false));
}

test "a frame whose bit reservoir is not whole, as at a decoding begun mid-file, is silence of a frame's length" {
    var buf: [8 * 417]u8 = undefined;
    for (0..8) |i| _ = silentFrame(buf[i * 417 ..]);
    // the first frame's data begins 32 bytes back, in frames this decoding never had: its
    // side information's first nine bits
    buf[4] = 0x10;
    var d: Decoder = .{};
    d.init();
    @memset(&d.pcm, 1);
    const first = d.frame(&buf, true).?;
    try testing.expectEqual(@as(u32, 1152), first.samples);
    try testing.expectEqual(@as(usize, 417), first.bytes);
    for (d.pcm[0 .. 2 * first.samples]) |s| try testing.expectEqual(@as(f32, 0), s);
    // the next, whose data is its own, is made as any
    const second = d.frame(buf[417..], true).?;
    try testing.expectEqual(@as(u32, 1152), second.samples);
}

/// Too large for a stack.
var decoding: core.audio.decoding.Decoding(4096, Decoder) = .{};

test "a file's decoding: a call decodes no more frames than it is handed, says later, and the next goes on to the same frames" {
    const Window = core.audio.decoding.Window;
    var buf: [21 * 417]u8 = undefined;
    const file = silentMp3(&buf, 20, 576, 1000, 0);
    const window: Window = .{ .bytes = file, .file_bytes = file.len, .read_end = true };
    const header = try core.audio.parse(window);
    // 20 frames of 1,152, less the delay and the padding
    try testing.expectEqual(@as(u64, 20 * 1152 - 576 - 1000), header.frames());
    const run: core.audio.convert.Frames = .{ .first = 0, .count = 4096 };

    // a frame a call: the first 4,096 frames lie past the delay passed over (576 and the
    // decoder's 529), so in the first five frames of 1,152
    decoding.begin(header);
    var calls: u32 = 0;
    const got = while (true) {
        calls += 1;
        switch (decoding.frames(header, window, run, 1)) {
            .later => try testing.expectEqual(calls, decoding.frames_decoded),
            .ready => |frames| break frames,
            .wait, .lost => return error.TestUnexpectedResult,
        }
    };
    try testing.expectEqual(@as(u32, 5), calls);
    try testing.expectEqual(@as(u32, 5), decoding.frames_decoded);
    try testing.expectEqual(@as(usize, 4096), got.len);

    // as many as there are: the same run in one call, the same frames decoded
    decoding.begin(header);
    try testing.expectEqual(@as(usize, 4096), decoding.frames(header, window, run, std.math.maxInt(u32)).ready.len);
    try testing.expectEqual(@as(u32, 5), decoding.frames_decoded);
    const cursor = decoding.cursor;
    // three of the five, then the rest: later with three decoded, and the same place reached
    decoding.begin(header);
    try testing.expectEqual(core.audio.decoding.Supply.later, decoding.frames(header, window, run, 3));
    try testing.expectEqual(@as(u32, 3), decoding.frames_decoded);
    try testing.expectEqual(@as(usize, 4096), decoding.frames(header, window, run, 3).ready.len);
    try testing.expectEqual(@as(u32, 5), decoding.frames_decoded);
    try testing.expectEqual(cursor, decoding.cursor);
}

test "a file's decoding: the frame that is the track's last makes its run ready in the same call, its silence with it" {
    const Window = core.audio.decoding.Window;
    var buf: [21 * 417]u8 = undefined;
    const file = silentMp3(&buf, 20, 576, 1000, 0);
    const window: Window = .{ .bytes = file, .file_bytes = file.len, .read_end = true };
    const header = try core.audio.parse(window);
    decoding.begin(header);
    // the track is 21,464 frames: its last run, of 984 and then silence
    const last: core.audio.convert.Frames = .{ .first = 20_480, .count = 4096 };
    var laters: u32 = 0;
    const frames = while (true) {
        switch (decoding.frames(header, window, last, 1)) {
            .later => laters += 1,
            .ready => |frames| break frames,
            .wait, .lost => return error.TestUnexpectedResult,
        }
    };
    try testing.expectEqual(@as(usize, 4096), frames.len);
    // every frame but the one that reached the track's end said later; that one did not
    try testing.expectEqual(decoding.frames_decoded - 1, laters);
    try testing.expect(decoding.decoded_end);
}

test "a file's decoding in memory that held something else: begin sets all it reads, the decoder's own state among it, for more frames than it keeps places of" {
    const Window = core.audio.decoding.Window;
    var buf: [101 * 417]u8 = undefined;
    const file = silentMp3(&buf, 100, 0, 0, 0);
    const window: Window = .{ .bytes = file, .file_bytes = file.len, .read_end = true };
    const header = try core.audio.parse(window);
    // odd, so an optional left as it was reads as present
    @memset(std.mem.asBytes(&decoding), 0xAB);
    // the decoder's own state as a loud file of this very header would leave it: taken for
    // the frame before the first, it would be heard
    @memset(std.mem.asBytes(&decoding.mp3.state), 0x40);
    decoding.mp3.state.header = file[0..4].*;
    decoding.begin(header);
    try testing.expectEqual(@as(?core.audio.decoding.Point, null), decoding.noted);
    var first: u64 = 0;
    while (first < header.frames()) : (first += 4096) {
        const frames = decoding.frames(header, window, .{ .first = first, .count = 4096 }, std.math.maxInt(u32)).ready;
        for (frames) |f| try testing.expectEqual([2]i32{ 0, 0 }, f);
    }
    try testing.expectEqual(@as(u32, 100), decoding.frames_decoded);
    try testing.expectEqual(@as(u32, 0), decoding.clipped);
}

test "a file's decoding: a frame not wholly arrived waits, and the file's last run is its frames and then silence" {
    const Window = core.audio.decoding.Window;
    var buf: [21 * 417]u8 = undefined;
    const file = silentMp3(&buf, 20, 576, 1000, 0);
    const window: Window = .{ .bytes = file, .file_bytes = file.len, .read_end = true };
    const header = try core.audio.parse(window);
    decoding.begin(header);
    // the tag frame and one and a half frames of audio have arrived
    const part: Window = .{ .bytes = file[0 .. 417 + 600], .file_bytes = file.len, .read_end = false };
    try testing.expectEqual(core.audio.decoding.Supply.wait, decoding.frames(header, part, .{ .first = 0, .count = 4096 }, std.math.maxInt(u32)));
    // one frame was decoded; the try that waited is not counted, however often it is made
    try testing.expectEqual(@as(u32, 1), decoding.frames_decoded);
    try testing.expectEqual(core.audio.decoding.Supply.wait, decoding.frames(header, part, .{ .first = 0, .count = 4096 }, 1));
    try testing.expectEqual(@as(u32, 1), decoding.frames_decoded);
    try testing.expectEqual(@as(u64, 417 + 417), decoding.keepFrom(header, .{ .first = 0, .count = 4096 }));
    // the rest arrives: every run to the track's end, the last longer than the track
    var first: u64 = 0;
    while (first < header.frames()) : (first += 4096) {
        const frames = decoding.frames(header, window, .{ .first = first, .count = 4096 }, std.math.maxInt(u32)).ready;
        try testing.expectEqual(@as(usize, 4096), frames.len);
        for (frames) |f| try testing.expectEqual([2]i32{ 0, 0 }, f);
    }
    try testing.expectEqual(@as(u32, 0), decoding.clipped);
    try testing.expectEqual(@as(?core.audio.decoding.Failed, null), decoding.failed);
}
