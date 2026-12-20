//! The enums that are stored in a database or sent between devices.
//! docs/spec/model.md, Stored enums.
//!
//! Each has an explicit number a case. A case is never renumbered and a number is never
//! reused: a database and a wire outlive a build. A new case takes the next number. The
//! test at the end pins every case to its number; a change that fails it has broken every
//! drive already written.
//!
//! A value read from a drive or a wire is turned into its enum with `fromStored`, which
//! gives null for a number this build does not know (a newer device's): the reader says
//! what it does then. Nothing here assumes a number it reads is a case.
const std = @import("std");
const constants = @import("../constants.zig");

/// The enum a stored number names; null for a number that names no case of this build.
pub fn fromStored(comptime E: type, number: @typeInfo(E).@"enum".tag_type) ?E {
    return std.enums.fromInt(E, number);
}

pub const LibraryKind = enum(u8) {
    /// A computer's own library: several roots, its files on its own disks.
    local = 0,
    /// A stick or disk carried between computers and decks: one root.
    drive = 1,
    /// A library a server holds: rows and checksums, and no audio at all. Every file of
    /// it is known by its keys and never present.
    remote = 2,
};

/// What a deck loads. PROVISIONAL: the deck's deck-kinds plan (docs/open.md, O3).
pub const ItemKind = enum(u8) { stem_set = 0, deck_program = 1 };

pub const Container = enum(u8) { wav = 0, aiff = 1, flac = 2, mp3 = 3, m4a = 4 };
pub const Encoding = enum(u8) { pcm = 0, flac = 1, mp3 = 2, aac = 3, alac = 4 };

/// How much of a file's analysis exists.
pub const Analysis = enum(u8) { none = 0, partial = 1, complete = 2 };

pub const PointKind = enum(u8) { cue = 0, hot_cue = 1, loop = 2 };

/// What a track has of a beat grid.
pub const GridState = enum(u8) {
    /// Nothing: the track can neither follow nor lead.
    none = 0,
    /// A tempo and no beat's place.
    tempo = 1,
    /// Anchors: every beat has a place.
    grid = 2,
};

pub const ListKind = enum(u8) { folder = 0, playlist = 1, filter = 2 };
pub const NoteTarget = enum(u8) { track = 0, session = 1, play = 2, list = 3 };

/// A kind of device. Grows by a case: another player.
pub const DeviceKind = enum(u8) {
    desktop = 0,
    xdj_xz = 1,
    /// The remote link: it syncs lists and starts and ends sessions, and holds no file,
    /// only checksums.
    server = 2,
};

pub const Content = enum(u8) { unknown = 0, clean = 1, explicit = 2 };

/// The order is the rank's: an original leads a remix.
pub const VariationKind = enum(u8) {
    original = 0,
    remix = 1,
    edit = 2,
    instrumental = 3,
    acapella = 4,
    stems = 5,
    other = 6,
};

pub const Rating = enum(u8) { unrated = 0, one = 1, two = 2, three = 3, four = 4, five = 5 };

/// How often a track has been played lately, in flames.
pub const Rotation = enum(u8) { cold = 0, one = 1, two = 2, three = 3 };

/// A column a browser sorts by. A sort is this and a direction: data, not a fixed list
/// of sorts.
pub const SortColumn = enum(u8) {
    title = 0,
    artist = 1,
    album = 2,
    genre = 3,
    tempo = 4,
    key = 5,
    rating = 6,
    added = 7,
    play_count = 8,
    last_played = 9,
};

/// What a browser may be told to hide. Nothing is changed or deleted by it.
pub const Hide = enum(u8) { played = 0, variations = 1, explicit = 2 };
pub const Hidden = std.EnumSet(Hide);

/// The algorithm of a library's public key, stored before the key's bytes. A library with
/// no key stores neither.
pub const KeyAlgorithm = enum(u8) {
    /// Ed25519: a 32-byte public key that signs.
    ed25519 = 1,

    /// The key's length in bytes.
    pub fn publicBytes(self: KeyAlgorithm) usize {
        return switch (self) {
            .ed25519 => 32,
        };
    }
};

test "every key algorithm's public key fits a library's field" {
    for (std.enums.values(KeyAlgorithm)) |algorithm| {
        try std.testing.expect(algorithm.publicBytes() <= constants.schema.sign_key_max_bytes);
    }
}

/// Whether a deck is heard, and so whether a play was. `unknown` on a device that cannot
/// tell.
pub const OnAir = enum(u8) { unknown = 0, yes = 1, no = 2 };

/// What `OnAir` was judged from. Stored beside what depends on it, so a fuller basis
/// later does not change what an old record meant.
pub const OnAirBasis = enum(u8) {
    /// Nothing: the device reads no mixer.
    none = 0,
    /// The channel's fader is not at its bottom, and nothing else is known.
    fader_up = 1,
    /// No mixer lies between the deck and the outputs: a deck that plays is heard.
    direct = 2,
};

// ---------------------------------------------------------------------------------------

fn pin(comptime E: type, comptime cases: anytype) !void {
    const info = @typeInfo(E).@"enum";
    try std.testing.expectEqual(info.field_names.len, cases.len);
    inline for (cases, 0..) |case, i| {
        try std.testing.expectEqualStrings(case[0], info.field_names[i]);
        try std.testing.expectEqual(@as(comptime_int, case[1]), info.field_values[i]);
    }
}

test "every stored case keeps its number" {
    try pin(LibraryKind, .{ .{ "local", 0 }, .{ "drive", 1 }, .{ "remote", 2 } });
    try pin(ItemKind, .{ .{ "stem_set", 0 }, .{ "deck_program", 1 } });
    try pin(Container, .{ .{ "wav", 0 }, .{ "aiff", 1 }, .{ "flac", 2 }, .{ "mp3", 3 }, .{ "m4a", 4 } });
    try pin(Encoding, .{ .{ "pcm", 0 }, .{ "flac", 1 }, .{ "mp3", 2 }, .{ "aac", 3 }, .{ "alac", 4 } });
    try pin(Analysis, .{ .{ "none", 0 }, .{ "partial", 1 }, .{ "complete", 2 } });
    try pin(PointKind, .{ .{ "cue", 0 }, .{ "hot_cue", 1 }, .{ "loop", 2 } });
    try pin(GridState, .{ .{ "none", 0 }, .{ "tempo", 1 }, .{ "grid", 2 } });
    try pin(ListKind, .{ .{ "folder", 0 }, .{ "playlist", 1 }, .{ "filter", 2 } });
    try pin(NoteTarget, .{ .{ "track", 0 }, .{ "session", 1 }, .{ "play", 2 }, .{ "list", 3 } });
    try pin(DeviceKind, .{ .{ "desktop", 0 }, .{ "xdj_xz", 1 }, .{ "server", 2 } });
    try pin(Content, .{ .{ "unknown", 0 }, .{ "clean", 1 }, .{ "explicit", 2 } });
    try pin(VariationKind, .{ .{ "original", 0 }, .{ "remix", 1 }, .{ "edit", 2 }, .{ "instrumental", 3 }, .{ "acapella", 4 }, .{ "stems", 5 }, .{ "other", 6 } });
    try pin(Rating, .{ .{ "unrated", 0 }, .{ "one", 1 }, .{ "two", 2 }, .{ "three", 3 }, .{ "four", 4 }, .{ "five", 5 } });
    try pin(Rotation, .{ .{ "cold", 0 }, .{ "one", 1 }, .{ "two", 2 }, .{ "three", 3 } });
    try pin(SortColumn, .{ .{ "title", 0 }, .{ "artist", 1 }, .{ "album", 2 }, .{ "genre", 3 }, .{ "tempo", 4 }, .{ "key", 5 }, .{ "rating", 6 }, .{ "added", 7 }, .{ "play_count", 8 }, .{ "last_played", 9 } });
    try pin(Hide, .{ .{ "played", 0 }, .{ "variations", 1 }, .{ "explicit", 2 } });
    try pin(KeyAlgorithm, .{.{ "ed25519", 1 }});
    try pin(OnAir, .{ .{ "unknown", 0 }, .{ "yes", 1 }, .{ "no", 2 } });
    try pin(OnAirBasis, .{ .{ "none", 0 }, .{ "fader_up", 1 }, .{ "direct", 2 } });
}

test "a stored number that names no case is not an enum" {
    try std.testing.expectEqual(@as(?Container, .flac), fromStored(Container, 2));
    try std.testing.expectEqual(@as(?Container, null), fromStored(Container, 200));
}
