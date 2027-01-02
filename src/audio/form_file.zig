//! A file in a deck's page form, written from its source strictly front to back: what is to
//! be written, from the source's header, tags and pictures alone (`planOf`), and its bytes
//! a piece at a time, each with its place (`Writing`). The one writer of the form, for a
//! computer's serving and for the preparing of a drive. docs/spec/audio-form-write.md.
//!
//! It opens no file, reads no clock and allocates nothing. It asks its caller for the
//! source's bytes at an offset (`readAt(offset, buffer) error{ReadFailed}!usize`, fewer
//! than asked only at the file's end), as the tag readers do, and works in the memory it
//! is handed.
const std = @import("std");
const constants = @import("../constants.zig");
const model = @import("../model.zig");
const units = @import("../units.zig");
const Refusal = @import("../refusal.zig").Refusal;
const converting = @import("converting.zig");
const decoding = @import("decoding.zig");
const form = @import("form.zig");
const form_tags = @import("form_tags.zig");
const header_file = @import("header.zig");

const Header = header_file.Header;
const Column = model.waveform.Column;

/// The fewest bytes a second of MP3 takes: 8 kbit/s, the lowest rate a frame's header names.
const mp3_second_bytes = 1000;

/// A file to be written: every place in it and its size, before a sample is made. A value.
pub const Plan = struct {
    header: Header,
    layout: form.Layout,
    source: form.Layout.Source,
    /// The source's size.
    file_bytes: u64,

    /// The written file's size.
    pub fn size(self: *const Plan) u64 {
        return self.layout.size();
    }

    /// The detail rows of its waveform: the room `Writing.begin` is handed.
    pub fn rows(self: *const Plan) usize {
        return @intCast(form.Wave.rows(self.layout.frames));
    }
};

/// What becomes of a source.
pub const Planned = union(enum) {
    /// It is converted.
    convert: Plan,
    /// It is in the form already, by its mark, its `data`'s head and its size: its own bytes
    /// are what a reader wants. The mark may be an older converter's (`converter`): whether
    /// such a file is made again from its source is its owner's choice.
    in_form: form.Mark,
    /// It is not converted, and why.
    as_it_is: Refusal,
};

/// What becomes of the source of `file_bytes` bytes, whose version its owner gives: its
/// header, its tags and its pictures read once. `room` is memory it works in.
///
/// A rate a deck does not take is not converted, nor a file whose header counts more audio
/// than the file can hold: `refusalOf` is the rule, and room is never taken on a header's
/// word alone. (A FLAC's frames have no least size to hold its count to.)
pub fn planOf(source: anytype, file_bytes: u64, version: u32, room: *Room) error{ReadFailed}!Planned {
    if (try markOf(source, file_bytes)) |mark| return .{ .in_form = mark };
    const header = header_file.parse(source, file_bytes) catch |e| return if (e == error.ReadFailed) error.ReadFailed else .{ .as_it_is = header_file.refusal(e) };
    if (refusalOf(header, file_bytes)) |why| return .{ .as_it_is = why };
    const frames = converting.framesOf(header).?;
    const tag = try form_tags.write(source, file_bytes, &room.texts, &room.tag);
    var pictures: form_tags.Pictures = .{};
    while (try pictures.next(source, file_bytes)) |_| {}
    const layout: form.Layout = .{ .frames = frames, .tags = @intCast(tag.len), .pictures = pictures.chunkBytes() };
    if (!layout.fits()) return .{ .as_it_is = .too_long };
    return .{ .convert = .{
        .header = header,
        .layout = layout,
        .source = .{ .converter = constants.audio_form.converter_version, .version = version, .rate = header.rate(), .frames = header.frames() },
        .file_bytes = file_bytes,
    } };
}

/// Why a file whose header is read is neither converted nor played by a deck; null when its
/// header says nothing against it.
pub fn refusalOf(header: Header, file_bytes: u64) ?Refusal {
    if (std.mem.indexOfScalar(u32, &constants.audio.file_rates_hz, header.rate()) == null) return .unsupported_rate;
    switch (header) {
        .pcm => |info| if (info.audio_bytes > file_bytes -| info.audio_offset) return .incomplete,
        .mp3 => |info| if (info.frames / info.rate > (file_bytes -| info.audio_offset) / mp3_second_bytes) return .incomplete,
        .flac => {},
    }
    if (converting.framesOf(header) != null) return null;
    // none of its own, or so few that none is left at the form's rate
    return if (units.framesAt(header.frames(), header.rate(), constants.audio_form.rate_hz) == 0) .empty else .too_long;
}

/// What `planOf` works in.
pub const Room = struct {
    texts: [form_tags.texts_bytes]u8 = undefined,
    tag: [form_tags.bytes_most]u8 = undefined,
};

/// The mark of a source in the form already and whole; null for any other, one whose mark
/// is not true of it among them, which is read as the plain WAV it also is.
pub fn markOf(source: anytype, file_bytes: u64) error{ReadFailed}!?form.Mark {
    var head: [form.head_bytes]u8 = undefined;
    if (try source.readAt(0, &head) != head.len) return null;
    const mark = (form.markOf(&head) catch return null) orelse return null;
    if (mark.fileBytes() != file_bytes) return null;
    var data: [8]u8 = undefined;
    if (try source.readAt(mark.dataHeadAt(), &data) != data.len or !mark.isDataHead(&data)) return null;
    return mark;
}

/// The writing of one planned file. A value of fixed size, far too large for a stack.
/// `Mp3` is the MP3 decoder, `zlktr_mp3.Decoder`, as `audio.decoding` takes it. It holds
/// nothing of anyone's: it may be left at any step.
pub fn Writing(comptime Mp3: type) type {
    return struct {
        const Self = @This();

        /// The bytes of a source held while it is converted: far more than the frames of a
        /// chunk take in any file, so a source whose chunk still waits with this much held is
        /// given up.
        const window_bytes = 4 * 1024 * 1024;

        /// A step's own bytes: the most before the first sample, a chunk of the audio, or as
        /// much of a picture.
        const piece_most = @max(converting.chunk_bytes, form.head_bytes + 8 + form_tags.bytes_most + 1 + 8, form.Wave.lead_bytes + form.Wave.overview_bytes);

        plan: Plan = undefined,
        /// The caller's memory for the detail rows, held until the audio is written, and how
        /// many are made.
        rows: []Column = &.{},
        rows_made: usize = 0,
        /// The written file's bytes given so far.
        at: u64 = 0,
        next: enum { head, audio, waveform, rows, pictures_head, picture_head, picture, pad, end } = .head,

        converting: converting.Converting(Mp3) = .{},
        /// The source's bytes held, `held` of them from `base`.
        base: u64 = 0,
        held: usize = 0,
        read_end: bool = false,

        pictures: form_tags.Pictures = .{},
        /// What of the picture being written is still to come, in the source.
        picture_at: u64 = 0,
        picture_left: u64 = 0,

        texts: [form_tags.texts_bytes]u8 = undefined,
        chunk_rows: [converting.chunk_rows]Column = undefined,
        window: [window_bytes]u8 = undefined,
        out: [piece_most]u8 = undefined,

        /// What a step came to.
        pub const Step = union(enum) {
            /// The file's next bytes. They stay as they are until the next step is asked.
            piece: struct { at: u64, bytes: []const u8 },
            /// The file is whole: the pieces given are all of its size.
            done,
            /// No file can be made of what was given: it is dropped, and nothing more asked.
            failed: Failed,
        };

        pub const Failed = enum {
            /// The source ended before what its header, its tags or its pictures name.
            ended_early,
            /// Its bytes could not be read.
            read_failed,
            /// A frame of it does not decode (`converting.decoding.failed`), or a chunk's
            /// frames lie further apart than the window holds.
            undecodable,
            /// It is not the file the plan was of: another header, or tags or pictures of
            /// another size. Any other change is its owner's to find, by the source's size
            /// and time after `done`.
            changed,
        };

        /// A file is to be written from its start. `rows` is room for `plan.rows()`, the
        /// writing's until its end. Sets all that a writing reads, so the memory may hold
        /// anything before.
        pub fn begin(self: *Self, plan: Plan, rows: []Column) void {
            std.debug.assert(rows.len >= plan.rows());
            self.plan = plan;
            self.rows = rows[0..plan.rows()];
            self.rows_made = 0;
            self.at = 0;
            self.next = .head;
            self.converting.begin(plan.header);
            self.base = 0;
            self.held = 0;
            self.read_end = false;
            self.pictures = .{};
            self.picture_at = 0;
            self.picture_left = 0;
        }

        /// The file's waveform, whole once `step` has said `done`.
        pub fn overview(self: *const Self) *const model.waveform.Overview {
            return &self.converting.overview.columns;
        }

        /// The next piece, at most `piece_most` bytes but for the detail rows, which are one
        /// piece of the caller's own memory. The same source, plan and converter give the
        /// same bytes in all.
        pub fn step(self: *Self, source: anytype) Step {
            const bytes = self.made(source) catch |e| return .{ .failed = switch (e) {
                error.ReadFailed => .read_failed,
                error.EndedEarly => .ended_early,
                error.Undecodable => .undecodable,
                error.Changed => .changed,
            } };
            if (bytes.len == 0) {
                std.debug.assert(self.at == self.plan.size());
                return .done;
            }
            defer self.at += bytes.len;
            return .{ .piece = .{ .at = self.at, .bytes = bytes } };
        }

        /// The next piece's bytes; none at the file's end.
        fn made(self: *Self, source: anytype) error{ ReadFailed, EndedEarly, Undecodable, Changed }![]const u8 {
            const layout = &self.plan.layout;
            sections: switch (self.next) {
                .head => {
                    self.next = .audio;
                    return self.head(source);
                },
                .audio => {
                    if (try self.audio(source)) |bytes| return bytes;
                    std.debug.assert(self.at == layout.waveformAt() and self.rows_made == self.rows.len);
                    continue :sections .waveform;
                },
                .waveform => {
                    const lead = form.Wave.lead_bytes;
                    self.out[0..lead].* = layout.waveformHead(.part);
                    // nobody waits for an analysis: peaks alone, and the head says so
                    const whole: []model.waveform.Tinted = @ptrCast(self.out[lead..][0..form.Wave.overview_bytes]);
                    for (whole, self.overview()) |*column, from| column.* = .{ .peak = from.peak, .value = 0 };
                    self.next = .rows;
                    return self.out[0 .. lead + form.Wave.overview_bytes];
                },
                .rows => {
                    self.next = if (layout.pictures == 0) .end else .pictures_head;
                    return std.mem.sliceAsBytes(self.rows);
                },
                .pictures_head => {
                    // the plan's walk gave the frames' length, so it is written before them
                    self.out[0..8].* = layout.picturesHead();
                    const tag = form_tags.picturesTagHead(@intCast(layout.pictures));
                    @memcpy(self.out[8..][0..tag.len], &tag);
                    self.next = .picture_head;
                    return self.out[0 .. 8 + tag.len];
                },
                .picture_head => {
                    const picture = try self.pictures.next(source, self.plan.file_bytes) orelse {
                        if (self.pictures.chunkBytes() != layout.pictures) return error.Changed;
                        continue :sections .pad;
                    };
                    if (self.pictures.chunkBytes() > layout.pictures) return error.Changed;
                    self.picture_at = picture.bytes().offset;
                    self.picture_left = picture.bytes().len;
                    self.next = .picture;
                    return picture.head(self.out[0..form_tags.Picture.head_most]);
                },
                .picture => {
                    const n: usize = @intCast(@min(self.picture_left, self.out.len));
                    if (try source.readAt(self.picture_at, self.out[0..n]) != n) return error.EndedEarly;
                    self.picture_at += n;
                    self.picture_left -= n;
                    if (self.picture_left == 0) self.next = .picture_head;
                    return self.out[0..n];
                },
                .pad => {
                    self.next = .end;
                    if (layout.pictures & 1 == 0) continue :sections .end;
                    self.out[0] = 0;
                    return self.out[0..1];
                },
                .end => return &.{},
            }
        }

        /// Everything before the first sample: the form's head, the tags, `data`'s head.
        fn head(self: *Self, source: anytype) ![]const u8 {
            const plan = &self.plan;
            const layout = &plan.layout;
            const header = header_file.parse(source, self.plan.file_bytes) catch |e| return if (e == error.ReadFailed) error.ReadFailed else error.Changed;
            if (!std.meta.eql(header, plan.header)) return error.Changed;
            const all = self.out[0..@intCast(layout.audioOffset())];
            all[0..form.head_bytes].* = layout.head(plan.source);
            const tags_at = form.head_bytes + 8;
            // read whatever the plan says, so that tags come since are a change too
            const tag = try form_tags.write(source, plan.file_bytes, &self.texts, self.out[tags_at..][0..form_tags.bytes_most]);
            if (tag.len != layout.tags) return error.Changed;
            if (tag.len != 0) {
                all[form.head_bytes..][0..8].* = layout.tagsHead();
                if (tag.len & 1 != 0) all[tags_at + tag.len] = 0;
            }
            all[all.len - 8 ..][0..8].* = layout.dataHead();
            return all;
        }

        /// The next chunk of the audio, its rows kept; null after the last.
        fn audio(self: *Self, source: anytype) !?[]const u8 {
            while (true) {
                const window: decoding.Window = .{ .bytes = self.window[0..self.held], .base = self.base, .file_bytes = self.plan.file_bytes, .read_end = self.read_end };
                switch (self.converting.step(window, &self.out, &self.chunk_rows)) {
                    .made => |chunk| {
                        @memcpy(self.rows[self.rows_made..][0..chunk.rows], self.chunk_rows[0..chunk.rows]);
                        self.rows_made += chunk.rows;
                        return self.out[0 .. chunk.frames * form.frame_bytes];
                    },
                    .wait => try self.fill(source),
                    .lost => return if (self.converting.decoding.failed != null) error.Undecodable else error.EndedEarly,
                    .done => return null,
                }
            }
        }

        /// What the chunks still to make do not want is let go, and more is read.
        fn fill(self: *Self, source: anytype) !void {
            const keep = self.converting.keepFrom();
            if (keep >= self.base + self.held) {
                self.base = keep;
                self.held = 0;
            } else if (keep > self.base) {
                const gone: usize = @intCast(keep - self.base);
                std.mem.copyForwards(u8, self.window[0 .. self.held - gone], self.window[gone..self.held]);
                self.base = keep;
                self.held -= gone;
            }
            const room = self.window[self.held..];
            if (room.len == 0) return error.Undecodable;
            const got = try source.readAt(self.base + self.held, room);
            self.read_end = got < room.len;
            self.held += got;
        }
    };
}

const testing = std.testing;
const tags = @import("../tags.zig");
const build = tags.build;
const Bytes = tags.Bytes;

const NoMp3 = @import("decoding.zig").NoMp3;

/// Too large for a stack.
var writing: Writing(NoMp3) = .{};
var plan_room: Room = .{};
var rows_room: [8192]Column = undefined;

/// A 16-bit stereo WAV of `frames` frames at `rate`, its left a sawtooth, its right the
/// left's negative at half the size, and after its audio the tag `tag`, when it has bytes.
fn wavOf(list: *std.ArrayList(u8), rate: u32, frames: u32, tag: []const u8) !void {
    const a = testing.allocator;
    try list.appendSlice(a, "RIFF\x00\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x02\x00");
    try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, rate)));
    try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, rate * 4)));
    try list.appendSlice(a, "\x04\x00\x10\x00data");
    try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(u32, frames * 4)));
    for (0..frames) |i| {
        const left: i16 = @intCast(@as(i32, @intCast(i * 257 % 65536)) - 32768);
        const right: i16 = @intCast(-@divTrunc(@as(i32, left), 2));
        try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(i16, left)));
        try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToLittle(i16, right)));
    }
    if (tag.len != 0) try build.chunk(list, "id3 ", tag, .little);
}

/// A FLAC's head, 48,000 Hz, 16 bits, stereo, that counts `frames` frames in blocks of 4,096.
fn flacOf(list: *std.ArrayList(u8), frames: u64) !void {
    const a = testing.allocator;
    try list.appendSlice(a, "fLaC\x80\x00\x00\x22\x10\x00\x10\x00\x00\x00\x00\x00\x00\x00");
    try list.appendSlice(a, &std.mem.toBytes(std.mem.nativeToBig(u64, @as(u64, 48_000) << 44 | 1 << 41 | 15 << 36 | frames)));
    try list.appendNTimes(a, 0, 16);
}

/// A tag of a title, `title`, and of two pictures, the second `picture`.
fn tagOf(list: *std.ArrayList(u8), title: []const u8, picture: []const u8) !void {
    const a = testing.allocator;
    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(a);
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(a);
    try body.appendSlice(a, "\x00");
    try body.appendSlice(a, title);
    try build.frame(&frames, "TIT2", body.items);
    try build.frame(&frames, "APIC", "\x00image/png\x00\x04\x00" ++ "\x89PNG a back");
    body.clearRetainingCapacity();
    try body.appendSlice(a, "\x00image/jpeg\x00\x03\x00");
    try body.appendSlice(a, picture);
    try build.frame(&frames, "APIC", body.items);
    try build.tag(list, frames.items);
}

/// Every piece of the file planned of `source`, joined: each where the one before it ended.
fn written(plan: Plan, source: anytype, out: *std.ArrayList(u8)) !void {
    // memory that held something else
    @memset(std.mem.asBytes(&rows_room), 0xA5);
    @memset(&writing.window, 0xA5);
    @memset(&writing.out, 0xA5);
    writing.begin(plan, &rows_room);
    while (true) switch (writing.step(source)) {
        .piece => |piece| {
            try testing.expectEqual(out.items.len, piece.at);
            try testing.expect(piece.bytes.len != 0);
            try out.appendSlice(testing.allocator, piece.bytes);
        },
        .done => break,
        .failed => return error.WritingFailed,
    };
    try testing.expectEqual(plan.size(), out.items.len);
}

/// A source whose bytes the `limit`-th read and those after it do not give.
const Failing = struct {
    bytes: []const u8,
    reads: *u32,
    limit: u32,

    pub fn readAt(self: Failing, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        self.reads.* += 1;
        if (self.reads.* > self.limit) return error.ReadFailed;
        return (Bytes{ .bytes = self.bytes }).readAt(offset, buffer);
    }
};

test "the pieces joined are the file: its head and tags, its audio as the conversion makes it, its waveform, its pictures, each where the layout says" {
    const a = testing.allocator;
    // a picture of more than a piece, whose tag then ends at an odd byte or an even one, as
    // does the title's; the track shorter than a chunk, of many, and of more bytes than the
    // window holds
    for ([_]struct { rate: u32, frames: u32, title: []const u8, picture: usize }{
        .{ .rate = 48_000, .frames = 30_001, .title = "odd", .picture = 100_001 },
        .{ .rate = 44_100, .frames = 30_001, .title = "even", .picture = 100_002 },
        .{ .rate = 96_000, .frames = 77, .title = "short", .picture = 1 },
        .{ .rate = 48_000, .frames = 9_000, .title = "", .picture = 0 },
        .{ .rate = 44_100, .frames = 1_100_000, .title = "long", .picture = 5 },
    }) |case| {
        errdefer std.debug.print("{d} frames at {d} Hz\n", .{ case.frames, case.rate });
        const picture = try a.alloc(u8, case.picture);
        defer a.free(picture);
        for (picture, 0..) |*b, i| b.* = @truncate(i *% 31);
        var tag: std.ArrayList(u8) = .empty;
        defer tag.deinit(a);
        if (case.title.len != 0) try tagOf(&tag, case.title, picture);
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(a);
        try wavOf(&source, case.rate, case.frames, tag.items);
        const from: Bytes = .{ .bytes = source.items };
        const plan = (try planOf(from, source.items.len, 7, &plan_room)).convert;
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(a);
        try written(plan, from, &out);

        // the reader's side of the form
        const file = out.items;
        const mark = (try form.markOf(file[0..form.head_bytes])).?;
        try testing.expectEqual(form.Mark{
            .converter = constants.audio_form.converter_version,
            .source_version = 7,
            .source_rate = case.rate,
            .source_frames = case.frames,
            .frames = plan.layout.frames,
            .after_data = mark.after_data,
            .audio_offset = mark.audio_offset,
        }, mark);
        try testing.expectEqual(file.len, mark.fileBytes());
        try testing.expectEqual(file.len - 8, std.mem.readInt(u32, file[4..8], .little));
        try testing.expect(mark.isDataHead(file[@intCast(mark.dataHeadAt())..][0..8]));
        try testing.expectEqual(form.Wave.Known.part, try form.Wave.check(file[@intCast(mark.waveformAt())..][0..form.Wave.lead_bytes], mark));

        // the audio and the waveform are the conversion's own
        var whole: converting.Converting(NoMp3) = undefined;
        whole.begin(plan.header);
        var chunk: [converting.chunk_bytes]u8 = undefined;
        var rows: [converting.chunk_rows]Column = undefined;
        var at: usize = @intCast(mark.audio_offset);
        var row: u32 = 0;
        const window: decoding.Window = .{ .bytes = source.items, .file_bytes = source.items.len, .read_end = true };
        while (true) switch (whole.step(window, &chunk, &rows)) {
            .made => |made| {
                const n = made.frames * form.frame_bytes;
                try testing.expectEqualSlices(u8, chunk[0..n], file[at..][0..n]);
                at += n;
                if (made.rows != 0) try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(rows[0..made.rows]), file[@intCast(mark.rowAt(row))..][0 .. made.rows * 4]);
                row += made.rows;
            },
            .done => break,
            .wait, .lost => return error.TestUnexpectedResult,
        };
        try testing.expectEqual(mark.waveformAt(), at);
        for (whole.overview.columns, 0..) |column, c| try testing.expectEqualSlices(u8, &.{ column.peak, 0 }, file[@intCast(mark.overviewAt() + c * 2)..][0..2]);
        try testing.expectEqualSlices(Column, &whole.overview.columns, writing.overview());
        try testing.expectEqualSlices(u8, std.mem.sliceAsBytes(writing.rows[0..writing.rows_made]), file[@intCast(mark.rowAt(0))..][0 .. row * 4]);

        // the tags' readers find in it what the source has
        const read: Bytes = .{ .bytes = file };
        const found = try tags.texts(read, file.len, &plan_room.texts);
        if (case.title.len == 0) {
            try testing.expectEqual(form.head_bytes + 8, mark.audio_offset);
            try testing.expectEqual(mark.fileBytes(), mark.picturesAt(true));
        } else try testing.expectEqualStrings(case.title, found.get(&plan_room.texts, .title).?);
        var ours: form_tags.Pictures = .{};
        var theirs: form_tags.Pictures = .{};
        while (try theirs.next(from, source.items.len)) |p| {
            const q = (try ours.next(read, file.len)).?;
            const s = p.bytes();
            const o = q.bytes();
            try testing.expectEqualSlices(u8, source.items[@intCast(s.offset)..][0..@intCast(s.len)], file[@intCast(o.offset)..][0..@intCast(o.len)]);
        }
        try testing.expectEqual(null, try ours.next(read, file.len));

        // and it is itself in the form, so it is not converted again; cut short or grown, or
        // its mark untrue of it, it is not
        try testing.expectEqual(mark, (try planOf(read, file.len, 9, &plan_room)).in_form);
        try testing.expect(try planOf(Bytes{ .bytes = file[0 .. file.len - 2] }, file.len - 2, 9, &plan_room) != .in_form);
        file[@intCast(mark.dataHeadAt())] = 'D';
        try testing.expect(try planOf(read, file.len, 9, &plan_room) != .in_form);
        file[@intCast(mark.dataHeadAt())] = 'd';
        const source_rate = file[56..60];
        std.mem.writeInt(u32, source_rate, 0, .little);
        try testing.expect(try planOf(read, file.len, 9, &plan_room) != .in_form);
        std.mem.writeInt(u32, source_rate, case.rate, .little);
        try out.appendSlice(a, "\x00\x00");
        try testing.expect(try planOf(Bytes{ .bytes = out.items }, out.items.len, 9, &plan_room) != .in_form);
    }
}

test "a WAV that does not say its length is converted as the one that says it, to the file's end" {
    const a = testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try wavOf(&source, 48_000, 9_000, "");
    var files: [2]std.ArrayList(u8) = @splat(.empty);
    defer for (&files) |*file| file.deinit(a);
    for (&files) |*file| {
        const from: Bytes = .{ .bytes = source.items };
        try written((try planOf(from, source.items.len, 7, &plan_room)).convert, from, file);
        @memset(source.items[40..44], 0xFF);
    }
    try testing.expectEqualSlices(u8, files[0].items, files[1].items);
}

test "a source not converted says why, by the shared refusals" {
    const a = testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    const Case = struct { rate: u32 = 44_100, frames: u32 = 100, cut: usize = 0, why: Refusal };
    for ([_]Case{
        .{ .rate = 64_000, .why = .unsupported_rate },
        .{ .cut = 5, .why = .incomplete },
        .{ .frames = 0, .why = .empty },
        // a frame that is less than half a frame at the form's rate
        .{ .rate = 96_000, .frames = 1, .why = .empty },
    }) |case| {
        source.clearRetainingCapacity();
        try wavOf(&source, case.rate, case.frames, "");
        const bytes = source.items[0 .. source.items.len - case.cut];
        try testing.expectEqual(case.why, (try planOf(Bytes{ .bytes = bytes }, bytes.len, 1, &plan_room)).as_it_is);
    }
    // more frames than the form counts, in a file of a header alone
    source.clearRetainingCapacity();
    try flacOf(&source, 1 << 32);
    try testing.expectEqual(Refusal.too_long, (try planOf(Bytes{ .bytes = source.items }, source.items.len, 1, &plan_room)).as_it_is);
    // an MP3 whose encoder counts seven hours of frames in two frames' bytes
    source.clearRetainingCapacity();
    var frame: [417]u8 = .{ 0xFF, 0xFB, 0x90, 0x00 } ++ @as([413]u8, @splat(0));
    frame[36..48].* = "Xing\x00\x00\x00\x01\x00\x0f\x42\x40".*;
    try source.appendSlice(a, &frame);
    @memset(frame[36..48], 0);
    try source.appendSlice(a, &frame);
    try testing.expectEqual(Refusal.incomplete, (try planOf(Bytes{ .bytes = source.items }, source.items.len, 1, &plan_room)).as_it_is);
    const text = "words, and no audio at all";
    try testing.expectEqual(Refusal.unknown_format, (try planOf(Bytes{ .bytes = text }, text.len, 1, &plan_room)).as_it_is);
}

test "a writing fails by name: a read that fails at any place, a source cut short, one of another header than planned, or of tags or pictures of another size, one that does not decode" {
    const a = testing.allocator;
    var tag: std.ArrayList(u8) = .empty;
    defer tag.deinit(a);
    try tagOf(&tag, "a title", "\xff\xd8 a front");
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(a);
    try wavOf(&source, 48_000, 9_000, tag.items);
    const from: Bytes = .{ .bytes = source.items };
    const plan = (try planOf(from, source.items.len, 1, &plan_room)).convert;

    // each read of the whole in turn is the one that fails
    var reads: u32 = 0;
    var all: u32 = 0;
    while (true) : (all += 1) {
        reads = 0;
        writing.begin(plan, &rows_room);
        const failing: Failing = .{ .bytes = source.items, .reads = &reads, .limit = all };
        const end = while (true) switch (writing.step(failing)) {
            .piece => {},
            .done => break null,
            .failed => |why| break why,
        };
        if (end) |why| try testing.expectEqual(.read_failed, why) else break;
    }
    try testing.expect(all > 20);

    const ends = struct {
        fn of(p: Plan, bytes: []const u8) @TypeOf(writing).Failed {
            writing.begin(p, &rows_room);
            while (true) switch (writing.step(Bytes{ .bytes = bytes })) {
                // whatever the source became, nothing is given past the planned size
                .piece => |piece| std.debug.assert(piece.at + piece.bytes.len <= p.size()),
                .done => unreachable,
                .failed => |why| return why,
            };
        }
    }.of;
    // its header still what it was, its audio gone after a while: no tag is there either, so
    // the plan is of a file with none
    var bare: std.ArrayList(u8) = .empty;
    defer bare.deinit(a);
    try wavOf(&bare, 48_000, 9_000, "");
    const bare_plan = (try planOf(Bytes{ .bytes = bare.items }, bare.items.len, 1, &plan_room)).convert;
    try testing.expectEqual(.ended_early, ends(bare_plan, bare.items[0..20_000]));
    // another length; another title, longer; the pictures' type no longer carried
    var other: std.ArrayList(u8) = .empty;
    defer other.deinit(a);
    try wavOf(&other, 48_000, 9_001, "");
    try testing.expectEqual(.changed, ends(bare_plan, other.items));
    try testing.expectEqual(.changed, ends(plan, bare.items));
    // the same title, and a picture grown past the room planned for it
    var grown_tag: std.ArrayList(u8) = .empty;
    defer grown_tag.deinit(a);
    try tagOf(&grown_tag, "a title", &@as([5000]u8, @splat(0xD8)));
    var grown: std.ArrayList(u8) = .empty;
    defer grown.deinit(a);
    try wavOf(&grown, 48_000, 9_000, grown_tag.items);
    var grown_plan = plan;
    grown_plan.file_bytes = grown.items.len;
    try testing.expectEqual(.changed, ends(grown_plan, grown.items));
    // frames that are none
    var flac: std.ArrayList(u8) = .empty;
    defer flac.deinit(a);
    try flacOf(&flac, 9_000);
    try flac.appendNTimes(a, 0, 20_000);
    try testing.expectEqual(.undecodable, ends((try planOf(Bytes{ .bytes = flac.items }, flac.items.len, 1, &plan_room)).convert, flac.items));
    const at = std.mem.indexOf(u8, source.items, "image/jpeg").?;
    source.items[at] = 0;
    try testing.expectEqual(.changed, ends(plan, source.items));
}
