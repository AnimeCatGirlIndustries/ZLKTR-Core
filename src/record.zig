//! Records: the model's values in a fixed layout, for what a device's tree serves and what
//! sync moves. docs/spec/wire.md, Records.
//!
//! A record is its length (`u32`, little endian, the bytes after it), then its fields in a
//! stated order. Integers are little endian at their width; text is a `u16` length and
//! UTF-8 bytes; an optional is a presence byte (0 or 1) and then the value; an enum is its
//! stored number at its tag's width. Nothing is padded and no struct is copied.
//!
//! Growth: a field may be added at a record's end, never anywhere else. A reader of an
//! older layout skips what follows the fields it knows; a reader of a newer one gives an
//! added field its stated default when the record ends before it. Any other change is a
//! new record, not an edit of this one.
//!
//! No allocation, no I/O. A `Writer` writes into the caller's buffer; a `Reader` reads from
//! the caller's buffer, and text it gives is a slice of that buffer, valid while the buffer
//! is. One pass; a length that runs past the buffer is `Malformed`, never followed.
const std = @import("std");

pub const EncodeError = error{
    /// The buffer is too short for the record.
    NoSpace,
    /// A value the record cannot hold: text longer than a `u16` or not UTF-8, an enum this
    /// build has no number for.
    Malformed,
};

pub const DecodeError = error{
    /// Not a record of this layout: cut short, a length past the buffer, a presence byte
    /// that is neither 0 nor 1, text that is not UTF-8.
    Malformed,
};

/// Bytes of a record's length field.
pub const length_bytes = 4;

pub const Writer = struct {
    buffer: []u8,
    at: usize = length_bytes,

    pub fn init(buffer: []u8) EncodeError!Writer {
        if (buffer.len < length_bytes) return error.NoSpace;
        return .{ .buffer = buffer };
    }

    fn put(self: *Writer, bytes: []const u8) EncodeError!void {
        if (bytes.len > self.buffer.len - self.at) return error.NoSpace;
        @memcpy(self.buffer[self.at..][0..bytes.len], bytes);
        self.at += bytes.len;
    }

    pub fn int(self: *Writer, comptime T: type, value: T) EncodeError!void {
        var bytes: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &bytes, value, .little);
        try self.put(&bytes);
    }

    pub fn boolean(self: *Writer, value: bool) EncodeError!void {
        try self.int(u8, @intFromBool(value));
    }

    pub fn text(self: *Writer, value: []const u8) EncodeError!void {
        const len = std.math.cast(u16, value.len) orelse return error.Malformed;
        if (!std.unicode.utf8ValidateSlice(value)) return error.Malformed;
        try self.int(u16, len);
        try self.put(value);
    }

    /// Bytes that need not be text, such as a path: a `u16` length, and they as they are.
    pub fn raw(self: *Writer, value: []const u8) EncodeError!void {
        try self.int(u16, std.math.cast(u16, value.len) orelse return error.Malformed);
        try self.put(value);
    }

    pub fn enumeration(self: *Writer, comptime E: type, value: E) EncodeError!void {
        try self.int(@typeInfo(E).@"enum".tag_type, @backingInt(value));
    }

    /// Finishes the record: writes its length first. The record's bytes, a slice of the
    /// buffer.
    pub fn finish(self: *Writer) []u8 {
        std.mem.writeInt(u32, self.buffer[0..length_bytes], @intCast(self.at - length_bytes), .little);
        return self.buffer[0..self.at];
    }
};

pub const Reader = struct {
    /// The record's fields, after its length.
    fields: []const u8,
    at: usize = 0,

    /// The record at the start of `bytes`, and how many bytes it takes there.
    pub fn init(bytes: []const u8) DecodeError!struct { reader: Reader, len: usize } {
        if (bytes.len < length_bytes) return error.Malformed;
        const len = std.mem.readInt(u32, bytes[0..length_bytes], .little);
        if (len > bytes.len - length_bytes) return error.Malformed;
        return .{ .reader = .{ .fields = bytes[length_bytes..][0..len] }, .len = length_bytes + len };
    }

    /// Whether the record has ended: a field added after its writer's layout is absent and
    /// takes its default.
    pub fn ended(self: *const Reader) bool {
        return self.at == self.fields.len;
    }

    fn take(self: *Reader, n: usize) DecodeError![]const u8 {
        if (n > self.fields.len - self.at) return error.Malformed;
        const bytes = self.fields[self.at..][0..n];
        self.at += n;
        return bytes;
    }

    pub fn int(self: *Reader, comptime T: type) DecodeError!T {
        return std.mem.readInt(T, (try self.take(@sizeOf(T)))[0..@sizeOf(T)], .little);
    }

    pub fn boolean(self: *Reader) DecodeError!bool {
        return switch (try self.int(u8)) {
            0 => false,
            1 => true,
            else => error.Malformed,
        };
    }

    /// Text as a slice of the record's buffer.
    pub fn text(self: *Reader) DecodeError![]const u8 {
        const value = try self.take(try self.int(u16));
        if (!std.unicode.utf8ValidateSlice(value)) return error.Malformed;
        return value;
    }

    /// Bytes that need not be text, as a slice of the record's buffer.
    pub fn raw(self: *Reader) DecodeError![]const u8 {
        return self.take(try self.int(u16));
    }

    /// The enum a stored number names, or null for a number this build does not know: the
    /// caller says what it does then.
    pub fn enumeration(self: *Reader, comptime E: type) DecodeError!?E {
        return std.enums.fromInt(E, try self.int(@typeInfo(E).@"enum".tag_type));
    }
};

const testing = std.testing;

test "a record is its length and its fields, and a reader gives them back" {
    var buffer: [64]u8 = undefined;
    var w = try Writer.init(&buffer);
    try w.int(u32, 0x01020304);
    try w.text("hé");
    try w.boolean(true);
    const bytes = w.finish();
    try testing.expectEqualSlices(u8, &.{ 10, 0, 0, 0, 4, 3, 2, 1, 3, 0, 'h', 0xC3, 0xA9, 1 }, bytes);
    const r = try Reader.init(bytes);
    var reader = r.reader;
    try testing.expectEqual(bytes.len, r.len);
    try testing.expectEqual(@as(u32, 0x01020304), try reader.int(u32));
    try testing.expectEqualStrings("hé", try reader.text());
    try testing.expect(try reader.boolean());
    try testing.expect(reader.ended());
}

test "what does not hold together is malformed, never followed" {
    try testing.expectError(error.Malformed, Reader.init(&.{ 1, 0, 0 }));
    try testing.expectError(error.Malformed, Reader.init(&.{ 9, 0, 0, 0, 1 }));
    var r = (try Reader.init(&.{ 3, 0, 0, 0, 5, 0, 'a' })).reader;
    try testing.expectError(error.Malformed, r.text());
    r = (try Reader.init(&.{ 1, 0, 0, 0, 2 })).reader;
    try testing.expectError(error.Malformed, r.boolean());
    r = (try Reader.init(&.{ 3, 0, 0, 0, 1, 0, 0xFF })).reader;
    try testing.expectError(error.Malformed, r.text());
}

test "a value the record cannot hold, or a buffer too short, is refused" {
    var small: [6]u8 = undefined;
    var w = try Writer.init(&small);
    try testing.expectError(error.NoSpace, w.int(u32, 1));
    var buffer: [16]u8 = undefined;
    w = try Writer.init(&buffer);
    try testing.expectError(error.Malformed, w.text(&.{0xFF}));
}
