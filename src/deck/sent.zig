//! What a deck is sent: events, one tagged union, each applied in the order it is sent. The
//! deck holds every level they change; nothing is published beside them. docs/spec/deck.md; what each means at the unit is zlktr-xz's deck spec, "What a
//! deck is sent, and what it reads". Defined here once: what runs a deck and what sends to
//! it both switch on every case. The deck reads its jog itself. The ring the events come by
//! is the program's.
//!
//! A command is small and holds no pointer: a load is a handle and a number, never the
//! track. A case is here when something sends it. What names no track is a plain type at
//! this file's top; a load names the program's track, so `Load` and `Command` are
//! `Of(Loaded)`'s.
const std = @import("std");
const vinyl = @import("../control.zig").vinyl;

/// The loop's end the jog moves while its key is held (zlktr-xz's deck spec, "IN and OUT
/// ADJUST"): IN's while LOOP IN is down, else OUT's while LOOP OUT is down.
pub const Adjust = enum(u8) { none, in, out };

/// The brake's and the start's times, and the lift ramp, the let-go's own ramp back to the
/// tempo on a playing deck: each a speed of one in that time. Each defaults to its row's in
/// the settings table, as a deck's vinyl does.
pub const Vinyl = struct {
    brake_ms: u16 = (vinyl.Times{}).brake_ms,
    start_ms: u16 = (vinyl.Times{}).start_ms,
    lift_ms: u16 = (vinyl.Times{}).lift_ms,
};

/// What the jog's keys did at a reply (zlktr-xz's deck spec, "What a deck is sent"): PLAY or
/// CUE went down; CUE came up, or the link stopped answering while it was down.
pub const Pressed = struct {
    play: bool = false,
    cue: bool = false,
    cue_up: bool = false,
};

/// CALL pressed (docs/spec/deck.md, "Stored loops and the beat jump"): which way from where
/// the deck is the stored loop called lies.
pub const LoopCall = enum(u8) { next, previous };

/// A jump of beats (docs/spec/deck.md, "Stored loops and the beat jump"): two to the power
/// `exp` beats, as a beat loop's length is said, on or back.
pub const BeatJump = struct {
    exp: i8,
    back: bool,
};

/// What a deck is sent that names a track: `Loaded` is what a program's load names a track
/// by, held, compared and handed back, never read here.
pub fn Of(comptime Loaded: type) type {
    return struct {
        /// A track the program has made ready: its load, which the program reads the track's
        /// audio by, and the track's length in the deck's frames.
        pub const Load = struct {
            of: Loaded,
            frames: u32,
        };

        /// The events: each happened once, and the deck takes them in the order they were
        /// sent. PLAY is the deck's own, from its jog's reply.
        pub const Command = union(enum) {
            load: Load,
            /// The deck holds nothing from here.
            unload,
            /// TEMPO RESET pressed: what it does goes by the lock and by SHIFT as the deck
            /// holds it (docs/spec/deck.md, "The tempo").
            tempo_reset,
            /// IN pressed: the loop's start where the deck is (zlktr-xz's deck spec, "Cues and
            /// loops").
            loop_in,
            /// OUT pressed: the loop's end where the deck is, and the deck loops.
            loop_out,
            /// RELOOP/EXIT pressed: out of the loop, or back into it at its start.
            reloop,
            /// The deck's sound faded to silence and its thread ended, as the owner of the
            /// machine's state tells every deck at a stop: the program's thread's case, which
            /// that thread takes, and the model is unchanged by it.
            fade,
            /// The deck's stream begun: the program's thread, opened until now, writes from
            /// here. Sent by the owner of the machine's state once the mixer holds its frame,
            /// and by whatever runs a deck with no owner (a test, a measuring program). The
            /// program's thread's case, like `fade`: the model is unchanged by it.
            start,
            /// A hot cue's pad pressed, its number from 0: the point set, played, or with SHIFT
            /// held cleared.
            hot_cue: u8,
            /// A hot cue's pad let go: the number of its point.
            hot_cue_up: u8,
            /// A loop of beats asked, from where the deck is: its length, two to this power
            /// beats (-2 is a quarter of a beat, 5 is 32). Asked of the deck that loops that
            /// loop, it leaves it.
            beat_loop: i8,
            /// The 4 BEAT key: a loop of four beats; on a looping deck the loop doubled, or
            /// with SHIFT held halved.
            four_beat,
            /// IN held past the controls' hold time: a loop of four beats from the start it
            /// set.
            loop_in_held,
            /// The loop's end moved to half its length from its start.
            loop_halve,
            /// The loop's end moved to twice its length from its start.
            loop_double,
            /// MEMORY pressed: the deck's loop kept among the track's stored loops.
            loop_store,
            /// CALL pressed: the deck goes to the stored loop next after, or last before,
            /// where it is.
            loop_call: LoopCall,
            /// DELETE pressed: the stored loop the deck's loop is, cleared.
            loop_delete,
            /// The deck moved a number of beats on or back.
            beat_jump: BeatJump,
            /// A SLIP LOOP pad pressed: a loop of two to this power beats for as long as it is
            /// held, the deck's motor going on underneath (docs/spec/deck.md, "Slip").
            slip_loop: i8,
            /// That pad let go, named by its length: the deck leaves the loop and is where it
            /// would have been.
            slip_loop_up: i8,
            /// SHIFT went down or came up. The jog scrubs only while it is down, with no
            /// cool-down.
            shift: bool,
            /// LOOP IN or LOOP OUT went down or came up: the end of a looping deck's loop that
            /// the jog moves now.
            adjust: Adjust,
            /// The TEMPO slider moved: the tempo it asks where it stands, parts a million of
            /// the track's own speed.
            slider: i32,
            /// The brake's time as it now stands, the start's, and the lift's: each a speed of
            /// one in that many ms.
            brake_ms: u16,
            start_ms: u16,
            lift_ms: u16,
            /// SLIP pressed: the deck's slip turned over (docs/spec/deck.md, "Slip").
            slip,
            /// QUANTIZE pressed: the deck's quantize turned over (docs/spec/deck.md,
            /// "Quantize").
            quantize,
            /// Quantize as it was kept: sent once, at a start, by what reads the kept settings.
            quantize_kept: bool,
        };
    };
}

const testing = std.testing;

/// A load named as zlktr-xz names one: 32 bits, a lane and its load's number.
const Lane = packed struct(u32) { lane: u8, load: u24 };

test "a load holds what the program names its track by and its length; the vinyl times are the settings table's own" {
    const S = Of(Lane);
    const sent: S.Command = .{ .load = .{ .of = .{ .lane = 1, .load = 2 }, .frames = 3 } };
    try testing.expectEqual(S.Load{ .of = .{ .lane = 1, .load = 2 }, .frames = 3 }, sent.load);
    // the same track's name, the same types
    try testing.expectEqual(Of(Lane).Command, S.Command);
    try testing.expectEqual(Vinyl{ .brake_ms = 0, .start_ms = 0, .lift_ms = 100 }, Vinyl{});
}

test "the cases and the fields a recorded trace names keep their names and their order" {
    const S = Of(Lane);
    try testing.expectEqualSlices([]const u8, &.{ "load", "unload", "tempo_reset", "loop_in", "loop_out", "reloop", "fade", "start", "hot_cue", "hot_cue_up", "beat_loop", "four_beat", "loop_in_held", "loop_halve", "loop_double", "loop_store", "loop_call", "loop_delete", "beat_jump", "slip_loop", "slip_loop_up", "shift", "adjust", "slider", "brake_ms", "start_ms", "lift_ms", "slip", "quantize", "quantize_kept" }, std.meta.fieldNames(S.Command));
    try testing.expectEqualSlices([]const u8, &.{ "none", "in", "out" }, std.meta.fieldNames(Adjust));
    try testing.expectEqualSlices([]const u8, &.{ "brake_ms", "start_ms", "lift_ms" }, std.meta.fieldNames(Vinyl));
    try testing.expectEqualSlices([]const u8, &.{ "play", "cue", "cue_up" }, std.meta.fieldNames(Pressed));
}
