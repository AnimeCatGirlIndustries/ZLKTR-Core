//! A file converted to a deck's page form, front to back: its frames had by
//! `audio.decoding`, made the form's rate by `audio.convert`, made words by
//! `audio.sample.wordOf` and packed as `data`'s bytes (`audio.form.pack`), a chunk a step,
//! with the waveform of those words made beside them. The same three a deck's loader makes
//! a page with, so the words are the ones a deck's page would hold had the deck converted
//! the file itself. docs/spec/audio-form.md.
//!
//! It reads no file and no clock, and allocates nothing: it is handed a window of the
//! file's bytes and the memory a chunk's bytes go into.
const std = @import("std");
const constants = @import("../constants.zig");
const model = @import("../model.zig");
const units = @import("../units.zig");
const convert = @import("convert.zig");
const decoding = @import("decoding.zig");
const form = @import("form.zig");
const sample = @import("sample.zig");
const waveform = @import("waveform.zig");
const Header = @import("header.zig").Header;

const rate = constants.audio_form.rate_hz;

/// Frames a step makes, but for a track's last.
pub const chunk_frames = 4096;
/// The bytes a step makes at most: what its `out` must hold.
pub const chunk_bytes = chunk_frames * form.frame_bytes;
/// The detail rows a step finishes at most: what its `rows` must hold. A chunk's whole
/// rows, one begun before it and the track's last part row.
pub const chunk_rows = chunk_frames / form.Wave.row_frames + 2;

const Conversion = convert.Convert(rate, chunk_frames);

/// The most of a file's frames one chunk needs: a chunk at the highest rate converted, with
/// the conversion's reach either side.
const source_most = most: {
    @setEvalBranchQuota(100_000);
    break :most Conversion.needs(1, rate * constants.sinc.narrowing, std.math.maxInt(u32)).count;
};

const Overview = waveform.Overview(constants.waveform.overview_columns, form.frames_most / chunk_frames + 1, chunk_frames);

/// The converted length of a file whose header is `header`; null for a file that is not
/// converted: a rate the conversion does not take, or a length past what it or `data`
/// counts. Such a file is served as it is. A length this gives is still to be held to a
/// whole file by its caller, with its tags and pictures (`form.Layout.fits`): the last
/// quarter of a percent under `data`'s bound, four and a half hours, fits no file.
pub fn framesOf(header: Header) ?u64 {
    if (!Conversion.fits(header.rate(), header.frames())) return null;
    const frames = units.framesAt(header.frames(), header.rate(), rate);
    if (frames == 0 or frames > form.frames_most) return null;
    return frames;
}

/// One file's conversion. A value of fixed size, too large for a stack. `Mp3` is the MP3
/// decoder, `zlktr_mp3.Decoder`, as `audio.decoding` takes it.
pub fn Converting(comptime Mp3: type) type {
    return struct {
        const Self = @This();

        decoding: decoding.Decoding(source_most, Mp3) = .{},
        /// The overview of the words made so far: whole once every chunk is made.
        overview: Overview = .{},
        header: Header = undefined,
        /// The converted track's frames.
        frames: u64 = 0,
        /// The next chunk to make.
        next: u32 = 0,
        /// Samples the conversion made past full scale and held to it. With the
        /// decoding's own (`held`).
        clipped: u32 = 0,
        /// The first byte of the file the chunks still to make want.
        keep: u64 = 0,
        /// The detail row being made across chunks: its peak so far and its frames so far.
        row_peak: u8 = 0,
        row_fill: u32 = 0,
        made: [chunk_frames][2]f32 = undefined,

        /// What a step came to.
        pub const Step = union(enum) {
            /// A chunk's frames are in `out` as `data`'s bytes, and the detail rows they
            /// finished in `rows`.
            made: struct { frames: u32, rows: u32 },
            /// More of the file is wanted.
            wait,
            /// The file's bytes end before its frames, or a frame does not decode
            /// (`decoding.failed`).
            lost,
            /// Every chunk has been made.
            done,
        };

        /// A file whose header is `header` is to be converted from its start. `framesOf`
        /// gave its length. Sets all that a conversion reads, so the memory may hold anything
        /// before.
        pub fn begin(self: *Self, header: Header) void {
            self.header = header;
            self.frames = framesOf(header).?;
            self.next = 0;
            self.clipped = 0;
            self.row_peak = 0;
            self.row_fill = 0;
            self.decoding.begin(header);
            self.overview.begin(self.frames);
            self.keep = 0;
            self.keeping();
        }

        /// The first byte the next chunk wants, where it wants any: never before what an
        /// earlier chunk wanted, so what a caller let go is not asked for again.
        fn keeping(self: *Self) void {
            const needs = Conversion.needs(self.next, self.header.rate(), self.header.frames());
            if (needs.count != 0) self.keep = @max(self.keep, self.decoding.keepFrom(self.header, needs));
        }

        /// Samples held to full scale so far, by the decoder and by the conversion.
        pub fn held(self: *const Self) u32 {
            return self.clipped +| self.decoding.clipped;
        }

        /// The first byte of the file the chunks still to make want: what is before it may
        /// be let go. It never goes back.
        pub fn keepFrom(self: *const Self) u64 {
            return self.keep;
        }

        /// The next chunk: its frames as `data`'s bytes into `out` (`chunk_bytes` of room),
        /// and the detail rows it finished into `rows` (`chunk_rows` of room), in order from
        /// the track's start. The track's last chunk finishes its last row, whole or not.
        pub fn step(self: *Self, window: decoding.Window, out: []u8, rows: []model.waveform.Column) Step {
            std.debug.assert(out.len >= chunk_bytes and rows.len >= chunk_rows);
            const first = @as(u64, self.next) * chunk_frames;
            if (first >= self.frames) return .done;
            const file_rate = self.header.rate();
            const file_frames = self.header.frames();
            const named = Conversion.needs(self.next, file_rate, file_frames);
            const source = switch (self.decoding.frames(self.header, window, named, std.math.maxInt(u32))) {
                .ready => |frames| frames,
                .wait => return .wait,
                .lost => return .lost,
                // as many frames a call as there are
                .later => unreachable,
            };
            for (0..Conversion.blocksOf(file_rate)) |b| Conversion.make(self.next, @intCast(b), source, named, file_rate, file_frames, &self.made);
            const count: u32 = @intCast(@min(chunk_frames, self.frames - first));
            const frames = self.made[0..count];
            self.clipped +|= form.pack(frames, out[0 .. count * form.frame_bytes]);
            // the waveform is of the words, as a deck's is of its page: each sample as the
            // word it became
            for (frames) |*frame| {
                for (frame) |*v| v.* = @as(f32, @floatFromInt(sample.wordOf(v.* * sample.full_scale)[0])) * sample.scale;
            }
            _ = self.overview.chunk(self.next, frames);
            const finished = self.rowsOf(frames, first + count == self.frames, rows);
            self.next += 1;
            self.keeping();
            return .{ .made = .{ .frames = count, .rows = finished } };
        }

        /// The detail rows `frames` finish, the track's next frames: each the peak of its
        /// frames, a row across two chunks the larger of its parts'.
        fn rowsOf(self: *Self, frames: []const [2]f32, last: bool, rows: []model.waveform.Column) u32 {
            const row_frames = form.Wave.row_frames;
            var finished: u32 = 0;
            var at: usize = 0;
            while (at < frames.len) {
                const take = @min(row_frames - self.row_fill, frames.len - at);
                self.row_peak = @max(self.row_peak, waveform.level(frames[at..][0..take]));
                self.row_fill += @intCast(take);
                at += take;
                if (self.row_fill == row_frames or (last and at == frames.len)) {
                    rows[finished] = .{ .peak = self.row_peak, .low = 0, .mid = 0, .high = 0 };
                    finished += 1;
                    self.row_peak = 0;
                    self.row_fill = 0;
                }
            }
            return finished;
        }
    };
}

const testing = std.testing;
const tags = @import("../tags.zig");
const header_file = @import("header.zig");
const pcm = @import("pcm.zig");

/// An MP3 decoder that is never run: the files here are WAVs.
const NoMp3 = struct {
    pcm: [2]f32 = undefined,
    const Decoded = struct { samples: u32, channels: u32, bytes: usize };
    pub fn init(_: *NoMp3) void {}
    pub fn frame(_: *NoMp3, _: []const u8, _: bool) ?Decoded {
        unreachable;
    }
};

/// Too large for a stack.
var converting: Converting(NoMp3) = .{};
var detail: waveform.Detail(1024, chunk_frames) = undefined;
var overview: Overview = .{};

/// A 16-bit WAV at `file_rate` of `frames` frames: left a sawtooth that reaches both
/// extremes, right its negative at half the size.
fn wavOf(list: *std.ArrayList(u8), file_rate: u32, frames: u32) !void {
    const a = testing.allocator;
    try list.appendSlice(a, "RIFF\x00\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x02\x00");
    try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, file_rate)));
    try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, file_rate * 4)));
    try list.appendSlice(a, "\x04\x00\x10\x00data");
    try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, frames * 4)));
    for (0..frames) |i| {
        const left: i16 = @intCast(@as(i32, @intCast(i * 257 % 65536)) - 32768);
        const right: i16 = @intCast(-@divTrunc(@as(i32, left), 2));
        try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(i16, left)));
        try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(i16, right)));
    }
}

/// The file converted whole: its bytes of `data` and its detail rows.
fn whole(file: []const u8, audio: *std.ArrayList(u8), rows: *std.ArrayList(model.waveform.Column)) !Header {
    const a = testing.allocator;
    const window: decoding.Window = .{ .bytes = file, .file_bytes = file.len, .read_end = true };
    const header = try header_file.parse(window);
    converting.begin(header);
    var out: [chunk_bytes]u8 = undefined;
    var made_rows: [chunk_rows]model.waveform.Column = undefined;
    while (true) {
        switch (converting.step(window, &out, &made_rows)) {
            .made => |made| {
                try audio.appendSlice(a, out[0 .. made.frames * form.frame_bytes]);
                try rows.appendSlice(a, made_rows[0..made.rows]);
            },
            .done => return header,
            .wait, .lost => return error.TestUnexpectedResult,
        }
    }
}

/// The overview and the detail rows a deck's own builders make of `audio`, `data`'s bytes,
/// taken a page at a time: held against what the conversion made beside the audio.
fn expectWaveformOf(audio: []const u8, rows: []const model.waveform.Column) !void {
    const frames = audio.len / form.frame_bytes;
    try testing.expectEqual(form.Wave.rows(frames), rows.len);
    overview.begin(frames);
    detail.begin(frames, form.Wave.row_frames, 0);
    var page: [chunk_frames][2]i32 = undefined;
    var floats: [chunk_frames][2]f32 = undefined;
    var first: usize = 0;
    var number: u32 = 0;
    while (first < frames) : ({
        first += chunk_frames;
        number += 1;
    }) {
        const count: usize = @min(chunk_frames, frames - first);
        const bytes = audio[first * form.frame_bytes ..][0 .. count * form.frame_bytes];
        pcm.unpack(.{ .audio_offset = 0, .audio_bytes = bytes.len, .frames = count, .rate = rate, .depth = .s24, .order = .little }, bytes, page[0..count]);
        for (floats[0..count], page[0..count]) |*f, w| f.* = .{ @as(f32, @floatFromInt(w[0])) * sample.scale, @as(f32, @floatFromInt(w[1])) * sample.scale };
        _ = overview.chunk(number, floats[0..count]);
        _ = detail.chunk(number, floats[0..count]);
    }
    try testing.expectEqualSlices(model.waveform.Column, &overview.columns, &converting.overview.columns);
    try testing.expectEqual(@as(u16, constants.waveform.overview_columns), converting.overview.filled);
    try testing.expectEqualSlices(model.waveform.Column, detail.columns[0..rows.len], rows);
}

test "a file already at the form's rate is its own samples, exact, and its waveform is the one a deck makes of those words" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    var audio: std.ArrayList(u8) = .empty;
    defer audio.deinit(testing.allocator);
    var rows: std.ArrayList(model.waveform.Column) = .empty;
    defer rows.deinit(testing.allocator);
    // shorter than a column a row, and not a whole count of rows
    try wavOf(&file, 44_100, 1000);
    const header = try whole(file.items, &audio, &rows);
    try testing.expectEqual(@as(?u64, 1000), framesOf(header));
    try testing.expectEqual(@as(usize, 6000), audio.items.len);
    // a 16-bit sample is the 24-bit word 256 times it: a zero byte under its two
    for (0..1000) |i| {
        const from = file.items[44 + i * 4 ..][0..4];
        try testing.expectEqualSlices(u8, &.{ 0, from[0], from[1], 0, from[2], from[3] }, audio.items[i * 6 ..][0..6]);
    }
    try testing.expectEqual(@as(usize, 3), rows.items.len);
    // the sawtooth reaches full scale in the first row
    try testing.expectEqual(@as(u8, 255), rows.items[0].peak);
    try expectWaveformOf(audio.items, rows.items);
    try testing.expectEqual(@as(u32, 0), converting.held());
}

test "a file at another rate is its length at the form's, in chunks that meet, and its waveform is the one a deck makes of those words" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    var audio: std.ArrayList(u8) = .empty;
    defer audio.deinit(testing.allocator);
    var rows: std.ArrayList(model.waveform.Column) = .empty;
    defer rows.deinit(testing.allocator);
    try wavOf(&file, 48_000, 10_000);
    const header = try whole(file.items, &audio, &rows);
    // 10,000 x 44,100 / 48,000 = 9,187.5, to the nearest: three chunks, the last of 996
    try testing.expectEqual(@as(?u64, 9188), framesOf(header));
    try testing.expectEqual(@as(usize, 9188 * 6), audio.items.len);
    try testing.expectEqual(@as(u32, 3), converting.next);
    // 20 whole rows and a part
    try testing.expectEqual(@as(usize, 21), rows.items.len);
    try expectWaveformOf(audio.items, rows.items);

    // the chunks are the conversion's own, whatever made them: each of the file's chunks
    // made alone, as a deck makes a page, is the same bytes
    const info = header.pcm;
    var source: [source_most][2]i32 = undefined;
    var made: [chunk_frames][2]f32 = undefined;
    var bytes: [chunk_bytes]u8 = undefined;
    var held: u32 = 0;
    for ([_]u32{ 2, 0, 1 }) |chunk| {
        const named = Conversion.needs(chunk, 48_000, 10_000);
        const lie = info.bytesOf(named.first, named.count);
        pcm.unpack(info, file.items[@intCast(lie.offset)..][0..@intCast(lie.len)], source[0..named.count]);
        for (0..Conversion.blocksOf(48_000)) |b| Conversion.make(chunk, @intCast(b), source[0..named.count], named, 48_000, 10_000, &made);
        const count: usize = @min(chunk_frames, 9188 - @as(usize, chunk) * chunk_frames);
        held += form.pack(made[0..count], bytes[0 .. count * 6]);
        try testing.expectEqualSlices(u8, bytes[0 .. count * 6], audio.items[@as(usize, chunk) * chunk_bytes ..][0 .. count * 6]);
    }
    // a full-scale sawtooth rings past full scale at its steps: those samples are held, and
    // counted as the chunks made alone count them
    try testing.expect(held != 0);
    try testing.expectEqual(held, converting.held());
}

test "a step that wants more of the file changes nothing and is made again; what is before keepFrom is let go; bytes that end early are lost each time" {
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    var audio: std.ArrayList(u8) = .empty;
    defer audio.deinit(testing.allocator);
    var rows: std.ArrayList(model.waveform.Column) = .empty;
    defer rows.deinit(testing.allocator);
    try wavOf(&file, 48_000, 10_000);
    const header = try whole(file.items, &audio, &rows);

    // again, the file arriving 3,000 bytes at a time and let go behind `keepFrom`
    converting.begin(header);
    var out: [chunk_bytes]u8 = undefined;
    var made_rows: [chunk_rows]model.waveform.Column = undefined;
    var arrived: usize = 0;
    var at: usize = 0;
    var waits: u32 = 0;
    var kept: u64 = 0;
    while (true) {
        try testing.expect(converting.keepFrom() >= kept);
        kept = converting.keepFrom();
        // nothing before `keepFrom` is held, where that much has arrived
        const from: usize = @intCast(@min(kept, arrived));
        const window: decoding.Window = .{ .bytes = file.items[from..arrived], .base = from, .file_bytes = file.items.len, .read_end = arrived == file.items.len };
        switch (converting.step(window, &out, &made_rows)) {
            .made => |made| {
                try testing.expectEqualSlices(u8, audio.items[at..][0 .. made.frames * 6], out[0 .. made.frames * 6]);
                at += made.frames * 6;
            },
            .wait => {
                waits += 1;
                arrived = @min(arrived + 3000, file.items.len);
            },
            .done => break,
            .lost => return error.TestUnexpectedResult,
        }
    }
    try testing.expectEqual(audio.items.len, at);
    try testing.expect(waits > 3);
    // the file's audio was let go as it was used: all but the last chunk's reach
    try testing.expect(kept > file.items.len - 6000);

    // the drive gone with half the file arrived: the chunks it holds, then lost, and lost again
    converting.begin(header);
    const half: decoding.Window = .{ .bytes = file.items[0..20_000], .file_bytes = file.items.len, .read_end = true };
    try testing.expectEqual(@as(u32, 4096), converting.step(half, &out, &made_rows).made.frames);
    try testing.expectEqual(@as(@TypeOf(converting).Step, .lost), converting.step(half, &out, &made_rows));
    try testing.expectEqual(@as(@TypeOf(converting).Step, .lost), converting.step(half, &out, &made_rows));
    try testing.expectEqual(@as(u32, 1), converting.next);
}

test "tracks that end on an edge: one chunk exactly, and a whole count of rows" {
    for ([_]u32{ 4096, 4410, 441, 8192 }) |frames| {
        var file: std.ArrayList(u8) = .empty;
        defer file.deinit(testing.allocator);
        var audio: std.ArrayList(u8) = .empty;
        defer audio.deinit(testing.allocator);
        var rows: std.ArrayList(model.waveform.Column) = .empty;
        defer rows.deinit(testing.allocator);
        try wavOf(&file, 44_100, frames);
        _ = try whole(file.items, &audio, &rows);
        try testing.expectEqual(@as(usize, frames) * 6, audio.items.len);
        try testing.expectEqual(@as(u32, (frames + 4095) / 4096), converting.next);
        try testing.expectEqual(@as(usize, (frames + 440) / 441), rows.items.len);
        try expectWaveformOf(audio.items, rows.items);
    }
}

test "a file is not converted at a rate the conversion does not take, or of a length data does not count" {
    const of = struct {
        fn header(file_rate: u32, frames: u64) Header {
            return .{ .pcm = .{ .audio_offset = 44, .audio_bytes = frames * 4, .frames = frames, .rate = file_rate, .depth = .s16, .order = .little } };
        }
    }.header;
    try testing.expectEqual(@as(?u64, 44_100), framesOf(of(48_000, 48_000)));
    try testing.expectEqual(@as(?u64, 44_100), framesOf(of(176_400, 176_400)));
    try testing.expectEqual(@as(?u64, null), framesOf(of(176_401, 176_401)));
    try testing.expectEqual(@as(?u64, null), framesOf(of(0, 1000)));
    // 715,827,882 frames are the most `data` counts
    try testing.expectEqual(@as(?u64, 715_827_882), framesOf(of(44_100, 715_827_882)));
    try testing.expectEqual(@as(?u64, null), framesOf(of(44_100, 715_827_883)));
    // a frame of a file at four times the rate is a quarter of one: none
    try testing.expectEqual(@as(?u64, null), framesOf(of(176_400, 1)));
}

test "a chunk at any rate converted needs no more of a file's frames than the decoding holds for one" {
    // round rates and ones that are no whole ratio, to the highest taken; chunks at a
    // file's start, within it, and the last of the longest file
    for ([_]u32{ 8_000, 11_025, 22_050, 32_000, 44_100, 48_000, 88_200, 96_000, 100_000, 176_399, 176_400 }) |r| {
        for ([_]u32{ 0, 1, 1000 }) |chunk| try testing.expect(Conversion.needs(chunk, r, std.math.maxInt(u32)).count <= source_most);
        // the longest file converted at this rate: its last chunks
        const longest = units.framesAt(form.frames_most, rate, r) - 1;
        const last: u32 = @intCast((framesOf(.{ .pcm = .{ .audio_offset = 0, .audio_bytes = 0, .frames = longest, .rate = r, .depth = .s16, .order = .little } }).? - 1) / chunk_frames);
        for ([_]u32{ last - 1, last }) |chunk| try testing.expect(Conversion.needs(chunk, r, longest).count <= source_most);
    }
}
