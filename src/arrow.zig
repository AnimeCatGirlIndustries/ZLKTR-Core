//! An Arrow file of one record batch: whole numbers and text by column, written in one go and
//! read a value at a time. docs/spec/store.md, "The profile", says what of Arrow's form is
//! written and read; every other file is refused and never guessed at.
//!
//! A table's columns are an enum: each case a column, its tag the column's name, in their
//! order, with `pub fn column(self) Column` for what it holds. Nothing here opens a file or
//! allocates. The bytes go out through the caller's `sink.writeAll(bytes)` and come in through
//! its `source.readAt(offset, buffer)`, as a file's readers here are shaped.
const std = @import("std");
const constants = @import("constants.zig").arrow;
const Span = @import("units.zig").Span;

pub const Type = enum {
    u8,
    u16,
    u32,
    u64,
    /// UTF-8.
    text,
    /// Any bytes: a name as a file system gave it.
    bytes,

    fn width(self: Type) ?u4 {
        return switch (self) {
            .u8 => 1,
            .u16 => 2,
            .u32 => 4,
            .u64 => 8,
            .text, .bytes => null,
        };
    }
};

pub const Column = struct {
    holds: Type,
    /// Whether a row may have none.
    absent: bool = false,
};

const mark = "ARROW1";
/// The footer's length and the mark, which end the file.
const tail_bytes = 4 + mark.len;
const batch_at = 8;
const align_bytes = 8;
const prefix_bytes = 8;
const end_of_stream = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0, 0, 0, 0 };

// Arrow's numbers, from format/Schema.fbs and Message.fbs.
const version_5 = 4;
const header_schema = 1;
const header_batch = 3;
const type_int = 2;
const type_binary = 4;
const type_utf8 = 5;
/// The one key of a schema's own metadata that is written and read.
const form_key = "zlktr";

fn aligned(n: u64) u64 {
    return std.mem.alignForward(u64, n, align_bytes);
}

pub fn Table(comptime Field: type) type {
    const fields = std.enums.values(Field);
    if (fields.len == 0 or fields.len > constants.columns_most) @compileError("a table has 1 to columns_most columns");

    return struct {
        const Self = @This();

        rows: u32,
        places: std.enums.EnumArray(Field, Place),

        /// Where a column lies, from the source's first byte.
        const Place = struct {
            /// A bit a row, where any row has none.
            present: ?u64,
            /// The numbers; for a text its offsets, one more than there are rows.
            values: u64,
            /// A text's own bytes.
            body: Span,
        };

        /// What a table comes to, counted before it is written.
        pub const Sizes = struct {
            rows: u32,
            absent: std.enums.EnumArray(Field, u32),
            body: std.enums.EnumArray(Field, u32),

            fn of(self: *const Sizes, field: Field) [3]u64 {
                const present = if (self.absent.get(field) == 0) 0 else std.math.divCeil(u64, self.rows, 8) catch unreachable;
                return if (field.column().holds.width()) |w|
                    .{ present, @as(u64, self.rows) * w, 0 }
                else
                    .{ present, (@as(u64, self.rows) + 1) * 4, self.body.get(field) };
            }

            fn bodyBytes(self: *const Sizes) u64 {
                var sum: u64 = 0;
                for (fields) |field| for (self.of(field)) |n| {
                    sum += aligned(n);
                };
                return sum;
            }
        };

        /// Counts what `values` has. `values` gives the same, asked any number of times, by
        /// `number(field, row) ?u64` and `text(field, row) ?[]const u8`; null for none, which
        /// only a column that may be absent has. A number fits its column. `TooLong`: more rows
        /// than `rows_most`, or a column whose texts are 2 GiB or more, which no reader opens.
        pub fn measure(values: anytype, rows: u32) error{TooLong}!Sizes {
            if (rows > constants.rows_most) return error.TooLong;
            var sizes: Sizes = .{ .rows = rows, .absent = .initFill(0), .body = .initFill(0) };
            for (fields) |field| {
                const column = field.column();
                var none: u32 = 0;
                var body: u64 = 0;
                for (0..rows) |i| {
                    const row: u32 = @intCast(i);
                    if (column.holds.width() != null) {
                        if (values.number(field, row) == null) none += 1;
                    } else if (values.text(field, row)) |bytes| {
                        body += bytes.len;
                        if (body > std.math.maxInt(i32)) return error.TooLong;
                    } else none += 1;
                }
                std.debug.assert(none == 0 or column.absent);
                sizes.absent.set(field, none);
                sizes.body.set(field, @intCast(body));
            }
            return sizes;
        }

        /// The whole file, in order. `form` says what the columns mean, and a reader that wants
        /// another refuses it. `sizes` is what `measure` gave of the same values. `scratch` is
        /// at least `constants.arrow.metadata_bytes`, and is not kept.
        /// Gives how many bytes the file has.
        pub fn write(sink: anytype, values: anytype, sizes: *const Sizes, comptime form: []const u8, scratch: *[constants.metadata_bytes]u8) !u64 {
            comptime {
                var names: usize = 0;
                for (fields) |field| names += @tagName(field).len;
                if (roomOf(fields.len, names, form.len) > constants.metadata_bytes) @compileError("the columns' names and the form's do not fit a file's head");
            }
            var out: Out(@TypeOf(sink)) = .{ .sink = sink };
            try out.put(mark ++ [_]u8{ 0, 0 });

            const schema = message(scratch, header_schema, 0, form, sizes);
            try out.put(schema);
            const block_at = out.count;
            const body_bytes = sizes.bodyBytes();
            const batch = message(scratch, header_batch, body_bytes, form, sizes);
            try out.put(batch);
            const metadata: u32 = @intCast(batch.len);

            for (fields) |field| try putColumn(&out, values, field, sizes);
            std.debug.assert(out.count == block_at + metadata + body_bytes);
            try out.put(&end_of_stream);

            var b: Builder = .{ .buf = scratch };
            const footer = b.table(b.hold(), &.{ .{ .int16 = version_5 }, .ref, .ref, .ref });
            b.structs(footer[2], 0);
            b.structs(footer[3], 1);
            b.int(u64, block_at);
            b.int(u32, metadata);
            b.int(u32, 0);
            b.int(u64, body_bytes);
            putSchema(&b, footer[1], form);
            const bytes = b.done();
            try out.put(bytes);
            var end: [tail_bytes]u8 = undefined;
            std.mem.writeInt(u32, end[0..4], @intCast(bytes.len), .little);
            end[4..].* = mark.*;
            try out.put(&end);
            try out.flush();
            return out.count;
        }

        /// A message with its prefix and padding, a slice of `scratch`.
        fn message(scratch: *[constants.metadata_bytes]u8, header: u8, body_bytes: u64, form: []const u8, sizes: *const Sizes) []const u8 {
            var b: Builder = .{ .buf = scratch[prefix_bytes..] };
            const table = b.table(b.hold(), &.{ .{ .int16 = version_5 }, .{ .int8 = header }, .ref, .{ .int64 = body_bytes } });
            switch (header) {
                header_schema => putSchema(&b, table[2], form),
                else => {
                    const batch = b.table(table[2], &.{ .{ .int64 = sizes.rows }, .ref, .ref });
                    b.structs(batch[1], fields.len);
                    for (fields) |field| {
                        b.int(u64, sizes.rows);
                        b.int(u64, sizes.absent.get(field));
                    }
                    comptime var buffers: u32 = 0;
                    inline for (fields) |field| buffers += if (comptime field.column().holds.width() == null) 3 else 2;
                    b.structs(batch[2], buffers);
                    var at: u64 = 0;
                    for (fields) |field| {
                        const lens = sizes.of(field);
                        const count: usize = if (field.column().holds.width() == null) 3 else 2;
                        for (lens[0..count]) |n| {
                            b.int(u64, at);
                            b.int(u64, n);
                            at += aligned(n);
                        }
                    }
                },
            }
            const len = b.done().len;
            scratch[0..4].* = @splat(0xFF);
            std.mem.writeInt(u32, scratch[4..8], @intCast(len), .little);
            return scratch[0 .. prefix_bytes + len];
        }

        fn putSchema(b: *Builder, from: u32, form: []const u8) void {
            const schema = b.table(from, &.{ .none, .ref, .ref });
            b.list(schema[1], fields.len);
            const first = b.len;
            for (fields) |_| b.int(u32, 0);
            for (fields, 0..) |field, i| {
                const column = field.column();
                const table = b.table(first + 4 * @as(u32, @intCast(i)), &.{
                    .ref,
                    .{ .int8 = @intFromBool(column.absent) },
                    .{ .int8 = switch (column.holds) {
                        .text => type_utf8,
                        .bytes => type_binary,
                        else => type_int,
                    } },
                    .ref,
                    .none,
                    .ref,
                });
                b.string(table[0], @tagName(field));
                _ = if (column.holds.width()) |w| b.table(table[3], &.{.{ .int32 = @as(u32, w) * 8 }}) else b.table(table[3], &.{});
                b.list(table[5], 0);
            }
            b.list(schema[2], 1);
            const pair = b.table(b.hold(), &.{ .ref, .ref });
            b.string(pair[0], form_key);
            b.string(pair[1], form);
        }

        fn putColumn(out: anytype, values: anytype, field: Field, sizes: *const Sizes) !void {
            const width = field.column().holds.width();
            const rows = sizes.rows;
            if (sizes.absent.get(field) != 0) {
                var row: u32 = 0;
                while (row < rows) {
                    var byte: u8 = 0;
                    for (0..@min(8, rows - row)) |bit| {
                        const there = if (width != null) values.number(field, row) != null else values.text(field, row) != null;
                        byte |= @as(u8, @intFromBool(there)) << @intCast(bit);
                        row += 1;
                    }
                    try out.put(&.{byte});
                }
                try out.pad();
            }
            if (width) |w| {
                for (0..rows) |i| {
                    const value = values.number(field, @intCast(i)) orelse 0;
                    std.debug.assert(w == 8 or value >> @intCast(@as(u7, w) * 8) == 0);
                    var le: [8]u8 = undefined;
                    std.mem.writeInt(u64, &le, value, .little);
                    try out.put(le[0..w]);
                }
                return out.pad();
            }
            var at: u32 = 0;
            for (0..@as(usize, rows) + 1) |i| {
                var le: [4]u8 = undefined;
                std.mem.writeInt(u32, &le, at, .little);
                try out.put(&le);
                if (i < rows) if (values.text(field, @intCast(i))) |bytes| {
                    at += @intCast(bytes.len);
                };
            }
            std.debug.assert(at == sizes.body.get(field));
            try out.pad();
            for (0..rows) |i| if (values.text(field, @intCast(i))) |bytes| try out.put(bytes);
            try out.pad();
        }

        pub const OpenError = error{
            ReadFailed,
            /// A whole Arrow file, and not one of this form: other columns, another way to keep them.
            AnotherForm,
            /// No Arrow file, or one whose parts do not hold together.
            Malformed,
        };

        /// Finds where each column lies, in three reads. `file` is where the Arrow file's
        /// bytes are in `source`. `scratch` is not kept. A column that the file has and the enum
        /// has not is passed over.
        pub fn open(source: anytype, file: Span, form: []const u8, scratch: *[constants.metadata_bytes]u8) OpenError!Self {
            if (file.len < batch_at + tail_bytes) return error.Malformed;
            var tail: [tail_bytes]u8 = undefined;
            try readAll(source, file.offset + file.len - tail_bytes, &tail);
            if (!std.mem.eql(u8, tail[4..], mark)) return error.Malformed;
            const footer_bytes = std.mem.readInt(u32, tail[0..4], .little);
            if (footer_bytes > file.len - batch_at - tail_bytes) return error.Malformed;
            if (footer_bytes > scratch.len) return error.AnotherForm;
            const footer_at = file.len - tail_bytes - footer_bytes;
            try readAll(source, file.offset + footer_at, scratch[0..footer_bytes]);

            // which buffers are a column's, by the schema's order
            const First = struct { column: u16, buffer: u16 };
            var first: std.enums.EnumArray(Field, ?First) = .initFill(null);
            var buffers: u16 = 0;
            var columns: u16 = 0;
            const block = block: {
                const flat: Flat = .{ .bytes = scratch[0..footer_bytes] };
                const footer = try flat.ref(0);
                if (try flat.int(u16, footer, 0, 0) != version_5) return error.AnotherForm;
                if (try flat.vector(footer, 2, 24)) |dictionaries| if (dictionaries.count != 0) return error.AnotherForm;
                const schema = try flat.child(footer, 1) orelse return error.Malformed;
                if (try flat.int(u16, schema, 0, 0) != 0) return error.AnotherForm; // big endian
                if (!try flat.hasForm(schema, form)) return error.AnotherForm;
                const list = try flat.vector(schema, 1, 4) orelse return error.Malformed;
                if (list.count > constants.columns_most) return error.AnotherForm;
                for (0..list.count) |i| {
                    const field = try flat.ref(list.at + 4 * @as(u32, @intCast(i)));
                    const name = try flat.text(field, 0) orelse return error.Malformed;
                    if (try flat.slot(field, 4) != null) return error.AnotherForm; // a dictionary's
                    const holds = try flat.holds(field);
                    if (std.meta.stringToEnum(Field, name)) |wanted| {
                        if (first.get(wanted) != null) return error.Malformed;
                        if (holds != wanted.column().holds) return error.AnotherForm;
                        first.set(wanted, .{ .column = columns, .buffer = buffers });
                    }
                    buffers += if (holds.width() == null) 3 else 2;
                    columns += 1;
                }
                for (fields) |field| if (first.get(field) == null) return error.AnotherForm;
                const blocks = try flat.vector(footer, 3, 24) orelse return error.Malformed;
                if (blocks.count != 1) return error.AnotherForm;
                break :block .{
                    .at = try flat.at(u64, blocks.at),
                    .metadata = try flat.at(u32, blocks.at + 8),
                    .body = try flat.at(u64, blocks.at + 16),
                };
            };
            if (block.metadata < prefix_bytes or block.at > footer_at or block.metadata > footer_at - block.at or
                block.body > footer_at - block.at - block.metadata) return error.Malformed;
            if (block.metadata > scratch.len) return error.AnotherForm;

            try readAll(source, file.offset + block.at, scratch[0..block.metadata]);
            if (!std.mem.eql(u8, scratch[0..4], end_of_stream[0..4])) return error.Malformed;
            const flat: Flat = .{ .bytes = scratch[prefix_bytes..block.metadata] };
            const message_at = try flat.ref(0);
            if (try flat.int(u16, message_at, 0, 0) != version_5) return error.AnotherForm;
            if (try flat.int(u8, message_at, 1, 0) != header_batch) return error.Malformed;
            if (try flat.int(u64, message_at, 3, 0) != block.body) return error.Malformed;
            const batch = try flat.child(message_at, 2) orelse return error.Malformed;
            if (try flat.slot(batch, 3) != null) return error.AnotherForm; // compressed
            const rows = try flat.int(u64, batch, 0, 0);
            if (rows > constants.rows_most) return error.AnotherForm;
            const nodes = try flat.vector(batch, 1, 16) orelse return error.Malformed;
            const spans = try flat.vector(batch, 2, 16) orelse return error.Malformed;
            if (nodes.count != columns or spans.count != buffers) return error.Malformed;

            var self: Self = .{ .rows = @intCast(rows), .places = undefined };
            const body: Span = .{ .offset = file.offset + block.at + block.metadata, .len = block.body };
            for (fields) |field| {
                const is = first.get(field).?;
                const node = nodes.at + 16 * @as(u32, is.column);
                if (try flat.at(u64, node) != rows) return error.Malformed;
                const from = spans.at + 16 * @as(u32, is.buffer);
                const present = try flat.span(from, body);
                const values = try flat.span(from + 16, body);
                const width = field.column().holds.width();
                const least = if (width) |w| rows * w else (rows + 1) * 4;
                if (values.len < least) return error.Malformed;
                if (present.len == 0) {
                    // rows with none, and no word of which they are
                    if (try flat.at(u64, node + 8) != 0) return error.Malformed;
                } else {
                    if (!field.column().absent) return error.AnotherForm;
                    if (present.len < std.math.divCeil(u64, rows, 8) catch unreachable) return error.Malformed;
                }
                self.places.set(field, .{
                    .present = if (present.len == 0) null else present.offset,
                    .values = values.offset,
                    .body = if (width == null) try flat.span(from + 32, body) else .{ .offset = 0, .len = 0 },
                });
            }
            return self;
        }

        pub const ReadError = error{ ReadFailed, Malformed };

        fn has(self: *const Self, source: anytype, field: Field, row: u32) ReadError!bool {
            std.debug.assert(row < self.rows);
            const at = self.places.get(field).present orelse return true;
            var byte: [1]u8 = undefined;
            try readAll(source, at + row / 8, &byte);
            return byte[0] >> @intCast(row % 8) & 1 != 0;
        }

        /// One number, null for a row that has none: one read, and one more where any row has
        /// none. `row` is below `rows`.
        pub fn number(self: *const Self, source: anytype, field: Field, row: u32) ReadError!?u64 {
            const width = field.column().holds.width().?;
            if (!try self.has(source, field, row)) return null;
            var le: [8]u8 = @splat(0);
            try readAll(source, self.places.get(field).values + @as(u64, row) * width, le[0..width]);
            return std.mem.readInt(u64, &le, .little);
        }

        /// A column's numbers from row `from` on, as many as `out` holds, in one read. Those rows
        /// are below `rows`, and a row with none reads 0. `T` is the column's own. What the
        /// numbers say is the file's word: one that is a row's is to be held to `rows` before
        /// it is given to a call here.
        pub fn numbers(self: *const Self, comptime T: type, source: anytype, field: Field, from: u32, out: []T) ReadError!void {
            std.debug.assert(field.column().holds.width().? == @sizeOf(T));
            std.debug.assert(from <= self.rows and out.len <= self.rows - from);
            try readAll(source, self.places.get(field).values + @as(u64, from) * @sizeOf(T), std.mem.sliceAsBytes(out));
            for (out) |*value| value.* = std.mem.littleToNative(T, value.*);
        }

        /// Where one text's bytes lie in the source, null for a row that has none: one read, and
        /// one more where any row has none.
        pub fn textAt(self: *const Self, source: anytype, field: Field, row: u32) ReadError!?Span {
            std.debug.assert(field.column().holds.width() == null);
            if (!try self.has(source, field, row)) return null;
            const place = self.places.get(field);
            var le: [8]u8 = undefined;
            try readAll(source, place.values + @as(u64, row) * 4, &le);
            const from = std.mem.readInt(u32, le[0..4], .little);
            const to = std.mem.readInt(u32, le[4..8], .little);
            if (from > to or to > place.body.len) return error.Malformed;
            return .{ .offset = place.body.offset + from, .len = to - from };
        }

        /// One text in `out`, which is as long as it, or longer: a slice of `out`. In a damaged
        /// file a text may be no UTF-8.
        pub fn text(self: *const Self, source: anytype, field: Field, row: u32, out: []u8) (ReadError || error{TooLong})!?[]const u8 {
            const lies = try self.textAt(source, field, row) orelse return null;
            if (lies.len > out.len) return error.TooLong;
            const into = out[0..@intCast(lies.len)];
            try readAll(source, lies.offset, into);
            return into;
        }
    };
}

fn readAll(source: anytype, offset: u64, buffer: []u8) error{ ReadFailed, Malformed }!void {
    if (buffer.len == 0) return;
    if (try source.readAt(offset, buffer) != buffer.len) return error.Malformed;
}

/// Bytes on their way out, gathered so that a number is no write of its own.
fn Out(comptime Sink: type) type {
    return struct {
        sink: Sink,
        held: [4096]u8 = undefined,
        len: usize = 0,
        count: u64 = 0,

        fn put(self: *@This(), bytes: []const u8) !void {
            self.count += bytes.len;
            if (bytes.len > self.held.len - self.len) {
                try self.flush();
                if (bytes.len > self.held.len) return self.sink.writeAll(bytes);
            }
            @memcpy(self.held[self.len..][0..bytes.len], bytes);
            self.len += bytes.len;
        }

        fn pad(self: *@This()) !void {
            const zeros: [align_bytes]u8 = @splat(0);
            try self.put(zeros[0..@intCast(aligned(self.count) - self.count)]);
        }

        fn flush(self: *@This()) !void {
            if (self.len != 0) try self.sink.writeAll(self.held[0..self.len]);
            self.len = 0;
        }
    };
}

/// The most bytes of a schema, or of a batch's head, with what goes round them: of so many
/// columns, with that many bytes in all their names and in the form's.
fn roomOf(columns: usize, names: usize, form: usize) usize {
    return 256 + form + names + 128 * columns;
}

/// A FlatBuffers value made from its front: a table before what it points to. Its room is
/// `metadata_bytes`, which `roomOf` is held to as a table is compiled.
const Builder = struct {
    buf: []u8,
    len: u32 = 0,

    const Slot = union(enum) { none, ref, int8: u8, int16: u16, int32: u32, int64: u64 };

    fn int(self: *Builder, comptime T: type, value: T) void {
        std.mem.writeInt(T, self.buf[self.len..][0..@sizeOf(T)], value, .little);
        self.len += @sizeOf(T);
    }

    fn pad(self: *Builder, to: u32) void {
        const end = std.mem.alignForward(u32, self.len, to);
        @memset(self.buf[self.len..end], 0);
        self.len = end;
    }

    /// Room for a reference, which `point` fills.
    fn hold(self: *Builder) u32 {
        self.pad(4);
        defer self.int(u32, 0);
        return self.len;
    }

    /// The reference at `from` is to what comes next.
    fn point(self: *Builder, from: u32) void {
        std.mem.writeInt(u32, self.buf[from..][0..4], self.len - from, .little);
    }

    /// A table whose fields are `slots`, behind the places of them, which the reference at
    /// `from` is then to. Gives where each field lies.
    fn table(self: *Builder, from: u32, slots: []const Slot) [6]u32 {
        self.pad(2);
        const before = self.len;
        var places: [6]u32 = @splat(0);
        const size: u32 = @intCast(4 + 2 * slots.len);
        const at = std.mem.alignForward(u32, before + size, 8);
        var end = at + 4;
        for (slots, 0..) |slot, i| {
            const bytes: u32 = switch (slot) {
                .none => continue,
                .int8 => 1,
                .int16 => 2,
                .ref, .int32 => 4,
                .int64 => 8,
            };
            places[i] = std.mem.alignForward(u32, end, bytes);
            end = places[i] + bytes;
        }
        @memset(self.buf[before..end], 0);
        std.mem.writeInt(u16, self.buf[before..][0..2], @intCast(size), .little);
        std.mem.writeInt(u16, self.buf[before + 2 ..][0..2], @intCast(end - at), .little);
        std.mem.writeInt(u32, self.buf[at..][0..4], at - before, .little);
        std.mem.writeInt(u32, self.buf[from..][0..4], at - from, .little);
        for (slots, 0..) |slot, i| {
            if (places[i] != 0) std.mem.writeInt(u16, self.buf[before + 4 + 2 * i ..][0..2], @intCast(places[i] - at), .little);
            const to = self.buf[places[i]..];
            switch (slot) {
                .none, .ref => {},
                .int8 => |v| to[0] = v,
                .int16 => |v| std.mem.writeInt(u16, to[0..2], v, .little),
                .int32 => |v| std.mem.writeInt(u32, to[0..4], v, .little),
                .int64 => |v| std.mem.writeInt(u64, to[0..8], v, .little),
            }
        }
        self.len = end;
        return places;
    }

    fn string(self: *Builder, from: u32, text: []const u8) void {
        self.pad(4);
        self.point(from);
        self.int(u32, @intCast(text.len));
        @memcpy(self.buf[self.len..][0..text.len], text);
        self.len += @intCast(text.len);
        self.int(u8, 0);
    }

    /// The head of a list of `count` references.
    fn list(self: *Builder, from: u32, count: u32) void {
        self.pad(4);
        self.point(from);
        self.int(u32, count);
    }

    /// The head of a list of `count` values, each on eight bytes.
    fn structs(self: *Builder, from: u32, count: u32) void {
        self.pad(4);
        if (self.len % 8 == 0) self.int(u32, 0);
        self.point(from);
        self.int(u32, count);
    }

    fn done(self: *Builder) []const u8 {
        self.pad(8);
        return self.buf[0..self.len];
    }
};

/// A FlatBuffers value read where it lies. Every step is held inside `bytes`, whatever they say.
const Flat = struct {
    bytes: []const u8,

    const Error = error{ AnotherForm, Malformed };
    const List = struct { at: u32, count: u32 };

    fn at(self: Flat, comptime T: type, from: u64) Error!T {
        if (from > self.bytes.len or self.bytes.len - from < @sizeOf(T)) return error.Malformed;
        return std.mem.readInt(T, self.bytes[@intCast(from)..][0..@sizeOf(T)], .little);
    }

    fn ref(self: Flat, from: u32) Error!u32 {
        const to = @as(u64, from) + try self.at(u32, from);
        if (to >= self.bytes.len) return error.Malformed;
        return @intCast(to);
    }

    /// Where a table's field lies, null where it has none.
    fn slot(self: Flat, table: u32, index: u16) Error!?u32 {
        const back: i32 = @bitCast(try self.at(u32, table));
        const places = @as(i64, table) - back;
        if (places < 0) return error.Malformed;
        const from: u64 = @intCast(places);
        if (try self.at(u16, from) < 4 + 2 * (index + 1)) return null;
        const offset = try self.at(u16, from + 4 + 2 * @as(u64, index));
        return if (offset == 0) null else table + offset;
    }

    fn int(self: Flat, comptime T: type, table: u32, index: u16, otherwise: T) Error!T {
        return self.at(T, try self.slot(table, index) orelse return otherwise);
    }

    fn child(self: Flat, table: u32, index: u16) Error!?u32 {
        return try self.ref(try self.slot(table, index) orelse return null);
    }

    fn vector(self: Flat, table: u32, index: u16, each: u32) Error!?List {
        const from = try self.child(table, index) orelse return null;
        const count = try self.at(u32, from);
        if (@as(u64, count) * each > self.bytes.len - from - 4) return error.Malformed;
        return .{ .at = from + 4, .count = count };
    }

    fn text(self: Flat, table: u32, index: u16) Error!?[]const u8 {
        const list = try self.vector(table, index, 1) orelse return null;
        return self.bytes[list.at..][0..list.count];
    }

    /// What a field of a schema holds. Any type but the profile's is another form, as its
    /// buffers are not known.
    fn holds(self: Flat, field: u32) Error!Type {
        if (try self.vector(field, 5, 4)) |children| if (children.count != 0) return error.AnotherForm;
        switch (try self.int(u8, field, 2, 0)) {
            type_utf8 => return .text,
            type_binary => return .bytes,
            type_int => {
                const number = try self.child(field, 3) orelse return error.Malformed;
                if (try self.int(u8, number, 1, 0) != 0) return error.AnotherForm; // signed
                return switch (try self.int(u32, number, 0, 0)) {
                    8 => .u8,
                    16 => .u16,
                    32 => .u32,
                    64 => .u64,
                    else => error.Malformed,
                };
            },
            else => return error.AnotherForm,
        }
    }

    fn hasForm(self: Flat, schema: u32, form: []const u8) Error!bool {
        const pairs = try self.vector(schema, 2, 4) orelse return false;
        if (pairs.count > constants.columns_most) return false;
        for (0..pairs.count) |i| {
            const pair = try self.ref(pairs.at + 4 * @as(u32, @intCast(i)));
            const key = try self.text(pair, 0) orelse continue;
            if (std.mem.eql(u8, key, form_key)) return std.mem.eql(u8, try self.text(pair, 1) orelse return false, form);
        }
        return false;
    }

    /// A buffer's place, held inside the batch's body.
    fn span(self: Flat, from: u32, body: Span) Error!Span {
        const offset = try self.at(u64, from);
        const len = try self.at(u64, @as(u64, from) + 8);
        if (offset % align_bytes != 0 or offset > body.len or len > body.len - offset) return error.Malformed;
        return .{ .offset = body.offset + offset, .len = len };
    }
};

// ---------------------------------------------------------------------------------------

const testing = std.testing;

const Sample = enum {
    uid,
    small,
    middle,
    large,
    title,
    path,

    pub fn column(self: Sample) Column {
        return switch (self) {
            .uid => .{ .holds = .u64 },
            .small => .{ .holds = .u8, .absent = true },
            .middle => .{ .holds = .u16 },
            .large => .{ .holds = .u32, .absent = true },
            .title => .{ .holds = .text, .absent = true },
            .path => .{ .holds = .bytes },
        };
    }
};
const sample_form = "sample 1";
const Samples = Table(Sample);

/// The rows that tools/arrow_vectors.py gives too.
const SampleRows = struct {
    pub fn number(_: @This(), field: Sample, row: u32) ?u64 {
        const n: u64 = row;
        return switch (field) {
            .uid => 0xFEDC_BA98_7654_3210 -% n * 0x0101_0101_0101,
            .small => if (row % 3 == 1) null else (n * 37) % 256,
            .middle => 65_535 - n,
            .large => if (row % 9 == 8) null else n * 100_003,
            else => unreachable,
        };
    }
    pub fn text(_: @This(), field: Sample, row: u32) ?[]const u8 {
        const titles = [_]?[]const u8{ "Stra\u{df}e", "", null, "\u{97f3}\u{697d}", "a longer title, of more than eight bytes" };
        const paths = [_][]const u8{ "/a.wav", "/H\xffuse/b.mp3", "" };
        return switch (field) {
            .title => titles[row % titles.len],
            .path => paths[row % paths.len],
            else => unreachable,
        };
    }
};

const Memory = struct {
    bytes: []const u8,
    reads: u32 = 0,
    /// Where the file is in `bytes`, for a test that asks whether any read went past it.
    file: ?Span = null,
    outside: bool = false,

    fn readAt(self: *Memory, offset: u64, buffer: []u8) error{ReadFailed}!usize {
        self.reads += 1;
        if (self.file) |file| if (offset < file.offset or offset + buffer.len > file.offset + file.len) {
            self.outside = true;
        };
        if (offset >= self.bytes.len) return 0;
        const n = @min(buffer.len, self.bytes.len - @as(usize, @intCast(offset)));
        @memcpy(buffer[0..n], self.bytes[@intCast(offset)..][0..n]);
        return n;
    }
};

const Gathered = struct {
    list: std.ArrayList(u8) = .empty,
    fn writeAll(self: *Gathered, bytes: []const u8) !void {
        try self.list.appendSlice(testing.allocator, bytes);
    }
};

fn written(rows: u32) !Gathered {
    var out: Gathered = .{};
    errdefer out.list.deinit(testing.allocator);
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    @memset(scratch, 0xAA); // what it held is no part of the file
    const sizes = try Samples.measure(SampleRows{}, rows);
    const count = try Samples.write(&out, SampleRows{}, &sizes, sample_form, scratch);
    try testing.expectEqual(count, out.list.items.len);
    return out;
}

fn expectSamples(source: *Memory, file: Span, rows: u32) !void {
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    source.reads = 0;
    const table = try Samples.open(source, file, sample_form, scratch);
    try testing.expectEqual(3, source.reads);
    try testing.expectEqual(rows, table.rows);
    const wanted: SampleRows = .{};
    var room: [64]u8 = undefined;
    for (0..rows) |i| {
        const row: u32 = @intCast(i);
        for ([_]Sample{ .uid, .small, .middle, .large }) |field|
            try testing.expectEqual(wanted.number(field, row), try table.number(source, field, row));
        for ([_]Sample{ .title, .path }) |field| {
            const is = try table.text(source, field, row, &room);
            if (wanted.text(field, row)) |text| try testing.expectEqualStrings(text, is.?) else try testing.expect(is == null);
        }
    }
    if (rows < 2) return;
    var run: [8]u16 = undefined;
    const part = run[0..@min(run.len, rows - 1)];
    source.reads = 0;
    try table.numbers(u16, source, .middle, 1, part);
    try testing.expectEqual(@as(u32, 1), source.reads);
    for (part, 1..) |value, row| try testing.expectEqual(65_535 - row, value);
}

test "a file that another writer made is read, by itself and from inside another file" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/arrow.txt"), '\n');
    var cases: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var parts = std.mem.tokenizeScalar(u8, line, ' ');
        const name = parts.next().?;
        const rows = try std.fmt.parseInt(u32, parts.next().?, 10);
        const hex = parts.next().?;
        const held = try testing.allocator.alloc(u8, 24 + hex.len / 2);
        defer testing.allocator.free(held);
        @memset(held, 0x5A);
        _ = try std.fmt.hexToBytes(held[11..], hex);
        var source: Memory = .{ .bytes = held };
        const file: Span = .{ .offset = 11, .len = hex.len / 2 };
        cases += 1;
        if (std.mem.startsWith(u8, name, "another")) {
            const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
            defer testing.allocator.destroy(scratch);
            testing.expectError(error.AnotherForm, Samples.open(&source, file, sample_form, scratch)) catch |err| {
                std.debug.print("{s}\n", .{name});
                return err;
            };
        } else try expectSamples(&source, file, rows);
    }
    try testing.expectEqual(@as(u32, 14), cases);
}

test "what is written is read back, with no row, one, and more than a byte of present ones" {
    for ([_]u32{ 0, 1, 7, 8, 9, 64, 1000 }) |rows| {
        var out = try written(rows);
        defer out.list.deinit(testing.allocator);
        try testing.expectEqual(@as(usize, 0), (out.list.items.len - tail_bytes) % 8);
        var source: Memory = .{ .bytes = out.list.items };
        try expectSamples(&source, .{ .offset = 0, .len = out.list.items.len }, rows);
    }
}

test "the written file is the one that pyarrow and Polars were shown" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/arrow_written.txt"), '\n');
    var cases: u32 = 0;
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var parts = std.mem.tokenizeScalar(u8, line, ' ');
        var out = try written(try std.fmt.parseInt(u32, parts.next().?, 10));
        defer out.list.deinit(testing.allocator);
        const hex = try std.fmt.allocPrint(testing.allocator, "{x}", .{out.list.items});
        defer testing.allocator.free(hex);
        try testing.expectEqualStrings(parts.next().?, hex);
        cases += 1;
    }
    try testing.expectEqual(@as(u32, 2), cases);
}

test "another form of our own is refused" {
    var out = try written(3);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    const file: Span = .{ .offset = 0, .len = out.list.items.len };
    try testing.expectError(error.AnotherForm, Samples.open(&source, file, "sample 2", scratch));
}

test "a file cut short or changed anywhere is refused or read, and never past its end" {
    var out = try written(9);
    defer out.list.deinit(testing.allocator);
    const bytes = out.list.items;
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    for (0..bytes.len) |n| {
        var source: Memory = .{ .bytes = bytes[0..n] };
        if (Samples.open(&source, .{ .offset = 0, .len = n }, sample_form, scratch)) |_| return error.TestUnexpectedResult else |_| {}
        // a file shorter than its row says
        if (Samples.open(&source, .{ .offset = 0, .len = bytes.len }, sample_form, scratch)) |_| return error.TestUnexpectedResult else |_| {}
    }
    // inside a larger file, so that a read past its end finds bytes
    const held = try testing.allocator.alloc(u8, bytes.len + 2000);
    defer testing.allocator.free(held);
    @memset(held, 0x5A);
    const file: Span = .{ .offset = 1000, .len = bytes.len };
    const in = held[1000..][0..bytes.len];
    @memcpy(in, bytes);
    // each bit, then each number as it might be: none, one, just past what there is, the most
    const numbers = [_]u64{ 0, 1, 7, bytes.len, bytes.len + 8, std.math.maxInt(i32), std.math.maxInt(u32) - 7, std.math.maxInt(u32), 1 << 63, std.math.maxInt(u64) - 7, std.math.maxInt(u64) };
    for (0..bytes.len * 8 + bytes.len / 4 * numbers.len * 2) |turn| {
        @memcpy(in, bytes);
        if (turn < bytes.len * 8) in[turn / 8] ^= @as(u8, 1) << @intCast(turn % 8) else {
            const n = turn - bytes.len * 8;
            const at = n / (numbers.len * 2) * 4;
            var le: [8]u8 = undefined;
            std.mem.writeInt(u64, &le, numbers[n / 2 % numbers.len], .little);
            const wide: usize = if (n % 2 == 0) 4 else 8;
            const part = in[at..@min(at + wide, in.len)];
            @memcpy(part, le[0..part.len]);
        }
        var source: Memory = .{ .bytes = held, .file = file };
        defer testing.expect(!source.outside) catch @panic("read outside the file");
        const table = Samples.open(&source, file, sample_form, scratch) catch continue;
        var room: [64]u8 = undefined;
        for (0..@min(table.rows, 20)) |row| for (std.enums.values(Sample)) |field| {
            if (field.column().holds.width() != null)
                _ = table.number(&source, field, @intCast(row)) catch {}
            else
                _ = table.text(&source, field, @intCast(row), &room) catch {};
        };
    }
}

/// A written file with its heads' places found, to change one thing in.
const Changed = struct {
    bytes: []u8,
    footer: Flat,
    footer_at: u32,
    batch_at: u32,

    fn of(bytes: []u8) !Changed {
        const len = std.mem.readInt(u32, bytes[bytes.len - tail_bytes ..][0..4], .little);
        const at: u32 = @intCast(bytes.len - tail_bytes - len);
        var self: Changed = .{ .bytes = bytes, .footer = .{ .bytes = bytes[at..][0..len] }, .footer_at = at, .batch_at = undefined };
        self.batch_at = @intCast(try self.footer.at(u64, (try self.footer.vector(try self.footer.ref(0), 3, 24)).?.at));
        return self;
    }
    fn batch(self: *const Changed) Flat {
        return .{ .bytes = self.bytes[self.batch_at + prefix_bytes .. self.footer_at] };
    }
    fn set(self: *const Changed, comptime T: type, at: usize, value: T) void {
        std.mem.writeInt(T, self.bytes[at..][0..@sizeOf(T)], value, .little);
    }
    /// A table's field of its own gets the place of another of its fields.
    fn give(self: *const Changed, flat: Flat, table: u32, index: u16, of_index: u16) !void {
        const base = @intFromPtr(flat.bytes.ptr) - @intFromPtr(self.bytes.ptr);
        const back: i32 = @bitCast(try flat.at(u32, table));
        const places: u32 = @intCast(@as(i64, table) - back);
        self.set(u16, base + places + 4 + 2 * index, try flat.at(u16, places + 4 + 2 * of_index));
    }
};

/// What another writer's files do not show: those have a signed column and a compressed body.
const Change = enum {
    end_mark,
    footer_past_the_file,
    footer_longer_than_the_room,
    version,
    big_endian,
    dictionaries,
    columns,
    pairs,
    column_twice,
    a_dictionarys_column,
    a_nested_column,
    text_for_bytes,
    two_batches,
    head_longer_than_the_room,
    head_short,
    head_past_the_body,
    body_past_the_footer,
    prefix,
    heads_version,
    heads_header,
    heads_body,
    rows,
    nodes,
    buffers,
    nodes_rows,
    absent_with_no_word,
    values_short,
    offsets_short,
    present_short,
    present_where_none_is_absent,
    a_buffer_off_its_boundary,
    a_text_past_the_body,

    fn wanted(self: Change) anyerror {
        return switch (self) {
            .footer_longer_than_the_room, .version, .big_endian, .dictionaries, .columns, .pairs, .a_dictionarys_column, .a_nested_column, .text_for_bytes, .two_batches, .head_longer_than_the_room, .heads_version, .rows, .present_where_none_is_absent => error.AnotherForm,
            else => error.Malformed,
        };
    }

    fn make(self: Change, in: *const Changed) !void {
        const end = in.bytes.len;
        const f = in.footer;
        const footer = try f.ref(0);
        const schema = (try f.child(footer, 1)).?;
        const columns = (try f.vector(schema, 1, 4)).?;
        const block = in.footer_at + (try f.vector(footer, 3, 24)).?.at;
        const b = in.batch();
        const head = try b.ref(0);
        const batch = (try b.child(head, 2)).?;
        const heads = in.batch_at + prefix_bytes;
        const node = heads + (try b.vector(batch, 1, 16)).?.at;
        const spans = heads + (try b.vector(batch, 2, 16)).?.at;
        // the columns in the enum's order: uid, small, middle, large, title, path
        const column = struct {
            fn at(flat: Flat, list: Flat.List, which: Sample) !u32 {
                return flat.ref(list.at + 4 * @as(u32, @backingInt(which)));
            }
        }.at;
        switch (self) {
            .end_mark => in.bytes[end - 1] = '2',
            .footer_past_the_file => in.set(u32, end - tail_bytes, std.math.maxInt(u32)),
            .footer_longer_than_the_room => in.set(u32, end - tail_bytes, constants.metadata_bytes + 8),
            .version => in.set(u16, in.footer_at + (try f.slot(footer, 0)).?, 3),
            .big_endian => try in.give(f, schema, 0, 1),
            .dictionaries => in.set(u32, in.footer_at + (try f.child(footer, 2)).?, 1),
            .columns => in.set(u32, in.footer_at + columns.at - 4, constants.columns_most + 1),
            .pairs => {
                // the columns' own list, which has room behind it, taken for the pairs
                try in.give(f, schema, 2, 1);
                in.set(u32, in.footer_at + columns.at - 4, constants.columns_most + 1);
            },
            .column_twice => in.bytes[in.footer_at + (try f.child(try column(f, columns, .large), 0)).? + 4 ..][0..5].* = "small".*,
            .a_dictionarys_column => try in.give(f, try column(f, columns, .middle), 4, 0),
            .a_nested_column => in.set(u32, in.footer_at + (try f.child(try column(f, columns, .middle), 5)).?, 1),
            .text_for_bytes => in.set(u8, in.footer_at + (try f.slot(try column(f, columns, .path), 2)).?, type_utf8),
            .two_batches => in.set(u32, block - 4, 2),
            .head_longer_than_the_room => {
                in.set(u32, block + 8, constants.metadata_bytes + 8);
                in.set(u64, block + 16, 0);
            },
            .head_short => in.set(u32, block + 8, prefix_bytes - 1),
            .head_past_the_body => in.set(u64, block, in.footer_at + 1),
            .body_past_the_footer => {
                // both of the two that say it
                const body = try f.at(u64, block - in.footer_at + 16) + 9;
                in.set(u64, block + 16, body);
                in.set(u64, heads + (try b.slot(head, 3)).?, body);
            },
            .prefix => in.bytes[in.batch_at + 3] = 0,
            .heads_version => in.set(u16, heads + (try b.slot(head, 0)).?, 3),
            .heads_header => in.set(u8, heads + (try b.slot(head, 1)).?, header_schema),
            .heads_body => in.set(u64, heads + (try b.slot(head, 3)).?, 8),
            .rows => in.set(u64, heads + (try b.slot(batch, 0)).?, constants.rows_most + 1),
            .nodes => in.set(u32, node - 4, 5),
            .buffers => in.set(u32, spans - 4, 13),
            .nodes_rows => in.set(u64, node + 16 * 2, 8),
            .absent_with_no_word => in.set(u64, node + 16 * 2 + 8, 1),
            .values_short => in.set(u64, spans + 16 * 1 + 8, 71),
            // a title's, whose rows are nine
            .offsets_short => in.set(u64, spans + 16 * 9 + 8, 9 * 4),
            .present_short => in.set(u64, spans + 16 * 2 + 8, 1),
            .present_where_none_is_absent => in.set(u64, spans + 16 * 0 + 8, 8),
            .a_buffer_off_its_boundary => in.set(u64, spans + 16 * 1, 4),
            .a_text_past_the_body => in.set(u64, spans + 16 * 10 + 8, 1 << 40),
        }
    }
};

test "one thing in a file's heads changed: each has its refusal" {
    // rows enough that a head longer than the room lies inside the file all the same
    var out = try written(5000);
    defer out.list.deinit(testing.allocator);
    var few = try written(9);
    defer few.list.deinit(testing.allocator);
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    for (std.enums.values(Change)) |change| {
        const from = switch (change) {
            .footer_longer_than_the_room, .head_longer_than_the_room => out.list.items,
            else => few.list.items,
        };
        const bytes = try testing.allocator.dupe(u8, from);
        defer testing.allocator.free(bytes);
        const in: Changed = try .of(bytes);
        try change.make(&in);
        var source: Memory = .{ .bytes = bytes };
        testing.expectError(change.wanted(), Samples.open(&source, .{ .offset = 0, .len = bytes.len }, sample_form, scratch)) catch |err| {
            std.debug.print("{t}\n", .{change});
            return err;
        };
    }
}

/// One column of texts, each of `len` bytes.
const Long = struct {
    bytes: []const u8,
    const Only = enum {
        text,
        pub fn column(_: Only) Column {
            return .{ .holds = .bytes };
        }
    };
    pub fn number(_: Long, _: Only, _: u32) ?u64 {
        unreachable;
    }
    pub fn text(self: Long, _: Only, _: u32) ?[]const u8 {
        return self.bytes;
    }
};

test "a file that is cut while it is open gives no value that was not read" {
    var out = try written(9);
    defer out.list.deinit(testing.allocator);
    var source: Memory = .{ .bytes = out.list.items };
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    const table = try Samples.open(&source, .{ .offset = 0, .len = out.list.items.len }, sample_form, scratch);
    source.bytes = out.list.items[0..@intCast(table.places.get(.uid).values + 3 * 8 + 1)];
    try testing.expect(try table.number(&source, .uid, 2) != null);
    try testing.expectError(error.Malformed, table.number(&source, .uid, 3));
    var run: [4]u64 = undefined;
    try testing.expectError(error.Malformed, table.numbers(u64, &source, .uid, 0, &run));
    var room: [64]u8 = undefined;
    try testing.expectError(error.Malformed, table.text(&source, .path, 0, &room));
}

test "too much is refused before a byte is written, a text longer than what is gathered is written whole, and one longer than its room is said" {
    try testing.expectError(error.TooLong, Samples.measure(SampleRows{}, constants.rows_most + 1));
    const Longs = Table(Long.Only);
    // its bytes are never read: only how many there are
    const huge = @as([*]const u8, @ptrFromInt(8))[0 .. 1 << 30];
    try testing.expectError(error.TooLong, Longs.measure(Long{ .bytes = huge }, 2));
    _ = try Longs.measure(Long{ .bytes = huge[0 .. (1 << 30) - 1] }, 2);

    var bytes: [5000]u8 = undefined;
    for (&bytes, 0..) |*b, i| b.* = @truncate(i * 7 + i / 256);
    const values: Long = .{ .bytes = &bytes };
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    var out: Gathered = .{};
    defer out.list.deinit(testing.allocator);
    _ = try Longs.write(&out, values, &try Longs.measure(values, 3), sample_form, scratch);
    var source: Memory = .{ .bytes = out.list.items };
    const table = try Longs.open(&source, .{ .offset = 0, .len = out.list.items.len }, sample_form, scratch);
    var room: [5000]u8 = undefined;
    for (0..3) |row| try testing.expectEqualSlices(u8, &bytes, (try table.text(&source, .text, @intCast(row), &room)).?);
    try testing.expectError(error.TooLong, table.text(&source, .text, 1, room[0..4999]));
}

test "the room that a head is said to need holds it, and the most columns with long names fit" {
    const scratch = try testing.allocator.create([constants.metadata_bytes]u8);
    defer testing.allocator.destroy(scratch);
    const sizes = try Samples.measure(SampleRows{}, 9);
    for ([_]u8{ header_schema, header_batch }) |header|
        try testing.expect(Samples.message(scratch, header, 0, sample_form, &sizes).len + 64 <= roomOf(6, 29, sample_form.len));
    try testing.expect(roomOf(constants.columns_most, constants.columns_most * 64, 64) <= constants.metadata_bytes);
}
