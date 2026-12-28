//! Why something asked of a device was refused: one closed set, for everything that
//! crosses between devices. docs/spec/model.md, Refusals.
//!
//! A refusal's word is its tag's name, lower case: what a log line says, and what 9P's
//! `error` reply carries, so the two ends say one thing. Numbers are explicit, never
//! reused and never renumbered; each group has room to grow.
const std = @import("std");

pub const Refusal = enum(u16) {
    // 1..: a file and its place
    absolute_path = 1,
    no_stick = 2,
    open_failed = 3,
    read_failed = 4,
    // 32..: a file's format
    unknown_format = 32,
    not_wav = 33,
    not_aiff = 34,
    not_flac = 35,
    unsupported_block = 36,
    incomplete = 37,
    unsupported_encoding = 38,
    unsupported_channels = 39,
    unsupported_rate = 40,
    unsupported_depth = 41,
    empty = 42,
    too_long = 43,
    not_mp3 = 44,
    // 64..: a device's capacity
    out_of_memory = 64,
    busy = 65,
    queue_full = 66,
    // 96..: an act asked of a deck
    locked = 96,
    /// The deck is heard: playing, or a cue held.
    heard = 97,
    not_loadable = 98,
    unknown_item = 99,
    no_such_deck = 100,
    // 128..: a library
    no_such_library = 128,
    /// The library's schema version is one this device does not know, newer or older.
    unknown_schema = 129,
    // 130 is not in use.
    /// Of what is in a deck's socket too, as `unreadable` and `not_mounted` are: its first
    /// sector is not exFAT's.
    not_exfat = 131,
    /// A computer's to say: a deck cannot tell an encrypted drive from any other that is
    /// not exFAT, and says `not_exfat`.
    encrypted = 132,
    /// A library's file that cannot be read or is damaged; and of what is in a socket, that
    /// its first sector could not be read.
    unreadable = 133,
    read_only = 134,
    /// The library's sort keys were made by a fold this device does not have: what was
    /// typed cannot be folded to match them. Sorting still works.
    unknown_fold = 135,
    /// The library holds no audio: what needs audio (its files, a load, a preview, a scan,
    /// a transfer into it) cannot be asked of it.
    no_audio = 136,
    /// The library carries no key, and what was asked needs one.
    no_key = 137,
    /// The file is not a library's: not an SQLite database, or one whose `application_id`
    /// is not `constants.schema.application_id`.
    not_a_library = 138,
    /// What is in a socket holds exFAT and could not be mounted.
    not_mounted = 139,
    // 160..: sync and transfer
    hash_mismatch = 160,
    /// What was named is not as the asker last saw it: a row written since, or a remote
    /// file whose length or version differs from its row.
    changed = 161,
    // 162 is kept for `batch_too_large`, which the library session's branch proposes.
    /// This device cannot keep that play, and it is not to be asked again: it keeps no plays
    /// for that library (a folder served with no database and no tag writer), or the file
    /// has no room for the count and this device may not rewrite it.
    not_kept = 163,
    // 192..: the protocol itself
    malformed = 192,
    unknown_command = 193,
    unsupported_version = 194,
    /// The device asking has not been paired with this one.
    not_paired = 195,
    /// A request names a fid the connection does not hold.
    unknown_fid = 196,
    /// A request's new fid is one the connection already holds.
    fid_in_use = 197,
    /// A walk through a file, or a create in one.
    not_a_directory = 198,
    /// A walk to a name a directory of a device's tree does not hold. Not `unknown_item`,
    /// an item named in a ctl command that a library does not hold.
    no_such_file = 199,
    /// A read or write on a fid not opened, or opened for the other direction.
    not_open = 200,

    /// The longest word, for a caller's buffer.
    pub const max_word_bytes = longest: {
        var n: usize = 0;
        for (std.meta.fieldNames(Refusal)) |name| n = @max(n, name.len);
        break :longest n;
    };

    /// The word: static, valid for the program's life.
    pub fn word(self: Refusal) []const u8 {
        return @tagName(self);
    }

    /// The word as a screen writes it: in capitals, its parts spaced.
    pub fn capitals(self: Refusal, out: *[max_word_bytes]u8) []const u8 {
        const text = self.word();
        for (text, out[0..text.len]) |c, *o| o.* = if (c == '_') ' ' else std.ascii.toUpper(c);
        return out[0..text.len];
    }

    /// The refusal a word names; null for a word that names none (a newer device's).
    /// Work is bounded by the number of cases.
    pub fn fromWord(text: []const u8) ?Refusal {
        return std.meta.stringToEnum(Refusal, text);
    }

    /// The refusal a stored or sent number names; null for one that names none.
    pub fn fromNumber(number: u16) ?Refusal {
        return std.enums.fromInt(Refusal, number);
    }
};

test "a refusal goes to its word and back, and an unknown word is no refusal" {
    try std.testing.expectEqualStrings("unsupported_rate", Refusal.unsupported_rate.word());
    try std.testing.expectEqual(@as(?Refusal, .locked), Refusal.fromWord("locked"));
    try std.testing.expectEqual(@as(?Refusal, null), Refusal.fromWord("no_such_word"));
    try std.testing.expectEqual(@as(?Refusal, .hash_mismatch), Refusal.fromNumber(160));
    try std.testing.expectEqual(@as(?Refusal, .not_kept), Refusal.fromNumber(163));
    try std.testing.expectEqual(@as(?Refusal, null), Refusal.fromNumber(162));
    try std.testing.expectEqual(@as(?Refusal, null), Refusal.fromNumber(0));
    try std.testing.expectEqual(@as(usize, "unsupported_encoding".len), Refusal.max_word_bytes);
}

test "a refusal in capitals is its word with the parts spaced, the longest whole" {
    var room: [Refusal.max_word_bytes]u8 = undefined;
    try std.testing.expectEqualStrings("NOT EXFAT", Refusal.not_exfat.capitals(&room));
    try std.testing.expectEqualStrings("UNREADABLE", Refusal.unreadable.capitals(&room));
    try std.testing.expectEqualStrings("NOT MOUNTED", Refusal.not_mounted.capitals(&room));
    try std.testing.expectEqualStrings("UNSUPPORTED ENCODING", Refusal.unsupported_encoding.capitals(&room));
    try std.testing.expectEqual(@as(?Refusal, .not_mounted), Refusal.fromNumber(139));
}
