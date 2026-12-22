//! A track's marks: its stored points and its beat grid as one value, what a deck holds of
//! its track beside the audio. docs/spec/deck.md, A track's marks.
//!
//! Made from what a file's tags hold (Serato's markers and its beat grid, `serato.zig`'s
//! values), in the file's own frames; then the same marks in another rate's frames, which
//! a deck makes once, at its load. Here and nowhere else Serato's values become the
//! model's: its seconds and its tempo are floats in its own bytes, read once into whole
//! frames and millionths of a beat a minute, and no float goes further.
//!
//! LIFETIME. `Marks` is a value with no pointer in it: it may be copied and published. It
//! holds a `Grid`, about 3 KiB, so it is placed in memory reserved for it and written
//! through a pointer, never returned onto a small stack.
const std = @import("std");
const units = @import("../units.zig");
const serato = @import("../serato.zig");
const tags = @import("../tags.zig");
const bounds = @import("../constants.zig").tags;
const grid = @import("grid.zig");
const points = @import("points.zig");

const Frames = units.Frames;
const Grid = grid.Grid;
const Points = points.Points;

pub const Marks = struct {
    points: Points = .{},
    grid: Grid = .{ .none = .no_source },
    /// The points whoever holds these marks has set or cleared in them (`set`, `setLoop`,
    /// `clear`): the ones its file's marks do not replace.
    touched: Points.Mask = 0,
    /// The file's marks were taken (`fill`). They are taken once.
    filled: bool = false,

    /// The cue or a hot cue put at `frame`, in a track `length` frames long, and the point
    /// the holder's own from here on.
    pub fn set(self: *Marks, id: points.Id, frame: Frames, length: Frames) points.Error!void {
        try self.points.set(id, frame, length);
        self.touched |= Points.bit(switch (id) {
            .cue => .cue,
            .hot_cue => |i| .{ .hot_cue = i },
        });
    }

    /// Loop `index` defined, and the holder's own from here on.
    pub fn setLoop(self: *Marks, index: u8, in: Frames, out: Frames, length: Frames) points.Error!void {
        try self.points.setLoop(index, in, out, length);
        self.touched |= Points.bit(.{ .loop = index });
    }

    /// The point no longer defined, and the holder's own from here on: its file's point
    /// there does not come back.
    pub fn clear(self: *Marks, which: points.Which) points.Error!void {
        try self.points.clear(which);
        self.touched |= Points.bit(which);
    }

    /// The file's marks taken, once: `from` is marks of the same track in the same frames.
    /// Each point of the file's the holder has neither set nor cleared (`touched`) is taken,
    /// and the grid when there is none here. A point the holder set stays, one it cleared
    /// stays cleared, and a loop it stored keeps its place, the file's loop of that place not
    /// taken. A second call changes nothing.
    pub fn fill(self: *Marks, from: *const Marks) void {
        if (self.filled) return;
        self.filled = true;
        self.points.fill(&from.points, self.touched);
        if (self.grid == .none) self.grid = from.grid;
    }

    /// These marks, in frames at `from_hz`, as marks of the same audio at `to_hz`, where it
    /// is `to_length` frames long, into `out`. The length is given, not reckoned: whoever
    /// converted the audio knows how many frames it made. A position goes to its nearest
    /// frame (`units.framesAt`), held inside the track; a loop that would have no frame
    /// left is left out; a grid whose anchors would no longer rise, or would leave the
    /// track, is `none`, `malformed`. Returns how many points were left out.
    pub fn at(self: *const Marks, from_hz: u32, to_hz: u32, to_length: Frames, out: *Marks) u32 {
        if (from_hz == to_hz) {
            out.* = self.*;
            return 0;
        }
        var left_out: u32 = 0;
        out.points = .{};
        if (self.points.cuePoint()) |frame| {
            out.points.set(.cue, inside(frame, from_hz, to_hz, to_length), to_length) catch {
                left_out += 1;
            };
        }
        for (0..points.hot_cues) |i| if (self.points.hotCue(i)) |frame| {
            out.points.set(.{ .hot_cue = @intCast(i) }, inside(frame, from_hz, to_hz, to_length), to_length) catch {
                left_out += 1;
            };
        };
        for (0..points.loops) |i| if (self.points.loopAt(i)) |l| {
            const in = units.framesAt(l.in, from_hz, to_hz);
            const end = @min(units.framesAt(l.out, from_hz, to_hz), to_length);
            out.points.setLoop(@intCast(i), in, end, to_length) catch {
                left_out += 1;
            };
        };
        switch (self.grid) {
            .none => |why| out.grid = .{ .none = why },
            .tempo => |beat_frames| out.grid = .{ .tempo = units.beatFramesAt(beat_frames, from_hz, to_hz) },
            .grid => |*a| {
                out.grid = .{ .grid = .{
                    .count = a.count,
                    .tail = units.beatFramesAt(a.tail, from_hz, to_hz),
                    .bar_beat = a.bar_beat,
                    .frames = undefined,
                    .beats = undefined,
                } };
                const made = &out.grid.grid;
                for (0..a.count) |i| {
                    made.frames[i] = units.framesAt(a.frames[i], from_hz, to_hz);
                    made.beats[i] = a.beats[i];
                }
                if (!out.grid.holds(to_length)) out.grid = .{ .none = .malformed };
            },
        }
        return left_out;
    }
};

/// The room a read of a track's marks works in: the caller's, about 11 KiB, used within the
/// call. Nothing of it is read afterwards.
pub const Room = struct {
    object: [bounds.object_bytes]u8 = undefined,
    decoded: [serato.decodedBytes(bounds.object_bytes)]u8 = undefined,
    entries: [bounds.max_entries]serato.Entry = undefined,
    markers: [grid.max_anchors]serato.Marker = undefined,
};

/// What a read says beside the marks, for a program's log.
pub const Read = struct {
    /// Entries of Serato's markers left out (`pointsOf`).
    left_out: u32 = 0,
    /// Something of the tags did not hold together, or the markers held more entries than
    /// are read: what could be read is in the marks, and nothing was taken from the rest.
    unread: bool = false,
};

/// A track's marks from the tags at `place` of its file (`tags.Where`), into `out`, for a
/// track `length` frames long at `rate_hz`, the file's own: Serato's markers its points,
/// Serato's beat grid or the tag's tempo its grid (`pointsOf`, `gridOf`). Tags that hold
/// none of them give marks of no point and no grid. `error.ReadFailed` is the source's, for
/// bytes it does not hold: on a deck the read is made again when more of the file has
/// arrived, and `out` is then not to be read.
pub fn read(source: anytype, place: tags.Place, rate_hz: u32, length: Frames, room: *Room, out: *Marks) error{ReadFailed}!Read {
    var said: Read = .{};
    out.points = .{};
    if (try held(tags.objectAt(source, place, .markers, &room.object), &said)) |object| {
        if (serato.markers(object, &room.decoded, &room.entries)) |entries| {
            said.left_out = pointsOf(entries, rate_hz, length, &out.points);
        } else |_| {
            said.unread = true;
        }
    }
    const tag_tempo = try held(tags.tempoAt(source, place), &said);
    gridOf(try held(tags.objectAt(source, place, .beat_grid, &room.object), &said), tag_tempo, rate_hz, length, &room.markers, &out.grid);
    return said;
}

/// What a read of the tags gave: a failed read is the caller's to make again; tags that do
/// not hold together are said and hold nothing.
fn held(result: anytype, said: *Read) error{ReadFailed}!@typeInfo(@TypeOf(result)).error_union.payload {
    return result catch |err| switch (err) {
        error.ReadFailed => error.ReadFailed,
        error.Malformed => {
            said.unread = true;
            return null;
        },
    };
}

/// A position at another rate, held to the track's last frame: a point on the last frames
/// of a file must not fall off a track a frame shorter at a lower rate. A track of no
/// frames holds nothing, and `Points.set` refuses.
fn inside(frame: Frames, from_hz: u32, to_hz: u32, to_length: Frames) Frames {
    return @min(units.framesAt(frame, from_hz, to_hz), to_length -| 1);
}

/// Serato's markers as a track's points, into `out`, for a track `length` frames long at
/// `rate_hz`: a cue is the hot cue of its index, at its millisecond's nearest frame; a loop
/// the stored loop of its index. An entry whose index the model has no place for, whose
/// position is past the track's end or whose loop has no frame is left out. Serato stores
/// no main cue: the set's cue stays undefined. Returns how many entries were left out.
pub fn pointsOf(entries: []const serato.Entry, rate_hz: u32, length: Frames, out: *Points) u32 {
    var left_out: u32 = 0;
    out.* = .{};
    for (entries) |entry| {
        switch (entry) {
            .cue => |c| out.set(.{ .hot_cue = c.index }, ofMs(c.ms, rate_hz), length) catch {
                left_out += 1;
            },
            .loop => |l| out.setLoop(l.index, ofMs(l.start_ms, rate_hz), ofMs(l.end_ms, rate_hz), length) catch {
                left_out += 1;
            },
        }
    }
    return left_out;
}

/// A millisecond of a track as its nearest frame at `rate_hz`.
fn ofMs(ms: u32, rate_hz: u32) Frames {
    return units.framesAt(ms, 1000, rate_hz);
}

/// A track's grid from its file's tags, into `out`, for a track `length` frames long at
/// `rate_hz`: Serato's beat grid when the file holds one (`object`, the bytes
/// `tags.readObject` gave for it), each marker an anchor and the last marker's tempo the
/// tail; else the tag's stated tempo alone (`tag_tempo`, from `tags.tempo`); else none.
/// Always a grid that holds (`Grid.holds`): what does not hold together is `none` with its
/// reason. `scratch` is the caller's room for Serato's markers.
pub fn gridOf(object: ?[]const u8, tag_tempo: ?units.MicroBpm, rate_hz: u32, length: Frames, scratch: *[grid.max_anchors]serato.Marker, out: *Grid) void {
    if (object) |bytes| {
        const found = serato.beatGrid(bytes, scratch) catch |err| {
            out.* = .{ .none = switch (err) {
                error.TooMany => .too_many,
                error.Malformed => .malformed,
            } };
            return;
        };
        if (found) |g| {
            ofSerato(g, rate_hz, length, out);
            return;
        }
    }
    const micro_bpm = tag_tempo orelse {
        out.* = .{ .none = .no_source };
        return;
    };
    out.* = if (units.inRange(micro_bpm)) .{ .tempo = units.beatFramesFromMicroBpm(rate_hz, micro_bpm) } else .{ .none = .tempo_range };
}

/// Serato's grid as the model's: beats counted from its first marker, which states no
/// bar. The one place a float of Serato's is read: a marker's seconds into its nearest
/// frame, the tempo into millionths of a beat a minute.
fn ofSerato(found: serato.BeatGrid, rate_hz: u32, length: Frames, out: *Grid) void {
    out.* = .{ .none = .malformed };
    const count = found.inner.len + 1;
    if (count > grid.max_anchors) {
        out.* = .{ .none = .too_many };
        return;
    }
    const micro_bpm = whole(@as(f64, found.bpm) * 1_000_000, std.math.maxInt(units.MicroBpm)) orelse return;
    if (!units.inRange(@intCast(micro_bpm))) {
        out.* = .{ .none = .tempo_range };
        return;
    }
    var made: grid.Anchors = .{
        .count = @intCast(count),
        .tail = units.beatFramesFromMicroBpm(rate_hz, @intCast(micro_bpm)),
        .bar_beat = 0,
        .frames = undefined,
        .beats = undefined,
    };
    var beat: u32 = 0;
    for (found.inner, 0..) |m, i| {
        made.frames[i] = frameOf(m.seconds, rate_hz) orelse return;
        made.beats[i] = beat;
        if (m.beats_to_next == 0 or m.beats_to_next > std.math.maxInt(u32) - beat) return;
        beat += m.beats_to_next;
    }
    made.frames[count - 1] = frameOf(found.last_seconds, rate_hz) orelse return;
    made.beats[count - 1] = beat;
    out.* = .{ .grid = made };
    if (!out.holds(length)) out.* = .{ .none = .malformed };
}

/// A marker's seconds as its nearest frame; null when it is no time in a track.
fn frameOf(seconds: f32, rate_hz: u32) ?Frames {
    return whole(@as(f64, seconds) * @as(f64, @floatFromInt(rate_hz)), std.math.maxInt(u32));
}

/// A float of Serato's as the nearest whole number, from 0 to `most`; null when it is no
/// number, below 0 or past `most`.
fn whole(value: f64, most: u64) ?u64 {
    if (!std.math.isFinite(value) or value < 0) return null;
    const rounded = @round(value);
    if (rounded > @as(f64, @floatFromInt(most))) return null;
    return @intFromFloat(rounded);
}

const testing = std.testing;

/// "Serato BeatGrid" made by a test: the version, the count, then each marker's seconds
/// and its second word (the beats to the next, or the last marker's tempo), and one byte.
fn beatGridBytes(out: *std.ArrayList(u8), markers: []const struct { f32, u32 }) !void {
    try out.appendSlice(testing.allocator, &.{ 1, 0 });
    var word: [4]u8 = undefined;
    std.mem.writeInt(u32, &word, @intCast(markers.len), .big);
    try out.appendSlice(testing.allocator, &word);
    for (markers) |m| {
        std.mem.writeInt(u32, &word, @bitCast(m[0]), .big);
        try out.appendSlice(testing.allocator, &word);
        std.mem.writeInt(u32, &word, m[1], .big);
        try out.appendSlice(testing.allocator, &word);
    }
    try out.append(testing.allocator, 0);
}

fn bits(bpm: f32) u32 {
    return @bitCast(bpm);
}

/// The grid of a made object, in memory of its own.
fn gridFrom(markers: []const struct { f32, u32 }, tag_tempo: ?units.MicroBpm, rate_hz: u32, length: Frames, out: *Grid) !void {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(testing.allocator);
    try beatGridBytes(&bytes, markers);
    var scratch: [grid.max_anchors]serato.Marker = undefined;
    gridOf(bytes.items, tag_tempo, rate_hz, length, &scratch, out);
}

test "Serato's markers are the hot cues and the loops of their indexes, a millisecond its nearest frame; none is the cue" {
    var p: Points = undefined;
    const left_out = pointsOf(&.{
        .{ .cue = .{ .index = 0, .ms = 1000, .rgb = 0xCC0000, .name = "in" } },
        .{ .cue = .{ .index = 7, .ms = 1, .rgb = 0, .name = "" } },
        .{ .loop = .{ .index = 2, .start_ms = 2000, .end_ms = 4000 } },
    }, 44_100, 441_000, &p);
    try testing.expectEqual(@as(u32, 0), left_out);
    try testing.expectEqual(@as(?Frames, 44_100), p.hotCue(0));
    // 44.1 frames: the nearest is 44
    try testing.expectEqual(@as(?Frames, 44), p.hotCue(7));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 88_200, .out = 176_400 }), p.loopAt(2));
    try testing.expectEqual(@as(?Frames, null), p.cuePoint());
    try testing.expectEqual(@as(usize, 1 + 2 + 2), p.count());
}

test "an entry the model has no place for, one past the track's end and a loop of no frame are left out and counted" {
    var p: Points = undefined;
    const left_out = pointsOf(&.{
        .{ .cue = .{ .index = 8, .ms = 0, .rgb = 0, .name = "" } },
        .{ .cue = .{ .index = 1, .ms = 10_000, .rgb = 0, .name = "" } },
        .{ .loop = .{ .index = 0, .start_ms = 500, .end_ms = 500 } },
        .{ .loop = .{ .index = 1, .start_ms = 9000, .end_ms = 10_001 } },
        .{ .cue = .{ .index = 3, .ms = 9999, .rgb = 0, .name = "" } },
    }, 44_100, 441_000, &p);
    try testing.expectEqual(@as(u32, 4), left_out);
    try testing.expectEqual(@as(usize, 2), p.count());
    try testing.expectEqual(@as(?Frames, 440_956), p.hotCue(3));
}

test "Serato's grid: each marker an anchor, beats counted from the first, the last marker's tempo the tail" {
    const g = try testing.allocator.create(Grid);
    defer testing.allocator.destroy(g);
    try gridFrom(&.{ .{ 0.5, 16 }, .{ 8.5, 32 }, .{ 21.5, bits(150.0) } }, null, 44_100, 44_100 * 60, g);
    const a = &g.grid;
    try testing.expectEqual(@as(u16, 3), a.count);
    try testing.expectEqualSlices(Frames, &.{ 22_050, 374_850, 948_150 }, a.frames[0..3]);
    try testing.expectEqualSlices(u32, &.{ 0, 16, 48 }, a.beats[0..3]);
    try testing.expectEqual(units.beatFramesFromMicroBpm(44_100, 150_000_000), a.tail);
    try testing.expectEqual(@as(u32, 0), a.bar_beat);
    try testing.expect(g.holds(44_100 * 60));
    // 16 beats in 8 s: the first stretch is 120 beats a minute, a beat every 22,050 frames
    try testing.expectEqual(@as(?Frames, 22_050 + 4 * 22_050), a.frameAt(4 * units.beat));
}

test "a grid of one marker is one tempo from its first beat" {
    const g = try testing.allocator.create(Grid);
    defer testing.allocator.destroy(g);
    try gridFrom(&.{.{ 0.25, bits(120.0) }}, null, 48_000, 48_000 * 10, g);
    try testing.expectEqual(@as(u16, 1), g.grid.count);
    try testing.expectEqual(@as(Frames, 12_000), g.grid.frames[0]);
    try testing.expectEqual(@as(?Frames, 12_000 + 24_000), g.grid.frameAt(units.beat));
}

test "what is no grid says why: too many markers, a tempo no clock has, markers that do not hold together" {
    const g = try testing.allocator.create(Grid);
    defer testing.allocator.destroy(g);
    var scratch: [grid.max_anchors]serato.Marker = undefined;

    // one marker more than a grid holds
    var many: [grid.max_anchors + 1]struct { f32, u32 } = undefined;
    for (&many, 0..) |*m, i| m.* = .{ @floatFromInt(i), 1 };
    many[many.len - 1][1] = bits(120.0);
    try gridFrom(&many, null, 44_100, 44_100 * 600, g);
    try testing.expectEqual(Grid{ .none = .too_many }, g.*);
    // and as many as it holds is a grid
    many[grid.max_anchors - 1][1] = bits(120.0);
    try gridFrom(many[0..grid.max_anchors], null, 44_100, 44_100 * 600, g);
    try testing.expectEqual(@as(u16, grid.max_anchors), g.grid.count);

    try gridFrom(&.{.{ 0, bits(5.0) }}, null, 44_100, 44_100, g);
    try testing.expectEqual(Grid{ .none = .tempo_range }, g.*);
    try gridFrom(&.{.{ 0, bits(std.math.nan(f32)) }}, null, 44_100, 44_100, g);
    try testing.expectEqual(Grid{ .none = .malformed }, g.*);
    // a marker before the track, one past its end, markers out of order, no beats between two
    try gridFrom(&.{.{ -1, bits(120.0) }}, null, 44_100, 44_100, g);
    try testing.expectEqual(Grid{ .none = .malformed }, g.*);
    try gridFrom(&.{.{ 1, bits(120.0) }}, null, 44_100, 44_100, g);
    try testing.expectEqual(Grid{ .none = .malformed }, g.*);
    try gridFrom(&.{ .{ 0.5, 4 }, .{ 0.25, bits(120.0) } }, null, 44_100, 44_100, g);
    try testing.expectEqual(Grid{ .none = .malformed }, g.*);
    try gridFrom(&.{ .{ 0.25, 0 }, .{ 0.5, bits(120.0) } }, null, 44_100, 44_100, g);
    try testing.expectEqual(Grid{ .none = .malformed }, g.*);
    // bytes that are not the object
    gridOf("no", null, 44_100, 44_100, &scratch, g);
    try testing.expectEqual(Grid{ .none = .malformed }, g.*);
}

test "with no grid object the tag's tempo is a tempo alone; with neither, none" {
    const g = try testing.allocator.create(Grid);
    defer testing.allocator.destroy(g);
    var scratch: [grid.max_anchors]serato.Marker = undefined;
    gridOf(null, 128_000_000, 44_100, 44_100, &scratch, g);
    try testing.expectEqual(Grid{ .tempo = units.beatFramesFromMicroBpm(44_100, 128_000_000) }, g.*);
    gridOf(null, 5_000_000, 44_100, 44_100, &scratch, g);
    try testing.expectEqual(Grid{ .none = .tempo_range }, g.*);
    gridOf(null, null, 44_100, 44_100, &scratch, g);
    try testing.expectEqual(Grid{ .none = .no_source }, g.*);
    // an object that holds no marker leaves the tag's tempo to say
    try gridFrom(&.{}, 128_000_000, 44_100, 44_100, g);
    try testing.expectEqual(Grid{ .tempo = units.beatFramesFromMicroBpm(44_100, 128_000_000) }, g.*);
}

test "marks at another rate: every position its nearest frame there, the beats and the tempo the same" {
    const from = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(from);
    const to = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(to);
    from.* = .{};
    try from.points.set(.cue, 48_000, 480_000);
    try from.points.set(.{ .hot_cue = 4 }, 96_000, 480_000);
    try from.points.setLoop(1, 24_000, 120_000, 480_000);
    try gridFrom(&.{ .{ 0.5, 16 }, .{ 4.5, bits(120.0) } }, null, 48_000, 480_000, &from.grid);

    try testing.expectEqual(@as(u32, 0), from.at(48_000, 44_100, 441_000, to));
    try testing.expectEqual(@as(?Frames, 44_100), to.points.cuePoint());
    try testing.expectEqual(@as(?Frames, 88_200), to.points.hotCue(4));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 22_050, .out = 110_250 }), to.points.loopAt(1));
    try testing.expectEqualSlices(Frames, &.{ 22_050, 198_450 }, to.grid.grid.frames[0..2]);
    try testing.expectEqualSlices(u32, &.{ 0, 16 }, to.grid.grid.beats[0..2]);
    try testing.expectEqual(units.beatFramesFromMicroBpm(44_100, 120_000_000), to.grid.grid.tail);
    try testing.expect(to.grid.holds(441_000));

    // the same rate is the same marks
    try testing.expectEqual(@as(u32, 0), from.at(48_000, 48_000, 480_000, to));
    try testing.expectEqual(from.points, to.points);
    try testing.expectEqualSlices(Frames, from.grid.grid.frames[0..2], to.grid.grid.frames[0..2]);
}

test "at a lower rate a point on the file's last frame stays in the track, two points on one frame stay two, a loop left with no frame is left out" {
    const from = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(from);
    const to = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(to);
    from.* = .{ .grid = .{ .tempo = units.beatFramesFromMicroBpm(96_000, 120_000_000) } };
    // 9 frames at 96,000 Hz are 4 at 44,100 (4.13)
    try from.points.set(.{ .hot_cue = 0 }, 8, 9);
    try from.points.set(.{ .hot_cue = 1 }, 7, 9);
    try from.points.setLoop(0, 4, 5, 9);
    try from.points.setLoop(1, 0, 9, 9);
    try testing.expectEqual(@as(u32, 1), from.at(96_000, 44_100, 4, to));
    try testing.expectEqual(@as(?Frames, 3), to.points.hotCue(0));
    try testing.expectEqual(@as(?Frames, 3), to.points.hotCue(1));
    try testing.expectEqual(@as(?points.Loop, null), to.points.loopAt(0));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 0, .out = 4 }), to.points.loopAt(1));
    try testing.expectEqual(Grid{ .tempo = units.beatFramesFromMicroBpm(44_100, 120_000_000) }, to.grid);
}

test "a grid whose anchors fall on one frame at a lower rate is no grid there, and a reason why none stays" {
    const from = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(from);
    const to = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(to);
    from.* = .{ .grid = .{ .grid = try grid.Anchors.of(&.{ 10, 11 }, &.{ 0, 1 }, units.beatFramesFromMicroBpm(96_000, 120_000_000), 0) } };
    _ = from.at(96_000, 8_000, 8_000, to);
    try testing.expectEqual(Grid{ .none = .malformed }, to.grid);
    from.grid = .{ .none = .too_many };
    _ = from.at(96_000, 8_000, 8_000, to);
    try testing.expectEqual(Grid{ .none = .too_many }, to.grid);
}

/// "Serato Markers2" made by a test: the version, then base64 of the version and each
/// entry (its name, a zero, its length, its body), then zeros.
fn markersBytes(out: *std.ArrayList(u8), entries: []const struct { []const u8, []const u8 }) !void {
    var raw: std.ArrayList(u8) = .empty;
    defer raw.deinit(testing.allocator);
    try raw.appendSlice(testing.allocator, &.{ 1, 1 });
    var word: [4]u8 = undefined;
    for (entries) |e| {
        try raw.appendSlice(testing.allocator, e[0]);
        try raw.append(testing.allocator, 0);
        std.mem.writeInt(u32, &word, @intCast(e[1].len), .big);
        try raw.appendSlice(testing.allocator, &word);
        try raw.appendSlice(testing.allocator, e[1]);
    }
    try raw.append(testing.allocator, 0);
    try out.appendSlice(testing.allocator, &.{ 1, 1 });
    const encoder = std.base64.standard.Encoder;
    const text = try out.addManyAsSlice(testing.allocator, encoder.calcSize(raw.items.len));
    _ = encoder.encode(text, raw.items);
    try out.appendNTimes(testing.allocator, 0, 8);
}

/// A cue's body at `ms` and a loop's from `start_ms` to `end_ms`, as Serato lays them out.
fn cueBody(index: u8, ms: u32) [13]u8 {
    var body: [13]u8 = @splat(0);
    body[1] = index;
    std.mem.writeInt(u32, body[2..6], ms, .big);
    return body;
}

fn loopBody(index: u8, start_ms: u32, end_ms: u32) [10]u8 {
    var body: [10]u8 = @splat(0);
    body[1] = index;
    std.mem.writeInt(u32, body[2..6], start_ms, .big);
    std.mem.writeInt(u32, body[6..10], end_ms, .big);
    return body;
}

test "a track's marks read from its file's tags: Serato's markers and grid in an ID3 tag, and the tag's tempo when it has no grid" {
    const room = try testing.allocator.create(Room);
    defer testing.allocator.destroy(room);
    const m = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(m);

    var markers_object: std.ArrayList(u8) = .empty;
    defer markers_object.deinit(testing.allocator);
    try markersBytes(&markers_object, &.{
        .{ "COLOR", &.{ 0, 0xFF, 0xFF, 0xFF } },
        .{ "CUE", &cueBody(0, 500) },
        .{ "CUE", &cueBody(3, 99_000) },
        .{ "LOOP", &loopBody(1, 1000, 3000) },
        .{ "BPMLOCK", &.{0} },
    });
    var grid_object: std.ArrayList(u8) = .empty;
    defer grid_object.deinit(testing.allocator);
    try beatGridBytes(&grid_object, &.{.{ 0.25, bits(125.0) }});

    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try tags.build.geob(&frames, "Serato Markers2", markers_object.items);
    try tags.build.frame(&frames, "TBPM", "\x00100");
    try tags.build.geob(&frames, "Serato BeatGrid", grid_object.items);
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try tags.build.tag(&file, frames.items);
    const place: tags.Place = .{ .id3 = .{ .offset = 0, .len = file.items.len } };

    // ten seconds at 48,000 Hz: the cue at 99 s is past its end
    const said = try read(tags.Bytes{ .bytes = file.items }, place, 48_000, 480_000, room, m);
    try testing.expectEqual(Read{ .left_out = 1 }, said);
    try testing.expectEqual(@as(?Frames, 24_000), m.points.hotCue(0));
    try testing.expectEqual(@as(?Frames, null), m.points.hotCue(3));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 48_000, .out = 144_000 }), m.points.loopAt(1));
    // the grid is Serato's, not the tag's tempo
    try testing.expectEqual(@as(Frames, 12_000), m.grid.grid.frames[0]);
    try testing.expectEqual(units.beatFramesFromMicroBpm(48_000, 125_000_000), m.grid.grid.tail);

    // the tempo alone
    frames.clearRetainingCapacity();
    file.clearRetainingCapacity();
    try tags.build.frame(&frames, "TBPM", "\x00100");
    try tags.build.tag(&file, frames.items);
    const tempo_only: tags.Place = .{ .id3 = .{ .offset = 0, .len = file.items.len } };
    try testing.expectEqual(Read{}, try read(tags.Bytes{ .bytes = file.items }, tempo_only, 48_000, 480_000, room, m));
    try testing.expectEqual(Points{}, m.points);
    try testing.expectEqual(Grid{ .tempo = units.beatFramesFromMicroBpm(48_000, 100_000_000) }, m.grid);
}

test "a read of marks: markers that do not hold together are said and give no point; bytes not held fail the read, to be made again" {
    const room = try testing.allocator.create(Room);
    defer testing.allocator.destroy(room);
    const m = try testing.allocator.create(Marks);
    defer testing.allocator.destroy(m);

    var frames: std.ArrayList(u8) = .empty;
    defer frames.deinit(testing.allocator);
    try tags.build.geob(&frames, "Serato Markers2", "\x01\x01not base64 of an object");
    var grid_object: std.ArrayList(u8) = .empty;
    defer grid_object.deinit(testing.allocator);
    try beatGridBytes(&grid_object, &.{.{ 0, bits(140.0) }});
    try tags.build.geob(&frames, "Serato BeatGrid", grid_object.items);
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(testing.allocator);
    try tags.build.tag(&file, frames.items);
    const place: tags.Place = .{ .id3 = .{ .offset = 0, .len = file.items.len } };

    const said = try read(tags.Bytes{ .bytes = file.items }, place, 44_100, 441_000, room, m);
    try testing.expectEqual(Read{ .unread = true }, said);
    try testing.expectEqual(Points{}, m.points);
    try testing.expectEqual(@as(u16, 1), m.grid.grid.count);

    // a source that holds only the tag's first bytes
    const Short = struct {
        bytes: []const u8,
        pub fn readAt(self: @This(), offset: u64, buffer: []u8) error{ReadFailed}!usize {
            if (offset + buffer.len > 40) return error.ReadFailed;
            @memcpy(buffer, self.bytes[@intCast(offset)..][0..buffer.len]);
            return buffer.len;
        }
    };
    try testing.expectError(error.ReadFailed, read(Short{ .bytes = file.items }, place, 44_100, 441_000, room, m));
}

test "marks hold no pointer and fit in a page" {
    try testing.expect(@sizeOf(Marks) <= 4096);
}

test "marks filled from a file's: the points not set and the grid when there is none; a point set and a grid held stay" {
    var mine: Marks = .{};
    try mine.set(.{ .hot_cue = 0 }, 7, 1_000);
    var file: Marks = .{ .grid = .{ .tempo = 22_050 << 32 } };
    try file.points.set(.{ .hot_cue = 0 }, 9, 1_000);
    try file.points.set(.{ .hot_cue = 3 }, 30, 1_000);
    mine.fill(&file);
    try testing.expectEqual(@as(?Frames, 7), mine.points.hotCue(0));
    try testing.expectEqual(@as(?Frames, 30), mine.points.hotCue(3));
    try testing.expectEqual(Grid{ .tempo = 22_050 << 32 }, mine.grid);
    // a grid held is not replaced
    var with_grid: Marks = .{ .grid = .{ .tempo = 11_025 << 32 } };
    with_grid.fill(&file);
    try testing.expectEqual(Grid{ .tempo = 11_025 << 32 }, with_grid.grid);
}

test "the file's marks do not replace what the holder set or cleared, a loop stored keeps its place, and they are taken once" {
    var file: Marks = .{};
    try file.points.set(.cue, 5, 1_000);
    try file.points.set(.{ .hot_cue = 0 }, 9, 1_000);
    try file.points.set(.{ .hot_cue = 1 }, 19, 1_000);
    try file.points.set(.{ .hot_cue = 2 }, 29, 1_000);
    try file.points.setLoop(0, 100, 200, 1_000);
    try file.points.setLoop(1, 300, 400, 1_000);

    var mine: Marks = .{};
    try mine.set(.{ .hot_cue = 0 }, 7, 1_000);
    // cleared with nothing there, and set then cleared: neither comes from the file
    try mine.clear(.{ .hot_cue = 1 });
    try mine.set(.cue, 6, 1_000);
    try mine.clear(.cue);
    try mine.setLoop(0, 500, 600, 1_000);
    mine.fill(&file);
    try testing.expectEqual(@as(?Frames, 7), mine.points.hotCue(0));
    try testing.expectEqual(@as(?Frames, null), mine.points.hotCue(1));
    try testing.expectEqual(@as(?Frames, 29), mine.points.hotCue(2));
    try testing.expectEqual(@as(?Frames, null), mine.points.cuePoint());
    try testing.expectEqual(@as(?points.Loop, .{ .in = 500, .out = 600 }), mine.points.loopAt(0));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 300, .out = 400 }), mine.points.loopAt(1));

    // once: a point cleared after the fill is not taken again, nor is anything else
    try mine.clear(.{ .hot_cue = 2 });
    const before = mine;
    var other: Marks = .{ .grid = .{ .tempo = 11_025 << 32 } };
    try other.points.set(.{ .hot_cue = 5 }, 50, 1_000);
    mine.fill(&other);
    try testing.expectEqual(before.points, mine.points);
    try testing.expectEqual(before.touched, mine.touched);

    // marks nobody set anything in are the file's
    var untouched: Marks = .{};
    untouched.fill(&file);
    try testing.expectEqual(file.points, untouched.points);
}
