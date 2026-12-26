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

/// The loop's end the jog moves while its key is held (zlktr-xz's deck spec, "IN and OUT
/// ADJUST"): IN's while LOOP IN is down, else OUT's while LOOP OUT is down. The deck's own
/// reading of the keys it holds (`Holds.adjust`).
pub const Adjust = enum(u8) { none, in, out };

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

/// A SEARCH key (docs/spec/deck-transport.md, "Search"): the way it takes a deck.
pub const Search = enum(u8) { forward, back };

/// A jump of beats (docs/spec/deck.md, "Stored loops and the beat jump"): two to the power
/// `exp` beats, as a beat loop's length is said, on or back.
pub const BeatJump = struct {
    exp: i8,
    back: bool,
};

/// What a deck's pads do (docs/spec/deck.md, "The pads"): chosen by the deck's pad mode
/// keys, and the deck's own.
pub const PadMode = enum(u8) {
    hot_cue,
    beat_loop,
    slip_loop,
    beat_jump,

    /// The loop a BEAT LOOP or SLIP LOOP pad makes, two to this power beats: the pads 1/4,
    /// 1/2, 1, 2, 4, 8, 16 and 32.
    pub fn beats(pad: u8) i8 {
        return @as(i8, @intCast(pad)) - 2;
    }

    /// The jump a BEAT JUMP pad makes: the pads 1 back, 1 on, 2 back, 2 on, 4 back, 4 on,
    /// 8 back and 8 on.
    pub fn jump(pad: u8) BeatJump {
        return .{ .exp = @intCast(pad / 2), .back = pad % 2 == 0 };
    }
};

/// A deck's pads: one a hot cue.
pub const pads = @import("../model/points.zig").hot_cues;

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
            /// IN went down: the loop's start where the deck is (zlktr-xz's deck spec, "Cues and
            /// loops"). The deck holds the key down until `loop_in_up`: held its time it is a
            /// loop of four beats, and on a looping deck the jog moves the loop's start.
            loop_in,
            /// OUT went down: the loop's end where the deck is, and the deck loops. The deck
            /// holds the key down until `loop_out_up`: on a looping deck the jog moves the
            /// loop's end.
            loop_out,
            /// RELOOP/EXIT pressed: out of the loop, or back into it at its start.
            reloop,
            /// A pad went down, its number from 0: what it does is its deck's pad mode's, a
            /// hot cue (set, played, or with SHIFT held cleared), a loop of beats, a slip
            /// loop, or a jump of beats.
            pad: u8,
            /// That pad came up: a hot cue that sounded while it was held stops, a slip loop
            /// is left. A pad the deck does not hold is passed over.
            pad_up: u8,
            /// A pad mode key pressed: what the pads do from here. Every pad the deck holds
            /// is let go first.
            pad_mode: PadMode,
            /// The 4 BEAT key went down: a loop of four beats; on a looping deck the loop
            /// doubled, or with SHIFT held halved. Held its time from a press on a deck that
            /// was not looping, the loop is doubled: eight beats.
            four_beat,
            /// MEMORY pressed: the deck's loop kept among the track's stored loops.
            loop_store,
            /// CALL pressed: the deck goes to the stored loop next after, or last before,
            /// where it is.
            loop_call: LoopCall,
            /// DELETE pressed: the stored loop the deck's loop is, cleared.
            loop_delete,
            /// SHIFT went down or came up. The jog scrubs only while it is down, with no
            /// cool-down.
            shift: bool,
            /// The TEMPO slider moved: where it stands, parts a million of its travel from its
            /// centre to a stop, faster above 0 (`control.tempo.place`). The deck makes it a
            /// tempo over its range.
            slide: i32,
            /// The brake's time as it now stands, the start's, and the lift's: each a speed of
            /// one in that many ms.
            brake_ms: u16,
            start_ms: u16,
            lift_ms: u16,
            /// SLIP pressed: the deck's slip turned over (docs/spec/deck.md, "Slip"), or with
            /// the deck's SHIFT down its instant start (docs/spec/deck-transport.md).
            slip,
            /// QUANTIZE pressed: the deck's quantize turned over (docs/spec/deck.md,
            /// "Quantize").
            quantize,
            /// Quantize set, not turned over: as a kept setting has it, or as the sender holds
            /// it when it sends a deck its levels afresh.
            quantize_kept: bool,
            /// Events before this one were lost, a key's let-go perhaps among them: every pad
            /// the deck took as held is let go. Its sender follows it with the levels as
            /// they stand.
            released,
            /// LOOP IN came up, LOOP OUT came up, the 4 BEAT key came up.
            loop_in_up,
            loop_out_up,
            four_beat_up,
            /// TEMPO RANGE pressed: the deck's tempo range is the next of its ranges.
            tempo_range,
            /// The deck's tempo range as the settings have it, its place in
            /// `control.tempo.ranges_ppm`: set, when a drive's settings are applied or a
            /// deck is sent its levels afresh.
            tempo_range_kept: u8,
            /// REV pressed: the deck's direction turned over (docs/spec/deck.md, "Reverse");
            /// with SHIFT down, a censor begun for as long as the key is held.
            reverse,
            /// REV came up: a censor it held ends.
            reverse_up,
            /// A SEARCH key went down: the deck holds it from here, and times it.
            search: Search,
            /// A SEARCH key came up: let go before its hold's time it was a tap, a jump
            /// (docs/spec/deck-transport.md, "Search").
            search_up: Search,
        };
    };
}

const testing = std.testing;

/// A load named as zlktr-xz names one: 32 bits, a lane and its load's number.
const Lane = packed struct(u32) { lane: u8, load: u24 };

test "a load holds what the program names its track by and its length" {
    const S = Of(Lane);
    const sent: S.Command = .{ .load = .{ .of = .{ .lane = 1, .load = 2 }, .frames = 3 } };
    try testing.expectEqual(S.Load{ .of = .{ .lane = 1, .load = 2 }, .frames = 3 }, sent.load);
    // the same track's name, the same types
    try testing.expectEqual(Of(Lane).Command, S.Command);
}

test "the cases and the fields a recorded trace names keep their names and their order" {
    const S = Of(Lane);
    try testing.expectEqualSlices([]const u8, &.{ "load", "unload", "tempo_reset", "loop_in", "loop_out", "reloop", "pad", "pad_up", "pad_mode", "four_beat", "loop_store", "loop_call", "loop_delete", "shift", "slide", "brake_ms", "start_ms", "lift_ms", "slip", "quantize", "quantize_kept", "released", "loop_in_up", "loop_out_up", "four_beat_up", "tempo_range", "tempo_range_kept", "reverse", "reverse_up", "search", "search_up" }, std.meta.fieldNames(S.Command));
    try testing.expectEqualSlices([]const u8, &.{ "none", "in", "out" }, std.meta.fieldNames(Adjust));
    try testing.expectEqualSlices([]const u8, &.{ "play", "cue", "cue_up" }, std.meta.fieldNames(Pressed));
}
