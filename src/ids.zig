//! Identities. docs/spec/units.md, Identities.
const std = @import("std");
const constants = @import("constants.zig");

/// What names a row in every library it is copied to: 64 random bits. Made by whoever
/// creates the row, from random bits the caller supplies; the library draws none itself.
pub const Uid = enum(u64) {
    _,

    /// Bytes of a uid written as text: sixteen hexadecimal digits.
    pub const text_bytes = hex_digits;

    pub fn from(bits: u64) Uid {
        return @fromBackingInt(@intCast(bits));
    }
    pub fn value(self: Uid) u64 {
        return @backingInt(self);
    }

    /// The uid as every line, name and record writes it: lower case, most significant
    /// digit first.
    pub fn text(self: Uid) [text_bytes]u8 {
        return hex(self.value());
    }

    /// The uid a text names: exactly sixteen hexadecimal digits of either case and nothing
    /// else, so no sign, prefix or separator. Null for any other text.
    pub fn parse(written: []const u8) ?Uid {
        if (written.len != text_bytes) return null;
        var bits: u64 = 0;
        for (written) |c| bits = bits << 4 | (std.fmt.charToDigit(c, 16) catch return null);
        return from(bits);
    }
};

/// Digits of 64 bits written in hexadecimal.
const hex_digits = 16;

fn hex(bits: u64) [hex_digits]u8 {
    var out: [hex_digits]u8 = undefined;
    for (&out, 0..) |*digit, i| {
        const nibble: u4 = @truncate(bits >> @intCast(4 * (hex_digits - 1 - i)));
        digit.* = "0123456789abcdef"[nibble];
    }
    return out;
}

/// A controller's uid, from the Ethernet address its factory set, which never leaves the
/// unit; this does. The serial number is not used (O32). A
/// constant amount of work; nothing is kept.
pub fn controllerUid(address: *const [constants.device.ethernet_address_bytes]u8) Uid {
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    hash.update(constants.device.uid_context);
    hash.update(address);
    const digest = hash.finalResult();
    return Uid.from(std.mem.readInt(u64, digest[0..8], .little));
}

/// What names a file's audio, whatever the file is called and wherever it lies:
/// audio_key.zig computes it.
pub const AudioKey = enum(u64) {
    _,

    /// Bytes of a key written as text: sixteen lower-case hexadecimal digits.
    pub const text_bytes = hex_digits;

    pub fn from(bits: u64) AudioKey {
        return @fromBackingInt(@intCast(bits));
    }
    pub fn value(self: AudioKey) u64 {
        return @backingInt(self);
    }

    /// The key as it is written in a file's name, most significant digit first.
    pub fn text(self: AudioKey) [text_bytes]u8 {
        return hex(self.value());
    }

    /// The key's first byte: which of the 256 analysis directories its file is in.
    pub fn shard(self: AudioKey) u8 {
        return @truncate(self.value() >> 56);
    }
};

/// A library's change counter: a transaction that writes takes the next value and stamps
/// it on every row it touches. Ordered within one library only.
pub const Rev = u64;

test "a controller's uid is as the vectors say" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/controller_uid.txt"), '\n');
    var cases: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        var address: [constants.device.ethernet_address_bytes]u8 = undefined;
        _ = try std.fmt.hexToBytes(&address, fields.next().?);
        const expected = try std.fmt.parseInt(u64, fields.next().?, 16);
        try std.testing.expectEqual(Uid.from(expected), controllerUid(&address));
        cases += 1;
    }
    try std.testing.expectEqual(@as(u32, 4), cases);
}

test "a key is written as sixteen digits and sharded by its first byte" {
    const key = AudioKey.from(0x0123_4567_89AB_CDEF);
    try std.testing.expectEqualStrings("0123456789abcdef", &key.text());
    try std.testing.expectEqual(@as(u8, 0x01), key.shard());
}

test "a uid is written as sixteen lower-case digits and read from exactly sixteen of either case" {
    const uid = Uid.from(0x0123_4567_89AB_CDEF);
    try std.testing.expectEqualStrings("0123456789abcdef", &uid.text());
    try std.testing.expectEqualStrings("000000000000000f", &Uid.from(0xF).text());
    try std.testing.expectEqual(uid, Uid.parse("0123456789abcdef").?);
    try std.testing.expectEqual(uid, Uid.parse("0123456789ABCDef").?);
    try std.testing.expectEqual(Uid.from(std.math.maxInt(u64)), Uid.parse("ffffffffffffffff").?);
    // not sixteen digits, or not digits: a sign, a prefix, a separator and a space are none
    for ([_][]const u8{
        "",                 "f",                "0123456789abcde",  "0123456789abcdef0",
        "0x23456789abcdef", "+123456789abcdef", "-123456789abcdef", "0123_4567_89abcd",
        "0123456789abcde ", " 123456789abcdef", "0123456789abcdeg",
    }) |text| try std.testing.expectEqual(@as(?Uid, null), Uid.parse(text));
}
