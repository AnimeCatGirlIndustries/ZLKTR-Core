//! Identities. docs/spec/units.md, Identities.
const std = @import("std");
const constants = @import("constants.zig");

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

/// A controller's uid, from the values its factory set: its Ethernet address and its serial
/// number exactly as the boot loader's environment holds them. The two never leave the
/// unit; this does. `SerialTooLong` for a serial of more than 65,535 bytes. A constant
/// amount of work for a serial of a given length; nothing is kept.
pub fn controllerUid(address: *const [constants.device.ethernet_address_bytes]u8, serial: []const u8) error{SerialTooLong}!Uid {
    const len = std.math.cast(u16, serial.len) orelse return error.SerialTooLong;
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    hash.update(constants.device.uid_context);
    hash.update(address);
    var len_bytes: [2]u8 = undefined;
    std.mem.writeInt(u16, &len_bytes, len, .little);
    hash.update(&len_bytes);
    hash.update(serial);
    const digest = hash.finalResult();
    return Uid.from(std.mem.readInt(u64, digest[0..8], .little));
}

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

test "a controller's uid is as the vectors say" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/controller_uid.txt"), '\n');
    var cases: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, line, ' ');
        var address: [constants.device.ethernet_address_bytes]u8 = undefined;
        _ = try std.fmt.hexToBytes(&address, fields.next().?);
        const serial_hex = fields.next().?;
        var serial_buffer: [64]u8 = undefined;
        const serial = if (std.mem.eql(u8, serial_hex, "-")) serial_buffer[0..0] else try std.fmt.hexToBytes(&serial_buffer, serial_hex);
        const expected = try std.fmt.parseInt(u64, fields.next().?, 16);
        try std.testing.expectEqual(Uid.from(expected), try controllerUid(&address, serial));
        cases += 1;
    }
    try std.testing.expectEqual(@as(u32, 6), cases);
}

test "a serial too long for its length field is refused" {
    const address: [constants.device.ethernet_address_bytes]u8 = @splat(0);
    var long: [70_000]u8 = undefined;
    @memset(&long, 'x');
    try std.testing.expectError(error.SerialTooLong, controllerUid(&address, &long));
}

test "a key is written as sixteen digits and sharded by its first byte" {
    const key = AudioKey.from(0x0123_4567_89AB_CDEF);
    try std.testing.expectEqualStrings("0123456789abcdef", &key.text());
    try std.testing.expectEqual(@as(u8, 0x01), key.shard());
}
