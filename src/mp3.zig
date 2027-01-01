//! MP3 (MPEG Layer III): its frames decoded one after another by the vendored minimp3
//! (`third_party/minimp3/`), which this file alone calls. A frame is decoded from bytes its
//! caller holds, into this decoder's own buffer of samples. The file's header (its length,
//! where its audio begins, the delay to pass over) is this library's `audio.mp3`, and so is
//! where each frame is. docs/spec/decoders.md.
//!
//! The module `zlktr_mp3`, apart from `zlktr_core`'s root because it links C: a program
//! takes it beside `zlktr_core`.
const std = @import("std");
const core = @import("zlktr_core");

const frameHeader = core.audio.mp3.frameHeader;
const max_frame_samples = core.audio.mp3.max_frame_samples;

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
        /// Samples a channel in `pcm`.
        samples: u32,
        /// One channel, or two.
        channels: u32,
    };

    /// The frame that is `bytes`, whole and no more, as `audio.mp3.Walk` finds it: minimp3 then
    /// looks for none of its own. One whose bit reservoir is not whole (the first frames after
    /// a decoding begins mid-file), or that does not hold together, is silence of its length,
    /// so frames are counted as from the start.
    pub fn frame(self: *Decoder, bytes: []const u8) Frame {
        const header = frameHeader(bytes[0..4]).?;
        std.debug.assert(bytes.len == header.bytes);
        var info = std.mem.zeroes(FrameInfo);
        const made = mp3dec_decode_frame(&self.state, bytes.ptr, @intCast(bytes.len), &self.pcm, &info);
        if (made != header.samples) @memset(self.pcm[0 .. header.samples * header.channels], 0);
        return .{ .samples = header.samples, .channels = header.channels };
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

test "frames decoded one after another: silence decodes to silence, 1,152 samples a channel" {
    var buf: [40 * 417 + 64]u8 = undefined;
    const file = silentMp3(&buf, 20, 576, 1000, 0);
    var d: Decoder = .{};
    d.init();
    for (1..21) |i| {
        @memset(&d.pcm, 1);
        try testing.expectEqual(Decoder.Frame{ .samples = 1152, .channels = 2 }, d.frame(file[i * 417 ..][0..417]));
        for (d.pcm) |s| try testing.expectEqual(@as(f32, 0), s);
    }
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
    const first = d.frame(buf[0..417]);
    try testing.expectEqual(@as(u32, 1152), first.samples);
    for (d.pcm[0 .. 2 * first.samples]) |s| try testing.expectEqual(@as(f32, 0), s);
    // the next, whose data is its own, is made as any
    @memset(&d.pcm, 1);
    try testing.expectEqual(@as(u32, 1152), d.frame(buf[417..][0..417]).samples);
    for (d.pcm) |s| try testing.expectEqual(@as(f32, 0), s);
}

/// Too large for a stack.
var decoding: core.audio.decoding.Decoding(4096, Decoder) = .{};

test "a file's decoding: a call decodes no more frames than it is handed, says later, and the next goes on to the same frames" {
    const Window = core.audio.decoding.Window;
    var buf: [21 * 417]u8 = undefined;
    const file = silentMp3(&buf, 20, 576, 1000, 0);
    const window: Window = .{ .bytes = file, .file_bytes = file.len, .read_end = true };
    const header = try core.audio.parse(window, window.file_bytes);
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

test "a file with no tag, a stretch of it damaged and a tag at its end, is as long as its decoding, however it arrives" {
    const Window = core.audio.decoding.Window;
    const frames = 24;
    var buf: [frames * 417 + 900 + 128]u8 = undefined;
    @memset(&buf, 0x55);
    for (0..5) |i| _ = silentFrame(buf[i * 417 ..]);
    for (5..frames) |i| _ = silentFrame(buf[900 + i * 417 ..]);
    const header = try core.audio.parse(Window{ .bytes = &buf, .file_bytes = buf.len, .read_end = true }, buf.len);
    try testing.expectEqual(@as(u64, frames * 1152 - 529), header.frames());
    for ([_]usize{ 1, 100, 417, 1000, buf.len }) |piece| {
        decoding.begin(header);
        var arrived: usize = 0;
        var first: u64 = 0;
        while (first < header.frames()) {
            const base: usize = @intCast(@min(decoding.keepFrom(header, .{ .first = first, .count = 4096 }), arrived));
            const window: Window = .{ .bytes = buf[base..arrived], .base = base, .file_bytes = buf.len, .read_end = arrived == buf.len };
            switch (decoding.frames(header, window, .{ .first = first, .count = 4096 }, std.math.maxInt(u32))) {
                .ready => first += 4096,
                .wait => arrived = @min(arrived + piece, buf.len),
                .later, .lost => return error.TestUnexpectedResult,
            }
        }
        // the last frame it has is the one that reaches the track's end
        try testing.expectEqual(@as(u32, frames), decoding.frames_decoded);
        try testing.expectEqual(@as(u64, 900 + frames * 417), decoding.cursor);
    }
}

/// A frame of MPEG-1 Layer III at 44,100 Hz and 128 kbit/s, two channels, that is heard: each of
/// its four granules 200 bits of spectrum, every value 1 or -1, its signs by `seed`; all of them
/// in the 100 bytes before the frame, as a bit reservoir has them. 417 bytes.
fn loudFrame(out: []u8, seed: u32) void {
    const frame = silentFrame(out);
    var at: usize = 4 * 8;
    const put = struct {
        fn f(to: []u8, bit: *usize, value: u32, bits: usize) void {
            for (0..bits) |i| {
                if (value >> @intCast(bits - 1 - i) & 1 != 0) to[bit.* / 8] |= @as(u8, 0x80) >> @intCast(bit.* % 8);
                bit.* += 1;
            }
        }
    }.f;
    const to = out[0..frame.len];
    // where its data begins, back from here; then bits of the encoder's own and of no use here
    put(to, &at, 100, 9);
    put(to, &at, 0, 3 + 8);
    for (0..4) |_| {
        // its length, no pairs of large values, its gain, no scale factors, no window switched
        put(to, &at, 200, 12);
        put(to, &at, 0, 9);
        put(to, &at, 190, 8);
        put(to, &at, 0, 4 + 1 + 15 + 7 + 2);
        // the table of quads whose code is four bits: 0 is four values of 1, then their signs
        put(to, &at, 1, 1);
    }
    var random: std.Random.DefaultPrng = .init(seed);
    for (to[36..]) |*b| b.* = random.random().int(u8) & 0x0F;
}

test "a frame after a damaged stretch is made as a decoding begun there makes it: nothing from before the stretch is taken for its own" {
    const Window = core.audio.decoding.Window;
    const before = 6;
    const after = 6;
    const gap = 150;
    const S = struct {
        var buf: [(before + after) * 417 + gap]u8 = undefined;
    };
    @memset(&S.buf, 0x55);
    for (0..before) |i| loudFrame(S.buf[i * 417 ..], @intCast(i));
    for (before..before + after) |i| loudFrame(S.buf[gap + i * 417 ..], @intCast(i));
    const header = try core.audio.parse(Window{ .bytes = &S.buf, .file_bytes = S.buf.len, .read_end = true }, S.buf.len);
    try testing.expectEqual(@as(u64, (before + after) * 1152 - 529), header.frames());

    // what the frames after the stretch are alone: the first of them silence, its data lost
    var alone: Decoder = .{};
    alone.init();
    for ([_]usize{ 1, 50, S.buf.len }) |piece| {
        decoding.begin(header);
        alone.init();
        var arrived: usize = 0;
        for (0..before + after) |i| {
            // what the frame `i` gives, the decoder's delay taken off
            const first = @as(u32, @intCast(i)) * 1152 -| 529;
            const count: u32 = if (i == 0) 1152 - 529 else 1152;
            const got = while (true) {
                const window: Window = .{ .bytes = S.buf[0..arrived], .file_bytes = S.buf.len, .read_end = arrived == S.buf.len };
                switch (decoding.frames(header, window, .{ .first = first, .count = count }, 100)) {
                    .ready => |frames| break frames,
                    .wait => arrived = @min(arrived + piece, S.buf.len),
                    .later, .lost => return error.TestUnexpectedResult,
                }
            };
            var loudest: u32 = 0;
            for (got) |f| loudest = @max(loudest, @abs(f[0]), @abs(f[1]));
            // the first of a run has its data nowhere, and the frame after it is heard
            if (i == 0 or i == before) try testing.expectEqual(@as(u32, 0), loudest) else try testing.expect(loudest > 1000);
            if (i < before) continue;
            const wanted = alone.frame(S.buf[gap + i * 417 ..][0..417]);
            for (got, 0..) |f, n| {
                for (f, 0..) |said, channel| try testing.expectEqual(core.audio.sample.wordOf(alone.pcm[n * wanted.channels + channel] * core.audio.sample.full_scale)[0], said);
            }
        }
    }
}

test "a file's decoding resumed at the point noted for a run gives the run's own frames, a damaged stretch behind it or not" {
    const Window = core.audio.decoding.Window;
    const count = 60;
    const gap = 333;
    const runs = 16;
    const S = struct {
        var buf: [count * 417 + gap]u8 = undefined;
        var whole: [runs][4096][2]i32 = undefined;
        var points: [runs]?core.audio.decoding.Point = undefined;
    };
    @memset(&S.buf, 0x55);
    for (0..count) |i| loudFrame(S.buf[(if (i < count / 2) @as(usize, 0) else gap) + i * 417 ..], @intCast(i));
    const window: Window = .{ .bytes = &S.buf, .file_bytes = S.buf.len, .read_end = true };
    const header = try core.audio.parse(window, window.file_bytes);
    decoding.begin(header);
    for (0..runs) |r| {
        S.whole[r] = decoding.frames(header, window, .{ .first = @as(u32, @intCast(r)) * 4096, .count = 4096 }, 1000).ready[0..4096].*;
        S.points[r] = decoding.noted;
    }
    for (0..runs) |r| {
        const run: core.audio.convert.Frames = .{ .first = @as(u32, @intCast(r)) * 4096, .count = 4096 };
        // the first runs are had from the file's start, the rest from a place in it
        try testing.expectEqual(run.first < 8 * 1152 + 1152, S.points[r] == null);
        decoding.resumeAt(header, S.points[r]);
        const base: usize = @intCast(decoding.keepFrom(header, run));
        const rest: Window = .{ .bytes = S.buf[base..], .base = base, .file_bytes = S.buf.len, .read_end = true };
        try testing.expectEqualSlices([2]i32, &S.whole[r], decoding.frames(header, rest, run, 1000).ready);
    }
    // a run whose preroll reaches back to the track's first frame: the file's first frame gives
    // it after the delay, so is no place to have it from
    const near: core.audio.convert.Frames = .{ .first = 8 * 1152, .count = 2048 };
    decoding.begin(header);
    _ = decoding.frames(header, window, .{ .first = 4096, .count = 4096 }, 1000);
    const straight = S.whole[2][near.first - 2 * 4096 ..][0..2048];
    try testing.expectEqualSlices([2]i32, straight, decoding.frames(header, window, near, 1000).ready);
    try testing.expectEqual(@as(?core.audio.decoding.Point, null), decoding.noted);
    decoding.resumeAt(header, decoding.noted);
    try testing.expectEqualSlices([2]i32, straight, decoding.frames(header, window, near, 1000).ready);
}

test "a file of MPEG-2, one channel and no tag, is decoded to the length its frames count" {
    const Window = core.audio.decoding.Window;
    var buf: [10 * 208]u8 = @splat(0);
    for (0..10) |i| buf[i * 208 ..][0..4].* = .{ 0xFF, 0xF3, 0x80, 0xC0 };
    const window: Window = .{ .bytes = &buf, .file_bytes = buf.len, .read_end = true };
    const header = try core.audio.parse(window, window.file_bytes);
    try testing.expectEqual(@as(u64, 10 * 576 - 529), header.frames());
    decoding.begin(header);
    for (0..2) |r| try testing.expectEqual(@as(usize, 4096), decoding.frames(header, window, .{ .first = @as(u32, @intCast(r)) * 4096, .count = 4096 }, 100).ready.len);
    try testing.expectEqual(@as(u32, 10), decoding.frames_decoded);
}

test "a file's decoding: the frame that is the track's last makes its run ready in the same call, its silence with it" {
    const Window = core.audio.decoding.Window;
    var buf: [21 * 417]u8 = undefined;
    const file = silentMp3(&buf, 20, 576, 1000, 0);
    const window: Window = .{ .bytes = file, .file_bytes = file.len, .read_end = true };
    const header = try core.audio.parse(window, window.file_bytes);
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
    const header = try core.audio.parse(window, window.file_bytes);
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
    const header = try core.audio.parse(window, window.file_bytes);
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
