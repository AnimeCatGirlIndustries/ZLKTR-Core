//! Identities. docs/spec/units.md, Identities.
const std = @import("std");

/// What names a row in every library it is copied to: 64 random bits. Made by whoever
/// creates the row, from random bits the caller supplies; the library draws none itself.
pub const Uid = enum(u64) {
    _,

    pub fn from(bits: u64) Uid {
        return @fromBackingInt(@intCast(bits));
    }
    pub fn value(self: Uid) u64 {
        return @backingInt(self);
    }
};

/// What names a file's audio, whatever the file is called and wherever it lies:
/// audio_key.zig computes it.
pub const AudioKey = enum(u64) {
    _,

    /// Bytes of a key written as text: sixteen lower-case hexadecimal digits.
    pub const text_bytes = 16;

    pub fn from(bits: u64) AudioKey {
        return @fromBackingInt(@intCast(bits));
    }
    pub fn value(self: AudioKey) u64 {
        return @backingInt(self);
    }

    /// The key as it is written in a file's name, most significant digit first.
    pub fn text(self: AudioKey) [text_bytes]u8 {
        var out: [text_bytes]u8 = undefined;
        for (&out, 0..) |*digit, i| {
            const nibble: u4 = @truncate(self.value() >> @intCast(4 * (text_bytes - 1 - i)));
            digit.* = "0123456789abcdef"[nibble];
        }
        return out;
    }

    /// The key's first byte: which of the 256 analysis directories its file is in.
    pub fn shard(self: AudioKey) u8 {
        return @truncate(self.value() >> 56);
    }
};

/// A library's change counter: a transaction that writes takes the next value and stamps
/// it on every row it touches. Ordered within one library only.
pub const Rev = u64;

test "a key is written as sixteen digits and sharded by its first byte" {
    const key = AudioKey.from(0x0123_4567_89AB_CDEF);
    try std.testing.expectEqualStrings("0123456789abcdef", &key.text());
    try std.testing.expectEqual(@as(u8, 0x01), key.shard());
}
