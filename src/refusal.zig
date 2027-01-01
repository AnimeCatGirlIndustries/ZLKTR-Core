//! Why something asked of a device was refused: one closed set, for everything that
//! crosses between devices. docs/spec/model.md, Refusals.
//!
//! A refusal's word is its tag's name, lower case: what a log line says, and what 9P's
//! `error` reply carries, so the two ends say one thing. Numbers are explicit, never
//! reused and never renumbered; each group has room to grow. A number missing from a group
//! was a refusal's that is gone, but for 130, which never was one, and 162, kept for
//! `batch_too_large` (sync-records.md).
const std = @import("std");

pub const Refusal = enum(u16) {
    // 1..: a file and its place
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
    // 96..: an act asked of a deck
    locked = 96,
    /// The deck is heard: playing, or a cue held.
    heard = 97,
    unknown_item = 99,
    no_such_deck = 100,
    // 128..: a library
    no_such_library = 128,
    /// Of what is in a deck's socket too, as `unreadable` and `not_mounted` are: its first
    /// sector is not exFAT's.
    not_exfat = 131,
    /// A library's file that cannot be read or is damaged; and of what is in a socket, that
    /// its first sector could not be read.
    unreadable = 133,
    read_only = 134,
    /// What is in a socket holds exFAT and could not be mounted.
    not_mounted = 139,
    // 160..: sync and transfer
    /// What was named is not as the asker last saw it: a row written since, or a remote
    /// file whose length or version differs from its row.
    changed = 161,
    // 192..: the protocol itself
    malformed = 192,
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
};

test "a refusal goes to its word and back, and an unknown word is no refusal" {
    try std.testing.expectEqualStrings("unsupported_rate", Refusal.unsupported_rate.word());
    try std.testing.expectEqual(@as(?Refusal, .locked), Refusal.fromWord("locked"));
    try std.testing.expectEqual(@as(?Refusal, null), Refusal.fromWord("no_such_word"));
    try std.testing.expectEqual(@as(usize, "unsupported_encoding".len), Refusal.max_word_bytes);
}

test "a refusal in capitals is its word with the parts spaced, the longest whole" {
    var room: [Refusal.max_word_bytes]u8 = undefined;
    try std.testing.expectEqualStrings("NOT EXFAT", Refusal.not_exfat.capitals(&room));
    try std.testing.expectEqualStrings("UNREADABLE", Refusal.unreadable.capitals(&room));
    try std.testing.expectEqualStrings("NOT MOUNTED", Refusal.not_mounted.capitals(&room));
    try std.testing.expectEqualStrings("UNSUPPORTED ENCODING", Refusal.unsupported_encoding.capitals(&room));
}
