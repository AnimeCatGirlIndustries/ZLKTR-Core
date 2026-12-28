//! A library's rows, as values. docs/spec/model.md, Library data.
//!
//! Each struct mirrors one table of the schema: a field is the column of the same name.
//!
//! LIFETIME. These are VIEWS. Every `[]const u8` in a row is borrowed from whoever produced
//! the row (a record being decoded, a database statement being stepped) and is valid only
//! as long as that producer says: until its buffer is reused or its statement is stepped.
//! A row owns nothing and frees nothing. To keep a row, copy what it points to into memory
//! of your own. A row is never put in a ring or a published value: what crosses threads
//! is a fixed-size value with no slice in it.
//!
//! Text is UTF-8 bytes. A path is bytes, compared as bytes, never interpreted.
//!
//! PROVISIONAL throughout, where docs/open.md says so: the item's shape (O3), the key
//! (O7).
const std = @import("std");
const constants = @import("../constants.zig");
const units = @import("../units.zig");
const ids = @import("../ids.zig");
const enums = @import("enums.zig");

const Uid = ids.Uid;
const AudioKey = ids.AudioKey;
const Rev = ids.Rev;
const Frames = units.Frames;
const WallMs = units.WallMs;
const SessionMs = units.SessionMs;
const MicroBpm = units.MicroBpm;
const Colour = units.Colour;

pub const Library = struct {
    uid: Uid,
    kind: enums.LibraryKind,
    name: []const u8,
    colour: ?Colour,
    rev: Rev,
};

pub const Root = struct {
    uid: Uid,
    volume: ?[]const u8,
    path: []const u8,
    label: ?[]const u8,
    scanned_ms: ?WallMs,
};

pub const File = struct {
    audio_key: AudioKey,
    root: Uid,
    /// Relative to its root; bytes, exactly as the holder's file system gives them.
    path: []const u8,
    size_bytes: u64,
    mtime_ms: WallMs,
    container: enums.Container,
    encoding: enums.Encoding,
    rate_hz: u32,
    channels: u8,
    depth_bits: u8,
    bitrate_kbps: ?u16,
    frames: Frames,
    /// The audio region, which the key was made of: where it begins in the file, and its bytes.
    region_offset: u64,
    region_bytes: u64,
    analysis: enums.Analysis,
    missing: bool,

    /// `track.quality` of this file: higher is better, and any lossless file is above
    /// any lossy one.
    pub fn quality(self: *const File) u32 {
        return qualityOf(self.encoding, self.depth_bits, self.rate_hz, self.bitrate_kbps);
    }
};

/// `File.quality`, of a file with no row.
pub fn qualityOf(encoding: enums.Encoding, depth_bits: u8, rate_hz: u32, bitrate_kbps: ?u16) u32 {
    return switch (encoding) {
        .pcm, .flac, .alac => constants.schema.quality_lossless_base +
            @as(u32, depth_bits) * constants.schema.quality_depth_weight +
            rate_hz / 1000,
        .mp3, .aac => bitrate_kbps orelse 0,
    };
}

pub const Track = struct {
    uid: Uid,
    kind: enums.ItemKind,
    title: []const u8,
    artist: []const u8,
    album: []const u8,
    genre: []const u8,
    label: []const u8,
    remixer: []const u8,
    comment: []const u8,
    year: ?u16,
    /// For a column and a screen. What a deck plays by is the track's grid.
    tempo_micro_bpm: ?MicroBpm,
    /// PROVISIONAL: the cases and their order are undecided; stored as its number.
    key: ?u8,
    /// Thousandths of a decibel; the deck's loader makes its linear gain from it.
    gain_mdb: ?i32,
    frames: ?Frames,
    rate_hz: ?u32,
    colour: ?Colour,
    rating: enums.Rating,
    added_ms: ?WallMs,
    content: enums.Content,
    quality: u32,
    variation_group: ?Uid,
    variation_kind: enums.VariationKind,
    variation_label: ?[]const u8,
    variation_rank: u16,
    variation_pinned: bool,
    play_count: u32,
    last_played_rev: ?Rev,
    last_played_ms: ?WallMs,
    /// As last worked out by a device with a clock.
    rotation: enums.Rotation,
};

/// Stem `stem` of a track: one audio file. A plain file is stem 0 alone.
pub const Stem = struct {
    /// 0 to `constants.stems.max - 1`.
    stem: u8,
    file: AudioKey,
    name: ?[]const u8,

    pub fn valid(self: *const Stem) bool {
        return self.stem < constants.stems.max;
    }
};

/// One defined point of a track.
pub const Point = struct {
    kind: enums.PointKind,
    /// Which hot cue or loop; 0 for the cue.
    slot: u8,
    frame: Frames,
    /// A loop's end, the first frame not in it; null for a cue or a hot cue.
    end_frame: ?Frames,
    /// The palette's swatch it is drawn in: role `swatch_<n>`.
    swatch: ?u8,
    /// What the source gave, which a palette change re-maps from.
    colour: ?Colour,
    name: ?[]const u8,

    /// A point's shape, typed: what its kind, slot and end frame say together.
    pub const Where = union(enums.PointKind) {
        cue: Frames,
        hot_cue: struct { slot: u8, frame: Frames },
        loop: struct { slot: u8, in: Frames, out: Frames },
    };

    /// The row's shape as a union, or null when its columns do not make one (a loop with
    /// no end, a cue or hot cue with one). Whether it lies inside its track is `valid`'s.
    pub fn where(self: *const Point) ?Where {
        return switch (self.kind) {
            .cue => if (self.end_frame == null) .{ .cue = self.frame } else null,
            .hot_cue => if (self.end_frame == null) .{ .hot_cue = .{ .slot = self.slot, .frame = self.frame } } else null,
            .loop => if (self.end_frame) |end| .{ .loop = .{ .slot = self.slot, .in = self.frame, .out = end } } else null,
        };
    }

    /// What a point must be to be one, in a track `length` frames long.
    pub fn valid(self: *const Point, length: Frames) bool {
        const slots: u8 = switch (self.kind) {
            .cue => 1,
            .hot_cue => constants.points.hot_cues,
            .loop => constants.points.loops,
        };
        if (self.slot >= slots or self.frame >= length) return false;
        if (self.swatch) |s| if (s >= constants.palette.swatches) return false;
        return switch (self.kind) {
            .cue, .hot_cue => self.end_frame == null,
            .loop => if (self.end_frame) |end| end > self.frame and end <= length else false,
        };
    }
};

pub const List = struct {
    uid: Uid,
    parent: ?Uid,
    kind: enums.ListKind,
    name: []const u8,
    position: u32,
    /// A filter view's expression, in the filter grammar.
    filter: ?[]const u8,
    /// The library's `rev` when a filter's matches were last worked out.
    materialised_rev: ?Rev,
    sort: ?enums.SortColumn,
    descending: bool,
};

pub const Tag = struct { uid: Uid, name: []const u8, colour: ?Colour };

pub const Session = struct {
    uid: Uid,
    device: ?Uid,
    name: []const u8,
    /// Null when a device with no clock wrote the session and none has dated it since.
    started_ms: ?WallMs,
    length_ms: ?u32,
};

pub const Play = struct {
    uid: Uid,
    session: Uid,
    track: Uid,
    deck: u8,
    loaded_at_ms: SessionMs,
    started_at_ms: ?SessionMs,
    ended_at_ms: ?SessionMs,
    /// For how long it moved.
    played_ms: u32,
    /// For how long it moved while on air, by `heard_basis`; null when on air was unknown.
    heard_ms: ?u32,
    heard_basis: enums.OnAirBasis,
    from_frame: ?Frames,
    to_frame: ?Frames,
    tempo_micro_bpm: ?MicroBpm,
    key_shift: i8,
    counted: bool,

    /// Whether a load heard `heard_ms` in total counts as a play: at least
    /// `constants.play.counted_heard_ms`. A device that reads no mixer knows nothing of
    /// "heard" (`heard_ms` null) and goes by how long the track moved, `played_ms`, so a
    /// track playing muted counts there. The caller sums what was heard
    /// in parts. One rule, so a deck and a desktop count alike.
    pub fn counts(played_ms: u32, heard_ms: ?u32) bool {
        return (heard_ms orelse played_ms) >= constants.play.counted_heard_ms;
    }
};

/// One row of a browser's screen: a track and what is worked out as it is read. A view,
/// as the track in it is.
pub const Listing = struct {
    track: Track,
    /// The running session has a counted play of it.
    played_this_session: bool,
    /// The other members of its variation group.
    variations: u16,
    notes: u16,
    has_row_waveform: bool,
};

pub const Note = struct {
    uid: Uid,
    target_kind: enums.NoteTarget,
    target: Uid,
    frame: ?Frames,
    body: []const u8,
    created_ms: ?WallMs,
    edited_ms: ?WallMs,
};

const testing = std.testing;

fn fileOf(encoding: enums.Encoding, depth: u8, rate: u32, kbps: ?u16) File {
    return .{
        .audio_key = .from(0),
        .root = .from(0),
        .path = "",
        .size_bytes = 0,
        .mtime_ms = .from(0),
        .container = .wav,
        .encoding = encoding,
        .rate_hz = rate,
        .channels = 2,
        .depth_bits = depth,
        .bitrate_kbps = kbps,
        .frames = 0,
        .region_offset = 0,
        .region_bytes = 0,
        .analysis = .none,
        .missing = false,
    };
}

test "the poorly encoded copy never outranks a lossless one" {
    const flac = fileOf(.flac, 16, 44_100, null).quality();
    const hires = fileOf(.pcm, 24, 96_000, null).quality();
    const mp3 = fileOf(.mp3, 0, 44_100, 320).quality();
    try testing.expectEqual(@as(u32, 1_016_044), flac);
    try testing.expect(hires > flac and flac > mp3);
    try testing.expectEqual(@as(u32, 320), mp3);
}

test "a point is one of the set, inside its track" {
    const hot: Point = .{ .kind = .hot_cue, .slot = 7, .frame = 999, .end_frame = null, .swatch = 15, .colour = null, .name = null };
    try testing.expect(hot.valid(1000));
    try testing.expect(!hot.valid(999));
    var bad = hot;
    bad.slot = 8;
    try testing.expect(!bad.valid(1000));
    bad = hot;
    bad.swatch = 16;
    try testing.expect(!bad.valid(1000));
    const loop: Point = .{ .kind = .loop, .slot = 0, .frame = 0, .end_frame = 1000, .swatch = null, .colour = null, .name = null };
    try testing.expect(loop.valid(1000));
    var empty = loop;
    empty.end_frame = 0;
    try testing.expect(!empty.valid(1000));
    empty.end_frame = null;
    try testing.expect(!empty.valid(1000));
}

test "a load counts as a play once heard 30 s in total; with nothing known of heard, by how long it moved" {
    try testing.expect(!Play.counts(60_000, 29_999));
    try testing.expect(Play.counts(60_000, 30_000));
    // heard in parts: the caller's sum
    try testing.expect(Play.counts(90_000, 12_000 + 18_000));
    // moved on headphones only: heard none
    try testing.expect(!Play.counts(120_000, 0));
    // no mixer read
    try testing.expect(!Play.counts(29_999, null));
    try testing.expect(Play.counts(30_000, null));
}
