//! A deck's state, and what is done to it: an event applied (`next`), a tempo made a step
//! (`stepOf`), the step of its next block (`step`), and what that block leaves of it
//! (`after`). All pure: the state is a value, each function returns the whole of what
//! changed, and nothing here is shared, stored atomically or read from a clock. A program's
//! deck thread holds the one `Deck`, and its jog tracker beside it, and nobody else reads
//! them: others read what the program reports of them. docs/spec/deck.md, and the page of each
//! of its functions beside it.
//!
//! A state is a union: a deck is empty or holds a track,
//! and only a deck that holds one has a position, a length and a transport. The position
//! is a fact and not a case: "at its end" is found by comparing.
//!
//! The deck learns of the world three ways: its commands (a load, a key, a level of the
//! controls), its track's file's marks, and its own jog's replies, which its tracker takes in
//! and whose edges come here. The platter's state machine (`jog/platter.zig`) gates them.
//!
//! What the deck's own motor wants is the tempo's step while it plays and nothing while it
//! is stopped, and it goes there over the start or brake time, or at once when that is 0:
//! an exact cut: cuts stay exact and are counted (`Cut`). What is
//! heard is the platter state's: the motor, bent by a nudge; the platter's own speed and
//! place, held; a spin's return to the motor; a scrub's jumps.
//!
//! The block is the program's: it makes the audio from where it keeps the track. The model
//! reads only where the block's walk left the deck (`Outcome`), so a block here is walked
//! and never made. The types that hold nothing of a program are at this file's top; those
//! that hold the program's track, and the functions, which read its jog and its numbers,
//! are `Of(description)`'s.
const std = @import("std");
const sinc = @import("../sinc.zig");
const command = @import("sent.zig");
const control = @import("../control.zig");
const platter = @import("../jog/platter.zig");
const tracker = @import("../jog/tracker.zig");
const points = @import("../model/points.zig");
const grid = @import("../model/grid.zig");
const shared = @import("shared.zig");
const units = @import("../units.zig");

/// A track's marks, in the deck's frames: what a program holds beside its deck and gives
/// `next` to read (`model/marks.zig`).
pub const Marks = @import("../model/marks.zig").Marks;

const Position = sinc.position.Position;
const Step = sinc.position.Step;
const unit = sinc.position.unit;

/// What a program's deck is made of: its track's name, its jog, and its numbers.
pub const Description = struct {
    /// What a load names a track by: held, compared and handed back, never read here.
    Loaded: type,
    /// The jog's numbers, for the tracker and the platter.
    jog: tracker.Jog,
    /// The deck's frames a second.
    rate: u32,
    /// The frames of a block: a motor's start or brake is a share of a speed a block.
    block_frames: u32,
    /// The greatest tempo either way, in parts a million of the track's own speed: a tempo
    /// is held to it before it is made a step. Not negative.
    tempo_limit_ppm: i32,
    /// The frames one turn of the jog moves the playhead with SHIFT held, scrubbing.
    scrub_turn_frames: u32,
    /// How long 4 BEAT or LOOP IN is held before its hold is made, in ms.
    loop_hold_ms: u32,
    /// SEARCH's numbers: the shared ones unless a program has its own.
    search: @import("../control.zig").search.Numbers = .{},
    /// The resampler's shape: a block holds a step past its greatest.
    shape: sinc.Shape,
};

/// What a deck that holds a track has been asked to do. One union for the report, the
/// screen and, when it has a reader, the timing report. A deck asked to stop may still
/// sound while its brake runs: what is heard is the step, not the transport.
pub const Transport = union(enum) {
    /// Still, the playhead kept: the motor wants no speed.
    stopped,
    /// The motor wants the tempo's step.
    playing,
};

/// A deck's loop as it is shown and reported (`View`): its state by name and its ends, 0
/// for an end it has none of. One definition for whatever shows a loop.
pub const LoopView = struct {
    state: State = .none,
    in: u32 = 0,
    out: u32 = 0,

    pub const State = std.meta.Tag(Loop);

    pub fn of(loop: Loop) LoopView {
        return switch (loop) {
            .none => .{},
            .started => |in| .{ .state = .started, .in = in },
            .set => |l| .{ .state = .set, .in = l.in, .out = l.out },
            .looping => |l| .{ .state = .looping, .in = l.in, .out = l.out },
        };
    }
};

/// A key that holds a deck, where a hold can be one of several keys, in one namespace
/// (docs/spec/deck.md, "What is kept up").
pub const Key = packed struct(u8) {
    kind: Kind = .none,
    n: u5 = 0,

    pub const Kind = enum(u3) { none, cue, hot_cue, slip_loop };

    pub const none: Key = .{};

    /// CUE.
    pub const cue: Key = .{ .kind = .cue };

    /// Hot cue `n`'s pad.
    pub fn hotCue(n: u8) Key {
        return .{ .kind = .hot_cue, .n = @intCast(n) };
    }

    /// The SLIP LOOP pad of two to the power `exp` beats.
    pub fn slipLoop(exp: i8) Key {
        return .{ .kind = .slip_loop, .n = @intCast(@as(i16, exp) - grid.loop_min_exp) };
    }

    comptime {
        // a pad's number is its hot cue's, and every pad's loop is a length the grid gives
        std.debug.assert(command.pads == points.hot_cues);
        std.debug.assert(command.PadMode.beats(0) >= grid.loop_min_exp);
        std.debug.assert(command.PadMode.beats(command.pads - 1) <= grid.loop_max_exp);
        // every hot cue's pad and every length of a loop of beats is a key
        std.debug.assert(points.hot_cues - 1 <= std.math.maxInt(u5));
        std.debug.assert(grid.loop_max_exp - grid.loop_min_exp <= std.math.maxInt(u5));
    }
};

/// What holds a deck (docs/spec/deck.md, "What is kept up"): the one registry of every
/// hold a deck can have, a place for each. Nothing else says which key sounds a stopped
/// deck, what keeps a deck away with slip, which loop key is down or since when. A load
/// and an unload end them all.
pub const Holds = struct {
    slots: [std.enums.values(Slot).len]Hold = @splat(.{}),

    pub const Slot = enum(u8) {
        /// A press that sounds a stopped deck from a point for as long as it is held: CUE
        /// from the cue point, or a hot cue's pad from its point (`Hold.key`). One at a
        /// time, since only that key's let-go ends it; `Hold.flag` when PLAY was
        /// pressed meanwhile, so that the deck plays on when the key is let go.
        preview,
        /// Away with slip, by the hand on the record.
        hand,
        /// Away with slip, by a loop the deck plays.
        loop,
        /// Away with slip, by a pad for as long as it is held: a hot cue's or a SLIP
        /// LOOP's (`Hold.key`). One at a time: the last pressed.
        pad,
        /// LOOP IN down, from its press's event to its let-go's; `Hold.flag` while its
        /// hold is not yet made, down since `Hold.since`.
        loop_in,
        /// LOOP OUT down.
        loop_out,
        /// 4 BEAT's hold, from a press on a deck that was not looping, while it waits its
        /// time: 4 BEAT is not kept as down.
        four_beat,
        /// Away, by a rev slip: REV held on a playing deck, with SHIFT whatever SLIP is, or with
        /// SLIP on and the deck's direction forward. The deck is heard the other way from its motor.
        rev_slip,
        /// A SEARCH key down, forward's and back's: `Hold.flag` while its time is not yet
        /// made and its let-go would be a tap, down since `Hold.since`. Its time made, its
        /// value is 1 while it scans, and 0 for a key that scans nothing (`scanSlot`).
        search_forward,
        search_back,
    };

    /// A wake in ms on the turn's clock, the low 14 bits: a hold's time is a difference
    /// of two of them, which wraps at 16.384 s. A hold is made at a wake from its time to
    /// twice its time after the press, and lapses at a later one, so a thread that stood
    /// still lets it lapse; only a stand of a whole wrap, within a hold's time, makes one
    /// late.
    pub const Ms = u14;

    /// A hold, in 16 bits: a deck's thread reads every one each block.
    pub const Hold = packed struct(u16) {
        on: bool = false,
        /// The one more fact a hold has. LOOP IN's, 4 BEAT's and a SEARCH key's: its time is
        /// not yet made.
        /// The preview's: PLAY was pressed meanwhile.
        flag: bool = false,
        /// The wake a hold that waits its time began at (`since`), the key of a hold
        /// that can be one of several keys' (`key`), or 1 for a SEARCH key that scans, 0 when it
        /// scans nothing.
        value: u14 = 0,

        /// A hold with nothing more to say: the hand, a loop, LOOP OUT.
        pub const down: Hold = .{ .on = true };

        /// A hold by `k`.
        pub fn keyed(k: Key) Hold {
            return .{ .on = true, .value = @as(u8, @bitCast(k)) };
        }

        /// A hold that waits its time, begun at `at_ms`.
        pub fn timed(at_ms: Ms) Hold {
            return .{ .on = true, .flag = true, .value = at_ms };
        }

        pub fn key(self: Hold) Key {
            return @bitCast(@as(u8, @truncate(self.value)));
        }

        pub fn since(self: Hold) Ms {
            return self.value;
        }
    };

    pub fn of(self: Holds, slot: Slot) Hold {
        return self.slots[@backingInt(slot)];
    }

    pub fn on(self: Holds, slot: Slot) bool {
        return self.of(slot).on;
    }

    fn at(self: *Holds, slot: Slot) *Hold {
        return &self.slots[@backingInt(slot)];
    }

    /// The hold begins, as `hold` says it, replacing what its place held.
    pub fn begin(self: *Holds, slot: Slot, hold: Hold) void {
        self.at(slot).* = hold;
    }

    pub fn end(self: *Holds, slot: Slot) void {
        self.at(slot).* = .{};
    }

    /// Whether anything holds the deck away with slip.
    pub fn away(self: Holds) bool {
        return self.on(.hand) or self.on(.loop) or self.on(.pad) or self.on(.rev_slip);
    }

    /// Nothing holds the deck away any longer.
    fn endAway(self: *Holds) void {
        self.end(.hand);
        self.end(.loop);
        self.end(.pad);
        self.end(.rev_slip);
    }

    /// The loop's end the jog moves on a looping deck: IN's while LOOP IN is down, else
    /// OUT's while LOOP OUT is down.
    pub fn adjust(self: Holds) command.Adjust {
        if (self.on(.loop_in)) return .in;
        if (self.on(.loop_out)) return .out;
        return .none;
    }

    /// The SEARCH key that scans the deck, if one does: held its time, with a scan begun.
    /// Forward's before back's when both are.
    fn scanSlot(self: Holds) ?Slot {
        for ([_]Slot{ .search_forward, .search_back }) |slot| {
            const hold = self.of(slot);
            if (hold.on and !hold.flag and hold.value != 0) return slot;
        }
        return null;
    }

    /// Whether a SEARCH key scans the deck.
    pub fn scanning(self: Holds) bool {
        return self.scanSlot() != null;
    }

    /// A scan is over, its key still down: an end of the track ended it.
    fn endScan(self: *Holds) void {
        for ([_]Slot{ .search_forward, .search_back }) |slot| {
            const hold = self.at(slot);
            if (hold.on and !hold.flag) hold.value = 0;
        }
    }

    /// Whether a hold waits its time: a deck that holds one is told each turn's wake
    /// (`Event.wake`).
    pub fn waiting(self: Holds) bool {
        return self.of(.loop_in).flag or self.of(.four_beat).flag or self.of(.search_forward).flag or self.of(.search_back).flag;
    }
};

/// A deck's track's marks: the track's marks, the file's model (`Marks`), and beside them
/// what the deck has done to them since the load. The file's marks are a file's and say
/// nothing of a deck; what a deck made its own is here.
pub const TrackMarks = struct {
    marks: Marks = .{},
    /// The points the deck has set or cleared since the load (`set`, `setLoop`, `clear`), and
    /// those that it took of the track's shared ones (`take`): its file's marks replace none.
    touched: points.Points.Mask = 0,
    /// The file's marks were taken (`fill`). They are taken once a load.
    filled: bool = false,
    /// What there is of the track, once no more of it will come (`Event.remains`): none while it
    /// may.
    there: There = .{},
    /// Which deck's they are, and when it last changed each point itself: what the program
    /// sends of the track's shared points is taken where that does not stand over it (`take`).
    by: shared.By = .left,
    own: [shared.slots]shared.Stamp = @splat(.{}),

    /// The cue or a hot cue put at `frame`, in a track `length` frames long, and the point
    /// the deck's own from here on.
    pub fn set(self: *TrackMarks, id: points.Id, frame: u64, length: u64) points.Error!void {
        try self.marks.points.set(id, frame, length);
        self.touched |= points.Points.bit(switch (id) {
            .cue => .cue,
            .hot_cue => |i| .{ .hot_cue = i },
        });
    }

    /// Loop `index` defined, and the deck's own from here on.
    pub fn setLoop(self: *TrackMarks, index: u8, in: u64, out: u64, length: u64) points.Error!void {
        try self.marks.points.setLoop(index, in, out, length);
        self.touched |= points.Points.bit(.{ .loop = index });
    }

    /// The point no longer defined, and the deck's own from here on: its file's point there
    /// does not come back.
    pub fn clear(self: *TrackMarks, which: points.Which) points.Error!void {
        try self.marks.points.clear(which);
        self.touched |= points.Points.bit(which);
    }

    /// The file's marks taken, once: `from` is marks of the same track in the same frames.
    /// Each point of the file's the deck has neither set nor cleared is taken, and the grid
    /// when there is none here. A point the deck set stays, one it cleared stays cleared,
    /// and a loop it stored keeps its place, the file's loop of that place not taken. A
    /// second call changes nothing.
    pub fn fill(self: *TrackMarks, from: *const Marks) void {
        if (self.filled) return;
        self.filled = true;
        self.marks.points.fill(&from.points, self.touched);
        if (self.marks.grid == .none) self.marks.grid = from.grid;
    }

    /// A press of the deck's own, done at once, at `ns`, in a track `frames` long. What the
    /// model asks is always a point of the track.
    pub fn edit(self: *TrackMarks, what: shared.Edit, frames: u32, ns: u64) void {
        switch (what) {
            .hot_cue => |h| if (h.frame) |frame|
                self.set(.{ .hot_cue = h.index }, frame, frames) catch unreachable
            else
                self.clear(.{ .hot_cue = h.index }) catch unreachable,
            .store => |l| self.setLoop(l.index, l.in, l.out, frames) catch unreachable,
            .clear => |l| self.clear(.{ .loop = l.index }) catch unreachable,
        }
        self.own[what.slot()] = .of(self.by, ns);
    }

    /// What the track's shared points came to, as the program sends it: each slot it names, but
    /// one that the deck has changed since. Nothing of the deck but its marks is changed.
    pub fn take(self: *TrackMarks, change: *const shared.Change) void {
        for (change.stamps, self.own, 0..) |stamp, own, slot| {
            const which = shared.which(@intCast(slot));
            const bit = points.Points.bit(which);
            if (change.slots & bit == 0 or (own.ns != 0 and !stamp.over(own))) continue;
            self.marks.points.copy(which, &change.points);
            self.touched |= bit;
        }
    }
};

/// A jump that waits for its beat (docs/spec/deck-points.md): pressed on a playing deck
/// with QUANTIZE on, it is taken at the start of the block that would reach the beat the
/// deck was coming to, so that the beat lands on the point. One at a time.
pub const Waiting = struct {
    /// The frame of the beat the deck was coming to.
    beat: u32,
    /// The frame that beat is to land on: a hot cue's point, or the loop's start.
    to: u32,
    /// The frame the deck was on at the press: a deck found before it has been taken back,
    /// by its loop or anything else, and waits no longer.
    since: u32,
    what: What,

    pub const What = enum(u8) {
        /// A hot cue played: the cue point goes with the deck, and a loop the point is
        /// outside is left.
        hot_cue,
        /// RELOOP: the loop set is played round from its start.
        reloop,
    };
};

/// A loop's end moved by the jog (docs/spec/deck-loops.md): which, and where the jog's counts
/// have put it past that whole frame, in 2^-32 of a frame: within half a frame.
pub const Adjusting = struct {
    rest: i32 = 0,
    end: End,

    pub const End = enum(u8) { in, out };
};

/// A deck's loop (docs/spec/deck-loops.md): its start set; a loop set and not
/// played round; a loop played round. Its ends are whole frames, `in < out <= frames`.
pub const Loop = union(enum) {
    none,
    started: u32,
    set: sinc.Loop,
    looping: sinc.Loop,

    /// The loop a block goes round, while the deck loops.
    pub fn played(self: Loop) ?sinc.Loop {
        return switch (self) {
            .looping => |l| l,
            .none, .started, .set => null,
        };
    }

    /// The loop left: one that plays stays set, and any other is as it was.
    fn left(self: Loop) Loop {
        return switch (self) {
            .looping => |l| .{ .set = l },
            .none, .started, .set => self,
        };
    }

    /// The loop's start, when one is set or started.
    fn start(self: Loop) ?u32 {
        return switch (self) {
            .none => null,
            .started => |in| in,
            .set, .looping => |l| l.in,
        };
    }
};

/// The frames that are there of a track no more of which will come: runs without a gap, apart
/// from each other, as round a deck and round the points it can jump to.
pub const There = struct {
    /// The most runs: the deck's place and its cue point, each hot cue and each stored loop,
    /// and the loop it has.
    pub const most = 3 + points.hot_cues + points.loops;

    runs: [most]sinc.Loop = @splat(.{ .in = 0, .out = 0 }),
    count: u8 = 0,

    /// One run more, when it is a stretch of a track of `frames` and there is room for it.
    pub fn add(self: *There, run: sinc.Loop, frames: u32) void {
        if (self.count == most or sinc.position.Loop.of(run, frames) == null) return;
        self.runs[self.count] = run;
        self.count += 1;
    }

    /// The run a frame is in.
    fn at(self: *const There, frame: u32) ?sinc.Loop {
        for (self.runs[0..self.count]) |run| if (frame >= run.in and frame < run.out) return run;
        return null;
    }

    /// The run a frame is in, or the one nearest it: null for none.
    fn near(self: *const There, frame: u32) ?sinc.Loop {
        var found: ?sinc.Loop = null;
        var least: u32 = std.math.maxInt(u32);
        for (self.runs[0..self.count]) |run| {
            const off = if (frame < run.in) run.in - frame else frame -| (run.out - 1);
            if (off < least or found == null) {
                found = run;
                least = off;
            }
        }
        return found;
    }
};

/// What there is of a deck's track, where the deck is, once no more of it will come: its drive pulled, its file no
/// longer read (docs/spec/deck-emergency-loop.md). `in < out <= frames`,
/// in whole frames, and the loop a deck makes by itself as it comes to either end.
pub const Remains = struct {
    in: u32,
    out: u32,
    /// The loop at the end is from here to `out`, and the one at the start from `in` to here.
    last: u32,
    first: u32,

    /// The longest loop made, as a power of two of beats, and the shortest.
    const longest = 2;
    const shortest = -1;

    /// The frames of `there`, in a track of `marks`: a loop at each end of four beats, or of two,
    /// one or a half, the longest there is room for; with no beat's length of `seconds` frames;
    /// and of all there is where that is less.
    fn of(there: sinc.Loop, marks: *const Marks, seconds: u32) Remains {
        const room = there.out - there.in;
        var r: Remains = .{ .in = there.in, .out = there.out, .last = there.in, .first = there.out };
        if (marks.grid == .none) {
            r.last = there.out - @min(room, seconds);
            r.first = there.in + @min(room, seconds);
            return r;
        }
        var exp: i8 = longest;
        while (exp >= shortest) : (exp -= 1) {
            const from = marks.grid.frameOn(there.out, -grid.beatsOf(exp).?) catch continue;
            if (from >= there.in and from < there.out) {
                r.last = @intCast(from);
                break;
            }
        }
        exp = longest;
        while (exp >= shortest) : (exp -= 1) {
            const to = marks.grid.frameOn(there.in, grid.beatsOf(exp).?) catch continue;
            if (to <= there.out and to > there.in) {
                r.first = @intCast(to);
                break;
            }
        }
        return r;
    }

    fn has(self: Remains, frame: u32) bool {
        return frame >= self.in and frame < self.out;
    }

    /// Whether a loop is whole inside.
    fn holds(self: Remains, loop: sinc.Loop) bool {
        return loop.in >= self.in and loop.out <= self.out;
    }

    /// The loop at the end a deck comes to forward, or going back.
    fn loopAt(self: Remains, forward: bool) sinc.Loop {
        return if (forward) .{ .in = self.last, .out = self.out } else .{ .in = self.in, .out = self.first };
    }
};

/// The deck's one tempo: its value, its range, whether it is locked, and whether the slider
/// has caught it since a reset, an unlock or a change of range left it elsewhere.
pub const Tempo = struct {
    /// Parts a million of the track's own speed: 0 is as recorded.
    ppm: i32 = 0,
    /// The range the slider asks over: its place in `control.tempo.ranges_ppm`.
    range: u8 = control.tempo.range_default,
    /// Locked: the slider moves nothing. A touch never locks it.
    locked: bool = false,
    /// The slider writes the tempo: it has caught it.
    caught: bool = true,
    /// Where the slider last stood, parts a million of its travel (`control.tempo.place`),
    /// to know when it crosses the tempo and what it asks when the range changes.
    slider: ?i32 = null,
};

/// A cut an event made in what is heard: for the deck's thread to count. Of the click a
/// hard cut can leave: cuts stay exact, are counted, and a filter is added only where one
/// is heard on the unit.
pub const Cut = enum {
    /// A stopped deck began to play at once: a start with no start time.
    start,
    /// A playing deck was stopped at once: a stop with no brake time.
    stop,
    /// A playing deck's track was taken from under it: by a load, or an unload.
    replaced,
    /// The playhead was put elsewhere: a scrub's jump, a jump of beats, a SEARCH key's tap,
    /// a scan's skip, or TRACK SEARCH back to the track's start.
    jump,
    /// CUE took the deck back to its cue point, or started it there.
    cue,
    /// RELOOP took the deck back to its loop's start.
    reloop,
    /// A hot cue's pad took the deck to its point, or back to it at the let-go.
    hot_cue,
    /// What held a deck away with slip ended, and the deck was put where its motor had gone
    /// on to.
    slip,
};

/// Why the deck's state refused a press: counted, and nothing changed.
pub const Refused = enum {
    /// The deck is empty.
    no_track,
    /// Its track has no beat's length.
    no_grid,
    /// It has none yet: what the file states is still to be read.
    grid_to_come,
    /// For a playing deck, and one that no key sounds from a point.
    must_play,
    /// There is none of what it asks: no loop, no start of one, no point, none stored that
    /// way, or a track of no frames.
    nothing_there,
    /// It is stored already.
    stored_already,
    /// Every place for it is in use.
    full,
    /// The loop would end at its start or before it, or be shorter than it can be.
    too_short,
    /// The loop, or the loop that goes with the deck, would leave the track.
    out_of_track,
    /// The jog moves the deck through its track, or moves a loop's end.
    moved,
    /// The place is one of the track that can no longer be read.
    unreadable,
};

/// A reply of a deck's jog, as the deck learns of it: what it changed of the platter, what
/// its keys did, and its time, in nanoseconds on the clock the jog's replies are stamped by.
pub const Reply = struct {
    edges: tracker.Edges = .{},
    pressed: command.Pressed = .{},
    ns: u64,
};

/// What the model reads of a block made, the program's or a walk alone
/// (`sinc.Resampler(shape).block`): where the block's walk left the deck, whether a step it
/// asked was held at the greatest, and whether the walk ran off an end of the track.
pub const Outcome = struct {
    /// Where the next block starts; where the position rests, when `ended`.
    at: Position,
    /// A step asked for was greater than the greatest, and was held at the greatest.
    held: bool,
    /// The position ran off an end of the track.
    ended: bool,
};

/// A deck of `d`: the state that holds the program's track, and every function, at the
/// program's jog and numbers.
pub fn Of(comptime d: Description) type {
    return struct {
        comptime {
            std.debug.assert(d.tempo_limit_ppm >= 0);
            // every range a slider asks over is inside what a tempo is held to
            for (control.tempo.ranges_ppm) |range| std.debug.assert(range <= d.tempo_limit_ppm);
            // a hold is timed in 14 bits of ms (`Holds.Ms`)
            std.debug.assert(d.loop_hold_ms < (1 << 13));
            std.debug.assert(d.search.hold_ms < (1 << 13));
        }

        /// The platter's state machine for the deck's jog, its frames the deck's.
        pub const Platter = platter.Of(d.jog, d.rate);

        /// The deck's tracker.
        pub const Tracker = Platter.Tracker;

        /// The resampler at the description's shape: its greatest step is what a block holds.
        const resample = sinc.Resampler(d.shape);

        /// What the deck is sent that names a track (`sent.zig`).
        pub const Load = command.Of(d.Loaded).Load;
        pub const Command = command.Of(d.Loaded).Command;

        /// A track on a deck: what a block is made from. The hot part, read every block.
        pub const Playing = struct {
            /// The track's load, as the program names it: its audio, and no other track's,
            /// whatever the program holds later. One stereo file.
            of: d.Loaded,
            /// The set's length, in the deck's frames.
            frames: u32,
            /// Where the next block starts. The block's own answer, always (`Outcome.at`), or a
            /// scrub's jump: the deck works out no position of its own.
            at: Position,
            transport: Transport,
            /// The step the deck's motor is at: going to the tempo's step, or to nothing, over the
            /// start or brake time. It goes on under every platter state.
            motor: Step = 0,
            /// The step the last block ended at: where the next block's line begins, when it slides.
            step: Step = 0,
            /// The last block's step was moved by the platter, the motor's brake or start, or a
            /// spin's ramp: the next block slides on from it, so that what was moving comes back in
            /// a line and not in a jump.
            slid: bool = false,
            /// The platter's state the last block was made in: a hold begins at the platter's own
            /// speed, never a line from what was heard before it.
            made_as: platter.Tag = .free,
            /// The deck ran back off its track's start and rests on the first frame, which it has
            /// passed: until it goes forward or is put elsewhere, its blocks give nothing.
            off_start: bool = false,
            /// The cue point, a whole frame: the track's first frame at a load, moved by CUE on a
            /// stopped deck and by a jump to a point.
            cue: u32 = 0,
            loop: Loop = .none,
            /// The loop's end the jog is moving, while LOOP IN or LOOP OUT is held on a looping deck.
            adjusting: ?Adjusting = null,
            /// A jump waiting for its beat.
            waiting: ?Waiting = null,
            /// With slip (docs/spec/deck-slip.md), the deck is away from where its motor
            /// would have it: the place the motor has gone on to underneath, from where the
            /// deck was when the first of what holds it away began (`Holds.away`), gone on
            /// each block by the motor's step. When nothing holds it any longer the deck is
            /// put on that place.
            slip: ?Position = null,
            /// What there is of the track where the deck is, once no more of it will come; null
            /// while it may.
            remains: ?Remains = null,
        };

        pub const Track = union(enum) {
            empty,
            loaded: Playing,
        };

        /// What is shown of a deck (docs/spec/deck-lights.md): each level and
        /// state of the deck that something shows or says today, read from the deck in one
        /// place, so that no reader derives its own. A field is added with its first
        /// reader. A value with no pointer: a program publishes it as it is.
        pub const View = struct {
            /// The track the deck holds, null for an empty deck; its length.
            of: ?d.Loaded = null,
            frames: u32 = 0,
            /// Where the next block starts.
            at: Position = .{ .frame = 0 },
            transport: Transport = .stopped,
            /// The deck is stopped exactly on its cue point: CUE sounds it from there, and
            /// moves the cue point from anywhere else.
            on_cue: bool = false,
            cue: u32 = 0,
            loop: LoopView = .{},
            /// Where the deck's motor has gone on to while slip holds the deck away, a frame.
            slip: ?u32 = null,
            /// The loop is one that holds the deck away: that place does not go round it.
            slip_loop: bool = false,
            /// The tempo, parts a million; locked; and whether the slider has caught it.
            tempo: i32 = 0,
            /// The tempo's range: its place in `control.tempo.ranges_ppm`.
            range: u8 = control.tempo.range_default,
            locked: bool = false,
            caught: bool = true,
            slip_on: bool = false,
            /// The deck's direction is reverse.
            reverse: bool = false,
            /// A rev slip is held: a playing deck is heard the other way from its motor, unless a
            /// hand or a scan has it.
            rev_slip: bool = false,
            /// Instant start is on.
            instant: bool = false,
            /// The jog is all rim: its top does not stop the record.
            rim: bool = false,
            quantize: bool = false,
            shift: bool = false,
            pads: command.PadMode = .hot_cue,
        };

        /// The deck as it is shown.
        pub fn view(deck: *const Deck) View {
            var v: View = .{
                .tempo = deck.tempo.ppm,
                .range = deck.tempo.range,
                .locked = deck.tempo.locked,
                .caught = deck.tempo.caught,
                .slip_on = deck.slip,
                .reverse = deck.reverse,
                .rev_slip = deck.holds.on(.rev_slip),
                .slip_loop = deck.holds.on(.loop),
                .instant = deck.instant,
                .rim = deck.rim,
                .quantize = deck.quantize,
                .shift = deck.shift,
                .pads = deck.pads,
            };
            const playing = switch (deck.track) {
                .empty => return v,
                .loaded => |p| p,
            };
            v.of = playing.of;
            v.frames = playing.frames;
            v.at = playing.at;
            v.transport = playing.transport;
            v.on_cue = playing.transport == .stopped and onCue(playing);
            v.cue = playing.cue;
            v.loop = .of(playing.loop);
            v.slip = if (playing.slip) |under| under.frame else null;
            return v;
        }

        /// Whether the deck stands exactly on its cue point: the frame, and no part of one.
        fn onCue(playing: Playing) bool {
            return playing.at.part == 0 and playing.at.frame == playing.cue;
        }

        pub const Deck = struct {
            tempo: Tempo = .{},
            /// The brake's, the start's and the lift's times, as last sent.
            times: control.vinyl.Times = .{},
            /// SHIFT held: the jog scrubs while it is.
            shift: bool = false,
            /// What holds the deck: the key that sounds it stopped, what keeps it away with
            /// slip, the loop keys down and the holds that wait their time.
            holds: Holds = .{},
            /// The jog while a SEARCH key scans the deck, which has it then: null else.
            searched: ?Searched = null,
            /// What the deck's pads do: the deck's own, chosen by its pad mode keys, kept
            /// across a load.
            pads: command.PadMode = .hot_cue,
            /// QUANTIZE on: the deck's own, set by its event.
            quantize: bool = false,
            /// SLIP on: the deck's own, turned over by its key, read when something begins to
            /// take the deck away.
            slip: bool = false,
            /// The direction is reverse (docs/spec/deck-step.md): the deck's own, turned
            /// over by its key. A load makes it forward.
            reverse: bool = false,
            /// Instant start (docs/spec/deck-step.md): the deck's own,
            /// turned over by SHIFT and SLIP, kept across a load. While on, a start takes no
            /// time (`startMs`).
            instant: bool = false,
            /// The jog's second way (docs/spec/jog.md, "All rim"): the deck's own, turned over by
            /// its key, kept across a load.
            rim: bool = false,
            platter: platter.State = .{ .free = .{} },
            track: Track = .empty,
        };

        comptime {
            // the whole of what a deck's thread reads of its deck every block, measured as built
            // at zlktr-xz's numbers: held for every description
            if (@sizeOf(Deck) > 280) @compileError(std.fmt.comptimePrint("a deck is {d} bytes", .{@sizeOf(Deck)}));
        }

        /// The step of a tempo: the track's own step and the tempo's part of it, in whole numbers.
        /// A tempo is held to the description's `tempo_limit_ppm` either way first, so the arithmetic
        /// has a bound whatever was sent. A tempo of 0 is exactly `sinc.position.unit`: a deck at
        /// that step from a whole frame plays its track's frames as they are, with no filter.
        ///
        /// The one place a deck's speed is made from its tempo.
        pub fn stepOf(tempo_ppm: i32) Step {
            const limit: i64 = d.tempo_limit_ppm;
            const ppm = std.math.clamp(@as(i64, tempo_ppm), -limit, limit);
            return sinc.position.unit + tracker.partsOf(sinc.position.unit, ppm);
        }

        /// A wake in ms, as a key's press keeps it.
        fn msOf(wake_ns: u64) Holds.Ms {
            return @truncate(wake_ns / std.time.ns_per_ms);
        }

        /// What a deck learns, one at a time.
        pub const Event = union(enum) {
            /// A turn's wake with nothing else in it: what the time alone brings, a key
            /// held its time. Told a deck whose keys wait (`Holds.waiting`).
            wake,
            /// The track's marks as its file has them, in the deck's frames, once the program
            /// has read them: what the deck has not set itself is taken from them
            /// (`TrackMarks.fill`). The program sends them for the load the deck holds.
            marks: *const Marks,
            /// What a press on any deck made of the points that every deck with the track has
            /// (`shared.zig`). The program sends it for the load the deck holds. What plays,
            /// waits or is held goes on as it was.
            points: *const shared.Change,
            /// No more of the track will come, and these frames of it are there: each run less the
            /// resampler's reach at an end that is not the track's. Null: it can be read again.
            /// The program sends it for the load the deck holds.
            remains: ?*const There,
            /// An event sent it, one of the program's ring.
            command: Command,
            /// A reply of its jog, just taken in by its tracker: what it changed of the platter,
            /// what its keys did, and its time.
            reply: Reply,
        };

        pub const Next = struct {
            deck: Deck,
            cut: ?Cut = null,
            refused: ?Refused = null,
            /// What the platter's state machine did that is counted.
            noted: ?platter.Noted = null,
            /// What the event changed of the track's points: the program's to tell the other
            /// decks that have the track.
            edit: ?shared.Edit = null,
        };

        /// An event as the deck took it, before `next` has made its change to the track's
        /// marks.
        const Taken = struct {
            deck: Deck,
            cut: ?Cut = null,
            refused: ?Refused = null,
            noted: ?platter.Noted = null,
            /// What the event changes of the track's marks.
            edit: ?shared.Edit = null,
        };

        /// What the platter's state machine needs of the deck at `wake_ns`, with its thresholds.
        fn seenOf(deck: Deck, limits: *const platter.Limits, wake_ns: u64) platter.Seen {
            return switch (deck.track) {
                .empty => .{ .limits = limits.*, .at = 0, .step = 0, .motor = 0, .wake = .from(wake_ns), .shift = deck.shift, .rim = deck.rim },
                .loaded => |playing| seen: {
                    const bounds: Bounds = .of(&playing);
                    break :seen .{ .limits = limits.*, .at = @intCast(playing.at.fixed()), .step = playing.step, .motor = playing.motor, .plays = playing.transport == .playing, .wake = .from(wake_ns), .shift = deck.shift, .rim = deck.rim, .low = bounds.low, .high = bounds.high };
                },
            };
        }

        /// The deck's tempo set to `ppm` by any of its writers: at once, a playing motor at the
        /// tempo's speed either way at the new one from the next block, an exact step; a start,
        /// a brake or a turn goes on to the new speed at its own rate.
        fn setTempo(deck: *Deck, ppm: i32) void {
            switch (deck.track) {
                .empty => {},
                .loaded => |*playing| if (playing.transport == .playing and @abs(playing.motor) == stepOf(deck.tempo.ppm)) {
                    playing.motor = if (playing.motor < 0) -stepOf(ppm) else stepOf(ppm);
                },
            }
            deck.tempo.ppm = ppm;
        }

        /// One event applied, the tracker as it stands after the reply it may carry. `marks` are
        /// the track's, in the deck's frames: the deck's own with the deck, kept beside it for
        /// their size, and changed here and nowhere else. A point set or cleared and a loop
        /// kept are made in them; a load and an unload empty them, another track's being none
        /// of this one's; and the track's file's marks, when the program has them
        /// (`Event.marks`), are taken around what the deck has set or cleared. `wake_ns` is the turn's wake, on the clock the jog's replies are
        /// stamped by. The gating table of zlktr-xz's controls spec is this function and the
        /// platter's state machine.
        pub fn next(deck: Deck, marks: *TrackMarks, jog_: *const Tracker, limits: *const platter.Limits, event: Event, wake_ns: u64) Next {
            var out = taken(deck, &marks.marks, jog_, limits, event, wake_ns);
            if (waitsElsewhere(&out.deck)) {
                // no block can go on to another run of what there is: the jump is at once
                var at_once = deck;
                at_once.quantize = false;
                out = taken(at_once, &marks.marks, jog_, limits, event, wake_ns);
                out.deck.quantize = deck.quantize;
            }
            // no more of a track that can no longer be read will say one. One wholly in
            // memory when its drive went is not told of it, and stays at a grid to come
            if (out.refused == .no_grid and !marks.filled and marks.there.count == 0) out.refused = .grid_to_come;
            if (astray(deck, &out, event, &marks.there)) |kept| out = .{ .deck = kept, .refused = .unreadable };
            // 4 BEAT's hold is of the loop its press made: once the deck plays that loop no
            // more, left or another begun, nothing comes of the hold
            if (deck.holds.of(.four_beat).flag and !std.meta.eql(loopStart(deck), loopStart(out.deck))) out.deck.holds.end(.four_beat);
            settle(&out.deck, jog_, limits, wake_ns);
            switch (out.deck.track) {
                .empty => {},
                .loaded => |*now| {
                    // a track just loaded was never away: nothing of the deck before is its
                    const was = switch (deck.track) {
                        .loaded => |playing| if (std.meta.eql(playing.of, now.of)) playing else now.*,
                        .empty => now.*,
                    };
                    out.cut = slipSettle(was, deck.platter, out.deck.slip, now, &out.deck.holds, &out.deck.platter, jog_) orelse out.cut;
                },
            }
            switch (event) {
                .command => |sent| switch (sent) {
                    .load, .unload => marks.* = .{ .by = marks.by },
                    else => {},
                },
                // a deck with no track has no marks to fill
                .marks => |file| switch (out.deck.track) {
                    .empty => {},
                    .loaded => |*now| {
                        marks.fill(file);
                        // the loops at the ends of what there is are the grid's
                        if (now.remains) |r| now.remains = .of(.{ .in = r.in, .out = r.out }, &marks.marks, remains_frames);
                    },
                },
                // nor any points for a change to be of
                .points => |change| if (out.deck.track == .loaded) marks.take(change),
                .remains => |said| switch (out.deck.track) {
                    .empty => {},
                    .loaded => |*now| {
                        var there: There = .{};
                        if (said) |runs| for (runs.runs[0..runs.count]) |run| there.add(run, now.frames);
                        // runs that are none of the track's say nothing
                        if (said == null or there.count != 0) {
                            marks.there = there;
                            if (there.near(now.at.frame)) |run| inRun(now, &out.deck.holds, .of(run, &marks.marks, remains_frames)) else now.remains = null;
                        }
                    },
                },
                .wake, .reply => {},
            }
            if (out.edit) |edit| marks.edit(edit, out.deck.track.loaded.frames, wake_ns);
            // a deck put outside its run of what there is, by this event or by a block before it: it
            // has the one it is in now, or the nearest
            if (out.refused == null) switch (out.deck.track) {
                .empty => {},
                .loaded => |*now| if (now.remains) |r| if (!r.has(now.at.frame)) if (marks.there.near(now.at.frame)) |run| {
                    if (run.in != r.in or run.out != r.out) inRun(now, &out.deck.holds, .of(run, &marks.marks, remains_frames));
                },
            };
            return .{ .deck = out.deck, .cut = out.cut, .refused = out.refused, .noted = out.noted, .edit = out.edit };
        }

        /// The loop a deck makes at an end of what there is of a track with no beat's length.
        const remains_frames: u32 = 2 * d.rate;

        /// The deck to keep when a press would take it to a place of its track that can no longer
        /// be read, or sound it from one; null when the press stands. One that would wait for its
        /// beat was made at once before this (`waitsElsewhere`). A key let go and the hand are
        /// never refused: a deck they leave at such a place is put in what there is by its next
        /// block (`putInside`).
        fn astray(deck: Deck, out: *const Taken, event: Event, there: *const There) ?Deck {
            const was = if (deck.track == .loaded) &deck.track.loaded else return null;
            const now = if (out.deck.track == .loaded) &out.deck.track.loaded else return null;
            if (now.remains == null or out.refused != null) return null;
            var kept = deck;
            switch (event) {
                .command => |sent| switch (sent) {
                    .pad, .reloop, .loop_call, .track_back => {},
                    .search_up => |way| kept.holds.end(searchSlot(way)),
                    else => return null,
                },
                .wake, .marks, .points, .remains, .reply => return null,
            }
            // put there, looping from there, or sounded from the place it stands on. A point set
            // where a deck stands and a loop left there are no jump
            const loops = now.loop.played() != null and !std.meta.eql(was.loop, now.loop);
            const sounds = was.transport != .playing and now.transport == .playing;
            const goes = loops or sounds or !std.meta.eql(was.at, now.at);
            return if (goes and there.at(now.at.frame) == null) kept else null;
        }

        /// The run of what there is that a deck is in, as it is said or as the deck comes to
        /// another. A place underneath and a jump that waits are of the run they were begun in,
        /// and no block goes on from one to another: slip ends where the deck is, as in a scan,
        /// and so does the wait.
        fn inRun(now: *Playing, holds: *Holds, run: Remains) void {
            now.remains = run;
            if (now.slip) |under| if (!Bounds.in(run, now.frames).holds(under)) {
                now.slip = null;
                holds.endAway();
            };
            if (now.waiting) |wait| if (!run.has(wait.to)) {
                now.waiting = null;
            };
        }

        /// Whether a deck's jump waits for a beat to go outside the run of what there is that the
        /// deck is in.
        fn waitsElsewhere(deck: *const Deck) bool {
            const now = if (deck.track == .loaded) &deck.track.loaded else return false;
            const wait = now.waiting orelse return false;
            return if (now.remains) |r| !r.has(wait.to) else false;
        }

        /// The places a deck's hand, a scrub, a scan and a jump are held to: its track's first
        /// frame to just past its last, and of a playing deck whose track can no longer be read
        /// what there is of it, up to just before an end that is not the track's.
        const Bounds = struct {
            there: sinc.Loop,
            low: i64,
            high: i64,

            fn of(playing: *const Playing) Bounds {
                if (playing.transport == .playing) if (playing.remains) |r| return .in(r, playing.frames);
                return .{ .there = .{ .in = 0, .out = playing.frames }, .low = 0, .high = @as(i64, playing.frames) << 32 };
            }

            /// A run's, of a track of `frames`.
            fn in(run: Remains, frames: u32) Bounds {
                return .{ .there = .{ .in = run.in, .out = run.out }, .low = @as(i64, run.in) << 32, .high = (@as(i64, run.out) << 32) - @intFromBool(run.out < frames) };
            }

            /// Whether a place is one of these.
            fn holds(self: Bounds, at: Position) bool {
                return at.fixed() >= self.low and at.fixed() <= self.high;
            }

            fn within(self: Bounds, at: i64) u64 {
                return @intCast(std.math.clamp(at, self.low, self.high));
            }
        };

        /// A loop the deck plays that reaches outside what there is of its track is left as the
        /// deck comes to go round it or to an end of what there is, in a block that slides from
        /// `from` to `to`, and at once by a deck outside, which is put elsewhere: it stays set, and
        /// the deck plays on to the end of what there is. Before slip is settled, which such a
        /// loop may hold the deck away with.
        fn outgrown(now: *Playing, holds: *Holds, from: Step, to: Step) void {
            const there = now.remains orelse return;
            const l = now.loop.played() orelse return;
            if (now.transport != .playing or there.holds(l)) return;
            const at = now.at.fixed();
            const back = travel(-from, -to);
            const ends = at + travel(from, to) >= @as(u64, @min(l.out, there.out)) << 32;
            const starts = back != 0 and at < back + (@as(u64, @max(l.in, there.in)) << 32);
            if (there.has(now.at.frame) and !ends and !starts) return;
            now.loop = now.loop.left();
            // 4 BEAT's hold is of the loop its press made
            if (holds.of(.four_beat).flag) holds.end(.four_beat);
        }

        /// The furthest a block that slides from `from` to `to` goes forward, in 2^-32 of a frame.
        fn travel(from: Step, to: Step) u64 {
            return @as(u64, @intCast(@max(from, to, 0))) * d.block_frames;
        }

        /// A playing deck found outside what there is of its track, its direction `forward` or
        /// back, is put inside by whole lengths of the loop at that end, so a loop of whole beats
        /// keeps it on the beat. Past the end it plays to, it is in that loop; before the other, it
        /// plays on from there. Before the platter is read, so that a hand goes on from there too.
        /// The cut it is.
        fn putInside(now: *Playing, holds: *Holds, state: *platter.State, jog_: *const Tracker, forward: bool) ?Cut {
            const there = now.remains orelse return null;
            if (now.transport != .playing) return null;
            const past = there.out < now.frames and now.at.frame >= there.out;
            if (!past and now.at.frame >= there.in) return null;
            const played = now.loop.played();
            const l = played orelse there.loopAt(past);
            if (played == null and past == forward) now.loop = .{ .looping = l };
            const way: i64 = if (past) unit else -unit;
            // the place underneath of a deck held away since it was put outside is there too
            if (now.slip) |*under| if (!Bounds.in(there, now.frames).holds(under.*)) {
                under.* = .of(@intCast(sinc.position.round(@intCast(under.fixed()), way, l)));
            };
            return move(now, holds, state, jog_, .seam, .of(@intCast(sinc.position.round(@intCast(now.at.fixed()), way, l))));
        }

        /// A playing deck whose track can no longer be read, held to what there is of it in a
        /// block that slides from `from` to `to`, its direction `forward` or back. The block is to
        /// rest, silent, when this is true:
        ///
        /// - coming to the end of what there is that the deck plays to, it loops the last beats
        ///   there, so that it is never silent. A jump that waits for a beat before that end was
        ///   made before this
        /// - coming to the other end, as under a hand, in a rev slip or while the motor still
        ///   turns round, it rests, as at the track's own start
        ///
        /// Nothing is done at an end that is the track's own, nor while the deck plays a loop,
        /// which is whole inside (`outgrown`) and which the walk takes it round.
        fn keptThere(now: *Playing, holds: *Holds, from: Step, to: Step, forward: bool) bool {
            const there = now.remains orelse return false;
            if (now.transport != .playing) return false;
            const at = now.at.fixed();
            const on = travel(from, to);
            const back = travel(-from, -to);
            const ends = there.out < now.frames and on != 0 and at + on >= @as(u64, there.out) << 32;
            const starts = there.in > 0 and back != 0 and at < back + (@as(u64, there.in) << 32);
            if (now.loop.played()) |l| {
                // the walk takes the deck round it by the way the block begins: one that turns
                // from a loop it has not come to is not taken round
                const way = sinc.position.heading(from, to);
                return (way > 0 and now.at.frame < l.in and starts) or (way < 0 and now.at.frame >= l.out and ends);
            }
            if (!(if (forward) ends else starts)) return ends or starts;
            now.loop = .{ .looping = there.loopAt(forward) };
            if (holds.of(.four_beat).flag) holds.end(.four_beat);
            return false;
        }

        /// The start of the loop the deck plays round, null for a deck that plays none.
        fn loopStart(deck: Deck) ?u32 {
            return switch (deck.track) {
                .empty => null,
                .loaded => |playing| if (playing.loop.played()) |l| l.in else null,
            };
        }

        /// How a hold stands at a wake: its time not come, come, or so long past (a thread
        /// that stood still for a hold's time more) that the hold is let lapse.
        const Timing = enum { waits, due, lapsed };

        fn holdAt(now_ms: Holds.Ms, since_ms: Holds.Ms) Timing {
            const held: u32 = now_ms -% since_ms;
            if (held < d.loop_hold_ms) return .waits;
            return if (held < 2 * d.loop_hold_ms) .due else .lapsed;
        }

        /// A SEARCH key's place among the holds.
        fn searchSlot(way: command.Search) Holds.Slot {
            return switch (way) {
                .forward => .search_forward,
                .back => .search_back,
            };
        }

        /// An event applied, before an adjustment of the loop is begun or ended by what it changed.
        fn taken(deck: Deck, marks: *const Marks, jog_: *const Tracker, limits: *const platter.Limits, event: Event, wake_ns: u64) Taken {
            const sounding = switch (deck.track) {
                .empty => false,
                .loaded => |playing| playing.transport == .playing,
            };
            var to = deck;
            switch (event) {
                .command => |sent| switch (sent) {
                    .load => |load| {
                        to.track = .{ .loaded = .{
                            .of = load.of,
                            .frames = load.frames,
                            .at = .{ .frame = 0 },
                            .transport = .stopped,
                        } };
                        to.platter = Platter.loaded(deck.platter, jog_, seenOf(deck, limits, wake_ns));
                        // a key down across it is nothing to the track that comes
                        to.holds = .{};
                        to.reverse = false;
                        return .{ .deck = to, .cut = if (sounding) .replaced else null };
                    },
                    .unload => {
                        to.track = .empty;
                        to.platter = Platter.loaded(deck.platter, jog_, seenOf(deck, limits, wake_ns));
                        // a key down across it is nothing to the track that comes
                        to.holds = .{};
                        return .{ .deck = to, .cut = if (sounding) .replaced else null };
                    },
                    // locked, it unlocks; else with SHIFT down it locks; else the tempo is 0. A
                    // slider that does not stand on the tempo then has it to catch
                    .tempo_reset => {
                        if (deck.tempo.locked) {
                            to.tempo.locked = false;
                            to.tempo.caught = onTempo(&to);
                        } else if (deck.shift) {
                            to.tempo.locked = true;
                        } else {
                            setTempo(&to, 0);
                            to.tempo.caught = onTempo(&to);
                        }
                        return .{ .deck = to };
                    },
                    // the next range, the first after the last
                    .tempo_range => {
                        ranged(&to, control.tempo.next(deck.tempo.range));
                        return .{ .deck = to };
                    },
                    // set, not gone on from: a range no deck has is passed over
                    .tempo_range_kept => |range| {
                        if (range < control.tempo.ranges_ppm.len) ranged(&to, range);
                        return .{ .deck = to };
                    },
                    .loop_in => {
                        to.holds.begin(.loop_in, .timed(msOf(wake_ns)));
                        switch (to.track) {
                            .empty => {},
                            .loaded => |*playing| switch (playing.loop) {
                                // SHIFT and IN while looping: back to the loop's start (a cut)
                                .looping => |l| if (deck.shift) {
                                    const cut = move(playing, &to.holds, &to.platter, jog_, .seam, .{ .frame = l.in });
                                    return .{ .deck = to, .cut = cut };
                                } else {
                                    // IN on a looping deck keeps the start, for the jog to move while
                                    // it is held (IN ADJUST)
                                },
                                .none, .started, .set => {
                                    playing.loop = .{ .started = onBeat(deck, marks, playing.*) };
                                    // the loop a RELOOP waits to play is no longer set
                                    if (playing.waiting) |wait| if (wait.what == .reloop) {
                                        playing.waiting = null;
                                    };
                                },
                            },
                        }
                        return .{ .deck = to };
                    },
                    .loop_out => {
                        to.holds.begin(.loop_out, .down);
                        return loopOut(to, marks, jog_);
                    },
                    .loop_in_up => {
                        to.holds.end(.loop_in);
                        return .{ .deck = to };
                    },
                    .loop_out_up => {
                        to.holds.end(.loop_out);
                        return .{ .deck = to };
                    },
                    .four_beat_up => {
                        to.holds.end(.four_beat);
                        return .{ .deck = to };
                    },
                    .reloop => return reloop(to, marks, jog_),
                    .pad => |n| {
                        if (n >= command.pads) return .{ .deck = to };
                        return switch (deck.pads) {
                            .hot_cue => pressHot(to, marks, jog_, n),
                            .beat_loop => beatLoop(to, marks, jog_, command.PadMode.beats(n)),
                            .slip_loop => slipLoop(to, marks, jog_, command.PadMode.beats(n)),
                            .beat_jump => beatJump(to, marks, jog_, command.PadMode.jump(n)),
                        };
                    },
                    // the pad that sounds the deck from its hot cue, or holds its slip loop:
                    // any other is passed over, whatever the mode
                    .pad_up => |n| {
                        if (n >= command.pads) return .{ .deck = to };
                        const cut = letGoHot(&to, jog_, n);
                        slipLoopUp(&to, command.PadMode.beats(n));
                        return .{ .deck = to, .cut = cut };
                    },
                    .pad_mode => |mode| {
                        if (mode == deck.pads) return .{ .deck = to };
                        const cut = letGoPads(&to, jog_);
                        to.pads = mode;
                        return .{ .deck = to, .cut = cut };
                    },
                    .four_beat => {
                        const loops = switch (deck.track) {
                            .empty => false,
                            .loaded => |playing| playing.loop == .looping,
                        };
                        // held on from a press on a deck that was not looping: eight beats
                        if (loops) to.holds.end(.four_beat) else to.holds.begin(.four_beat, .timed(msOf(wake_ns)));
                        return if (loops)
                            resize(to, marks, jog_, if (deck.shift) .halve else .double)
                        else
                            beatLoop(to, marks, jog_, four_beats);
                    },
                    // a SEARCH key: held from its press and timed, a tap or a hold by when it
                    // comes up
                    .search => |way| {
                        if (deck.track == .empty) return .{ .deck = deck, .refused = .no_track };
                        to.holds.begin(searchSlot(way), .timed(msOf(wake_ns)));
                        return .{ .deck = to };
                    },
                    .search_up => |way| {
                        const hold = deck.holds.of(searchSlot(way));
                        to.holds.end(searchSlot(way));
                        const tapped = hold.on and hold.flag and @as(u32, msOf(wake_ns) -% hold.since()) < d.search.hold_ms;
                        return if (tapped) searchTap(to, marks, jog_, way) else .{ .deck = to };
                    },
                    .track_back => return trackBack(to, jog_),
                    .loop_store => return loopStore(to, marks),
                    .loop_call => |way| return loopCall(to, marks, jog_, way),
                    .loop_delete => return loopDelete(to, marks),
                    .shift => |down| {
                        to.shift = down;
                        // SHIFT let go: a scrub ends (no cool-down for the jog)
                        if (deck.shift and !down) to.platter = Platter.unshifted(deck.platter, jog_, seenOf(to, limits, wake_ns));
                        return .{ .deck = to };
                    },
                    .slide => |place| {
                        slid(&to, place);
                        return .{ .deck = to };
                    },
                    .brake_ms => |time| {
                        to.times.brake_ms = time;
                        return .{ .deck = to };
                    },
                    .start_ms => |time| {
                        to.times.start_ms = time;
                        return .{ .deck = to };
                    },
                    .lift_ms => |time| {
                        to.times.lift_ms = time;
                        return .{ .deck = to };
                    },
                    .slip => {
                        // with SHIFT the key turns instant start, and SLIP stands as it is
                        if (deck.shift) to.instant = !deck.instant else to.slip = !deck.slip;
                        return .{ .deck = to };
                    },
                    .jog_mode => {
                        to.rim = !deck.rim;
                        // while a loop's end or a search has the jog the platter is told when it has
                        // it again
                        if (adjustingOf(deck) != null or deck.searched != null) return .{ .deck = to };
                        const moved = Platter.wayChanged(deck.platter, jog_, seenOf(deck, limits, wake_ns), to.rim);
                        to.platter = moved.state;
                        return .{ .deck = to, .noted = moved.noted };
                    },
                    .quantize => |on| {
                        to.quantize = on;
                        return .{ .deck = to };
                    },
                    .reverse => {
                        // a rev slip is a playing deck's, one that no key sounds from a point
                        const plays: ?*Playing = switch (to.track) {
                            .empty => null,
                            .loaded => |*p| if (p.transport == .playing and !deck.holds.on(.preview)) p else null,
                        };
                        // REV alone is one with SLIP on, on a deck whose direction is forward;
                        // else it turns the direction
                        if (!deck.shift and (!deck.slip or deck.reverse or plays == null)) {
                            to.reverse = !deck.reverse;
                            return .{ .deck = to };
                        }
                        const playing = plays orelse return .{ .deck = deck, .refused = if (deck.track == .empty) .no_track else .must_play };
                        to.holds.begin(.rev_slip, .down);
                        playing.slip = playing.slip orelse playing.at;
                        return .{ .deck = to };
                    },
                    // nothing holds the deck away any longer, unless something else does:
                    // the deck is put on its place (`slipSettle`)
                    .reverse_up => {
                        to.holds.end(.rev_slip);
                        return .{ .deck = to };
                    },
                    .released => {
                        to.holds.end(.loop_in);
                        to.holds.end(.loop_out);
                        to.holds.end(.four_beat);
                        to.holds.end(.rev_slip);
                        to.holds.end(.search_forward);
                        to.holds.end(.search_back);
                        const cut = letGoPads(&to, jog_);
                        return .{ .deck = to, .cut = cut };
                    },
                },
                .marks, .points, .remains => return .{ .deck = to },
                .wake => {
                    var out: Taken = .{ .deck = to };
                    // 4 BEAT held its time: the loop its press made doubled, once (a hold whose
                    // loop the deck left waits no more: `next` and `move`)
                    const now_ms = msOf(wake_ns);
                    if (to.holds.of(.four_beat).flag) switch (holdAt(now_ms, to.holds.of(.four_beat).since())) {
                        .waits => {},
                        .lapsed => out.deck.holds.end(.four_beat),
                        .due => {
                            out.deck.holds.end(.four_beat);
                            out = resize(out.deck, marks, jog_, .double);
                        },
                    };
                    // a SEARCH key down its time is a hold, and its let-go no tap
                    for ([_]Holds.Slot{ .search_forward, .search_back }) |slot| {
                        const hold = to.holds.of(slot);
                        if (hold.flag and @as(u32, now_ms -% hold.since()) >= d.search.hold_ms) {
                            out.deck.holds.begin(slot, .down);
                            out.refused = scanBegin(&out.deck, slot) orelse out.refused;
                        }
                    }
                    // LOOP IN held its time: four beats from the start it set, once
                    if (to.holds.of(.loop_in).flag) switch (holdAt(now_ms, to.holds.of(.loop_in).since())) {
                        .waits => {},
                        .lapsed => out.deck.holds.at(.loop_in).flag = false,
                        .due => {
                            out.deck.holds.at(.loop_in).flag = false;
                            const doubled = out;
                            out = loopInHeld(out.deck, marks, jog_);
                            out.cut = out.cut orelse doubled.cut;
                            out.refused = out.refused orelse doubled.refused;
                        },
                    };
                    return out;
                },
                .reply => |reply| {
                    var out: Taken = .{ .deck = to };
                    // the platter has nothing of the jog while it moves a loop's end, nor while a
                    // SEARCH key scans the deck, whose skips read how far it turned: the tracker
                    // keeps the touch for after. PLAY and CUE are the deck's still
                    const adjusting = adjustingOf(to);
                    if (adjusting != null or to.searched != null) {
                        if (reply.pressed.play) out.cut = pressPlay(&out.deck);
                        if (reply.pressed.cue) out.cut = pressCue(&out.deck, jog_) orelse out.cut;
                        if (reply.pressed.cue_up) out.cut = letGoCue(&out.deck, jog_) orelse out.cut;
                        if (out.deck.searched) |*searched| searched.turned +|= reply.edges.moved;
                        if (adjusting) |end| if (reply.edges.moved != 0) {
                            out.cut = moveEnd(&out.deck, jog_, end, reply.edges.moved) orelse out.cut;
                        };
                        return out;
                    }
                    const seen = seenOf(to, limits, wake_ns);
                    if (reply.edges.touch) |on| {
                        const moved = Platter.touched(to.platter, jog_, seen, on);
                        out.deck.platter = moved.state;
                        out.noted = moved.noted;
                    }
                    if (reply.pressed.play) out.cut = pressPlay(&out.deck);
                    if (reply.pressed.cue) out.cut = pressCue(&out.deck, jog_) orelse out.cut;
                    if (reply.pressed.cue_up) out.cut = letGoCue(&out.deck, jog_) orelse out.cut;
                    if (reply.edges.moved != 0) {
                        const moved = Platter.turned(out.deck.platter, jog_, seenOf(out.deck, limits, wake_ns), reply.edges.moved, .from(reply.ns));
                        out.deck.platter = moved.state;
                        out.noted = moved.noted orelse out.noted;
                    }
                    return out;
                },
            }
        }

        /// The time a start takes: the start time as last sent, or none with instant start on.
        /// The brake's is the setting's either way.
        fn startMs(deck: Deck) u16 {
            return if (deck.instant) 0 else deck.times.start_ms;
        }

        /// PLAY pressed: a stopped deck plays from its playhead, a playing one stops there, an empty
        /// one does nothing. A cut when there is no time to come and go in and the motor is heard.
        fn pressPlay(deck: *Deck) ?Cut {
            switch (deck.track) {
                .empty => return null,
                .loaded => |*playing| {
                    // sounding from a point with its key held: it plays on when the key is let go
                    const preview = deck.holds.at(.preview);
                    if (preview.on and !preview.flag) {
                        preview.flag = true;
                        return null;
                    }
                    const sounding = playing.transport == .playing;
                    // a rev slip is a playing deck's: PLAY ends it, and the deck stops on its
                    // place underneath (`slipSettle`)
                    deck.holds.end(.rev_slip);
                    playing.transport = if (sounding) .stopped else .playing;
                    const time = if (sounding) deck.times.brake_ms else startMs(deck.*);
                    // a scan is heard whatever the transport: PLAY in one cuts nothing
                    const motor_heard = (deck.platter == .free or deck.platter == .nudge) and !deck.holds.scanning();
                    return if (time != 0 or !motor_heard) null else if (sounding) .stop else .start;
                },
            }
        }

        /// The whole frame nearest where a deck's next block starts, within its track: where a
        /// press finds it.
        fn here(playing: Playing) u32 {
            const at = playing.at;
            const frame = at.frame +| @intFromBool(at.part >= 1 << 31);
            return @min(frame, playing.frames -| 1);
        }

        /// Where a point set now is put: where the deck is, or with QUANTIZE on and every
        /// beat's place known, the frame of the grid's beat nearest it.
        fn onBeat(deck: Deck, marks: *const Marks, playing: Playing) u32 {
            const at = here(playing);
            if (!deck.quantize) return at;
            return if (marks.grid.beatNear(at, playing.frames)) |frame| @intCast(frame) else at;
        }

        /// The wait of a jump to `to` pressed now, when it is to wait for its beat: QUANTIZE
        /// on, every beat's place known, the deck playing with its motor heard and no key
        /// sounding it from a point, and a beat still to come in the track, before the end of
        /// a loop the deck plays and of what there is of a track that can no longer be read. Null for a jump taken at once.
        fn waitFor(deck: Deck, marks: *const Marks, playing: Playing, to: u32, what: Waiting.What) ?Waiting {
            if (!deck.quantize or playing.transport != .playing or deck.holds.on(.preview)) return null;
            // a deck that travels backward takes a jump at once: the beat a deck comes to is
            // found forwards. So does one in rev slip, whichever way it is heard: the jump
            // may end the rev slip, and the block that made it would be the wrong way
            if (deck.holds.on(.rev_slip) or goesBack(deck.reverse, playing.motor)) return null;
            // a scan is a place sought by ear: nothing waits in one
            if (deck.holds.scanning()) return null;
            switch (deck.platter) {
                .free, .nudge => {},
                .held, .spin, .scrub => return null,
            }
            const beat = marks.grid.beatFrom(playing.at.frame, playing.frames) orelse return null;
            const wait: Waiting = .{ .beat = @intCast(beat), .to = to, .since = playing.at.frame, .what = what };
            return if (standing(playing, deck.platter, wait, false) == .waiting) wait else null;
        }

        /// The deck still, at once: no motor, no step, nothing to slide from, so its next
        /// block is a cut where a move puts it.
        fn stilled(playing: *Playing, holds: *Holds) void {
            playing.transport = .stopped;
            playing.motor = 0;
            playing.step = 0;
            playing.slid = false;
            holds.end(.preview);
        }

        /// Why a deck's place is written (docs/spec/deck.md, "The move").
        const Why = union(enum) {
            /// CUE on a playing deck, and the key that sounds a stopped deck let go: back to
            /// the cue point.
            cue,
            /// CUE on a stopped deck away from its cue point: the cue point is the whole
            /// frame where the deck stands, and the deck is on it.
            cue_set,
            /// A hot cue's pad, taken at once: its point, and SLIP's switch.
            hot_cue: struct { point: u32, slip_on: bool },
            /// A hot cue's jump that waited for its beat, made: its point. The place is the
            /// point less what the block still has to go to the beat.
            hot_cue_waited: u32,
            /// RELOOP, at once or made on its beat: the loop set is played from its start.
            reloop,
            /// A place in the loop the deck plays, taken by the loop's own rule: a deck at or
            /// past the end of a loop made or resized, where it would have been in the loop
            /// (`sinc.position.round`); SHIFT and IN, the loop's start. And a playing deck found
            /// outside what there is of its track, put inside by the same rule.
            seam,
            /// A loop's end moved by the jog before the deck: the loop's start.
            end_moved,
            /// CALL: a stored loop, the deck at its start.
            loop_call: sinc.Loop,
            /// A jump of beats: the loop the deck plays as the jump moved it, when it plays one.
            jump: ?sinc.Loop,
            /// Slip's return: the place underneath.
            slip,
            /// A scan's skip, and the track's start: a place sought, as the scan's start is. The loop the
            /// deck plays is left, still set, and slip ends where the deck is put.
            scan,
            /// The platter's own place: a held record at rest, and a scrub's counts.
            platter,
        };

        /// The deck's place written, `to`, at a block's start. Every write of `Playing.at`
        /// that is not a block's own walk (`after`) or a load is this one, and what follows
        /// of the cue point, the loop, slip, a jump that waits and the platter is by `why`
        /// alone: the table of docs/spec/deck.md, "The move". One caller adds to it, `jumpBy`, for
        /// a stopped deck's step of a search.
        /// The platter told is `Platter.cued` at the place's frame. What is returned is the
        /// cut the write is when the deck sounds: the caller knows whether it does. Slip's
        /// return to where the deck is already is none.
        fn move(now: *Playing, holds: *Holds, state: *platter.State, jog_: *const Tracker, why: Why, to: Position) ?Cut {
            const moved = !std.meta.eql(to, now.at);
            const looped = now.loop.played();
            now.at = to;
            // put on the first frame it rests on, as by a hand at rest there, the deck is off
            // its start still
            now.off_start = now.off_start and !moved;
            switch (why) {
                .cue_set => now.cue = to.frame,
                .hot_cue => |hot| now.cue = hot.point,
                .hot_cue_waited => |point| now.cue = point,
                .loop_call => |l| now.cue = l.in,
                .cue, .reloop, .seam, .end_moved, .jump, .slip, .scan, .platter => {},
            }
            switch (why) {
                // out of the loop that plays, the deck leaves it; the loop stays set
                .hot_cue, .hot_cue_waited => {
                    const point = now.cue;
                    switch (now.loop) {
                        .looping => |l| if (point < l.in or point >= l.out) {
                            now.loop = .{ .set = l };
                        },
                        .none, .started, .set => {},
                    }
                },
                .reloop => switch (now.loop) {
                    .set => |l| now.loop = .{ .looping = l },
                    .none, .started, .looping => {},
                },
                .loop_call => |l| now.loop = .{ .looping = l },
                .jump => |with| if (with) |l| {
                    now.loop = .{ .looping = l };
                },
                .scan => now.loop = now.loop.left(),
                .cue, .cue_set, .seam, .end_moved, .slip, .platter => {},
            }
            const start: ?u32 = if (looped) |l| l.in else null;
            const starts: ?u32 = if (now.loop.played()) |l| l.in else null;
            // as in `next`: the doubling hold of a loop left has nothing to double
            if (holds.of(.four_beat).flag and start != starts) holds.end(.four_beat);
            const slip_ends = switch (why) {
                .cue, .loop_call, .slip, .scan => true,
                // played with SLIP off on a deck that is away: the deck is where the press
                // put it, and nothing takes it back
                .hot_cue => |hot| !hot.slip_on,
                // made for a press that holds nothing with slip, on a deck that is away
                .hot_cue_waited => holds.of(.pad).key().kind != .hot_cue,
                .cue_set, .reloop, .seam, .end_moved, .jump, .platter => false,
            };
            if (slip_ends) {
                now.slip = null;
                holds.endAway();
            }
            switch (why) {
                .seam, .end_moved, .platter => {},
                .cue, .cue_set, .hot_cue, .hot_cue_waited, .reloop, .loop_call, .jump, .slip, .scan => now.waiting = null,
            }
            switch (why) {
                .end_moved, .platter => {},
                .cue, .cue_set, .hot_cue, .hot_cue_waited, .reloop, .seam, .loop_call, .jump, .slip, .scan => state.* = Platter.cued(state.*, jog_, to.frame),
            }
            return switch (why) {
                .cue, .loop_call => .cue,
                .hot_cue, .hot_cue_waited => .hot_cue,
                .reloop, .seam, .end_moved => .reloop,
                .jump, .scan => .jump,
                .slip => if (moved) .slip else null,
                .cue_set, .platter => null,
            };
        }

        /// CUE pressed (docs/spec/deck-points.md). On a playing deck: back to the
        /// cue point and stopped, at once, whatever the platter does (a hold goes on from the cue, a
        /// spin ends). On a stopped deck standing on its cue point, with the platter free or nudged:
        /// it sounds from there at the tempo's speed, at once, while CUE is held. On any other
        /// stopped deck: the cue point moves to where it stands. A scrub takes no CUE.
        fn pressCue(deck: *Deck, jog_: *const Tracker) ?Cut {
            const playing = switch (deck.track) {
                .empty => return null,
                .loaded => |*p| p,
            };
            if (deck.platter == .scrub) return null;
            // CUE ends a jump that waits, on a deck it finds stopped as on one it stops
            playing.waiting = null;
            if (playing.transport == .playing) {
                stilled(playing, &deck.holds);
                return move(playing, &deck.holds, &deck.platter, jog_, .cue, .{ .frame = playing.cue });
            }
            if (onCue(playing.*) and motorHeard(deck.platter)) {
                sound(playing, &deck.holds, deck.tempo.ppm, .cue);
                return .cue;
            }
            // a hold keeps the record on the mark, so the next press finds the deck on its cue
            return move(playing, &deck.holds, &deck.platter, jog_, .cue_set, .{ .frame = here(playing.*) });
        }

        /// Whether the platter leaves a stopped deck's motor to be heard, were it to run.
        fn motorHeard(state: platter.State) bool {
            return switch (state) {
                .free, .nudge => true,
                .held, .spin, .scrub => false,
            };
        }

        /// A stopped deck sounds from where it stands at the tempo's speed, at once, while
        /// `key` is held.
        fn sound(playing: *Playing, holds: *Holds, tempo_ppm: i32, key: Key) void {
            const tempo_step = stepOf(tempo_ppm);
            playing.transport = .playing;
            playing.motor = tempo_step;
            playing.step = tempo_step;
            playing.slid = false;
            holds.begin(.preview, .keyed(key));
        }

        /// CUE let go: a deck sounding from its cue point goes back to it and stops, at once; one
        /// whose PLAY was pressed meanwhile plays on.
        fn letGoCue(deck: *Deck, jog_: *const Tracker) ?Cut {
            if (deck.track == .empty) return null;
            // a pad has the hold: CUE's let-go is not its
            const preview = deck.holds.of(.preview);
            if (preview.on and preview.key() != Key.cue) return null;
            return if (letGo(deck, jog_)) .cue else null;
        }

        /// The key that sounds a stopped deck from its point is let go: the deck goes back to the
        /// point and stops, at once, and that is said; one whose PLAY was pressed meanwhile plays
        /// on. The point is the deck's cue point: a hot cue played moved it there.
        fn letGo(deck: *Deck, jog_: *const Tracker) bool {
            const playing = &deck.track.loaded;
            const preview = deck.holds.of(.preview);
            if (!preview.on) return false;
            if (preview.flag) {
                deck.holds.end(.preview);
                return false;
            }
            stilled(playing, &deck.holds);
            _ = move(playing, &deck.holds, &deck.platter, jog_, .cue, .{ .frame = playing.cue });
            return true;
        }

        /// A hot cue's pad pressed (docs/spec/deck-points.md). A point not set is set where
        /// the deck is, and the deck goes on as it was. A point set: the deck goes to it, the cue
        /// point with it. Playing, it plays on from there; stopped with the motor heard, it sounds
        /// from there at the tempo's speed while the pad is held; under a hand the hold goes on
        /// from the point where the platter is. With SHIFT a point set is cleared. A scrub takes
        /// no pad, and an empty deck none.
        fn pressHot(deck: Deck, marks: *const Marks, jog_: *const Tracker, n: u8) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            // a scrub takes no pad, to set and to clear as to play; a track of no frames has no
            // frame for a point
            if (deck.platter == .scrub) return .{ .deck = deck, .refused = .moved };
            if (playing.frames == 0) return .{ .deck = deck, .refused = .nothing_there };
            const set = marks.points.hotCue(n);
            if (deck.shift) {
                if (set == null) return .{ .deck = deck, .refused = .nothing_there };
                return .{ .deck = deck, .edit = .{ .hot_cue = .{ .index = n, .frame = null } } };
            }
            const point = set orelse return .{ .deck = deck, .edit = .{ .hot_cue = .{ .index = n, .frame = onBeat(deck, marks, playing.*) } } };
            // a point of the track: its last frame at the most, as a press finds the deck
            const frame: u32 = @intCast(@min(point, playing.frames -| 1));
            // with slip a pad pressed on a playing deck holds it away for as long as it is held
            if (deck.slip and playing.transport == .playing and !to.holds.on(.preview)) {
                to.holds.begin(.pad, .keyed(.hotCue(n)));
                playing.slip = playing.slip orelse playing.at;
            }
            // on the beat: the deck plays on, and the block that would reach its beat goes
            if (waitFor(to, marks, playing.*, frame, .hot_cue)) |wait| {
                playing.waiting = wait;
                return .{ .deck = to };
            }
            _ = move(playing, &to.holds, &to.platter, jog_, .{ .hot_cue = .{ .point = frame, .slip_on = deck.slip } }, .{ .frame = frame });
            if (playing.transport == .playing) {
                // sounding from a point already, CUE's or another pad's: this pad has the hold now
                if (to.holds.on(.preview)) to.holds.at(.preview).value = Holds.Hold.keyed(.hotCue(n)).value;
                return .{ .deck = to, .cut = .hot_cue };
            }
            if (!motorHeard(deck.platter)) return .{ .deck = to };
            sound(playing, &to.holds, deck.tempo.ppm, .hotCue(n));
            return .{ .deck = to, .cut = .hot_cue };
        }

        /// A hot cue's pad let go: when it is the pad that sounds the deck, the deck goes back to
        /// the point and stops, as CUE's let-go does.
        fn letGoHot(deck: *Deck, jog_: *const Tracker, n: u8) ?Cut {
            const playing = switch (deck.track) {
                .empty => return null,
                .loaded => |*p| p,
            };
            // the pad that holds the deck away with slip: its jump, if it still waits for its
            // beat, is not made, and the deck goes back where it would have been (`slipSettle`)
            if (deck.holds.of(.pad) == Holds.Hold.keyed(.hotCue(n))) {
                deck.holds.end(.pad);
                if (playing.waiting) |wait| if (wait.what == .hot_cue) {
                    playing.waiting = null;
                };
                return null;
            }
            if (deck.holds.of(.preview).key() != Key.hotCue(n)) return null;
            return if (letGo(deck, jog_)) .hot_cue else null;
        }

        /// Every pad the deck took as held is let go, as that pad's own let-go does it: the
        /// pad that holds the deck away with slip, a hot cue's or a SLIP LOOP's, and the hot
        /// cue's pad that sounds a stopped deck. CUE is not a pad: its hold is the jog's.
        fn letGoPads(deck: *Deck, jog_: *const Tracker) ?Cut {
            const playing = switch (deck.track) {
                .empty => return null,
                .loaded => |*p| p,
            };
            if (deck.holds.on(.pad)) {
                if (deck.holds.of(.pad).key().kind == .slip_loop) {
                    playing.loop = playing.loop.left();
                } else if (playing.waiting) |wait| if (wait.what == .hot_cue) {
                    playing.waiting = null;
                };
                deck.holds.end(.pad);
                return null;
            }
            if (deck.holds.of(.preview).key().kind != .hot_cue) return null;
            return if (letGo(deck, jog_)) .hot_cue else null;
        }

        /// OUT pressed: with a start set and the deck past it, the loop's end where the deck is,
        /// and the deck loops at once. With QUANTIZE on the end is on the nearest beat, and a
        /// deck past it is where it would have been in the loop. Refused with no start, or at
        /// or before it.
        fn loopOut(deck: Deck, marks: *const Marks, jog_: *const Tracker) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            // OUT on a looping deck keeps the end, for the jog to move while it is held (OUT ADJUST)
            if (playing.loop == .looping) return .{ .deck = deck };
            const in = playing.loop.start() orelse return .{ .deck = deck, .refused = .nothing_there };
            const out = onBeat(deck, marks, playing.*);
            if (out <= in) return .{ .deck = deck, .refused = .too_short };
            const l: sinc.Loop = .{ .in = in, .out = out };
            playing.loop = .{ .looping = l };
            playing.waiting = null;
            // only an end put on a beat behind the deck leaves the deck past it
            const cut = if (out < here(playing.*)) intoLoop(&to, jog_, l) else null;
            return .{ .deck = to, .cut = cut };
        }

        /// RELOOP/EXIT pressed: a looping deck leaves its loop and plays on, the loop kept; a deck
        /// with a loop set goes to its start and loops (a cut), on the beat with QUANTIZE on:
        /// the deck plays on until the block that would reach its beat. Refused with no loop set.
        fn reloop(deck: Deck, marks: *const Marks, jog_: *const Tracker) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            switch (playing.loop) {
                .none, .started => return .{ .deck = deck, .refused = .nothing_there },
                .looping => |l| {
                    playing.loop = .{ .set = l };
                    return .{ .deck = to };
                },
                .set => |l| {
                    if (waitFor(to, marks, playing.*, l.in, .reloop)) |wait| {
                        playing.waiting = wait;
                        return .{ .deck = to };
                    }
                    // before `to` is read: the move writes it
                    const cut = move(playing, &to.holds, &to.platter, jog_, .reloop, .{ .frame = l.in });
                    return .{ .deck = to, .cut = cut };
                },
            }
        }

        /// The power of two of beats the 4 BEAT key's loop is long.
        const four_beats = 2;

        /// The loop of two to the power `exp` beats from `from`, by the track's grid: null with
        /// no beat's length, for a length there is none of, and for one that ends past the
        /// track, which is never cut short.
        fn loopOfBeats(marks: *const Marks, from: u32, exp: i8, frames: u32) ?sinc.Loop {
            const beats = grid.beatsOf(exp) orelse return null;
            const l = marks.grid.loopOf(from, beats, frames) catch return null;
            return .{ .in = @intCast(l.in), .out = @intCast(l.out) };
        }

        /// Why `loopOfBeats` gives none.
        fn whyNoLoop(marks: *const Marks) Refused {
            return if (marks.grid == .none) .no_grid else .out_of_track;
        }

        /// The power of two of beats a loop is long by the track's grid, when it is one
        /// (`Grid.expOf`): however it was made.
        fn beatsOfLoop(marks: *const Marks, l: sinc.Loop, frames: u32) ?i8 {
            return marks.grid.expOf(.{ .in = l.in, .out = l.out }, frames);
        }

        /// A loop of beats asked (docs/spec/deck-loops.md): a loop of two to the power
        /// `exp` beats from where the deck is, and the deck loops at once, on as it was; with
        /// QUANTIZE on it starts on the nearest beat, and a deck past its end is where it
        /// would have been in it. Asked
        /// of a deck that loops a loop of that length, it leaves the loop, which stays set.
        /// Refused on an empty deck, with no beat's length, and past the track's end.
        fn beatLoop(deck: Deck, marks: *const Marks, jog_: *const Tracker, exp: i8) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            switch (playing.loop) {
                .looping => |l| if (beatsOfLoop(marks, l, playing.frames) == exp) {
                    playing.loop = .{ .set = l };
                    return .{ .deck = to };
                },
                .none, .started, .set => {},
            }
            const l = loopOfBeats(marks, onBeat(deck, marks, playing.*), exp, playing.frames) orelse return .{ .deck = deck, .refused = whyNoLoop(marks) };
            playing.loop = .{ .looping = l };
            playing.waiting = null;
            // only a start put on a beat behind the deck can leave the deck past the loop's end
            const cut = intoLoop(&to, jog_, l);
            return .{ .deck = to, .cut = cut };
        }

        /// A SLIP LOOP pad pressed (docs/spec/deck-slip.md): on a playing deck, a loop of
        /// two to the power `exp` beats from where the deck is, as a loop of beats is made, for
        /// as long as the pad is held, the deck's motor going on underneath whatever SLIP is.
        /// The pad has the hold from any other. Refused on a deck that is empty or not playing,
        /// with no beat's length, for a length there is none of, and past the track's end.
        fn slipLoop(deck: Deck, marks: *const Marks, jog_: *const Tracker, exp: i8) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            if (playing.transport != .playing or deck.holds.on(.preview)) return .{ .deck = deck, .refused = .must_play };
            const l = loopOfBeats(marks, onBeat(deck, marks, playing.*), exp, playing.frames) orelse return .{ .deck = deck, .refused = whyNoLoop(marks) };
            to.holds.begin(.loop, .down);
            to.holds.begin(.pad, .keyed(.slipLoop(exp)));
            playing.slip = playing.slip orelse playing.at;
            playing.loop = .{ .looping = l };
            playing.waiting = null;
            const cut = intoLoop(&to, jog_, l);
            return .{ .deck = to, .cut = cut };
        }

        /// A SLIP LOOP pad let go: when it is the pad that holds the deck away, the deck leaves
        /// the loop, which stays set, and goes back where it would have been (`slipSettle`).
        fn slipLoopUp(deck: *Deck, exp: i8) void {
            const playing = switch (deck.track) {
                .empty => return,
                .loaded => |*p| p,
            };
            if (deck.holds.of(.pad) != Holds.Hold.keyed(.slipLoop(exp))) return;
            deck.holds.end(.pad);
            playing.loop = playing.loop.left();
        }

        /// What an event or the clock began or ended of slip (docs/spec/deck-slip.md), the
        /// deck's track `was` before it and its platter `was_platter`. With SLIP on, a hand
        /// that takes the record of a playing deck, and a playing deck that begins to loop,
        /// hold the deck away from where its motor would have it, from where it was. A hand
        /// off, and a loop left, hold it no longer. When nothing holds it the deck is put on
        /// the place underneath, at the motor's step, a spin ended: a cut, said when the place
        /// is not where the deck is.
        fn slipSettle(was: Playing, was_platter: platter.Tag, on: bool, now: *Playing, holds: *Holds, state: *platter.State, jog_: *const Tracker) ?Cut {
            // away, though its pad may just have been let go and nothing hold it any longer
            const away = now.slip != null;
            // what ends
            if (holds.on(.hand) and state.* != .held) holds.end(.hand);
            if (holds.on(.loop) and now.loop != .looping) {
                holds.end(.loop);
                // its pad holds nothing more
                if (holds.of(.pad).key().kind == .slip_loop) holds.end(.pad);
            }
            // what begins
            if (on and now.transport == .playing) {
                if (state.* == .held and was_platter != .held) holds.begin(.hand, .down);
                if (now.loop == .looping and was.loop != .looping) holds.begin(.loop, .down);
            }
            if (holds.away()) {
                now.slip = now.slip orelse was.at;
                return null;
            }
            if (!away) return null;
            now.step = now.motor;
            now.slid = false;
            // its own copy: the move ends slip, whose place this is
            const under = now.slip.?;
            return move(now, holds, state, jog_, .slip, under);
        }

        /// A deck that loops `l` and is at or past its end is put where it would have been in
        /// the loop: as far past its start, less whole lengths of the loop, so a loop made or
        /// shortened on the beat keeps the deck on the beat. A cut, and the platter is told.
        fn intoLoop(deck: *Deck, jog_: *const Tracker, l: sinc.Loop) ?Cut {
            const playing = &deck.track.loaded;
            const at = playing.at.fixed();
            const to: u64 = @intCast(sinc.position.round(@intCast(at), unit, l));
            if (to == at) return null;
            return move(playing, &deck.holds, &deck.platter, jog_, .seam, .of(to));
        }

        /// IN held its time (docs/spec/deck-loops.md): a loop of
        /// four beats from the start IN set, and the deck loops; a deck that has played past
        /// its end is where it would have been in it. On a looping deck IN held is the jog's
        /// (IN ADJUST), and nothing is changed. Refused with no start set.
        fn loopInHeld(deck: Deck, marks: *const Marks, jog_: *const Tracker) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            const in = switch (playing.loop) {
                .looping => return .{ .deck = deck },
                .none, .set => return .{ .deck = deck, .refused = .nothing_there },
                .started => |in| in,
            };
            const l = loopOfBeats(marks, in, four_beats, playing.frames) orelse return .{ .deck = deck, .refused = whyNoLoop(marks) };
            playing.loop = .{ .looping = l };
            playing.waiting = null;
            const cut = intoLoop(&to, jog_, l);
            return .{ .deck = to, .cut = cut };
        }

        const Resize = enum { halve, double };

        /// The loop halved or doubled (docs/spec/deck-loops.md): its end moved, its
        /// start kept. A loop a power of two of beats long by the grid becomes the grid's loop
        /// of half or twice the beats, so it stays on the beat however often it is resized; any
        /// other, and one past the lengths the grid gives, half or twice its frames. Never
        /// shorter than a frame, and never past the track's end: refused. A deck left past the
        /// new end of the loop it plays is put where it would have been in the shorter loop.
        fn resize(deck: Deck, marks: *const Marks, jog_: *const Tracker, how: Resize) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            const l = switch (playing.loop) {
                .none, .started, .set => return .{ .deck = deck, .refused = .nothing_there },
                .looping => |l| l,
            };
            const length = l.out - l.in;
            const resized: sinc.Loop = resized: {
                if (beatsOfLoop(marks, l, playing.frames)) |exp| {
                    const to_exp = switch (how) {
                        .halve => exp - 1,
                        .double => exp + 1,
                    };
                    if (grid.beatsOf(to_exp) != null) break :resized loopOfBeats(marks, l.in, to_exp, playing.frames) orelse return .{ .deck = deck, .refused = .out_of_track };
                }
                break :resized .{ .in = l.in, .out = l.in +| switch (how) {
                    .halve => @max(1, length / 2),
                    .double => length *| 2,
                } };
            };
            if (resized.out == l.out) return .{ .deck = deck, .refused = .too_short };
            if (resized.out > playing.frames) return .{ .deck = deck, .refused = .out_of_track };
            playing.loop = .{ .looping = resized };
            const cut = intoLoop(&to, jog_, resized);
            return .{ .deck = to, .cut = cut };
        }

        /// The deck's loop, set or played round.
        fn loopOfDeck(playing: Playing) ?sinc.Loop {
            return switch (playing.loop) {
                .none, .started => null,
                .set, .looping => |l| l,
            };
        }

        /// Which of the track's stored loops `l` is, when it is one: the same ends.
        fn storedAs(marks: *const Marks, l: sinc.Loop) ?u8 {
            for (0..points.loops) |i| {
                const stored = marks.points.loopAt(i) orelse continue;
                if (stored.in == l.in and stored.out == l.out) return @intCast(i);
            }
            return null;
        }

        /// MEMORY pressed (docs/spec/deck-loops.md): the deck's
        /// loop, set or played, is kept in the first of the track's places not in use. The deck
        /// is unchanged and the loop goes into the marks. Refused with no loop, with every place
        /// in use, and for a loop kept already.
        fn loopStore(deck: Deck, marks: *const Marks) Taken {
            const l = switch (deck.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |playing| loopOfDeck(playing) orelse return .{ .deck = deck, .refused = .nothing_there },
            };
            if (storedAs(marks, l) != null) return .{ .deck = deck, .refused = .stored_already };
            for (0..points.loops) |i| {
                if (marks.points.loopAt(i) == null) return .{ .deck = deck, .edit = .{ .store = .{ .index = @intCast(i), .in = l.in, .out = l.out } } };
            }
            return .{ .deck = deck, .refused = .full };
        }

        /// DELETE pressed: the stored loop the deck's loop is, cleared from the track's; the
        /// deck's own loop stays. Refused when the deck's loop is none of them.
        fn loopDelete(deck: Deck, marks: *const Marks) Taken {
            const none: Taken = .{ .deck = deck, .refused = .nothing_there };
            const l = switch (deck.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |playing| loopOfDeck(playing) orelse return none,
            };
            const index = storedAs(marks, l) orelse return none;
            return .{ .deck = deck, .edit = .{ .clear = .{ .index = index, .in = l.in, .out = l.out } } };
        }

        /// CALL pressed: the stored loop whose start is next after, or last before, where the
        /// deck is. The deck goes to its start and stops there, at once, the cue point with it,
        /// and the loop is the deck's: PLAY plays into it, and it loops. A cut when the deck
        /// played. A stored loop that is not of this track (its end past the track's) is
        /// none. Refused with none that way; a scrub takes no jump, and an empty deck none.
        fn loopCall(deck: Deck, marks: *const Marks, jog_: *const Tracker, way: command.LoopCall) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            if (deck.platter == .scrub) return .{ .deck = deck, .refused = .moved };
            const at = here(playing.*);
            var found: ?sinc.Loop = null;
            for (0..points.loops) |i| {
                const stored = marks.points.loopAt(i) orelse continue;
                if (stored.out <= stored.in or stored.out > playing.frames) continue;
                const l: sinc.Loop = .{ .in = @intCast(stored.in), .out = @intCast(stored.out) };
                const nearer = switch (way) {
                    .next => l.in > at and (found == null or l.in < found.?.in),
                    .previous => l.in < at and (found == null or l.in > found.?.in),
                };
                if (nearer) found = l;
            }
            const l = found orelse return .{ .deck = deck, .refused = .nothing_there };
            const sounding = playing.transport == .playing;
            stilled(playing, &to.holds);
            const cut = move(playing, &to.holds, &to.platter, jog_, .{ .loop_call = l }, .{ .frame = l.in });
            return .{ .deck = to, .cut = if (sounding) cut else null };
        }

        /// A jump of beats: the deck goes two to the power `exp` beats of the grid on, or back,
        /// from where its next block starts, its part of a frame kept, held to the track: its
        /// first frame, and its last. A loop that plays moves with it by the same beats, so
        /// the deck is where it was in it; where that loop would not lie in the track, the
        /// jump is refused. At once, with QUANTIZE or without: whole beats keep the beat as it
        /// is. A jump that waits is replaced. With a tempo alone the beats are the tempo's.
        /// Refused with no beat's length; a scrub takes no jump, and an empty deck none.
        fn beatJump(deck: Deck, marks: *const Marks, jog_: *const Tracker, jump: command.BeatJump) Taken {
            if (deck.track == .empty) return .{ .deck = deck, .refused = .no_track };
            if (deck.platter == .scrub) return .{ .deck = deck, .refused = .moved };
            // a pad's jump is a length the grid gives
            const length = grid.beatsOf(jump.exp).?;
            if (marks.grid == .none) return .{ .deck = deck, .refused = .no_grid };
            return jumpBy(deck, marks, jog_, .{ .beats = if (jump.back) -length else length }, true) orelse .{ .deck = deck, .refused = .out_of_track };
        }

        /// How far a jump goes, back when less than 0: a count of frames, or of the grid's
        /// beats, which a track with no grid has none of.
        const By = union(enum) {
            frames: i64,
            beats: units.Beats,

            /// Where `from` goes: null before the track's first frame.
            fn of(by: By, marks: *const Marks, from: u32) ?i64 {
                switch (by) {
                    .frames => |frames| return if (from + frames < 0) null else from + frames,
                    .beats => |beats| {
                        const landed = marks.grid.frameOn(from, beats) catch return null;
                        // a grid that puts the beat past every track is past this one's end
                        return std.math.cast(i64, landed) orelse std.math.maxInt(i64);
                    },
                }
            }
        };

        /// A loaded deck put `by` on from where its next block starts, its part of a frame kept,
        /// held to the track: its first frame, and its last. `with_loop`: the loop the deck plays
        /// goes with it by as much, and null where that loop would not lie in the track. Else
        /// the loop stays where it is, and a jump out of it, by the end the deck's direction
        /// wraps at (its end forward, its start in reverse), leaves it, still set, and ends slip
        /// where the deck is: a place found by ear is where the deck plays from, and nothing
        /// takes it back to the place underneath. A cut when the deck plays.
        fn jumpBy(deck: Deck, marks: *const Marks, jog_: *const Tracker, by: By, with_loop: bool) ?Taken {
            var to = deck;
            const playing = &to.track.loaded;
            const looped = playing.loop.played();
            const with: ?sinc.Loop = if (!with_loop) null else if (looped) |l| with: {
                const in = by.of(marks, l.in) orelse return null;
                const out = by.of(marks, l.out) orelse return null;
                if (out <= in or out > playing.frames) return null;
                break :with .{ .in = @intCast(in), .out = @intCast(out) };
            } else null;
            const last = playing.frames -| 1;
            // the part of a frame is kept but where an end of the track holds the deck
            const place: Position = if (by.of(marks, @min(playing.at.frame, last))) |frame|
                (if (frame <= last) .{ .frame = @intCast(frame), .part = playing.at.part } else .{ .frame = last })
            else
                .{ .frame = 0 };
            if (!with_loop) if (looped) |l| if (if (deck.reverse) place.frame < l.in else place.frame >= l.out) {
                playing.loop = playing.loop.left();
                playing.slip = null;
                to.holds.endAway();
            };
            const cut = move(playing, &to.holds, &to.platter, jog_, .{ .jump = with }, place);
            return .{ .deck = to, .cut = if (playing.transport == .playing) cut else null };
        }

        /// TRACK SEARCH back (docs/spec/deck-search.md, "The track's start"): a deck further into
        /// its track than `search.track_start_ms` is put on the first frame, and plays on or
        /// stands there as it did, at once. A new place, as a scan's skip is.
        fn trackBack(deck: Deck, jog_: *const Tracker) Taken {
            var to = deck;
            const playing = switch (to.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |*p| p,
            };
            if (deck.platter == .scrub or playing.adjusting != null) return .{ .deck = deck, .refused = .moved };
            if (playing.at.frame <= @as(u64, d.search.track_start_ms) * d.rate / 1000) return .{ .deck = deck, .refused = .nothing_there };
            // a deck that brakes to a stop is heard too, and is stopped there
            const sounding = playing.transport == .playing or playing.step != 0;
            if (playing.transport != .playing) stilled(playing, &to.holds);
            const cut = move(playing, &to.holds, &to.platter, jog_, .scan, .{ .frame = 0 });
            return .{ .deck = to, .cut = if (sounding) cut else null };
        }

        /// A SEARCH key held its time begins a scan (docs/spec/deck-search.md):
        /// a new place, so the loop the deck plays is left, still set, slip ends where the
        /// deck is and a jump that waits ends. Refused on a scrubbing deck and while the jog
        /// moves a loop's end: the key is then down and scans nothing.
        fn scanBegin(deck: *Deck, slot: Holds.Slot) ?Refused {
            const playing = switch (deck.track) {
                .empty => return .no_track,
                .loaded => |*p| p,
            };
            if (deck.platter == .scrub or playing.adjusting != null) return .moved;
            scanLeaves(playing, &deck.holds);
            playing.waiting = null;
            // the jog of a search that the deck's own run off the track's end ended, where
            // nothing has come since, is not this one's
            if (!deck.holds.scanning()) deck.searched = null;
            deck.holds.at(slot).value = 1;
            return null;
        }

        /// A scan's start is a new place sought by ear, as each of its skips is (`move`'s
        /// `scan`): the loop the deck plays is left, still set, and slip ends where the deck
        /// is, with what held it away. So a loop made or a rev slip begun in a scan lasts
        /// until its next skip.
        fn scanLeaves(playing: *Playing, holds: *Holds) void {
            playing.loop = playing.loop.left();
            playing.slip = null;
            holds.endAway();
        }

        /// The blocks a scan is heard for before each skip (`Searched.blocks`).
        const scan_blocks: u32 = (d.search.scan_heard_ms * d.rate / 1000 + d.block_frames - 1) / d.block_frames;
        comptime {
            std.debug.assert(scan_blocks <= std.math.maxInt(u16));
        }
        /// The counts a jog turning at the record's speed moves in those blocks.
        const scan_counts: u64 = @as(u128, d.jog.counts_a_turn) * scan_blocks * d.block_frames * 1_000_000_000_000 / (@as(u128, d.jog.turn_ps) * d.rate);

        /// A SEARCH key tapped (docs/spec/deck-search.md): a playing deck goes
        /// `search.tap_beats` of the grid's beats, or `search.tap_no_grid_ms` where the track
        /// has no grid; a paused one a step of `1 / search.steps_a_second` s; with SHIFT
        /// either goes `search.large_ms`. Held to the track's ends, the part of a frame kept
        /// but there; the loop the deck plays goes with it, but for a paused deck's step,
        /// which leaves it. Refused on a scrubbing deck,
        /// while the jog moves a loop's end, and where the loop would leave the track.
        fn searchTap(deck: Deck, marks: *const Marks, jog_: *const Tracker, way: command.Search) Taken {
            const playing = switch (deck.track) {
                .empty => return .{ .deck = deck, .refused = .no_track },
                .loaded => |p| p,
            };
            if (deck.platter == .scrub or playing.adjusting != null) return .{ .deck = deck, .refused = .moved };
            const sounding = playing.transport == .playing;
            const sign: i64 = if (way == .back) -1 else 1;
            const by: By = if (deck.shift)
                .{ .frames = sign * @divTrunc(@as(i64, d.search.large_ms) * d.rate, 1000) }
            else if (!sounding)
                .{ .frames = sign * @divTrunc(d.rate, d.search.steps_a_second) }
            else if (marks.grid == .none)
                .{ .frames = sign * @divTrunc(@as(i64, d.search.tap_no_grid_ms) * d.rate, 1000) }
            else
                .{ .beats = sign * @as(i64, d.search.tap_beats) * units.beat };
            // a paused deck's step is for finding a place by ear: the loop stays where it is
            return jumpBy(deck, marks, jog_, by, deck.shift or sounding) orelse .{ .deck = deck, .refused = .out_of_track };
        }

        /// The end of the loop the jog is moving, if it is: LOOP IN or LOOP OUT held on a looping
        /// deck (docs/spec/deck-loops.md).
        fn adjustingOf(deck: Deck) ?Adjusting {
            return switch (deck.track) {
                .empty => null,
                .loaded => |playing| playing.adjusting,
            };
        }

        /// The jog taken and given back by what an event changed: taken by a scan for as long as
        /// one goes on, else by an adjustment, begun when LOOP IN or LOOP OUT is
        /// held on a looping deck, the jog taken from the platter; ended when the key is let go or
        /// the deck no longer loops. It is given back to the platter as a scrub's end gives it.
        fn settle(deck: *Deck, jog_: *const Tracker, limits: *const platter.Limits, wake_ns: u64) void {
            if (deck.holds.scanning()) {
                if (deck.searched == null) {
                    deck.searched = .{};
                    deck.platter = .{ .free = .{ .coasting = true } };
                }
            } else if (deck.searched != null) searchEnds(deck, jog_, seenOf(deck.*, limits, wake_ns));
            const playing = switch (deck.track) {
                .empty => return,
                .loaded => |*p| p,
            };
            // a loop made in a scan lasts until its next skip, and the jog stays the search's
            const wanted: ?Adjusting = if (deck.searched != null) null else switch (playing.loop) {
                .looping => switch (deck.holds.adjust()) {
                    .none => null,
                    .in => .{ .end = .in },
                    .out => .{ .end = .out },
                },
                .none, .started, .set => null,
            };
            if (wanted) |w| {
                if (playing.adjusting) |a| if (a.end == w.end) return;
                if (playing.adjusting == null) deck.platter = .{ .free = .{ .coasting = true } };
                playing.adjusting = w;
            } else if (playing.adjusting != null) {
                playing.adjusting = null;
                deck.platter = Platter.resumed(jog_, seenOf(deck.*, limits, wake_ns));
            }
        }

        /// The jog while a SEARCH key scans the deck, whichever of the two does.
        pub const Searched = struct {
            /// The counts it turned since the last skip, or since the scan began.
            turned: i32 = 0,
            /// The blocks heard since then.
            blocks: u16 = 0,
            /// The way it last turned, or null before it has.
            way: ?command.Search = null,
        };

        /// The scan is over: the jog is given back to the platter as a scrub's end gives it.
        fn searchEnds(deck: *Deck, jog_: *const Tracker, seen: platter.Seen) void {
            deck.searched = null;
            deck.platter = Platter.resumed(jog_, seen);
        }

        /// A skip of a scan by the key's way, in frames, back below 0: the jog's own way once
        /// it has turned, kept as it rests, and longer the faster it turned since the last skip.
        fn skipBy(searched: *Searched, key: command.Search) i64 {
            const speed = @as(u64, @abs(searched.turned)) * 1_000_000 / scan_counts;
            const turns = speed >= d.search.jog_least_ppm;
            if (turns) searched.way = if (searched.turned > 0) .forward else .back;
            searched.turned = 0;
            searched.blocks = 0;
            const way = searched.way orelse key;
            const least: u64 = switch (way) {
                .forward => d.search.scan_forward_ms,
                .back => d.search.scan_back_ms,
            };
            const more = if (turns) (d.search.scan_most_ms - least) * @min(speed, d.search.jog_most_ppm) / d.search.jog_most_ppm else 0;
            const by: i64 = @intCast((least + more) * d.rate / 1000);
            return if (way == .back) -by else by;
        }

        /// The jog turned by `moved` counts while a loop's end is held: the end moves at the
        /// platter's own rate, a count 12.25 frames, to the nearest whole frame, within the track
        /// and at least a frame from the other end. The deck loops on; past an end moved before
        /// it, it goes to the loop's start (a cut).
        fn moveEnd(deck: *Deck, jog_: *const Tracker, adjusting: Adjusting, moved: i32) ?Cut {
            const playing = &deck.track.loaded;
            // a loop left between two events, as by a jump made on its beat, has no end to
            // move, and the turn is no one's: the adjustment ends at this event (`settle`)
            const l = switch (playing.loop) {
                .looping => |l| l,
                .none, .started, .set => return null,
            };
            const end: i64 = switch (adjusting.end) {
                .in => l.in,
                .out => l.out,
            };
            // where the counts put the end, and the whole frame nearest it, held to where the end
            // can go: a held end keeps nothing past it, so that a turn back moves it at once
            const put = (end << 32) + adjusting.rest + @as(i64, moved) * Platter.count_frames;
            const lowest: i64, const highest: i64 = switch (adjusting.end) {
                .in => .{ 0, @as(i64, l.out) - 1 },
                .out => .{ @as(i64, l.in) + 1, playing.frames },
            };
            const nearest = std.math.clamp((put + (1 << 31)) >> 32, lowest, highest);
            const rest = std.math.clamp(put - (nearest << 32), @as(i64, if (nearest == lowest) 0 else -(1 << 31)), @as(i64, if (nearest == highest) 0 else (1 << 31) - 1));
            var to = l;
            switch (adjusting.end) {
                .in => to.in = @intCast(nearest),
                .out => to.out = @intCast(nearest),
            }
            playing.loop = .{ .looping = to };
            playing.adjusting = .{ .end = adjusting.end, .rest = @intCast(rest) };
            if (playing.at.frame < to.out) return null;
            return move(playing, &deck.holds, &deck.platter, jog_, .end_moved, .{ .frame = to.in });
        }

        /// The tempo a slider at `place` asks over the range at `range`.
        fn tempoAsked(range: u8, place: i32) i32 {
            return control.tempo.over(control.tempo.ranges_ppm[range], place);
        }

        /// The deck's range is `range`. The slider stands where it stood, and what it asks
        /// changes with the range as it does with a reading: a tempo it writes is what it asks
        /// over the range at once, and a tempo it has not caught is caught when what it asks
        /// reaches it or passes it. A locked tempo, and one the slider was never read for, stay.
        fn ranged(deck: *Deck, range: u8) void {
            const was = deck.tempo.range;
            deck.tempo.range = range;
            if (deck.tempo.locked) return;
            const place = deck.tempo.slider orelse return;
            const ppm = tempoAsked(range, place);
            if (!deck.tempo.caught) {
                const tempo = deck.tempo.ppm;
                if (ppm != tempo and (tempoAsked(was, place) < tempo) == (ppm < tempo)) return;
                deck.tempo.caught = true;
            }
            setTempo(deck, ppm);
        }

        /// Whether the slider asks the tempo the deck has: it has met it, so there is nothing to
        /// catch.
        fn onTempo(deck: *const Deck) bool {
            const place = deck.tempo.slider orelse return false;
            return tempoAsked(deck.tempo.range, place) == deck.tempo.ppm;
        }

        /// The slider read at `place`: it writes the tempo it asks over the deck's range once it
        /// has caught the tempo, unless the tempo is locked. It catches the tempo when what a
        /// reading asks reaches it or passes it.
        fn slid(deck: *Deck, place: i32) void {
            const was = deck.tempo.slider;
            deck.tempo.slider = place;
            if (deck.tempo.locked) return;
            const ppm = tempoAsked(deck.tempo.range, place);
            if (!deck.tempo.caught) {
                const tempo = deck.tempo.ppm;
                const reached = ppm == tempo or if (was) |w| (tempoAsked(deck.tempo.range, w) < tempo) != (ppm < tempo) else false;
                if (!reached) return;
                deck.tempo.caught = true;
            }
            setTempo(deck, ppm);
        }

        /// How far a hold's `place` is from where it is round the loop the deck plays: nothing,
        /// or whole lengths of the loop. In a loop a place is a place round it, so a hold's is
        /// the nearest to the deck, at `at`, of those a whole number of the loop's lengths
        /// apart: the walk takes the deck round the loop and the hold's place goes with it. A
        /// deck put on its place, `resting`, crosses the loop's end as a walk there would: past
        /// the end from before it, it is as far past the start; before the start from inside,
        /// as far before the end.
        fn roundLoop(place: i64, at: u64, l: sinc.Loop, resting: bool) i64 {
            const length = @as(i64, l.out - l.in) << 32;
            const from: i64 = @intCast(at);
            const ahead = place - from;
            var round: i64 = if (@abs(ahead) * 2 <= length) 0 else @divFloor(ahead + @divTrunc(length, 2), length) * length;
            if (resting) {
                const in = @as(i64, l.in) << 32;
                const out = @as(i64, l.out) << 32;
                const to = place - round;
                if (to >= out and from < out) round += length;
                if (to < in and from >= in) round -= length;
            }
            return round;
        }

        /// `motor` gone towards `target` by one block of a change of a speed of one in `time_ms`;
        /// at once when the time is 0.
        fn approach(motor: Step, target: Step, time_ms: u16) Step {
            if (time_ms == 0) return target;
            const most: Step = @divTrunc(unit * d.block_frames * 1000, @as(i64, d.rate) * time_ms);
            return if (target > motor) @min(target, motor + most) else @max(target, motor - most);
        }

        /// `motor` bent by `ppm` parts a million of its speed, the hand's way: forward on the
        /// rim is a deck going forward faster and one in reverse slower. A still motor is
        /// not bent.
        fn bend(motor: Step, ppm: i64) Step {
            return motor + tracker.partsOf(@intCast(@abs(motor)), ppm);
        }

        /// What a block is to be, as the step gives it: the deck as the block begins, and how the
        /// block moves it.
        pub const Stepped = struct {
            /// The deck as the block begins: its platter after what the clock moved, and a loaded
            /// deck's place where a rest or a scrub put it, its motor, step and slide the block's.
            /// One off its start and not going forward is at `Position.before_start`, for the
            /// block's walk alone: `after` has it on its first frame.
            deck: Deck,
            /// The step the block slides from, and the step it asks.
            from: Step = 0,
            asked: Step = 0,
            /// A held platter's place, in 2^-32 of a frame: what a block held at the greatest step
            /// gives up is measured from it.
            held_place: ?i64 = null,
            /// A scrub jumped the playhead.
            jumped: bool = false,
            /// A cut made at this block's start: a jump that waited for its beat taken, or
            /// a scan's skip.
            taken: ?Cut = null,
            /// A held platter's correction in the step.
            correction: Step = 0,
            /// The platter was read past the newest reply while it moved.
            past_newest: bool = false,
            /// What the clock alone moved in the platter's state machine that is counted.
            noted: ?platter.Noted = null,
            /// The tracker's answer at the block's time on the platter.
            platter_at: tracker.At,
        };

        /// The step of the deck's next block, and the deck as it begins (docs/spec/deck-step.md).
        /// Pure: the deck, its tracker and the turn's wake give it, and nothing is read of a track. A deck that is empty or stopped has its step of 0 by this same call. The platter
        /// is read `look_back_ms` before `wake_ns`, or at a reply that showed it stopped.
        pub fn step(deck: Deck, jog_: *const Tracker, limits: *const platter.Limits, wake_ns: u64) Stepped {
            var begun = deck;
            const t = jog_.readAt(.from(wake_ns));
            const ticked = Platter.tick(deck.platter, jog_, seenOf(deck, limits, wake_ns), t);
            begun.platter = ticked.state;
            const a = jog_.at(t);
            const past_newest = a.speed != 0 and jog_.pastNewest(t);
            switch (deck.track) {
                .empty => {
                    // no track: the platter tracked
                    switch (begun.platter) {
                        .scrub => |*scrub| scrub.last = jog_.count,
                        .free, .nudge, .held, .spin => {},
                    }
                    return .{ .deck = begun, .past_newest = past_newest, .noted = ticked.noted, .platter_at = a };
                },
                .loaded => |playing| {
                    var now = playing;
                    // the tempo's step the deck's way; a key that sounds a stopped deck from a
                    // point sounds it forward
                    const tempo_step = stepOf(deck.tempo.ppm);
                    const wants: Step = if (playing.transport != .playing) 0 else if (deck.reverse and !deck.holds.on(.preview)) -tempo_step else tempo_step;
                    // a change of direction passes through rest: the brake's time down, then
                    // the start's up, in one block where there is no brake time
                    const turning = (playing.motor > 0 and wants < 0) or (playing.motor < 0 and wants > 0);
                    const time = if (wants == 0 or turning) deck.times.brake_ms else startMs(deck);
                    const rested = approach(playing.motor, if (turning) 0 else wants, time);
                    // a scan has the motor at its step at once: no brake, start or turn in
                    // progress stands in one
                    const scans = deck.holds.scanning();
                    var motor = if (scans) wants else if (turning and rested == 0 and deck.times.brake_ms == 0) approach(0, wants, startMs(deck)) else rested;
                    var jumped = false;
                    var held_place: ?i64 = null;
                    var correction: Step = 0;
                    // a held platter at rest: the record is where it is, heard at step 0
                    var at_rest = false;
                    // a spin whose deck has stopped is the platter followed until it is still, not a
                    // wind-down of the deck's own
                    if (begun.platter == .spin and playing.transport == .stopped) begun.platter = .{ .held = Platter.released(jog_, seenOf(deck, limits, wake_ns)) };
                    // and a jog that is all rim holds no record that plays
                    if (begun.platter == .held and deck.rim and playing.transport == .playing) begun.platter = .{ .spin = Platter.takenUp(jog_, seenOf(deck, limits, wake_ns)) };
                    // a jump that waits for its beat and can wait no longer is made before the
                    // platter is read, so a hold goes on from the point
                    var went: ?Cut = null;
                    if (now.waiting) |wait| switch (standing(now, begun.platter, wait, begun.holds.on(.rev_slip) or goesBack(deck.reverse, motor))) {
                        .ended => now.waiting = null,
                        .at_once => went = made(&now, &begun.holds, &begun.platter, jog_, wait, @as(i64, wait.to) << 32),
                        .waiting => {},
                    };
                    // slip: what the clock or a jump made began or ended of it, before the
                    // platter is read, so a deck put back is made from there at its motor's step
                    outgrown(&now, &begun.holds, 0, 0);
                    went = slipSettle(playing, deck.platter, deck.slip, &now, &begun.holds, &begun.platter, jog_) orelse went;
                    // what there is of a track that can no longer be read
                    const forward = !deck.reverse or deck.holds.on(.preview);
                    went = putInside(&now, &begun.holds, &begun.platter, jog_, forward) orelse went;
                    var stood = now;
                    // a scan: the deck heard forward at the tempo's step, playing or paused,
                    // for the scan's blocks, then skipped the key's way, or the jog's once it has
                    // turned, a cut; at an end of the track, or of what there is of it, it stops,
                    // the keys still down, and at the track's last frame the deck is paused
                    var scanned = false;
                    if (scans) if (begun.holds.scanSlot()) |slot| {
                        scanned = true;
                        const searched = &begun.searched.?;
                        if (searched.blocks >= scan_blocks) {
                            const by = skipBy(searched, if (slot == .search_back) .back else .forward);
                            const there = Bounds.of(&now).there;
                            const last = there.out -| 1;
                            const target = @as(i64, now.at.frame) + by;
                            const ends = target <= there.in or target >= last;
                            const place: Position = if (target <= there.in) .{ .frame = there.in } else if (target >= last) .{ .frame = last } else .{ .frame = @intCast(target), .part = now.at.part };
                            went = move(&now, &begun.holds, &begun.platter, jog_, .scan, place) orelse went;
                            if (target >= last and there.out == playing.frames) {
                                now.transport = .stopped;
                                motor = 0;
                            }
                            if (ends) {
                                // the scan is over: the deck goes on as it is from this block,
                                // and one at rest is still from the block's first frame, with
                                // no line from the scan's step
                                scanned = false;
                                begun.holds.endScan();
                                begun.track = .{ .loaded = now };
                                searchEnds(&begun, jog_, seenOf(begun, limits, wake_ns));
                                at_rest = motor == 0;
                                // slip's place, where a hand has the deck now, is from here
                                stood = now;
                            }
                        }
                        if (begun.searched) |*goes_on| goes_on.blocks += 1;
                    };
                    // a rev slip: the deck heard the other way from its motor, which goes on as
                    // it would, the place underneath with it
                    const heard: Step = if (scanned) tempo_step else if (begun.holds.on(.rev_slip)) -motor else motor;
                    var asked: Step = switch (begun.platter) {
                        .free => heard,
                        .nudge => bend(heard, Platter.nudgePpm(limits.*, a.speed)),
                        // the platter's speed and the correction that keeps the deck on its place;
                        // the correction alone while the platter rests in its band
                        .held => |*held| held: {
                            const resting = jog_.rested(t);
                            held.* = Platter.follow(limits.*, held.*, a.place, resting);
                            const moving = held.rest == null;
                            const f = held.follow;
                            // the walk takes the deck round the loop it plays, and the hold's
                            // place goes round with it
                            if (now.loop.played()) |l| held.anchor_frame -= roundLoop(held.anchor_frame + Platter.framesOfPlace(f - held.anchor_count), now.at.fixed(), l, resting);
                            const p: i64 = @intCast(Bounds.of(&now).within(held.anchor_frame + Platter.framesOfPlace(f - held.anchor_count)));
                            held_place = p;
                            // at rest, under the hand or let go: the record stops where the platter
                            // stopped, so the deck is put on its place at once and silently, a still
                            // record heard at step 0, and never crawls back to it (a deck that ran on
                            // past a platter stopped under the hand and crawled back at the floor
                            // drifts)
                            if (resting) {
                                at_rest = true;
                                _ = move(&now, &begun.holds, &begun.platter, jog_, .platter, .of(@intCast(p)));
                                break :held 0;
                            }
                            const c = Platter.correction(limits.*, p - @as(i64, @intCast(now.at.fixed())), a.speed);
                            correction = c;
                            break :held if (moving) a.speed + c else c;
                        },
                        // a playing deck's let-go: from the last block's step to the tempo's at the lift
                        // ramp, its own ramp. A stopped deck has no spin: its let-go is
                        // the platter followed, above
                        .spin => approach(playing.step, heard, deck.times.lift_ms),
                        // the motor, and the playhead jumped by the counts moved since the last block
                        .scrub => |*scrub| scrub: {
                            const counts = jog_.count - scrub.last;
                            scrub.last = jog_.count;
                            if (counts != 0) {
                                const by: i64 = @intCast(@divTrunc(@as(i128, counts) * (@as(i128, d.scrub_turn_frames) << 32), d.jog.counts_a_turn));
                                _ = move(&now, &begun.holds, &begun.platter, jog_, .platter, .of(Bounds.of(&now).within(@as(i64, @intCast(now.at.fixed())) + by)));
                                jumped = true;
                            }
                            break :scrub heard;
                        },
                    };
                    // a spin that has reached the motor's step is free, its coast ignored
                    if (begun.platter == .spin and asked == heard) begun.platter = .{ .free = .{ .coasting = a.speed != 0 } };
                    // the block holds a step past the greatest and says so
                    const to = resample.held(asked);
                    // a block slides from the last block's step while the platter, the motor or a
                    // spin moves the speed, and the one block after
                    const moved_by_platter = switch (begun.platter) {
                        .free, .scrub => false,
                        .nudge, .held, .spin => true,
                    } or deck.platter == .spin;
                    const slides = moved_by_platter or motor != wants or (time != 0 and playing.motor != wants);
                    // a hand on the record is the platter's speed from its first block: a grab is never
                    // a line from the spin or the motor it caught
                    const grabbed = begun.platter == .held and playing.made_as != .held;
                    var from: Step = if (!grabbed and !at_rest and (slides or playing.slid)) playing.step else to;
                    now.motor = motor;
                    now.step = to;
                    now.slid = slides;
                    now.made_as = begun.platter;
                    // the block that would reach the beat begins on the point less the frames
                    // still to go, so the beat lands on the point to the frame; a point so near
                    // the track's start that the block would begin before its first frame is
                    // taken by the first block at or past the beat. So is one as near the first
                    // frame there is, unless the block would reach the end of what there is
                    if (now.waiting) |*wait| {
                        const at: i64 = @intCast(now.at.fixed());
                        const beat = @as(i64, wait.beat) << 32;
                        const place = (@as(i64, wait.to) << 32) + (at - beat);
                        const bounds: Bounds = .of(&now);
                        const reaches = at + @max(from, to) * d.block_frames;
                        if (reaches >= beat and (place >= bounds.low or (bounds.there.out < now.frames and reaches >= bounds.high))) {
                            went = made(&now, &begun.holds, &begun.platter, jog_, wait.*, place);
                        } else {
                            // a deck found before here at a later block has been taken back
                            wait.since = now.at.frame;
                        }
                    }
                    outgrown(&now, &begun.holds, from, to);
                    // slip: a loop the block's own jump began, or one just left; then the place underneath gone on
                    // by this block's motor, round a loop that is not slip's, held to the track
                    went = slipSettle(stood, deck.platter, deck.slip, &now, &begun.holds, &begun.platter, jog_) orelse went;
                    if (keptThere(&now, &begun.holds, from, to, forward)) {
                        from = 0;
                        asked = 0;
                        now.step = 0;
                    }
                    if (now.slip) |*slip| {
                        var under: i64 = @as(i64, @intCast(slip.fixed())) + @divTrunc(playing.motor + motor, 2) * d.block_frames;
                        // the way the motor went, as the walk takes a deck round
                        if (!begun.holds.on(.loop)) if (now.loop.played()) |l| {
                            under = sinc.position.round(under, playing.motor + motor, l);
                        };
                        // and round the loop at the end of what there is, as the deck would; at the
                        // other end it waits for the motor to turn round
                        if (now.remains) |there| {
                            if (if (forward) there.out < now.frames else there.in > 0) under = sinc.position.round(under, if (forward) unit else -unit, there.loopAt(forward));
                            const held: Bounds = .in(there, now.frames);
                            under = if (forward) @max(under, held.low) else @min(under, held.high);
                        }
                        slip.* = .of(@intCast(std.math.clamp(under, 0, @as(i64, now.frames) << 32)));
                    }
                    // off its start, still or going back: nothing is there, where a walk from the
                    // first frame would give that frame again in every block. A loop takes the
                    // deck round
                    if (now.off_start and now.loop.played() == null and sinc.position.heading(from, to) <= 0) now.at = .before_start;
                    begun.track = .{ .loaded = now };
                    return .{ .deck = begun, .from = from, .asked = asked, .held_place = held_place, .jumped = jumped, .taken = went, .correction = correction, .past_newest = past_newest, .noted = ticked.noted, .platter_at = a };
                },
            }
        }

        /// Whether a deck's motor takes it backward: the motor's way, or the deck's direction
        /// while the motor rests.
        fn goesBack(reverse: bool, motor: Step) bool {
            return if (motor != 0) motor < 0 else reverse;
        }

        /// How a jump that waits for its beat stands (docs/spec/deck-points.md).
        const Standing = enum {
            /// A scrub takes no jump: the wait ends, and the deck stays.
            ended,
            /// The deck is put on the point now: it no longer plays under its motor, or it
            /// travels backward or is in rev slip, or it has been taken back before where the wait last found
            /// it, or the loop it plays, or what there is of its track, ends before the beat, which
            /// it would never reach.
            at_once,
            /// The deck plays on to the beat.
            waiting,
        };

        fn standing(now: Playing, state: platter.State, wait: Waiting, back: bool) Standing {
            switch (state) {
                .scrub => return .ended,
                .held, .spin => return .at_once,
                .free, .nudge => {},
            }
            if (now.transport != .playing or back or now.at.frame < wait.since) return .at_once;
            if (now.remains) |there| if (wait.beat >= there.out) return .at_once;
            return switch (now.loop) {
                .looping => |l| if (wait.beat >= l.out) .at_once else .waiting,
                .none, .started, .set => .waiting,
            };
        }

        /// A jump that waited is made: the deck at `place`, in 2^-32 of a frame, held to its
        /// track; a hot cue's point the cue point, and a loop it is outside left; RELOOP's loop
        /// played. A cut at the block's start, said, and the platter is told.
        fn made(now: *Playing, holds: *Holds, state: *platter.State, jog_: *const Tracker, wait: Waiting, place: i64) Cut {
            const why: Why = switch (wait.what) {
                .hot_cue => .{ .hot_cue_waited = wait.to },
                .reloop => .reloop,
            };
            return move(now, holds, state, jog_, why, .of(Bounds.of(now).within(place))).?;
        }

        /// The deck after a block, and what is counted of the block.
        pub const After = struct {
            /// The deck after the block.
            deck: Deck,
            /// The step the block ended at, as it was held: 0 for a deck that is still.
            step: Step,
            /// The deck ran off an end of its track in this block, and is stopped there.
            ended: bool,
            /// The frames a held platter ran ahead of the deck past the greatest step, given up.
            given_up: u32 = 0,
        };

        /// What the deck is after the block `stepped` asked, the block's walk having left it
        /// at `outcome`: where the block left it, a place past the greatest step given up, and
        /// an end of the track met. `before` is the deck before the step, the one `stepped` was
        /// made from. One path: a deck that is empty is unchanged by this same call, at a step
        /// of 0, and nothing of `outcome` is read.
        pub fn after(before: Deck, stepped: Stepped, outcome: Outcome) After {
            var left = stepped.deck;
            switch (left.track) {
                .empty => return .{ .deck = left, .step = 0, .ended = false },
                .loaded => |*now| {
                    const was = before.track.loaded;
                    // run back off the track's start, the deck rests on its first frame
                    const off_start = std.meta.eql(outcome.at, Position.before_start);
                    now.at = if (off_start) .{ .frame = 0 } else outcome.at;
                    now.off_start = off_start;
                    // held past the greatest: the place the deck cannot reach is given up, the anchor
                    // moved so that the deck is on it at the block's end
                    var given_up: u32 = 0;
                    if (outcome.held) switch (left.platter) {
                        .held => |*held| if (stepped.held_place) |p| {
                            var e = p - @as(i64, @intCast(now.at.fixed()));
                            // the walk took the deck round the loop it plays: what is given up
                            // is the nearer way round, never the loop's length with it
                            if (now.loop.played()) |l| {
                                const length = @as(i64, l.out - l.in) << 32;
                                e -= @divFloor(e + @divTrunc(length, 2), length) * length;
                            }
                            held.anchor_frame -= e;
                            given_up = @intCast(@min(std.math.maxInt(u32), @abs(e) >> 32));
                        },
                        .free, .nudge, .spin, .scrub => {},
                    };
                    // an end of the track stops the deck there, whatever was moving it; its start
                    // only holds it, as a record's lead-in holds the needle
                    const to = now.step;
                    // in reverse the motor runs a playing deck onto its start as it runs one onto
                    // its end forwards, and it is stopped there
                    // A deck in rev slip is stopped by neither end: it rests there until the let-go
                    // puts it back on its place.
                    const rev_slip = stepped.deck.holds.on(.rev_slip);
                    // A hand that rests there has the deck still, its motor under it: the motor
                    // ends it at the let-go.
                    const at_start = outcome.ended and off_start and was.transport == .playing and now.motor < 0 and sinc.position.heading(stepped.from, stepped.asked) < 0 and !rev_slip;
                    const at_end = at_start or (outcome.ended and !off_start and (was.transport == .playing or to != 0) and !rev_slip);
                    if (at_end) {
                        now.transport = .stopped;
                        now.motor = 0;
                        now.step = 0;
                        now.slid = false;
                        now.slip = null;
                        left.holds.endAway();
                        left.holds.endScan();
                    }
                    // an end is the block the end stopped playing, or that ran onto it: a hand pushing
                    // the record on against it after is held there, block by block, and is not another
                    const ended = at_end and (was.transport == .playing or !std.meta.eql(outcome.at, was.at));
                    return .{ .deck = left, .step = to, .ended = ended, .given_up = given_up };
                },
            }
        }
    };
}

const testing = std.testing;

/// What sounds a stopped deck from a point, as a test says it.
const Preview = struct {
    how: enum { none, held, play_on } = .none,
    by: Key = .cue,

    const none: Preview = .{};
};

fn previewOf(deck: D.Deck) Preview {
    const hold = deck.holds.of(.preview);
    if (!hold.on) return .none;
    return .{ .how = if (hold.flag) .play_on else .held, .by = hold.key() };
}

/// A deck away with slip, as a test says it: the place underneath, and what holds it.
const Away = struct {
    under: ?Position,
    hand: bool = false,
    loop: bool = false,
    key: Key = .none,
};

/// Null for a deck that is not away and that nothing holds away: a hold with no place
/// underneath, which is no state of a deck, is said with no place.
fn awayOf(deck: D.Deck) ?Away {
    const under = deck.track.loaded.slip;
    if (under == null and !deck.holds.away()) return null;
    return .{ .under = under, .hand = deck.holds.on(.hand), .loop = deck.holds.on(.loop), .key = deck.holds.of(.pad).key() };
}

const Sample = tracker.Sample;

/// The cases' deck, its thresholds, and what its tracks are named by.
const cases = @import("heard.zig");
const Lane = cases.Lane;
const description = cases.description;
const deck_limits: *const platter.Limits = &cases.limits;
const D = Of(description);

/// The resampler a block is walked by.
const R = sinc.Resampler(description.shape);

/// The description's block and rate, as numbers.
const block_frames: comptime_int = description.block_frames;
const rate: comptime_int = description.rate;

/// The frames one turn of a held platter moves the track: 1.8 s of them.
const turn_frames = 79_380;

/// The load the cases' tracks are named by.
const lane0: Lane = .{ .lane = 0, .load = 0 };

const track_frames = 4096;

/// The long track's length.
const long_frames = 16_384;

/// A block's time, in nanoseconds: 128 frames at 44,100 a second.
const block_ns: u64 = block_frames * std.time.ns_per_s / rate;
const ms = std.time.ns_per_ms;

/// A jog never heard: the tracker of a link that has not answered.
const idle: D.Tracker = .{};

/// A track with no marks.
const no_marks: Marks = .{};

/// One event applied with the marks as they are given, which stay as they were: a case
/// asks several things of one deck and one track. A case that reads what the deck made of
/// the marks sends its event with `D.next`.
fn nextOf(deck: D.Deck, marks: *const Marks, jog_: *const D.Tracker, limits: *const platter.Limits, event: D.Event, wake_ns: u64) D.Next {
    var own: TrackMarks = .{ .marks = marks.*, .filled = true };
    // what there is of the track is its run that the deck is in
    if (deck.track == .loaded) if (deck.track.loaded.remains) |r| own.there.add(.{ .in = r.in, .out = r.out }, deck.track.loaded.frames);
    return D.next(deck, &own, jog_, limits, event, wake_ns);
}

/// A hot cue's pad pressed, and the point it left in the marks.
fn hotAfter(deck: D.Deck, marks: *const Marks, n: u8) ?u64 {
    var own: TrackMarks = .{ .marks = marks.*, .filled = true };
    const chosen = D.next(deck, &own, &idle, deck_limits, .{ .command = .{ .pad_mode = .hot_cue } }, 0).deck;
    _ = D.next(chosen, &own, &idle, deck_limits, .{ .command = .{ .pad = n } }, 0);
    return own.marks.points.hotCue(n);
}

/// What a block was and what it left, as the cases read it.
const Rendered = struct {
    /// The deck after the block.
    deck: D.Deck,
    /// What the block's walk found.
    made: Outcome,
    /// The frame the walk read its first frame at, when it read one.
    first: ?u32,
    /// The step the block ended at, as it was held: 0 for a deck that is still.
    step: Step,
    /// The deck ran off an end of its track in this block, and is stopped there.
    ended: bool,
    /// A scrub jumped the playhead at the block's start: a cut.
    jumped: bool,
    /// A jump that waited for its beat was taken at the block's start: its cut.
    taken: ?Cut,
    /// The frames a held platter ran ahead of the deck past the greatest step, given up.
    given_up: u32,
    /// What the clock alone moved in the platter's state machine that is counted.
    noted: ?platter.Noted,
    /// The tracker's answer at the block's time on the platter.
    platter_at: tracker.At,
};

/// A block as a program's deck thread takes it, walked and not made: the step, the block's
/// walk, then what the block leaves. A loop is of the track, the deck's promise, asserted
/// here as a program's block asserts it.
fn render(deck: D.Deck, jog_: *const D.Tracker, limits: *const platter.Limits, wake_ns: u64) Rendered {
    const stepped = D.step(deck, jog_, limits, wake_ns);
    var places: [block_frames]u64 = undefined;
    const walked = switch (stepped.deck.track) {
        .empty => R.block(&places, .{ .frame = 0 }, 0, 0, null, 0),
        .loaded => |now| walked: {
            if (now.loop.played()) |l| std.debug.assert(l.in < l.out and l.out <= now.frames);
            break :walked R.block(&places, now.at, stepped.from, stepped.asked, now.loop.played(), now.frames);
        },
    };
    const made: Outcome = .{ .at = walked.walked.at, .held = walked.held, .ended = walked.walked.ended };
    const left = D.after(deck, stepped, made);
    return .{
        .deck = left.deck,
        .made = made,
        .first = if (walked.walked.made != 0) Position.of(places[0]).frame else null,
        .step = left.step,
        .ended = left.ended,
        .jumped = stepped.jumped,
        .taken = stepped.taken,
        .given_up = left.given_up,
        .noted = stepped.noted,
        .platter_at = stepped.platter_at,
    };
}

fn command_(deck: D.Deck, sent: D.Command) D.Next {
    return nextOf(deck, &no_marks, &idle, deck_limits, .{ .command = sent }, 0);
}

fn loadedDeck() D.Deck {
    return command_(.{}, .{ .load = .{ .of = lane0, .frames = track_frames } }).deck;
}

/// PLAY pressed, as an edge of the jog's reply.
fn play(deck: D.Deck) D.Next {
    return nextOf(deck, &no_marks, &idle, deck_limits, .{ .reply = .{ .pressed = .{ .play = true }, .ns = 0 } }, 0);
}

/// CUE pressed, and CUE let go, as edges of the jog's reply.
fn cueDown(deck: D.Deck) D.Next {
    return nextOf(deck, &no_marks, &idle, deck_limits, .{ .reply = .{ .pressed = .{ .cue = true }, .ns = 0 } }, 0);
}
fn cueUp(deck: D.Deck) D.Next {
    return nextOf(deck, &no_marks, &idle, deck_limits, .{ .reply = .{ .pressed = .{ .cue_up = true }, .ns = 0 } }, 0);
}

/// The frame a block began on: where its walk read its first frame.
fn firstFrame(deck: *D.Deck) u32 {
    const r = render(deck.*, &idle, deck_limits, 0);
    deck.* = r.deck;
    return r.first.?;
}

/// 4 BEAT pressed and let go on a looping deck: the loop doubled; and with SHIFT down, halved.
fn double(deck: D.Deck, marks: *const Marks) D.Next {
    return nextOf(deck, marks, &idle, deck_limits, .{ .command = .four_beat }, 0);
}
fn halve(deck: D.Deck, marks: *const Marks) D.Next {
    var shifted = deck;
    shifted.shift = true;
    var out = nextOf(shifted, marks, &idle, deck_limits, .{ .command = .four_beat }, 0);
    out.deck.shift = deck.shift;
    return out;
}

/// A pad pressed in a mode, as the keys send it: the mode's key, then the pad.
fn padIn(deck: D.Deck, marks: *const Marks, mode: command.PadMode, n: u8) D.Next {
    const chosen = nextOf(deck, marks, &idle, deck_limits, .{ .command = .{ .pad_mode = mode } }, 0).deck;
    return nextOf(chosen, marks, &idle, deck_limits, .{ .command = .{ .pad = n } }, 0);
}

/// The BEAT LOOP and SLIP LOOP pad of two to the power `exp` beats.
fn slipPad(exp: i8) u8 {
    return @intCast(exp + 2);
}
fn beatLoopPad(deck: D.Deck, marks: *const Marks, exp: i8) D.Next {
    return padIn(deck, marks, .beat_loop, slipPad(exp));
}

/// The BEAT JUMP pad of two to the power `exp` beats, back or on.
fn jumpPad(deck: D.Deck, marks: *const Marks, exp: i8, back: bool) D.Next {
    return padIn(deck, marks, .beat_jump, @intCast(2 * exp + @intFromBool(!back)));
}

/// An event sent the deck with no jog, at time 0.
fn told(deck: D.Deck, event: D.Command) D.Deck {
    return nextOf(deck, &no_marks, &idle, deck_limits, .{ .command = event }, 0).deck;
}

/// The slider moved to where it asks `ppm` over the range a deck begins at, a tenth.
fn sliderAt(deck: D.Deck, ppm: i32) D.Deck {
    return told(deck, .{ .slide = ppm * 10 });
}

/// The deck rendered `n` blocks with no jog, and what the last one said.
fn renderBlocks(deck: *D.Deck, n: usize) Rendered {
    var last: Rendered = undefined;
    for (0..n) |_| {
        last = render(deck.*, &idle, deck_limits, 0);
        deck.* = last.deck;
    }
    return last;
}

/// What one block of a change of `time_ms` moves a step by.
fn perBlock(time_ms: u16) Step {
    return @divTrunc(unit * block_frames * 1000, @as(i64, rate) * time_ms);
}

test "a tempo of 0 is exactly the track's own step; a tempo is its part in a million; one past the limit is held to it" {
    try testing.expectEqual(unit, D.stepOf(0));
    try testing.expectEqual(unit + @divTrunc(unit, 10), D.stepOf(100_000));
    try testing.expectEqual(unit - @divTrunc(unit, 10), D.stepOf(-100_000));
    try testing.expectEqual(2 * unit, D.stepOf(description.tempo_limit_ppm));
    try testing.expectEqual(@as(Step, 0), D.stepOf(-description.tempo_limit_ppm));
    try testing.expectEqual(2 * unit, D.stepOf(std.math.maxInt(i32)));
    try testing.expectEqual(@as(Step, 0), D.stepOf(std.math.minInt(i32)));
}

test "a load holds the track from its first frame, stopped, at the deck's tempo; an unload holds nothing" {
    const tempo = sliderAt(.{}, 50_000);
    const loaded = command_(tempo, .{ .load = .{ .of = lane0, .frames = 1234 } });
    try testing.expectEqual(@as(?Cut, null), loaded.cut);
    try testing.expectEqual(@as(i32, 50_000), loaded.deck.tempo.ppm);
    try testing.expectEqual(@as(u32, 1234), loaded.deck.track.loaded.frames);
    try testing.expectEqual(Position{ .frame = 0 }, loaded.deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, loaded.deck.track.loaded.transport);
    try testing.expectEqual(D.Track.empty, command_(loaded.deck, .unload).deck.track);
}

test "PLAY, an edge of the jog's reply, plays a stopped deck from its playhead and pauses a playing one there; an empty deck does nothing" {
    const started = play(loadedDeck());
    try testing.expectEqual(@as(?Cut, .start), started.cut);
    try testing.expectEqual(Transport.playing, started.deck.track.loaded.transport);
    const paused = play(started.deck);
    try testing.expectEqual(@as(?Cut, .stop), paused.cut);
    try testing.expectEqual(Transport.stopped, paused.deck.track.loaded.transport);
    const empty = play(.{});
    try testing.expectEqual(@as(?Cut, null), empty.cut);
    try testing.expectEqual(D.Track.empty, empty.deck.track);
    // a track taken from under a playing deck is a cut
    try testing.expectEqual(@as(?Cut, .replaced), command_(started.deck, .unload).cut);
}

test "the slider writes the tempo while unlocked and caught; TEMPO RESET: it unlocks, with SHIFT down it locks, else the tempo is 0; after either the slider catches up" {
    var deck = sliderAt(.{}, 30_000);
    try testing.expectEqual(@as(i32, 30_000), deck.tempo.ppm);
    // the same reading again moves nothing
    deck = sliderAt(deck, 30_000);
    // TEMPO RESET, unlocked, no SHIFT: 0, and the slider not caught
    deck = command_(told(deck, .{ .shift = false }), .tempo_reset).deck;
    try testing.expectEqual(@as(i32, 0), deck.tempo.ppm);
    try testing.expect(!deck.tempo.caught);
    // the slider moved, still above 0: nothing; brought down past 0: caught, and it writes
    deck = sliderAt(deck, 20_000);
    try testing.expectEqual(@as(i32, 0), deck.tempo.ppm);
    deck = sliderAt(deck, -5_000);
    try testing.expect(deck.tempo.caught);
    try testing.expectEqual(@as(i32, -5_000), deck.tempo.ppm);
    // SHIFT down and TEMPO RESET: locked; the slider moves nothing
    deck = command_(told(deck, .{ .shift = true }), .tempo_reset).deck;
    try testing.expect(deck.tempo.locked);
    deck = sliderAt(deck, 40_000);
    try testing.expectEqual(@as(i32, -5_000), deck.tempo.ppm);
    // TEMPO RESET while locked unlocks, the tempo kept, and the slider catches up to it
    deck = command_(told(deck, .{ .shift = false }), .tempo_reset).deck;
    try testing.expect(!deck.tempo.locked and !deck.tempo.caught);
    try testing.expectEqual(@as(i32, -5_000), deck.tempo.ppm);
    deck = sliderAt(deck, 35_000);
    try testing.expectEqual(@as(i32, -5_000), deck.tempo.ppm);
    deck = sliderAt(deck, -10_000);
    try testing.expectEqual(@as(i32, -10_000), deck.tempo.ppm);
}

test "a deck begins at the settings' range; TEMPO RANGE takes the next, the first after the last, and the view says which" {
    var deck: D.Deck = .{};
    try testing.expectEqual(@as(u32, 100_000), control.tempo.ranges_ppm[D.view(&deck).range]);
    for ([_]u32{ 160_000, 500_000, 60_000, 100_000, 160_000 }) |range| {
        deck = command_(deck, .tempo_range).deck;
        try testing.expectEqual(range, control.tempo.ranges_ppm[D.view(&deck).range]);
    }
}

test "the slider is a place: the tempo it writes is its share of the deck's range, and a change of range makes it the same share of the new one at once" {
    // half the travel towards faster, over a tenth
    var deck = told(.{}, .{ .slide = 500_000 });
    try testing.expectEqual(@as(i32, 50_000), deck.tempo.ppm);
    // over 16 parts a hundred; over a half; over six; and a tenth again
    for ([_]i32{ 80_000, 250_000, 30_000, 50_000 }) |tempo| {
        deck = command_(deck, .tempo_range).deck;
        try testing.expectEqual(tempo, deck.tempo.ppm);
        try testing.expect(deck.tempo.caught);
    }
    // the slider moved under the widest range writes over it: at its top stop, half speed
    for (0..2) |_| deck = command_(deck, .tempo_range).deck;
    deck = told(deck, .{ .slide = -1_000_000 });
    try testing.expectEqual(@as(i32, -500_000), deck.tempo.ppm);
    try testing.expectEqual(unit / 2, D.stepOf(deck.tempo.ppm));
}

test "a kept range sets the deck's, whatever it was, as TEMPO RANGE's change does to the tempo; one no deck has is passed over" {
    var deck = told(.{}, .{ .slide = 500_000 });
    deck = told(deck, .{ .tempo_range_kept = 0 });
    try testing.expectEqual(@as(u32, 60_000), control.tempo.ranges_ppm[D.view(&deck).range]);
    try testing.expectEqual(@as(i32, 30_000), deck.tempo.ppm);
    // the same again changes nothing; the widest; one past the last is no range
    deck = told(deck, .{ .tempo_range_kept = 0 });
    try testing.expectEqual(@as(i32, 30_000), deck.tempo.ppm);
    deck = told(deck, .{ .tempo_range_kept = 3 });
    try testing.expectEqual(@as(i32, 250_000), deck.tempo.ppm);
    deck = told(deck, .{ .tempo_range_kept = 4 });
    try testing.expectEqual(@as(u32, 500_000), control.tempo.ranges_ppm[D.view(&deck).range]);
    try testing.expectEqual(@as(i32, 250_000), deck.tempo.ppm);
}

test "a slider that stands on the tempo has caught it, at a reset and at an unlock: the tempo follows it either way, and a change of range too" {
    for ([_]i32{ 20_000, -20_000 }) |to| {
        // at its middle, TEMPO RESET, then moved
        var deck = command_(sliderAt(.{}, 0), .tempo_reset).deck;
        try testing.expect(deck.tempo.caught);
        deck = sliderAt(deck, to);
        try testing.expectEqual(to, deck.tempo.ppm);
        // locked and unlocked, the slider not touched between, then moved
        deck = command_(told(deck, .{ .shift = true }), .tempo_reset).deck;
        deck = command_(told(deck, .{ .shift = false }), .tempo_reset).deck;
        try testing.expect(deck.tempo.caught);
        try testing.expectEqual(to * 2, sliderAt(deck, to * 2).tempo.ppm);
        // and with the next range in its place: a tenth to 16 parts a hundred
        try testing.expectEqual(@divExact(to * 16, 10), command_(deck, .tempo_range).deck.tempo.ppm);
        // locked, moved away and back, unlocked: it stands on the tempo again
        deck = command_(told(deck, .{ .shift = true }), .tempo_reset).deck;
        deck = sliderAt(sliderAt(deck, 50_000), to);
        deck = command_(told(deck, .{ .shift = false }), .tempo_reset).deck;
        try testing.expect(deck.tempo.caught);
    }
    // a slider never read stands nowhere
    try testing.expect(!command_(.{}, .tempo_reset).deck.tempo.caught);
    // what it asks is over the range the deck has now: locked at 30,000 over a tenth, and the
    // range made 16 parts a hundred before the unlock, it asks 48,000
    var deck = command_(told(sliderAt(.{}, 30_000), .{ .shift = true }), .tempo_reset).deck;
    deck = command_(told(command_(deck, .tempo_range).deck, .{ .shift = false }), .tempo_reset).deck;
    try testing.expect(!deck.tempo.caught);
    try testing.expectEqual(@as(i32, 30_000), deck.tempo.ppm);
}

test "a change of range that takes what the slider asks past a tempo it has not caught catches it, as a reading does" {
    // locked at 45,000 with the slider at half its travel, then unlocked: not caught, the
    // slider asking 50,000 over a tenth, above the tempo
    var deck = sliderAt(.{}, 45_000);
    deck = command_(told(deck, .{ .shift = true }), .tempo_reset).deck;
    deck = told(deck, .{ .slide = 500_000 });
    deck = command_(told(deck, .{ .shift = false }), .tempo_reset).deck;
    try testing.expect(!deck.tempo.caught);
    // over 16 parts a hundred it asks 80,000 and over the widest 250,000, still above: nothing
    for (0..2) |_| {
        deck = command_(deck, .tempo_range).deck;
        try testing.expect(!deck.tempo.caught);
        try testing.expectEqual(@as(i32, 45_000), deck.tempo.ppm);
    }
    // over six parts a hundred it asks 30,000, below: it has passed the tempo, and writes
    deck = command_(deck, .tempo_range).deck;
    try testing.expect(deck.tempo.caught);
    try testing.expectEqual(@as(i32, 30_000), deck.tempo.ppm);
}

test "a playing deck whose range changes is at the new tempo's exact step from its next block" {
    var deck = play(told(loadedDeck(), .{ .slide = 500_000 })).deck;
    try testing.expectEqual(D.stepOf(50_000), renderBlocks(&deck, 1).step);
    deck = command_(deck, .tempo_range).deck;
    const moved_ = renderBlocks(&deck, 1);
    try testing.expectEqual(D.stepOf(80_000), moved_.step);
    try testing.expect(!moved_.deck.track.loaded.slid);
}

test "a change of range moves no tempo the slider does not write: locked, not yet caught, or a slider never read" {
    // a slider never read: the tempo stays 0 and the range is the next
    var deck = command_(.{}, .tempo_range).deck;
    try testing.expectEqual(@as(i32, 0), deck.tempo.ppm);
    try testing.expectEqual(@as(u32, 160_000), control.tempo.ranges_ppm[D.view(&deck).range]);
    // locked at 30,000: the range goes round and the tempo is kept
    deck = command_(told(sliderAt(.{}, 30_000), .{ .shift = true }), .tempo_reset).deck;
    deck = command_(deck, .tempo_range).deck;
    try testing.expect(deck.tempo.locked);
    try testing.expectEqual(@as(i32, 30_000), deck.tempo.ppm);
    // reset to 0 with the slider at three tenths of its travel: not caught, and a range
    // over which it asks the same side of the tempo changes nothing; the slider catches the
    // tempo by what it asks over the new range
    deck = command_(sliderAt(.{}, 30_000), .tempo_reset).deck;
    deck = command_(deck, .tempo_range).deck;
    try testing.expect(!deck.tempo.caught);
    try testing.expectEqual(@as(i32, 0), deck.tempo.ppm);
    deck = told(deck, .{ .slide = 100_000 });
    try testing.expectEqual(@as(i32, 0), deck.tempo.ppm);
    deck = told(deck, .{ .slide = -20_000 });
    try testing.expect(deck.tempo.caught);
    try testing.expectEqual(@as(i32, -3_200), deck.tempo.ppm);
}

test "with a start time, a change of the tempo while playing is at once, an exact step; during a start it is where the start goes" {
    var deck = play(told(loadedDeck(), .{ .start_ms = 50 })).deck;
    _ = renderBlocks(&deck, 20);
    try testing.expectEqual(unit, deck.track.loaded.motor);
    deck = sliderAt(deck, 80_000);
    const moved_ = renderBlocks(&deck, 1);
    try testing.expectEqual(D.stepOf(80_000), moved_.step);
    try testing.expect(!moved_.deck.track.loaded.slid);
    // paused at once, played again: during the start a tempo is where the start goes
    deck = told(deck, .{ .start_ms = 50 });
    deck = play(deck).deck;
    _ = renderBlocks(&deck, 1);
    deck = play(deck).deck;
    try testing.expectEqual(perBlock(50), renderBlocks(&deck, 1).step);
    deck = sliderAt(deck, -80_000);
    try testing.expectEqual(2 * perBlock(50), renderBlocks(&deck, 1).step);
    _ = renderBlocks(&deck, 20);
    try testing.expectEqual(D.stepOf(-80_000), renderBlocks(&deck, 1).step);
}

test "an empty deck and a stopped deck take their block by the same call: the empty deck unchanged at a step of 0, and a stopped deck's playhead stays" {
    const none = render(.{}, &idle, deck_limits, 0);
    try testing.expectEqual(D.Track.empty, none.deck.track);
    try testing.expectEqual(@as(Step, 0), none.step);
    try testing.expect(!none.ended);
    var deck = loadedDeck();
    deck.track.loaded.at = .{ .frame = 300, .part = 77 };
    const stopped = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(deck, stopped.deck);
    try testing.expectEqual(@as(Step, 0), stopped.step);
}

test "a tempo moves the playhead by its step a frame: a tenth up, a block is 140.8 of the track's frames" {
    var deck = play(sliderAt(loadedDeck(), 100_000)).deck;
    const made = renderBlocks(&deck, 1);
    try testing.expectEqual(D.stepOf(100_000), made.step);
    try testing.expectEqual(@as(u32, 140), made.deck.track.loaded.at.frame);
}

test "a deck that plays off its track's end is stopped there and says so once; PLAY at the end stays at the end" {
    var deck = play(loadedDeck()).deck;
    var ends: u32 = 0;
    for (0..track_frames / block_frames + 2) |_| ends += @intFromBool(renderBlocks(&deck, 1).ended);
    try testing.expectEqual(@as(u32, 1), ends);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(Position{ .frame = track_frames }, deck.track.loaded.at);
    deck = play(deck).deck;
    try testing.expect(renderBlocks(&deck, 1).ended);
    try testing.expectEqual(Position{ .frame = track_frames }, deck.track.loaded.at);
}

test "with a brake time PLAY again is no cut: the step falls in a line, a brake's share a block, to nothing, then the deck is still" {
    var deck = play(told(loadedDeck(), .{ .brake_ms = 50 })).deck;
    _ = renderBlocks(&deck, 2);
    const paused = play(deck);
    try testing.expectEqual(@as(?Cut, null), paused.cut);
    deck = paused.deck;
    var last_step: Step = unit;
    var blocks: u32 = 0;
    while (true) : (blocks += 1) {
        const r = renderBlocks(&deck, 1);
        if (r.step == 0) break;
        try testing.expectEqual(@max(0, last_step - perBlock(50)), r.step);
        last_step = r.step;
        try testing.expect(blocks < 100);
    }
    try testing.expectEqual(@as(u32, 17), blocks);
    const at = deck.track.loaded.at;
    const still = renderBlocks(&deck, 3);
    try testing.expectEqual(at, still.deck.track.loaded.at);
}

test "with a start time PLAY is no cut: the step rises in a line from nothing to the tempo's, then holds" {
    var deck = sliderAt(told(loadedDeck(), .{ .start_ms = 50 }), 100_000);
    const started = play(deck);
    try testing.expectEqual(@as(?Cut, null), started.cut);
    deck = started.deck;
    var last_step: Step = 0;
    var blocks: u32 = 0;
    while (true) : (blocks += 1) {
        const r = renderBlocks(&deck, 1);
        try testing.expectEqual(@min(D.stepOf(100_000), last_step + perBlock(50)), r.step);
        last_step = r.step;
        if (r.step == D.stepOf(100_000)) break;
        try testing.expect(blocks < 100);
    }
    try testing.expectEqual(@as(u32, 18), blocks);
}

/// A hand at the jog: the replies it makes, each through the deck's tracker and applied to
/// the deck, as the deck's thread does.
const Hand = struct {
    jog: D.Tracker = .{},
    raw: u16 = 1000,
    seq: u32 = 0,
    touch: bool = false,
    shift: bool = false,
    /// The period the last reply carried: a reply that changes only the touch carries it
    /// still, as the jog's microcontroller does.
    period: ?u16 = null,
    /// What the last event or block counted.
    noted: ?platter.Noted = null,

    /// A reply at `ns`, the count moved by `moved` with the period `period`.
    fn reply(h: *Hand, deck: *D.Deck, ns: u64, moved: i32, period: ?u16) void {
        h.raw = @bitCast(@as(i16, @bitCast(h.raw)) +% @as(i16, @intCast(moved)));
        h.period = period;
        const r: Sample = .{ .down = moved < 0, .touch = h.touch, .count = h.raw, .period = period };
        const edges = h.jog.feed(r, .from(ns), h.seq);
        h.seq +%= 1;
        const n = nextOf(deck.*, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = edges, .ns = ns } }, ns);
        deck.* = n.deck;
        if (n.noted) |noted| h.noted = noted;
    }

    /// The touch put on or taken off, at `ns`, the count where it is and the period as it was.
    fn press(h: *Hand, deck: *D.Deck, ns: u64, on: bool) void {
        h.touch = on;
        h.reply(deck, ns, 0, h.period);
    }

    /// One block at `ns`.
    fn block_(h: *Hand, deck: *D.Deck, ns: u64) Rendered {
        const r = render(deck.*, &h.jog, deck_limits, ns);
        deck.* = r.deck;
        if (r.noted) |noted| h.noted = noted;
        return r;
    }
};

/// The jog's period for a speed of `thousandths` of the record's: 289.35 / speed.
fn periodFor(thousandths: u32) u16 {
    return @intCast(289_352 / thousandths);
}

/// A track long enough for a hand to scratch on, loaded: 16,384 frames.
fn longTrack() D.Deck {
    return command_(.{}, .{ .load = .{ .of = lane0, .frames = long_frames } }).deck;
}

/// The hand starts: its first reply heard, at count 1000, at `ns`.
fn handAt(deck: *D.Deck, ns: u64) Hand {
    var h: Hand = .{};
    h.reply(deck, ns, 0, null);
    return h;
}

test "a steady drag, its replies 1 ms +-0.5 ms apart with 1 to 4 counts each: the step moves less than 0.5% from block to block" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 1000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    // the record's speed: 3.6 counts a millisecond, the period 289
    const gaps = [_]u64{ 500_000, 1_500_000, 1_000_000, 700_000, 1_300_000, 900_000, 1_100_000 };
    var t: u64 = 1 * ms;
    var sent: i64 = 0;
    var wake: u64 = 5 * ms;
    var g: usize = 0;
    var last_step: ?Step = null;
    for (0..80) |n| {
        while (t + gaps[g % gaps.len] <= wake) {
            t += gaps[g % gaps.len];
            g += 1;
            const due: i64 = @intCast((t - 1 * ms) * 36 / (10 * ms));
            h.reply(&deck, t, @intCast(due - sent), 289);
            sent = due;
        }
        const r = h.block_(&deck, wake);
        wake += block_ns;
        if (n >= 20) {
            if (last_step) |was| try testing.expect(@abs(r.step - was) * 200 < unit);
            last_step = r.step;
        }
    }
    try testing.expect(deck.platter == .held);
    // and it is the record's speed, near enough
    try testing.expect(@abs(last_step.? - unit) * 50 < unit);
}

test "ten held turns forwards through the 16-bit wrap: the held place is ten turns of the track on, to within one count; and back where it began, to within one count" {
    var deck = longTrack();
    // a track of ten turns and more: the place is the deck's own sum, its anchor and the
    // follow point, which the block then follows
    deck.track.loaded.frames = 1 << 30;
    deck.track.loaded.at = .{ .frame = 1_000_000 };
    var h: Hand = .{ .raw = 64_000 };
    h.reply(&deck, 0, 0, null);
    h.press(&deck, 1 * ms, true);
    const start = deck.platter.held.anchor_frame;
    // 64,800 counts in 4s a millisecond, the platter at 1.1 records
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    for (0..16_200) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 4, 260);
    }
    // the hand at rest: the place is where the count is
    for (0..200) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    const ten_turns: i64 = 10 * (@as(i64, turn_frames) << 32);
    try testing.expect(@abs(heldPlace(deck) - (start + ten_turns)) <= D.Platter.count_frames);
    // and back the ten turns
    for (0..16_200) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, -4, 260);
    }
    for (0..200) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(@abs(heldPlace(deck) - start) <= D.Platter.count_frames);
}

/// A held deck's place: its anchor's frame and the follow point's movement since.
fn heldPlace(deck: D.Deck) i64 {
    const held = deck.platter.held;
    return held.anchor_frame + D.Platter.framesOfPlace(held.follow - held.anchor_count);
}

test "a hand pushing a held record on against its track's end counts one end: the block that ran onto it" {
    var deck = longTrack();
    // a turn's frames short of the end, forwards at twice the record's speed until well past it
    deck.track.loaded.at = .{ .frame = long_frames - 400 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    var ends: u32 = 0;
    for (0..200) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) ends += @intFromBool(h.block_(&deck, wake).ended);
        h.reply(&deck, t, 7, periodFor(1944));
    }
    try testing.expectEqual(@as(u32, 1), ends);
    try testing.expectEqual(@as(u32, long_frames), deck.track.loaded.at.frame);
}

test "a deck that ran back off its track's start gives nothing until it goes forward: in rev slip, with a scrub back in it, under a hand that turns on, rests and turns back again, and at PLAY in reverse; a deck that only reached the first frame gives it once, and a loop from it goes round" {
    // 200 frames and a block in, then back over them: the third block runs off
    var back = play(longTrack()).deck;
    back.track.loaded.at = .{ .frame = 200 };
    _ = renderBlocks(&back, 1);
    back = revSlipDown(back).deck;
    for (0..3) |_| try testing.expect(renderBlocks(&back, 1).first != null);
    for (0..20) |_| {
        const r = renderBlocks(&back, 1);
        try testing.expectEqual(@as(?u32, null), r.first);
        try testing.expectEqual(-unit, r.step);
        try testing.expectEqual(Position{ .frame = 0 }, back.track.loaded.at);
    }
    // whole blocks from the first frame: it is reached, and given by the block after
    back.track.loaded.at = .{ .frame = 2 * block_frames };
    back.track.loaded.off_start = false;
    _ = renderBlocks(&back, 2);
    try testing.expectEqual(Position{ .frame = 0 }, back.track.loaded.at);
    try testing.expectEqual(@as(?u32, 0), renderBlocks(&back, 1).first);
    try testing.expectEqual(@as(?u32, null), renderBlocks(&back, 1).first);
    // the jog turned back with SHIFT still down: a scrub against the start
    var scrub = handAt(&back, 0);
    for (1..30) |n| {
        scrub.reply(&back, n * 3 * ms, -7, null);
        try testing.expect(back.platter == .scrub);
        try testing.expectEqual(@as(?u32, null), scrub.block_(&back, n * 3 * ms + 1 * ms).first);
    }
    // the hand: back at twice the record's speed until well past the start, at rest, back again,
    // then forward, which alone gives the first frame, once
    var held = longTrack();
    held.track.loaded.at = .{ .frame = 400 };
    var h = handAt(&held, 0);
    h.press(&held, 1 * ms, true);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    var past: u32 = 0;
    var given: u32 = 0;
    for ([_]struct { i32, u32 }{ .{ -7, 100 }, .{ 0, 100 }, .{ -7, 100 }, .{ 7, 100 } }) |turn| {
        const counts, const replies = turn;
        for (0..replies) |_| {
            t += 1 * ms;
            while (wake < t) : (wake += block_ns) {
                const off = held.track.loaded.off_start;
                const r = h.block_(&held, wake);
                if (!off) continue;
                past += 1;
                if (r.first) |first| {
                    given += 1;
                    try testing.expectEqual(@as(u32, 0), first);
                    try testing.expect(counts > 0 and r.step > 0);
                }
            }
            h.reply(&held, t, counts, if (counts == 0) null else periodFor(1944));
        }
        if (counts <= 0) try testing.expectEqual(Position{ .frame = 0 }, held.track.loaded.at);
    }
    try testing.expect(past > 60);
    try testing.expectEqual(@as(u32, 1), given);
    try testing.expect(held.track.loaded.at.frame > 0);
    // a deck turned to reverse under a hand that rests off the start plays on, and ends when
    // its motor has it again
    var rested = told(told(play(longTrack()).deck, .{ .brake_ms = 0 }), .{ .start_ms = 0 });
    rested.track.loaded.at = .{ .frame = 400 };
    var resting = handAt(&rested, 0);
    resting.press(&rested, 1 * ms, true);
    t = 1 * ms;
    wake = 4 * ms;
    for ([_]i32{ -7, 0 }) |counts| for (0..100) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = resting.block_(&rested, wake);
        resting.reply(&rested, t, counts, if (counts == 0) null else periodFor(1944));
    };
    try testing.expect(rested.track.loaded.off_start);
    rested = told(rested, .reverse);
    for (0..20) |_| {
        const r = resting.block_(&rested, wake);
        wake += block_ns;
        try testing.expectEqual(@as(Step, 0), r.step);
        try testing.expect(!r.ended);
        try testing.expectEqual(Transport.playing, rested.track.loaded.transport);
    }
    resting.press(&rested, wake, false);
    var ended: u32 = 0;
    for (0..200) |_| {
        wake += block_ns;
        const r = resting.block_(&rested, wake);
        ended += @intFromBool(r.ended);
        try testing.expectEqual(@as(?u32, null), r.first);
    }
    try testing.expectEqual(@as(u32, 1), ended);
    try testing.expectEqual(Transport.stopped, rested.track.loaded.transport);
    // PLAY in reverse from there, a still block between
    var played = told(play(longTrack()).deck, .reverse);
    played.track.loaded.at = .{ .frame = 100 };
    try testing.expect(renderBlocks(&played, 1).ended);
    _ = renderBlocks(&played, 2);
    played = play(played).deck;
    const again = renderBlocks(&played, 1);
    try testing.expectEqual(@as(?u32, null), again.first);
    try testing.expect(again.ended);
    // a loop from the first frame: read, and on from the loop's end
    var around = told(play(longTrack()).deck, .reverse);
    around.track.loaded.at = .{ .frame = 1000 };
    _ = renderBlocks(&around, 1);
    around.track.loaded.at = .{ .frame = 0 };
    around.track.loaded.off_start = true;
    around.track.loaded.loop = .{ .looping = .{ .in = 0, .out = 4096 } };
    try testing.expectEqual(@as(?u32, 0), renderBlocks(&around, 1).first);
    try testing.expectEqual(Position{ .frame = 4096 - block_frames }, around.track.loaded.at);
}

test "a held deck moved a tenth of a turn and left at rest comes to its place, to within the correction's dead band" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 2000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    // 648 counts, three a millisecond
    for (0..216) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 3, periodFor(833));
    }
    for (0..300) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    const at: i64 = @intCast(deck.track.loaded.at.fixed());
    // at rest within the correction's dead band of a count, give or take its last block's line
    try testing.expect(@abs(heldPlace(deck) - at) <= 2 * D.Platter.count_frames);
    // and that place is the tenth of a turn exactly, but for the count past the newest reply
    // a platter between counts may be (zlktr-xz's controls spec, "What it answers")
    const tenth: i64 = D.Platter.framesOfPlace(648 * tracker.one);
    try testing.expect(@abs(heldPlace(deck) - ((2000 << 32) + tenth)) <= D.Platter.count_frames);
}

test "a resting hand rocking the count within the band: the deck still and silent, its place kept" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 5000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    const at = deck.track.loaded.at;
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    const rock = [_]i32{ 3, 5, -2, 4, -6, -3, 2, 1, -4 };
    for (0..400) |n| {
        t += 3 * ms;
        while (wake < t) : (wake += block_ns) {
            // at a step of 0 (that such a block is silence is the program's block's to say)
            const r = h.block_(&deck, wake);
            try testing.expectEqual(@as(Step, 0), r.step);
        }
        h.reply(&deck, t, rock[n % rock.len], null);
    }
    try testing.expectEqual(at, deck.track.loaded.at);
}

test "a let-go on a playing deck returns to the tempo at the lift ramp: from -3 in four times the lift" {
    var deck = play(told(longTrack(), .{ .lift_ms = 100 })).deck;
    deck.track.loaded.at = .{ .frame = 10_000 };
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    for (0..4) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    h.press(&deck, wake, true);
    // a backspin at -3: 10.8 counts a millisecond back, its period 96
    var t = wake;
    for (0..40) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, -11, 96);
    }
    try testing.expect(deck.track.loaded.step < -2 * unit);
    h.press(&deck, wake, false);
    try testing.expect(deck.platter == .spin);
    // each block a lift's share nearer the tempo's step: four speeds in four lifts
    var blocks: u32 = 0;
    while (deck.platter == .spin) : (blocks += 1) {
        _ = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expect(blocks < 1000);
    }
    try testing.expectEqual(unit, deck.track.loaded.step);
    const lift_blocks = 100 * rate / (1000 * block_frames);
    try testing.expect(blocks >= 3 * lift_blocks and blocks <= 5 * lift_blocks);
    try testing.expect(deck.platter == .free);
}

test "a let-go on a stopped deck goes on following the platter exactly as it coasts, the hand's spin carried on, until it is still: then Free, stopped, where the counts put it" {
    // a long brake, which a let-go on a stopped deck does not run: the platter is followed
    var deck = told(longTrack(), .{ .brake_ms = 2000 });
    deck.track.loaded.at = .{ .frame = 1000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    const anchor = deck.platter.held.anchor_frame;
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    var counted: i64 = 0;
    // scratched forwards at twice the record's speed for 30 ms
    for (0..30) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 7, periodFor(1944));
        counted += 7;
    }
    // let go: the jog coasts on, slowing by its friction, and the deck follows it
    h.press(&deck, t, false);
    try testing.expect(deck.platter == .held);
    const coast = [_]i32{ 6, 6, 5, 5, 4, 4, 3, 3, 2, 2, 2, 1, 1, 1 };
    for (coast) |counts| {
        t += 1 * ms;
        // its period what those counts in a millisecond are: 3.6 a millisecond is the record's
        while (wake < t) : (wake += block_ns) {
            _ = h.block_(&deck, wake);
            try testing.expect(deck.platter == .held);
        }
        h.reply(&deck, t, counts, periodFor(@intCast(@as(i32, 278) * counts)));
        counted += counts;
    }
    // still: the hold ends after the release time, Free and stopped
    var blocks: u32 = 0;
    while (deck.platter != .free) : (blocks += 1) {
        _ = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expect(blocks < 200);
    }
    try testing.expectEqual(@as(Step, 0), deck.track.loaded.step);
    // and the deck is where every count, the coast's included, put the track
    const want = anchor + D.Platter.framesOfPlace(counted * tracker.one);
    try testing.expect(@abs(@as(i64, @intCast(deck.track.loaded.at.fixed())) - want) <= D.Platter.count_frames);
}

/// A reply of a coasting platter: `gap_ms` after the last, the count moved by `counts`, its
/// period that of `thousandths` of the record's speed (0: no period).
const Coasting = struct { gap_ms: u64, counts: i32, thousandths: u32 };

/// `n` replies, each `r`.
fn repeat(comptime n: usize, comptime r: Coasting) [n]Coasting {
    return @splat(r);
}

/// A let-go on a stopped deck and the platter's coast after it, as its replies come.
const Coast = struct {
    /// What the case is for.
    what: []const u8,
    /// The hand rested on the platter, the count standing, before it let go.
    rested: bool = false,
    replies: []const Coasting,
    /// After the last reply, a reply each millisecond for this long with the count standing and
    /// the last period still in it (as a key's or the touch's reply carries it).
    standing_ms: u32 = 0,
    /// Then this long with no reply at all, blocks made: a jog's link sends only when something
    /// changed, so after a platter's last count nothing comes.
    silent_ms: u32 = 0,
};

const coasts = [_]Coast{
    .{ .what = "a hand rested before the let-go, each of the spin's replies moving less than the band", .rested = true, .replies = &(repeat(20, .{ .gap_ms = 5, .counts = 20, .thousandths = 1111 })) },
    .{ .what = "a stall before the last reply, its counts less than the band", .replies = &(repeat(10, .{ .gap_ms = 5, .counts = 20, .thousandths = 1111 }) ++ .{Coasting{ .gap_ms = 15, .counts = 12, .thousandths = 1111 }}) },
    .{ .what = "every reply stalled 40 ms, its period faster than its counts came", .replies = &(repeat(6, .{ .gap_ms = 40, .counts = 20, .thousandths = 1111 })) },
    .{ .what = "a coast slowing to a tail under the still speed, its counts ever further apart", .replies = &.{
        .{ .gap_ms = 2, .counts = 7, .thousandths = 1000 }, .{ .gap_ms = 2, .counts = 5, .thousandths = 700 },
        .{ .gap_ms = 3, .counts = 4, .thousandths = 400 },  .{ .gap_ms = 5, .counts = 3, .thousandths = 170 },
        .{ .gap_ms = 8, .counts = 2, .thousandths = 70 },   .{ .gap_ms = 12, .counts = 1, .thousandths = 30 },
        .{ .gap_ms = 18, .counts = 1, .thousandths = 20 },  .{ .gap_ms = 24, .counts = 1, .thousandths = 15 },
    } },
    .{ .what = "a tail under the still speed, then silence until the hold has ended", .silent_ms = 600, .replies = &.{
        .{ .gap_ms = 3, .counts = 6, .thousandths = 600 }, .{ .gap_ms = 5, .counts = 4, .thousandths = 250 },
        .{ .gap_ms = 8, .counts = 2, .thousandths = 80 },  .{ .gap_ms = 12, .counts = 1, .thousandths = 30 },
        .{ .gap_ms = 20, .counts = 1, .thousandths = 20 },
    } },
    .{ .what = "a spin at the record's speed stopped dead, then replies with the count standing and the period still in them", .standing_ms = 80, .replies = &repeat(10, .{ .gap_ms = 2, .counts = 7, .thousandths = 1000 }) },
    .{ .what = "a spin at the record's speed stopped dead, then silence until the hold has ended", .silent_ms = 600, .replies = &repeat(10, .{ .gap_ms = 2, .counts = 7, .thousandths = 1000 }) },
    .{ .what = "a flick at 3 slowing, a stall in its middle", .replies = &(repeat(8, .{ .gap_ms = 2, .counts = 22, .thousandths = 3000 }) ++ .{ Coasting{ .gap_ms = 30, .counts = 16, .thousandths = 2200 }, Coasting{ .gap_ms = 2, .counts = 8, .thousandths = 1100 }, Coasting{ .gap_ms = 14, .counts = 3, .thousandths = 300 } }) },
    .{ .what = "a coast whose replies come in bursts 300 ms apart, each hold over before the next burst", .replies = &(repeat(5, .{ .gap_ms = 1, .counts = 4, .thousandths = 1111 }) ++ .{Coasting{ .gap_ms = 300, .counts = 4, .thousandths = 1111 }} ++ repeat(4, .{ .gap_ms = 1, .counts = 4, .thousandths = 1111 }) ++ .{Coasting{ .gap_ms = 300, .counts = 4, .thousandths = 1111 }} ++ repeat(4, .{ .gap_ms = 1, .counts = 4, .thousandths = 1111 }) ++ .{Coasting{ .gap_ms = 300, .counts = 4, .thousandths = 1111 }} ++ repeat(4, .{ .gap_ms = 1, .counts = 4, .thousandths = 1111 })) },
    .{ .what = "a backspin, a stall before its last reply", .rested = true, .replies = &(repeat(12, .{ .gap_ms = 3, .counts = -21, .thousandths = 1944 }) ++ .{Coasting{ .gap_ms = 20, .counts = -9, .thousandths = 500 }}) },
};

test "a let-go on a stopped deck ends where every count put the track, within one count, whatever the coast's speed and however its replies came" {
    var failed = false;
    each: for (coasts) |coast| {
        var deck = told(longTrack(), .{ .brake_ms = 2000 });
        deck.track.loaded.at = .{ .frame = 8000 };
        var h = handAt(&deck, 0);
        h.press(&deck, 1 * ms, true);
        const anchor = deck.platter.held.anchor_frame;
        var t: u64 = 1 * ms;
        var wake: u64 = 4 * ms;
        var counted: i64 = 0;
        const way: i32 = if (coast.replies[0].counts < 0) -1 else 1;
        // dragged at twice the record's speed for 10 ms
        for (0..10) |_| {
            t += 1 * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, 7 * way, periodFor(1944));
            counted += 7 * way;
        }
        if (coast.rested) {
            // the hand still on the platter for 300 ms, the count standing: at rest in its band
            for (0..300) |_| {
                t += 1 * ms;
                while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
                h.reply(&deck, t, 0, null);
            }
        }
        h.press(&deck, t, false);
        for (coast.replies) |r| {
            t += r.gap_ms * ms;
            while (wake <= t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, r.counts, if (r.thousandths == 0) null else periodFor(r.thousandths));
            counted += r.counts;
        }
        const last = coast.replies[coast.replies.len - 1];
        for (0..coast.standing_ms) |_| {
            t += 1 * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, 0, if (last.thousandths == 0) null else periodFor(last.thousandths));
        }
        t += @as(u64, coast.silent_ms) * ms;
        while (wake <= t) : (wake += block_ns) _ = h.block_(&deck, wake);
        // the platter still, its replies saying so, until the deck is Free
        var blocks: u32 = 0;
        while (deck.platter != .free) : (blocks += 1) {
            t += 1 * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, 0, null);
            if (blocks > 2000) {
                std.debug.print("{s}: never Free, {any}\n", .{ coast.what, deck.platter });
                failed = true;
                continue :each;
            }
        }
        const want = anchor + D.Platter.framesOfPlace(counted * tracker.one);
        const at: i64 = @intCast(deck.track.loaded.at.fixed());
        if (deck.track.loaded.step != 0 or @abs(at - want) > D.Platter.count_frames) {
            std.debug.print("{s}: Free at {d} frames, the counts at {d}, its step {d}\n", .{ coast.what, at >> 32, want >> 32, deck.track.loaded.step });
            failed = true;
        }
    }
    try testing.expect(!failed);
}

/// A platter turned at a steady speed and stopped dead: its replies `cadence_ms` apart.
const Stop = struct {
    what: []const u8,
    thousandths: u32,
    cadence_ms: u32,
    /// Held under the hand to the stop; else let go before it, the deck stopped.
    touched: bool,
};

const stops = [_]Stop{
    .{ .what = "the record's speed, replies 1 ms apart, let go", .thousandths = 1000, .cadence_ms = 1, .touched = false },
    .{ .what = "the record's speed, replies 1 ms apart, under the hand", .thousandths = 1000, .cadence_ms = 1, .touched = true },
    .{ .what = "a flick at 3, replies 1 ms apart, let go", .thousandths = 3000, .cadence_ms = 1, .touched = false },
    .{ .what = "a flick at 3, replies 2 ms apart, under the hand", .thousandths = 3000, .cadence_ms = 2, .touched = true },
    .{ .what = "the record's speed, replies 10 ms apart, let go", .thousandths = 1000, .cadence_ms = 10, .touched = false },
};

/// The counts a platter stopped dead at `thousandths` may run the deck on: the speed stands
/// until the next count was due, a cadence on, and a block more, since a block reads the
/// platter once at its time and slides its step across its 2.9 ms; then it falls to
/// two counts over the time overdue, from the period's time to the still speed's
/// 11.1 ms; and a count either way for where between counts the platter stopped and the
/// deck's own dead band. A fixed wait of 10 ms would run it 35 counts past at the record's speed.
fn runOn(thousandths: u32, cadence_ms: u32) f64 {
    const speed: f64 = @as(f64, @floatFromInt(thousandths)) / 1000;
    const counts_a_ms = speed * 3.6;
    const period_ms = 2 / counts_a_ms;
    const block_ms: f64 = @as(f64, @floatFromInt(block_ns)) / ms;
    return counts_a_ms * (@as(f64, @floatFromInt(cadence_ms)) + block_ms) + 2 * @log(11.1 / period_ms) + 2;
}

test "a platter stopped dead runs the deck on no further than its cadence and the fall of its speed allow, and the deck ends within one count of it" {
    var failed = false;
    for (stops) |stop| {
        var deck = told(longTrack(), .{ .brake_ms = 2000 });
        deck.track.loaded.at = .{ .frame = 3000 };
        var h = handAt(&deck, 0);
        h.press(&deck, 1 * ms, true);
        const anchor = deck.platter.held.anchor_frame;
        var t: u64 = 1 * ms;
        var wake: u64 = 4 * ms;
        var counted: i64 = 0;
        // counts a reply at the speed and the cadence, 3.6 a millisecond at the record's, and
        // the period from their actual rate, as a platter's is
        const each: i32 = @intCast(@divTrunc(@as(u64, stop.thousandths) * 36 * stop.cadence_ms, 10_000));
        const actual: u32 = @intCast(@divTrunc(@as(u64, @intCast(each)) * 10_000, 36 * @as(u64, stop.cadence_ms)));
        var past: i64 = 0;
        for (0..@divTrunc(60, stop.cadence_ms) + 1) |n| {
            t += @as(u64, stop.cadence_ms) * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            if (n == 3 and !stop.touched) h.press(&deck, t, false);
            h.reply(&deck, t, each, periodFor(actual));
            counted += each;
        }
        // stopped dead: nothing more comes; blocks for 600 ms
        const want = anchor + D.Platter.framesOfPlace(counted * tracker.one);
        for (0..@divTrunc(600 * ms, block_ns)) |_| {
            _ = h.block_(&deck, wake);
            wake += block_ns;
            past = @max(past, @as(i64, @intCast(deck.track.loaded.at.fixed())) - want);
        }
        const allowed: i64 = @intFromFloat(runOn(actual, stop.cadence_ms) * @as(f64, @floatFromInt(D.Platter.count_frames)));
        const at: i64 = @intCast(deck.track.loaded.at.fixed());
        if (past > allowed) {
            std.debug.print("{s}: ran {d} frames past the platter, {d} allowed\n", .{ stop.what, past >> 32, allowed >> 32 });
            failed = true;
        }
        if (@abs(at - want) > D.Platter.count_frames or (!stop.touched and deck.platter != .free)) {
            std.debug.print("{s}: at {d} frames, the counts at {d}, {t}\n", .{ stop.what, at >> 32, want >> 32, deck.platter });
            failed = true;
        }
    }
    try testing.expect(!failed);
}

test "a held platter turned steadily, its replies 10 ms apart, is heard steadily: no block's step falls away between them" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 1000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    // twice the record's speed: 72 counts every 10 ms, the period 144
    for (0..30) |n| {
        t += 10 * ms;
        while (wake < t) : (wake += block_ns) {
            const r = h.block_(&deck, wake);
            // past the first replies, the platter read at every block at the replies' speed,
            // never fallen between them; the step that and the correction's 15% of it at most
            const speed = D.Tracker.speedOf(periodFor(2000));
            if (n >= 2) {
                try testing.expectEqual(speed, r.platter_at.speed);
                try testing.expect(@abs(r.step - speed) * 1_000_000 <= speed * deck_limits.correction_share_ppm + unit / 1000);
            }
        }
        h.reply(&deck, t, 72, periodFor(2000));
    }
}

test "a platter under the hand stopped dead from 5.6 times the record's speed: the first block that knows of the stop is silent and the deck on the platter's place, and it never crawls back" {
    for ([_]u32{ 1, 10 }) |cadence_ms| {
        var deck = longTrack();
        deck.track.loaded.at = .{ .frame = 1000 };
        var h = handAt(&deck, 0);
        h.press(&deck, 1 * ms, true);
        const anchor = deck.platter.held.anchor_frame;
        var t: u64 = 1 * ms;
        var wake: u64 = 4 * ms;
        var counted: i64 = 0;
        // 20 counts a millisecond, 5.56 times the record's speed, the period from that rate
        const each: i32 = @intCast(20 * cadence_ms);
        for (0..@divTrunc(60, cadence_ms)) |_| {
            t += @as(u64, cadence_ms) * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, each, periodFor(5556));
            counted += each;
        }
        // the hand stops it dead: the next reply has the count where it was and no period
        t += @as(u64, cadence_ms) * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 0, null);
        const want = anchor + D.Platter.framesOfPlace(counted * tracker.one);
        // the first block that knows of it: at step 0, the deck on the place (that it is
        // silent is the program's block's to say)
        const first = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expectEqual(@as(Step, 0), first.step);
        const at: i64 = @intCast(deck.track.loaded.at.fixed());
        try testing.expect(@abs(at - want) <= D.Platter.count_frames);
        // and there it stays, the hand still on it: no crawl back, nothing heard
        for (0..30) |_| {
            _ = h.block_(&deck, wake);
            wake += block_ns;
            try testing.expectEqual(at, @as(i64, @intCast(deck.track.loaded.at.fixed())));
        }
        try testing.expect(deck.platter == .held);
    }
}

test "a hold begun on an empty deck is anchored at a load where the platter is then, not where its last count before the load put it" {
    var deck: D.Deck = .{};
    var h = handAt(&deck, 0);
    // a stale count and then the far end's own, 20,000 counts on, before a track is loaded:
    // untouched on a motor at rest it is a hold by motion, on a deck with nothing to follow
    var wake: u64 = 3 * ms;
    h.reply(&deck, 1 * ms, 20_000, periodFor(1000));
    try testing.expect(deck.platter == .held);
    for (0..4) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    // the track loaded: the hold goes on from where the platter is, at the track's first frame
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .load = .{ .of = lane0, .frames = long_frames } } }, wake).deck;
    for (0..20) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(@abs(@as(i64, @intCast(deck.track.loaded.at.fixed()))) <= D.Platter.count_frames);
}

test "a hold that outlasts the jog's link going and coming back moves by the counts the platter moved meanwhile, through the wrap: the track's place does not jump" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 8000 };
    var h: Hand = .{ .raw = 65_530 };
    h.reply(&deck, 0, 0, null);
    h.press(&deck, 1 * ms, true);
    const anchor = deck.platter.held.anchor_frame;
    var wake: u64 = 4 * ms;
    for (0..20) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    // the link goes for less than the release time: the touch taken as off, the platter
    // followed as a let-go on a deck at rest, the hold not yet over
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = h.jog.lost(.from(wake)), .ns = wake } }, wake).deck;
    for (0..5) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(deck.platter == .held);
    // it comes back, the hand on, which confirms the hold: the platter ten counts on, through
    // the 16-bit wrap
    h.raw = 4;
    const r: Sample = .{ .down = false, .touch = true, .count = h.raw, .period = null };
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = h.jog.feed(r, .from(wake), 0), .ns = wake } }, wake).deck;
    for (0..200) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    const at: i64 = @intCast(deck.track.loaded.at.fixed());
    try testing.expect(@abs(at - (anchor + D.Platter.framesOfPlace(10 * tracker.one))) <= D.Platter.count_frames);
}

test "on a running motor an untouched movement past the hand's speed is held from where the deck is as it begins, however long a nudge it was before; a slow one-way turn is a nudge" {
    var deck = play(longTrack()).deck;
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    for (0..10) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    // slow and one way: two counts a reply every 4 ms, 0.14 of the record's speed
    h.reply(&deck, wake, 1, null);
    try testing.expect(deck.platter == .nudge);
    var t = wake;
    for (0..50) |_| {
        t += 4 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 1, periodFor(140));
        try testing.expect(deck.platter == .nudge);
    }
    // quick: past the hand's speed, held from the count before that turn, and from where the
    // deck was at its reply, a millisecond before the deck had it
    const was = deck.track.loaded;
    const edges = h.jog.feed(.{ .down = false, .touch = false, .count = h.raw +% 4, .period = periodFor(1000) }, .from(t), h.seq);
    const n = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = edges, .ns = t } }, t + 1 * ms);
    const held = n.deck.platter.held;
    try testing.expectEqual(platter.By.motion, held.by);
    try testing.expectEqual(@as(i64, 1051 * tracker.one), held.anchor_count);
    try testing.expectEqual(@as(i64, @intCast(was.at.fixed())) - 44 * @as(i64, was.step), held.anchor_frame);
    try testing.expectEqual(@as(?platter.Noted, .hold_by_motion), n.noted);
}

test "on a running motor a switch-off begins the let-go at once; on again within the release time it is a fresh hold, the let-go taken back and counted" {
    var deck = play(longTrack()).deck;
    var h = handAt(&deck, 0);
    // the motor running: its first block made
    _ = h.block_(&deck, 1 * ms);
    h.press(&deck, 1 * ms, true);
    try testing.expect(deck.platter == .held);
    h.press(&deck, 2 * ms, false);
    try testing.expect(deck.platter == .spin);
    h.press(&deck, 2 * ms + 10 * ms, true);
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(@as(?platter.Noted, .letgo_taken_back), h.noted);
}

test "on a motor at rest a switch off for less than the release time does not let go" {
    var deck = longTrack();
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    h.press(&deck, 2 * ms, false);
    _ = h.block_(&deck, 2 * ms + 10 * ms);
    try testing.expect(deck.platter == .held);
    h.press(&deck, 2 * ms + 20 * ms, true);
    _ = h.block_(&deck, 2 * ms + 60 * ms);
    try testing.expect(deck.platter == .held);
}

test "a flick past 8 is held at 8, the place it cannot reach given up and counted" {
    var deck = longTrack();
    deck.track.loaded.frames = 1 << 30;
    deck.track.loaded.at = .{ .frame = 1000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    // 12 records' speed: 43 counts a millisecond, its period 24
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    var given: u32 = 0;
    var held_at_most = false;
    for (0..40) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) {
            const r = h.block_(&deck, wake);
            given += r.given_up;
            held_at_most = held_at_most or r.step == R.greatest;
        }
        h.reply(&deck, t, 43, 24);
    }
    try testing.expect(held_at_most);
    try testing.expect(given > 0);
}

test "a nudge from the period's speed: steady from its first believed reply, held to its most, gone when the platter is still" {
    var deck = play(longTrack()).deck;
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    _ = h.block_(&deck, wake);
    var t = wake;
    // a tenth of the record's speed, one way: a count every 2.8 ms
    for (0..30) |_| {
        t += 2_800_000;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 1, periodFor(100));
    }
    try testing.expect(deck.platter == .nudge);
    const bent = deck.track.loaded.step;
    try testing.expect(bent > unit and bent < unit + @divTrunc(unit * deck_limits.nudge_most_ppm, 1_000_000) + 1);
    // still: the nudge ends, the motor's step again
    for (0..20) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(deck.platter == .free);
    try testing.expectEqual(unit, deck.track.loaded.step);
}

test "all rim, a hand on the jog's top bends a playing deck as the rim does, however fast and whichever way it turns; still, the deck is at its tempo" {
    var deck = told(play(longTrack()).deck, .jog_mode);
    try testing.expect(D.view(&deck).rim);
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    _ = h.block_(&deck, wake);
    var t = wake;
    h.press(&deck, t, true);
    try testing.expect(deck.platter == .free);
    const most = @divTrunc(unit * deck_limits.nudge_most_ppm, 1_000_000) + 1;
    for ([_]i32{ 1, -1 }) |way| {
        // three times the hand's speed at which the record would be held
        const counts = way * 4;
        for (0..30) |_| {
            t += 1 * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, counts, periodFor(1_100));
            try testing.expect(deck.platter == .nudge);
        }
        const bent = deck.track.loaded.step - unit;
        try testing.expect(bent * way > 0 and @abs(bent) <= most);
    }
    for (0..40) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(deck.platter == .free);
    try testing.expectEqual(unit, deck.track.loaded.step);
    // the hand off: nothing let go
    h.press(&deck, wake, false);
    try testing.expect(deck.platter == .free);
    try testing.expectEqual(null, h.noted);
}

test "all rim, a stopped deck is moved by the jog, its top touched or not, and stands where the jog comes to rest" {
    for ([_]bool{ true, false }) |touch| {
        var deck = told(longTrack(), .jog_mode);
        deck.track.loaded.at = .{ .frame = 1000 };
        var h = handAt(&deck, 0);
        h.press(&deck, 1 * ms, touch);
        var wake: u64 = 2 * ms;
        h.reply(&deck, wake, 2, null);
        h.reply(&deck, wake + 1 * ms, 2, periodFor(500));
        for (0..60) |_| {
            wake += block_ns;
            _ = h.block_(&deck, wake);
        }
        // the hand still on it, and the deck stands all the same
        try testing.expect(deck.platter == .free);
        const at: i64 = @intCast(deck.track.loaded.at.fixed());
        try testing.expect(@abs(at - ((1000 << 32) + D.Platter.framesOfPlace(4 * tracker.one))) <= D.Platter.count_frames);
    }
}

test "JOG MODE with a hand on the jog: its record is let go as by the hand lifted, and taken again as by a touch; the way is kept through a load" {
    var deck = play(longTrack()).deck;
    var h = handAt(&deck, 0);
    _ = h.block_(&deck, 1 * ms);
    h.press(&deck, 1 * ms, true);
    try testing.expect(deck.platter == .held);
    const pressed: D.Event = .{ .command = .jog_mode };
    const load: D.Event = .{ .command = .{ .load = .{ .of = lane0, .frames = long_frames } } };
    var lifted = deck;
    h.touch = false;
    var other = h;
    other.press(&lifted, 2 * ms, false);
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, pressed, 2 * ms).deck;
    try testing.expect(deck.platter == .spin);
    try testing.expectEqualDeep(lifted.platter, deck.platter);
    // a load while it comes back: no hand is on the new track
    const loaded = nextOf(deck, &no_marks, &h.jog, deck_limits, load, 3 * ms).deck;
    try testing.expect(loaded.rim and loaded.platter == .free);
    // pressed again with the hand still there: held from where the deck is
    const back = nextOf(deck, &no_marks, &h.jog, deck_limits, pressed, 20 * ms);
    try testing.expectEqual(platter.Noted.letgo_taken_back, back.noted.?);
    deck = back.deck;
    try testing.expect(!deck.rim and !D.view(&deck).rim);
    try testing.expectEqual(platter.By.touch, deck.platter.held.by);
    try testing.expectEqual(@as(i64, @intCast(deck.track.loaded.at.fixed())), deck.platter.held.anchor_frame);
    // with no hand on it nothing of the platter changes
    other.touch = false;
    const free = nextOf(lifted, &no_marks, &other.jog, deck_limits, pressed, 21 * ms).deck;
    try testing.expectEqualDeep(lifted.platter, free.platter);
}

test "JOG MODE with the wheel turning untouched: a playing deck's record held by that turn goes to the tempo, and the turn bends it at once; a stopped one's stays the wheel's until PLAY, and then goes to the tempo too" {
    for ([_]bool{ true, false }) |playing| {
        var deck = if (playing) play(longTrack()).deck else longTrack();
        deck.track.loaded.frames = 1 << 30;
        deck.track.loaded.at = .{ .frame = 1_000_000 };
        var h = handAt(&deck, 0);
        var wake: u64 = 1 * ms;
        var t = wake;
        const turnFor = struct {
            fn of(hand: *Hand, d: *D.Deck, at: *u64, block_at: *u64, replies: usize) !void {
                for (0..replies) |_| {
                    at.* += 1 * ms;
                    while (block_at.* < at.*) : (block_at.* += block_ns) {
                        _ = hand.block_(d, block_at.*);
                        if (d.rim and d.track.loaded.transport == .playing) try testing.expect(d.platter != .held);
                    }
                    hand.reply(d, at.*, -2, periodFor(550));
                }
            }
        }.of;
        try turnFor(&h, &deck, &t, &wake, 10);
        try testing.expectEqual(platter.By.motion, deck.platter.held.by);
        deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .jog_mode }, t).deck;
        try turnFor(&h, &deck, &t, &wake, 10);
        if (!playing) {
            try testing.expect(deck.platter == .held and deck.track.loaded.step < 0);
            deck = play(deck).deck;
        }
        // the lift's time and the start's over, the wheel turning back all the while
        try turnFor(&h, &deck, &t, &wake, 2_000);
        try testing.expect(deck.platter == .nudge);
        const bent = unit - deck.track.loaded.step;
        try testing.expect(bent > 0 and bent <= @divTrunc(unit * deck_limits.nudge_most_ppm, 1_000_000) + 1);
    }
}

test "JOG MODE back while the wheel bends a playing deck: a fast turn holds the record where the deck is then, and not where the bend began" {
    var deck = told(play(longTrack()).deck, .jog_mode);
    var h = handAt(&deck, 0);
    var wake: u64 = 1 * ms;
    var t = wake;
    for (0..40) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 3, periodFor(800));
    }
    try testing.expect(deck.platter == .nudge);
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .jog_mode }, t).deck;
    const here: i64 = @intCast(deck.track.loaded.at.fixed());
    h.reply(&deck, t + 1 * ms, 3, periodFor(800));
    // what the deck has played since that turn's reply is less than a block
    try testing.expectEqual(platter.By.motion, deck.platter.held.by);
    try testing.expect(@abs(deck.platter.held.anchor_frame - here) <= @as(i64, block_frames) << 32);
}

test "a wheel that bends a deck as it is paused, put back on its cue point or given another track moves nothing of it until it has been still, in either way, and PLAY plays it; the next turn then moves the record" {
    for ([_]bool{ false, true }) |rim| for ([_]enum { play, cue, load }{ .play, .cue, .load }) |stopped_by| {
        var deck = play(longTrack()).deck;
        if (rim) deck = told(deck, .jog_mode);
        var h = handAt(&deck, 0);
        var wake: u64 = 1 * ms;
        var t = wake;
        var stands: Position = undefined;
        for (0..40) |n| {
            if (n == 20) {
                try testing.expect(deck.platter == .nudge);
                deck = switch (stopped_by) {
                    .play => play(deck).deck,
                    .cue => cueUp(cueDown(deck).deck).deck,
                    .load => command_(deck, .{ .load = .{ .of = lane0, .frames = long_frames } }).deck,
                };
            }
            t += 1 * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            if (n == 25) stands = deck.track.loaded.at;
            h.reply(&deck, t, 1, periodFor(200));
        }
        try testing.expect(deck.platter.free.coasting);
        try testing.expectEqual(stands, deck.track.loaded.at);
        if (stopped_by != .play) {
            try testing.expectEqual(Position{ .frame = 0 }, stands);
            // on its cue point it sounds while CUE is kept up, the wheel turning on or not
            try testing.expectEqual(@as(?Cut, .cue), cueDown(deck).cut);
        }
        var plays = play(deck).deck;
        var on = h;
        var at = wake;
        for (1..40) |n| {
            while (at < t + n * ms) : (at += block_ns) _ = on.block_(&plays, at);
            on.reply(&plays, t + n * ms, 1, periodFor(200));
        }
        // all rim the wheel bends a deck that plays, whatever it turns on from
        if (rim) try testing.expect(plays.platter == .nudge) else {
            try testing.expect(plays.platter.free.coasting);
            try testing.expectEqual(unit, plays.track.loaded.step);
        }
        for (0..20) |_| {
            _ = h.block_(&deck, wake);
            wake += block_ns;
        }
        h.reply(&deck, wake, 1, periodFor(200));
        try testing.expectEqual(platter.By.motion, deck.platter.held.by);
    };
}

test "a slow nudge turned round is held, in the first way; not while the motor turns round itself, and not where JOG MODE has just ended the second way" {
    var deck = told(play(longTrack()).deck, .{ .brake_ms = 20 });
    deck.track.loaded.at = .{ .frame = 8_000 };
    var h = handAt(&deck, 0);
    _ = h.block_(&deck, 1 * ms);
    h.reply(&deck, 2 * ms, 1, periodFor(140));
    try testing.expect(deck.platter == .nudge);
    var round = deck;
    var other = h;
    other.reply(&round, 6 * ms, -1, periodFor(140));
    try testing.expectEqual(platter.By.motion, round.platter.held.by);
    // the same in the second way bends on, and back in the first is a nudge the new way
    round = told(deck, .jog_mode);
    other = h;
    other.reply(&round, 6 * ms, -1, periodFor(140));
    try testing.expect(round.platter == .nudge);
    round = nextOf(round, &no_marks, &other.jog, deck_limits, .{ .command = .jog_mode }, 7 * ms).deck;
    other.reply(&round, 10 * ms, -1, periodFor(140));
    try testing.expect(round.platter == .nudge);
    // REV: the motor comes to rest and goes back, and a slow turn begun at any block of it is the rim's
    deck = told(deck, .reverse);
    var wake: u64 = 5 * ms;
    var rested = false;
    for (0..60) |_| {
        _ = h.block_(&deck, wake);
        rested = rested or deck.track.loaded.motor == 0;
        var turned = deck;
        turned.platter = .{ .free = .{} };
        var hand = h;
        hand.reply(&turned, wake, 1, periodFor(140));
        try testing.expect(turned.platter == .nudge);
        wake += block_ns;
    }
    try testing.expect(rested and deck.track.loaded.motor < 0);
}

test "JOG MODE with the record of a stopped deck held, its touch gone off in the same turn: the record is let go" {
    var deck = longTrack();
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    try testing.expectEqual(platter.By.touch, deck.platter.held.by);
    h.touch = false;
    // the tracker has the reply, and the deck its command first
    const edges = h.jog.feed(.{ .down = false, .touch = false, .count = h.raw, .period = null }, .from(2 * ms), h.seq);
    h.seq += 1;
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .jog_mode }, 2 * ms).deck;
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = edges, .ns = 2 * ms } }, 2 * ms).deck;
    for (1..40) |n| _ = h.block_(&deck, 2 * ms + n * block_ns);
    try testing.expect(deck.platter == .free);
}

test "all rim, the way is the deck's with no track on it and with a loop's end in hand: a hand on the top holds nothing of the track loaded then, and JOG MODE there is the platter's when the jog is its own again" {
    var deck = told(.{}, .jog_mode);
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    try testing.expect(deck.platter == .free);
    deck = command_(deck, .{ .load = .{ .of = lane0, .frames = long_frames } }).deck;
    try testing.expect(deck.platter == .free);
    try testing.expect(command_(deck, .unload).deck.rim);

    h = looping(&deck);
    deck = told(told(deck, .jog_mode), .loop_out);
    h.press(&deck, 1 * ms, true);
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .jog_mode }, 1 * ms).deck;
    try testing.expect(!deck.rim and deck.platter == .free);
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .loop_out_up }, 2 * ms).deck;
    try testing.expect(deck.platter == .held);
}

test "all rim, a record on its way back is not caught by a braking hand, and a move with SHIFT ends with nothing held under the hand" {
    var deck = play(longTrack()).deck;
    var h = handAt(&deck, 0);
    _ = h.block_(&deck, 1 * ms);
    h.press(&deck, 1 * ms, true);
    h.reply(&deck, 2 * ms, 8, periodFor(2_000));
    h.reply(&deck, 3 * ms, 8, periodFor(2_000));
    h.press(&deck, 4 * ms, false);
    try testing.expect(deck.platter == .spin);
    var all = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .jog_mode }, 4 * ms).deck;
    var same = h;
    // slowed by far more than a coast: the first way takes it for a hand
    h.reply(&deck, 5 * ms, 1, periodFor(300));
    h.reply(&deck, 6 * ms, 1, periodFor(300));
    try testing.expect(deck.platter == .held);
    same.reply(&all, 5 * ms, 1, periodFor(300));
    same.reply(&all, 6 * ms, 1, periodFor(300));
    try testing.expect(all.platter == .spin);

    same.press(&all, 7 * ms, true);
    all = told(all, .{ .shift = true });
    same.reply(&all, 8 * ms, 3, null);
    try testing.expect(all.platter == .scrub);
    all = nextOf(all, &no_marks, &same.jog, deck_limits, .{ .command = .{ .shift = false } }, 9 * ms).deck;
    try testing.expect(all.platter == .free);
}

test "a turn with SHIFT held scrubs: the playhead jumps by its counts, held to the track, each a cut; none when no count moved; SHIFT let go, a turn is not a scrub" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 1000 };
    var h = handAt(&deck, 0);
    deck = told(deck, .{ .shift = true });
    h.reply(&deck, 1 * ms, 7, null);
    try testing.expect(deck.platter == .scrub);
    const jumped = h.block_(&deck, 3 * ms);
    try testing.expect(jumped.jumped);
    // seven counts of a turn's 6,480 and its 30 s: 1,429 frames
    try testing.expectEqual(@as(u32, 1000 + 1429), deck.track.loaded.at.frame);
    try testing.expect(!h.block_(&deck, 6 * ms).jumped);
    // back past the first frame: held there
    h.reply(&deck, 7 * ms, -100, null);
    _ = h.block_(&deck, 9 * ms);
    try testing.expectEqual(@as(u32, 0), deck.track.loaded.at.frame);
    // SHIFT let go, untouched: free, the scrub's coast ignored
    deck = told(deck, .{ .shift = false });
    try testing.expect(deck.platter == .free);
    h.reply(&deck, 10 * ms, 3, null);
    try testing.expect(deck.platter == .free);
}

test "a load during a spin ends it, the new track still; the platter on an empty deck is tracked and nothing heard" {
    var deck = play(longTrack()).deck;
    var h = handAt(&deck, 0);
    _ = h.block_(&deck, 1 * ms);
    h.press(&deck, 1 * ms, true);
    h.press(&deck, 2 * ms, false);
    try testing.expect(deck.platter == .spin);
    const loaded = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .load = .{ .of = lane0, .frames = 100 } } }, 3 * ms);
    try testing.expect(loaded.deck.platter == .free);
    try testing.expectEqual(Transport.stopped, loaded.deck.track.loaded.transport);
    var empty: D.Deck = .{};
    var e = handAt(&empty, 0);
    e.press(&empty, 1 * ms, true);
    try testing.expect(empty.platter == .held);
    const r = e.block_(&empty, 4 * ms);
    try testing.expectEqual(@as(Step, 0), r.step);
}

test "a touch never locks the tempo" {
    var deck = longTrack();
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    try testing.expect(!deck.tempo.locked);
    deck = sliderAt(deck, 20_000);
    try testing.expectEqual(@as(i32, 20_000), deck.tempo.ppm);
}

test "after a let-go the coasting jog is neither a nudge nor a hold by motion; once still, an untouched turn counts again" {
    var deck = play(told(longTrack(), .{ .lift_ms = 0 })).deck;
    var h = handAt(&deck, 0);
    var wake: u64 = 1 * ms;
    _ = h.block_(&deck, wake);
    h.press(&deck, wake, true);
    // the hand moving the record, then letting go of it while it turns
    var t = wake;
    for (0..10) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 3, periodFor(800));
    }
    h.press(&deck, t, false);
    _ = h.block_(&deck, wake);
    wake += block_ns;
    try testing.expect(deck.platter == .free);
    // the jog coasting on: turns ignored
    for (0..5) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 2, periodFor(600));
    }
    try testing.expect(deck.platter == .free);
    // still for a while: a turn counts
    for (0..20) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    h.reply(&deck, wake, 1, null);
    try testing.expect(deck.platter == .nudge);
}

/// A hold on a playing deck spun backwards at -3 and let go: the deck spinning back to the
/// tempo at a lift of `lift_ms`, the jog coasting with no replies. The clock after it.
fn spinning(deck: *D.Deck, h: *Hand, lift_ms: u16) u64 {
    deck.* = play(told(longTrack(), .{ .lift_ms = lift_ms })).deck;
    deck.track.loaded.at = .{ .frame = 12_000 };
    h.* = handAt(deck, 0);
    var wake: u64 = 3 * ms;
    for (0..4) |_| {
        _ = h.block_(deck, wake);
        wake += block_ns;
    }
    h.press(deck, wake, true);
    var t = wake;
    for (0..20) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(deck, wake);
        h.reply(deck, t, -11, 96);
    }
    h.press(deck, wake, false);
    // past the release time: the spin confirmed
    for (0..12) |_| {
        _ = h.block_(deck, wake);
        wake += block_ns;
    }
    return wake;
}

test "a press during a spin takes the platter's speed at once: across one block, and no backward run after it" {
    var deck: D.Deck = undefined;
    var h: Hand = undefined;
    var wake = spinning(&deck, &h, 1000);
    try testing.expect(deck.platter == .spin);
    try testing.expect(deck.track.loaded.step < 0);
    // the hand comes down on the still jog
    h.press(&deck, wake, true);
    try testing.expect(deck.platter == .held);
    const anchor = deck.platter.held.anchor_frame;
    // the block after the press slides from the spin's step to the platter's: the last
    // backward travel; from the next one on the deck moves forwards to its place, never back
    _ = h.block_(&deck, wake);
    wake += block_ns;
    var was: i64 = @intCast(deck.track.loaded.at.fixed());
    for (0..100) |_| {
        const r = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expect(r.step >= 0);
        const at: i64 = @intCast(deck.track.loaded.at.fixed());
        try testing.expect(at >= was);
        was = at;
    }
    try testing.expect(@abs(was - anchor) <= 2 * D.Platter.count_frames);
}

test "a hand lifted off a playing deck leaves the platter drifting under a hand's speed and slowing: no catch, the deck returns to the tempo and never stops again" {
    var deck = play(told(longTrack(), .{ .lift_ms = 100 })).deck;
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    for (0..4) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    // a hand rests on the top, the platter creeping back under it at 0.07 of the record's speed
    h.press(&deck, wake, true);
    var t = wake;
    for (0..6) |_| {
        t += 4 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, -1, periodFor(70));
    }
    // the hand lifts; the platter drifts on, a count every 5 ms, losing a third of its speed
    // within 20 ms, as the unit's left jog did at the first sitting, 2026-11-23, at 1,388.4 s of
    // its links' log (zlktr-xz's controls spec, "The readings")
    h.press(&deck, t, false);
    try testing.expect(deck.platter == .spin);
    const drift = [_]u32{ 73, 60, 44, 42, 36 };
    for (drift) |thousandths| {
        t += 5 * ms;
        while (wake < t) : (wake += block_ns) {
            _ = h.block_(&deck, wake);
            try testing.expect(deck.platter != .held);
        }
        h.reply(&deck, t, -1, periodFor(thousandths));
        try testing.expect(deck.platter != .held);
    }
    // and on to the tempo: the step only rises, and the deck is free at the tempo's step
    var was: Step = deck.track.loaded.step;
    for (0..80) |_| {
        const r = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expect(deck.platter != .held);
        try testing.expect(r.step >= was);
        was = r.step;
    }
    try testing.expect(deck.platter == .free);
    try testing.expectEqual(@as(Step, unit), was);
    try testing.expectEqual(@as(?platter.Noted, null), h.noted);
}

test "a hand braking a coasting spin at 3 is a hold by motion from where the braking began; the correction stays within 15% of the platter's speed, and 3% of the record's once still" {
    var deck = play(told(longTrack(), .{ .lift_ms = 1000 })).deck;
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    for (0..4) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    // a hold at 3, let go: the jog coasts on at 3
    h.press(&deck, wake, true);
    var t = wake;
    for (0..20) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 11, 96);
    }
    h.press(&deck, t, false);
    for (0..30) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 11, 96);
    }
    try testing.expect(deck.platter == .spin);
    // a hand catches it: the speed falls to 1 within 10 ms, and the hand moves on at 1
    h.noted = null;
    for (0..10) |n| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, if (n < 5) 7 else 4, periodFor(if (n < 5) 2000 else 1000));
    }
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(platter.By.motion, deck.platter.held.by);
    try testing.expectEqual(@as(?platter.Noted, .hold_by_motion), h.noted);
    // the stroke goes on at 1: the correction is never past 15% of the platter's speed
    const look = description.jog.look_back_ms * ms;
    for (0..60) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) {
            const v = h.jog.at(.from(wake - look)).speed;
            const r = h.block_(&deck, wake);
            if (!r.made.held) try testing.expect(@abs(r.step - v) * 1_000_000 <= @abs(v) * deck_limits.correction_share_ppm + unit);
        }
        h.reply(&deck, t, 4, periodFor(1100));
    }
    // the hand still, the hold confirmed by its touch: the correction alone, never past 3%
    // of the record's speed (a hold by motion no touch confirms would end as a let-go)
    h.press(&deck, t, true);
    for (0..200) |_| {
        const still = h.jog.at(.from(wake - look)).speed == 0;
        const r = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expect(deck.platter == .held);
        if (still) try testing.expect(@abs(r.step) * 1_000_000 <= unit * deck_limits.correction_floor_ppm + unit / 1000);
    }
}

test "a slow move past the band, under the still speed, is followed exactly: at rest, the place where the count is, within a count" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 3000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    const start: i64 = @intCast(deck.track.loaded.at.fixed());
    // 0.03 of the record's speed: a count every 9 ms, with no period the tracker believes
    // fast enough to be a speed: the place alone moves
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    for (0..200) |_| {
        t += 9 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 1, null);
    }
    // with no believed period the deck catches up at the correction's floor, 3% of the
    // record's speed: a while
    for (0..1500) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    const want: i64 = D.Platter.framesOfPlace(200 * tracker.one);
    try testing.expect(@abs(heldPlace(deck) - (start + want)) <= D.Platter.count_frames);
    // and the deck on it, within the correction's dead band
    try testing.expect(@abs(@as(i64, @intCast(deck.track.loaded.at.fixed())) - heldPlace(deck)) <= 2 * D.Platter.count_frames);
}

test "a creep slow one way and quick back, a hundred times, leaves the place where it began, within a count" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 3000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    const start: i64 = @intCast(deck.track.loaded.at.fixed());
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    for (0..100) |_| {
        // slow forwards: 30 counts a count every 6 ms
        for (0..30) |_| {
            t += 6 * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, 1, null);
        }
        // quick back: 30 counts in 3 replies
        for (0..3) |_| {
            t += 1 * ms;
            while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
            h.reply(&deck, t, -10, periodFor(2500));
        }
    }
    // with no believed period the deck catches up at the correction's floor, 3% of the
    // record's speed: a while
    for (0..1500) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    // the place where it began, within a count; the deck on its place, within the
    // correction's dead band and its last block's line
    try testing.expect(@abs(heldPlace(deck) - start) <= D.Platter.count_frames);
    try testing.expect(@abs(@as(i64, @intCast(deck.track.loaded.at.fixed())) - heldPlace(deck)) <= 2 * D.Platter.count_frames);
}

test "a deck braking after PLAY is a running motor: a slow untouched turn on it is a nudge, not a hold" {
    var deck = play(told(longTrack(), .{ .brake_ms = 2000 })).deck;
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    for (0..10) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    deck = play(deck).deck;
    _ = h.block_(&deck, wake);
    wake += block_ns;
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expect(deck.track.loaded.motor > 0);
    h.reply(&deck, wake, 1, null);
    try testing.expect(deck.platter == .nudge);
}

test "a hold by motion that no touch confirms ends as a let-go when the platter has been still for the release time, counted" {
    var deck = longTrack();
    var h = handAt(&deck, 0);
    // a motor at rest: an untouched turn is a hold by motion at once
    h.reply(&deck, 1 * ms, 3, null);
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(platter.By.motion, deck.platter.held.by);
    h.noted = null;
    var wake: u64 = 3 * ms;
    var blocks: u32 = 0;
    while (deck.platter == .held) : (blocks += 1) {
        _ = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expect(blocks < 100);
    }
    try testing.expect(deck.platter == .spin or deck.platter == .free);
    try testing.expectEqual(@as(?platter.Noted, .hold_unconfirmed), h.noted);
}

test "a load, PLAY and a pause during a hold: the hold goes on at the new track's first frame; the motor starts and brakes underneath, heard after the let-go" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 4000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    // a load: the hold goes on, its place the new track's first frame
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .load = .{ .of = lane0, .frames = long_frames } } }, 2 * ms).deck;
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(@as(i64, 0), deck.platter.held.anchor_frame);
    // PLAY under the hand: the transport plays and the motor rises, but the deck is the
    // platter's, still
    deck = play(deck).deck;
    try testing.expectEqual(Transport.playing, deck.track.loaded.transport);
    var wake: u64 = 4 * ms;
    for (0..10) |_| {
        const r = h.block_(&deck, wake);
        wake += block_ns;
        try testing.expectEqual(@as(Step, 0), r.step);
    }
    try testing.expectEqual(unit, deck.track.loaded.motor);
    // let go: the deck goes to the motor, which plays
    h.press(&deck, wake, false);
    for (0..60) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(deck.platter == .free);
    try testing.expectEqual(unit, deck.track.loaded.step);
    // held again and paused under the hand: the motor brakes underneath
    h.press(&deck, wake, true);
    deck = play(deck).deck;
    for (0..10) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expectEqual(@as(Step, 0), deck.track.loaded.motor);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
}

test "a hand already on the record when the jog's link answers again holds it at once, anchored where the deck is, nothing repaid; PLAY found down is no press" {
    var deck = play(longTrack()).deck;
    var h = handAt(&deck, 0);
    var wake: u64 = 1 * ms;
    for (0..5) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    h.press(&deck, wake, true);
    try testing.expect(deck.platter == .held);
    // the link stops answering mid-hold: the touch taken as off, a let-go on the running motor
    const edges = h.jog.lost(.from(wake));
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = edges, .ns = wake } }, wake).deck;
    try testing.expect(deck.platter == .spin);
    // back to the motor at the lift ramp, within the test's short track
    for (0..60) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(deck.platter == .free);
    // it answers again, the hand still on (and PLAY found down, a level and no press: the
    // keys' rule, the program's): held at once where the deck is, and the transport as it was
    const at: i64 = @intCast(deck.track.loaded.at.fixed());
    const r: Sample = .{ .down = false, .touch = true, .count = h.raw, .period = null };
    const first = h.jog.feed(r, .from(wake), h.seq);
    try testing.expectEqual(@as(?bool, true), first.touch);
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = first, .ns = wake } }, wake).deck;
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(at, deck.platter.held.anchor_frame);
    try testing.expectEqual(Transport.playing, deck.track.loaded.transport);
}

test "CUE on a playing deck goes back to the cue point and stops there at once: a cut, the next block silent on it" {
    var deck = play(loadedDeck()).deck;
    _ = renderBlocks(&deck, 4);
    const back = cueDown(deck);
    try testing.expectEqual(@as(?Cut, .cue), back.cut);
    deck = back.deck;
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(Position{ .frame = 0 }, deck.track.loaded.at);
    // the block after is still on the cue point: nothing slides from the speed it had
    const r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(Step, 0), r.step);
    try testing.expectEqual(Position{ .frame = 0 }, r.deck.track.loaded.at);
    // CUE let go on a deck not sounding from its cue does nothing
    try testing.expectEqual(@as(?Cut, null), cueUp(r.deck).cut);
}

test "CUE on a stopped deck away from its cue point moves the point there; on it, the deck sounds from it while CUE is held, and goes back when it is let go" {
    var deck = play(loadedDeck()).deck;
    _ = renderBlocks(&deck, 3);
    deck = play(deck).deck;
    const stood = deck.track.loaded.at.frame;
    // away from the cue point: the point moves to where the deck stands, and nothing sounds
    const marked = cueDown(deck);
    try testing.expectEqual(@as(?Cut, null), marked.cut);
    try testing.expectEqual(stood, marked.deck.track.loaded.cue);
    deck = cueUp(marked.deck).deck;
    // on it: it sounds from the cue point at once, at the tempo's speed
    const from = cueDown(deck);
    try testing.expectEqual(@as(?Cut, .cue), from.cut);
    deck = from.deck;
    try testing.expectEqual(stood, firstFrame(&deck));
    try testing.expectEqual(stood + block_frames, firstFrame(&deck));
    // let go: back on the cue point and still
    const back = cueUp(deck);
    try testing.expectEqual(@as(?Cut, .cue), back.cut);
    try testing.expectEqual(Transport.stopped, back.deck.track.loaded.transport);
    try testing.expectEqual(Position{ .frame = stood }, back.deck.track.loaded.at);
}

test "PLAY pressed while the deck sounds from its cue point: it plays on when CUE is let go; an empty deck takes no CUE" {
    var deck = cueDown(loadedDeck()).deck;
    try testing.expectEqual(Preview{ .how = .held }, previewOf(deck));
    deck = play(deck).deck;
    try testing.expectEqual(Preview{ .how = .play_on }, previewOf(deck));
    _ = renderBlocks(&deck, 2);
    const on = cueUp(deck);
    try testing.expectEqual(@as(?Cut, null), on.cut);
    try testing.expectEqual(Transport.playing, on.deck.track.loaded.transport);
    deck = on.deck;
    try testing.expectEqual(@as(u32, 2 * block_frames), firstFrame(&deck));
    // nothing on an empty deck
    const empty: D.Deck = .{};
    try testing.expectEqual(@as(?Cut, null), cueDown(empty).cut);
    try testing.expectEqual(@as(?Cut, null), cueUp(empty).cut);
}

/// CUE pressed and let go through the hand's tracker, at `ns`.
fn cueAt(h: *Hand, deck: *D.Deck, ns: u64, down: bool) ?Cut {
    const pressed: command.Pressed = if (down) .{ .cue = true } else .{ .cue_up = true };
    const n = nextOf(deck.*, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .pressed = pressed, .ns = ns } }, ns);
    deck.* = n.deck;
    return n.cut;
}

test "CUE during a spin on a playing deck: the deck stays on its cue point while the platter coasts on" {
    var deck = play(told(longTrack(), .{ .lift_ms = 400 })).deck;
    deck.track.loaded.at = .{ .frame = 12_000 };
    const cue = deck.track.loaded.cue;
    var h = handAt(&deck, 0);
    var wake: u64 = 3 * ms;
    _ = h.block_(&deck, wake);
    wake += block_ns;
    h.press(&deck, wake, true);
    // the hand spins the record backwards at 3 and lets go: the platter turns on, a reply a
    // millisecond, past the release time
    var t = wake;
    for (0..60) |n| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        // the touch comes off on a reply that still moves, as on the unit
        if (n == 20) h.touch = false;
        h.reply(&deck, t, -11, 96);
    }
    try testing.expectEqual(std.meta.Tag(platter.State).spin, std.meta.activeTag(deck.platter));
    try testing.expectEqual(@as(?Cut, .cue), cueAt(&h, &deck, t, true));
    _ = cueAt(&h, &deck, t, false);
    // the platter turning on from the spin, then slowing, then at rest
    for (0..40) |n| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, if (n < 20) -11 else -3, if (n < 20) 96 else 350);
        try testing.expectEqual(Position{ .frame = cue }, deck.track.loaded.at);
    }
    for (0..40) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expectEqual(platter.State{ .free = .{} }, deck.platter);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(Position{ .frame = cue }, deck.track.loaded.at);
}

test "a cue marked under a resting hand: the record stays on the mark, so the next CUE sounds from it" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 5000 };
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    // the hand finds the beat a few counts on, and rests there
    for (0..5) |_| {
        t += 3 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 7, periodFor(400));
    }
    for (0..20) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(@as(?Cut, null), cueAt(&h, &deck, wake, true));
    const cue = deck.track.loaded.cue;
    try testing.expect(cue > 5000);
    _ = cueAt(&h, &deck, wake, false);
    for (0..20) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expectEqual(Position{ .frame = cue }, deck.track.loaded.at);
    // the hand off the record, the platter still: CUE sounds from the mark
    h.press(&deck, wake, false);
    for (0..40) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expectEqual(Position{ .frame = cue }, deck.track.loaded.at);
    try testing.expectEqual(@as(?Cut, .cue), cueAt(&h, &deck, wake, true));
    try testing.expectEqual(Transport.playing, deck.track.loaded.transport);
}

test "a load sets the cue point to the track's first frame and lets go of any loop" {
    var deck = play(loadedDeck()).deck;
    _ = renderBlocks(&deck, 3);
    deck = command_(deck, .loop_in).deck;
    deck = play(deck).deck;
    deck = cueDown(deck).deck;
    deck = command_(deck, .{ .load = .{ .of = lane0, .frames = track_frames } }).deck;
    try testing.expectEqual(@as(u32, 0), deck.track.loaded.cue);
    try testing.expectEqual(Loop.none, deck.track.loaded.loop);
}

test "IN, then OUT past it: the deck loops at once; RELOOP leaves the loop and plays on, and again goes back to its start and loops" {
    var deck = play(loadedDeck()).deck;
    _ = renderBlocks(&deck, 2);
    // IN at frame 256, two blocks in
    deck = command_(deck, .loop_in).deck;
    try testing.expectEqual(Loop{ .started = 2 * block_frames }, deck.track.loaded.loop);
    _ = renderBlocks(&deck, 3);
    // OUT at frame 640: the loop is 256 up to 640, and the deck goes on from its start
    const out = command_(deck, .loop_out);
    try testing.expectEqual(@as(?Refused, null), out.refused);
    deck = out.deck;
    try testing.expectEqual(Loop{ .looping = .{ .in = 2 * block_frames, .out = 5 * block_frames } }, deck.track.loaded.loop);
    try testing.expectEqual(@as(u32, 2 * block_frames), firstFrame(&deck));
    // round and round: three blocks of 128 later it is at the start again
    _ = renderBlocks(&deck, 2);
    try testing.expectEqual(@as(u32, 2 * block_frames), firstFrame(&deck));
    // RELOOP/EXIT inside the loop: out of it, playing on past its end
    _ = renderBlocks(&deck, 1);
    const exit = command_(deck, .reloop);
    try testing.expectEqual(@as(?Cut, null), exit.cut);
    deck = exit.deck;
    try testing.expectEqual(Loop{ .set = .{ .in = 2 * block_frames, .out = 5 * block_frames } }, deck.track.loaded.loop);
    try testing.expectEqual(@as(u32, 4 * block_frames), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 5 * block_frames), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 6 * block_frames), firstFrame(&deck));
    // RELOOP again: back to the start, a cut, and looping
    const again = command_(deck, .reloop);
    try testing.expectEqual(@as(?Cut, .reloop), again.cut);
    deck = again.deck;
    try testing.expectEqual(@as(u32, 2 * block_frames), firstFrame(&deck));
}

/// A deck looping 256 up to 640 of its track, playing, its jog's hand on the link and off
/// the record.
fn looping(deck: *D.Deck) Hand {
    deck.* = play(loadedDeck()).deck;
    _ = renderBlocks(deck, 2);
    deck.* = command_(command_(deck.*, .loop_in).deck, .loop_in_up).deck;
    _ = renderBlocks(deck, 3);
    deck.* = command_(command_(deck.*, .loop_out).deck, .loop_out_up).deck;
    return handAt(deck, 0);
}

/// LOOP IN down on `deck` since the clock's start, and the wake that finds it held its time.
fn inHeld(deck: D.Deck, marks: *const Marks) D.Next {
    var down = deck;
    down.holds.begin(.loop_in, .timed(0));
    return nextOf(down, marks, &idle, deck_limits, .wake, description.loop_hold_ms * ms);
}

fn loopOf(deck: D.Deck) sinc.Loop {
    return deck.track.loaded.loop.looping;
}

test "LOOP OUT held on a looping deck: the jog moves the loop's end, 12.25 frames a count, to the nearest whole frame; the platter has nothing of it; let go, the jog is the platter's again" {
    var deck: D.Deck = undefined;
    var h = looping(&deck);
    deck = told(deck, .loop_out);
    try testing.expectEqual(Adjusting{ .end = .out }, deck.track.loaded.adjusting.?);
    // eight counts on: 98 frames later
    h.reply(&deck, 1 * ms, 8, periodFor(500));
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 738 }, loopOf(deck));
    // a count back: 725.75, so 726; another: 713.5, so 714
    h.reply(&deck, 2 * ms, -1, periodFor(500));
    try testing.expectEqual(@as(u32, 726), loopOf(deck).out);
    h.reply(&deck, 3 * ms, -1, periodFor(500));
    try testing.expectEqual(@as(u32, 714), loopOf(deck).out);
    // a touch and the turns took nothing of the platter: it is free, and the deck goes on
    // from where it was, inside the longer loop
    h.press(&deck, 4 * ms, true);
    try testing.expect(deck.platter == .free);
    try testing.expectEqual(@as(u32, 640), firstFrame(&deck));
    // OUT let go with the hand on the record: the hand holds it where the deck is
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .loop_out_up }, 5 * ms).deck;
    try testing.expectEqual(@as(?Adjusting, null), deck.track.loaded.adjusting);
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 714 }, loopOf(deck));
}

test "LOOP IN held on a looping deck moves the start; IN and OUT pressed on a looping deck keep the loop and are not refused" {
    var deck: D.Deck = undefined;
    var h = looping(&deck);
    const in = command_(deck, .loop_in);
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 640 }, loopOf(in.deck));
    const out = command_(deck, .loop_out);
    try testing.expectEqual(@as(?Refused, null), out.refused);
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 640 }, loopOf(out.deck));
    deck = told(deck, .loop_in);
    h.reply(&deck, 1 * ms, -4, periodFor(500));
    try testing.expectEqual(sinc.Loop{ .in = 207, .out = 640 }, loopOf(deck));
    // let go, no hand on the record: free, the platter's turning on ignored until it is still
    deck = told(deck, .loop_in_up);
    try testing.expectEqual(platter.State{ .free = .{ .coasting = true } }, deck.platter);
}

test "a loop's end moved stops at the track's ends and a frame from the other end; an end moved back past the deck sends it to the loop's start, a cut" {
    var deck: D.Deck = undefined;
    var h = looping(&deck);
    deck = told(deck, .loop_in);
    // the start turned past the end: a frame before it
    h.reply(&deck, 1 * ms, 100, periodFor(500));
    try testing.expectEqual(sinc.Loop{ .in = 639, .out = 640 }, loopOf(deck));
    // and back at once: the turn past the end is not owed
    h.reply(&deck, 2 * ms, -1, periodFor(500));
    try testing.expectEqual(@as(u32, 627), loopOf(deck).in);
    // to the track's first frame and no further
    h.reply(&deck, 3 * ms, -200, periodFor(500));
    try testing.expectEqual(@as(u32, 0), loopOf(deck).in);
    // the end turned back to before where the deck is: the deck goes to the start
    deck = told(told(deck, .loop_in_up), .loop_out);
    _ = renderBlocks(&deck, 3);
    const at = deck.track.loaded.at.frame;
    try testing.expect(at > 2 * block_frames);
    var cut: ?Cut = null;
    var ns: u64 = 4 * ms;
    while (loopOf(deck).out > at) : (ns += 1 * ms) {
        const n = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = .{ .moved = -4 }, .ns = ns } }, ns);
        deck = n.deck;
        cut = n.cut orelse cut;
    }
    try testing.expectEqual(@as(?Cut, .reloop), cut);
    try testing.expectEqual(Position{ .frame = 0 }, deck.track.loaded.at);
    // to the track's end and no further
    h.reply(&deck, ns, 1000, periodFor(500));
    try testing.expectEqual(@as(u32, track_frames), loopOf(deck).out);
}

test "RELOOP/EXIT while an end is held: the deck leaves its loop, and the jog is the platter's again" {
    var deck: D.Deck = undefined;
    _ = looping(&deck);
    deck = told(deck, .loop_out);
    deck = command_(deck, .reloop).deck;
    try testing.expectEqual(@as(?Adjusting, null), deck.track.loaded.adjusting);
    try testing.expect(deck.track.loaded.loop == .set);
    // a load lets go of the loop, and of an adjustment with it
    deck = command_(deck, .reloop).deck;
    try testing.expect(deck.track.loaded.adjusting != null);
    deck = command_(deck, .{ .load = .{ .of = lane0, .frames = track_frames } }).deck;
    try testing.expectEqual(@as(?Adjusting, null), deck.track.loaded.adjusting);
}

test "OUT with no start, or at or before the start, and RELOOP with no loop set, are refused and change nothing" {
    var deck = play(loadedDeck()).deck;
    _ = renderBlocks(&deck, 2);
    try testing.expectEqual(@as(?Refused, .nothing_there), command_(deck, .loop_out).refused);
    try testing.expectEqual(@as(?Refused, .nothing_there), command_(deck, .reloop).refused);
    // IN here, then OUT at the same place: refused
    deck = command_(deck, .loop_in).deck;
    try testing.expectEqual(@as(?Refused, .too_short), command_(deck, .loop_out).refused);
    // a started loop is no loop to RELOOP into
    try testing.expectEqual(@as(?Refused, .nothing_there), command_(deck, .reloop).refused);
    // an empty deck refuses OUT and RELOOP
    try testing.expectEqual(@as(?Refused, .no_track), command_(.{}, .loop_out).refused);
    try testing.expectEqual(@as(?Refused, .no_track), command_(.{}, .reloop).refused);
}

test "SHIFT and IN while looping goes back to the loop's start; IN alone keeps the loop, for its start to be moved while IN is held; out of the loop, IN sets a new start" {
    var deck = play(loadedDeck()).deck;
    _ = renderBlocks(&deck, 2);
    deck = command_(deck, .loop_in).deck;
    _ = renderBlocks(&deck, 3);
    deck = command_(deck, .loop_out).deck;
    _ = renderBlocks(&deck, 1);
    var shifted = told(deck, .{ .shift = true });
    const back = command_(shifted, .loop_in);
    try testing.expectEqual(@as(?Cut, .reloop), back.cut);
    shifted = back.deck;
    try testing.expectEqual(@as(u32, 2 * block_frames), firstFrame(&shifted));
    try testing.expect(shifted.track.loaded.loop == .looping);
    // without SHIFT: the loop kept
    try testing.expect(command_(deck, .loop_in).deck.track.loaded.loop == .looping);
    // out of the loop: a new start where the deck is, the loop let go
    const exited = command_(deck, .reloop).deck;
    const anew = command_(exited, .loop_in).deck;
    try testing.expectEqual(Loop{ .started = 3 * block_frames }, anew.track.loaded.loop);
}

/// Marks with these hot cues: each its number and its frame.
fn marksWith(hot: []const struct { u8, u32 }) Marks {
    var marks: Marks = .{};
    for (hot) |h| marks.points.set(.{ .hot_cue = h[0] }, h[1], long_frames) catch unreachable;
    return marks;
}

/// A hot cue's pad pressed, and let go, as the program sends them.
fn padDown(deck: D.Deck, marks: *const Marks, n: u8, shift: bool) D.Next {
    return padIn(told(deck, .{ .shift = shift }), marks, .hot_cue, n);
}
fn padUp(deck: D.Deck, marks: *const Marks, n: u8) D.Next {
    return nextOf(deck, marks, &idle, deck_limits, .{ .command = .{ .pad_up = n } }, 0);
}

test "a hot cue not set is set where the deck is, the deck going on as it was; with SHIFT one set is cleared; each is made in the deck's marks" {
    var marks: TrackMarks = .{};
    var deck = play(longTrack()).deck;
    _ = renderBlocks(&deck, 3);
    const at = deck.track.loaded.at.frame;
    try testing.expect(at != 0);

    const set = D.next(deck, &marks, &idle, deck_limits, .{ .command = .{ .pad = 2 } }, 0);
    try testing.expectEqual(deck, set.deck);
    try testing.expectEqual(@as(?Cut, null), set.cut);
    try testing.expectEqual(@as(?Refused, null), set.refused);
    try testing.expectEqual(@as(?u64, at), marks.marks.points.hotCue(2));

    const shifted = told(deck, .{ .shift = true });
    const cleared = D.next(shifted, &marks, &idle, deck_limits, .{ .command = .{ .pad = 2 } }, 0);
    try testing.expectEqual(shifted, cleared.deck);
    try testing.expectEqual(@as(?u64, null), marks.marks.points.hotCue(2));
}

test "a pad refused, and nothing changed: with SHIFT a point not set, an empty deck, a scrub" {
    const marks = marksWith(&.{.{ 0, 1000 }});
    const deck = longTrack();
    for ([_]D.Next{
        padDown(deck, &marks, 1, true),
        padDown(.{}, &marks, 0, false),
    }, [_]Refused{ .nothing_there, .no_track }) |refused, why| {
        try testing.expectEqual(@as(?Refused, why), refused.refused);
        try testing.expectEqual(@as(?Cut, null), refused.cut);
    }
    var scrubbing = deck;
    scrubbing.platter = .{ .scrub = undefined };
    const scrubbed = padDown(scrubbing, &marks, 0, false);
    try testing.expectEqual(@as(?Refused, .moved), scrubbed.refused);
    try testing.expectEqual(Position{ .frame = 0 }, scrubbed.deck.track.loaded.at);
    // a pad let go that holds nothing, and one there is none of, change nothing
    try testing.expectEqual(deck, padUp(deck, &marks, 0).deck);
    try testing.expectEqual(deck, padUp(deck, &marks, 200).deck);
}

test "a hot cue played on a playing deck: the next block begins on its point, a cut, and the deck plays on; the cue point went with it, so CUE returns there" {
    const marks = marksWith(&.{.{ 1, 5000 }});
    var deck = play(longTrack()).deck;
    _ = renderBlocks(&deck, 3);
    const jumped = padDown(deck, &marks, 1, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), jumped.cut);
    deck = jumped.deck;
    try testing.expectEqual(Transport.playing, deck.track.loaded.transport);
    try testing.expectEqual(Preview.none, previewOf(deck));
    try testing.expectEqual(@as(u32, 5000), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 5000 + block_frames), firstFrame(&deck));
    // the pad let go changes nothing of a deck that plays
    try testing.expectEqual(deck, padUp(deck, &marks, 1).deck);
    const back = cueDown(deck);
    try testing.expectEqual(@as(?Cut, .cue), back.cut);
    try testing.expectEqual(Position{ .frame = 5000 }, back.deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, back.deck.track.loaded.transport);
}

test "a hot cue on a stopped deck sounds from its point while its pad is held, and goes back to the point and stops when it is let go, a cut each way; PLAY pressed meanwhile, it plays on" {
    const marks = marksWith(&.{.{ 0, 3000 }});
    var deck = longTrack();
    const down = padDown(deck, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), down.cut);
    deck = down.deck;
    try testing.expectEqual(Preview{ .how = .held, .by = .hotCue(0) }, previewOf(deck));
    try testing.expectEqual(@as(u32, 3000), firstFrame(&deck));
    // at the tempo's step from its first block: no start time
    try testing.expectEqual(D.stepOf(0), deck.track.loaded.step);
    _ = renderBlocks(&deck, 4);
    const up = padUp(deck, &marks, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), up.cut);
    deck = up.deck;
    try testing.expectEqual(Position{ .frame = 3000 }, deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(Preview.none, previewOf(deck));
    try testing.expectEqual(@as(Step, 0), renderBlocks(&deck, 1).step);

    // PLAY while the pad holds it: no cut, and at the let-go it plays on
    deck = padDown(deck, &marks, 0, false).deck;
    _ = renderBlocks(&deck, 2);
    const played = play(deck);
    try testing.expectEqual(@as(?Cut, null), played.cut);
    deck = played.deck;
    try testing.expectEqual(Preview{ .how = .play_on, .by = .hotCue(0) }, previewOf(deck));
    const on = padUp(deck, &marks, 0);
    try testing.expectEqual(@as(?Cut, null), on.cut);
    deck = on.deck;
    try testing.expectEqual(Transport.playing, deck.track.loaded.transport);
    try testing.expectEqual(Preview.none, previewOf(deck));
    try testing.expectEqual(@as(u32, 3000 + 2 * block_frames), firstFrame(&deck));
}

test "one press sounds a stopped deck at a time: a pad pressed while CUE or another pad holds it takes the deck to its point and the hold with it, and only its let-go stops the deck" {
    const marks = marksWith(&.{ .{ 0, 3000 }, .{ 1, 7000 } });
    var deck = longTrack();
    // CUE on the cue point sounds the deck
    deck = cueDown(deck).deck;
    try testing.expectEqual(Preview{ .how = .held }, previewOf(deck));
    // a pad takes it
    const taken = padDown(deck, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), taken.cut);
    deck = taken.deck;
    try testing.expectEqual(Preview{ .how = .held, .by = .hotCue(0) }, previewOf(deck));
    try testing.expectEqual(@as(u32, 3000), firstFrame(&deck));
    // CUE let go is not the hold's
    const cue_up = cueUp(deck);
    try testing.expectEqual(@as(?Cut, null), cue_up.cut);
    try testing.expectEqual(deck, cue_up.deck);
    // the second pad takes it from the first, and from one whose PLAY was pressed: the
    // deck plays on at that pad's let-go still
    const played_on = padDown(play(deck).deck, &marks, 1, false).deck;
    try testing.expectEqual(Preview{ .how = .play_on, .by = .hotCue(1) }, previewOf(played_on));
    deck = padDown(deck, &marks, 1, false).deck;
    try testing.expectEqual(Preview{ .how = .held, .by = .hotCue(1) }, previewOf(deck));
    try testing.expectEqual(@as(u32, 7000), firstFrame(&deck));
    try testing.expectEqual(deck, padUp(deck, &marks, 0).deck);
    const up = padUp(deck, &marks, 1);
    try testing.expectEqual(@as(?Cut, .hot_cue), up.cut);
    try testing.expectEqual(Position{ .frame = 7000 }, up.deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, up.deck.track.loaded.transport);
}

test "a hot cue played to a place outside the loop that plays leaves the loop, still set; to a place inside, the deck loops on" {
    const marks = marksWith(&.{ .{ 0, 100 }, .{ 1, 9000 } });
    var deck = play(longTrack()).deck;
    deck = command_(deck, .loop_in).deck;
    _ = renderBlocks(&deck, 3);
    deck = command_(deck, .loop_out).deck;
    const loop = deck.track.loaded.loop.looping;
    try testing.expect(loop.in == 0 and loop.out > 100);
    deck = padDown(deck, &marks, 0, false).deck;
    try testing.expectEqual(Loop{ .looping = loop }, deck.track.loaded.loop);
    try testing.expectEqual(@as(u32, 100), firstFrame(&deck));
    deck = padDown(deck, &marks, 1, false).deck;
    try testing.expectEqual(Loop{ .set = loop }, deck.track.loaded.loop);
    try testing.expectEqual(@as(u32, 9000), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 9000 + block_frames), firstFrame(&deck));
}

test "a hot cue under a hand: the deck is on its point and the hold goes on anchored there where the platter is, no sound of its own; a nudge goes on from there; a point past a shorter track's end is its last frame" {
    const marks = marksWith(&.{ .{ 0, 3000 }, .{ 1, long_frames - 1 } });
    const turned: D.Tracker = .{ .count = 40 };
    var deck = longTrack();
    deck.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 0, .follow = 0, .rest = 0, .by = .touch } };
    const held = nextOf(deck, &marks, &turned, deck_limits, .{ .command = .{ .pad = 0 } }, 0);
    try testing.expectEqual(@as(?Cut, null), held.cut);
    try testing.expectEqual(Position{ .frame = 3000 }, held.deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, held.deck.track.loaded.transport);
    try testing.expectEqual(Preview.none, previewOf(held.deck));
    try testing.expectEqual(@as(u32, 3000), held.deck.track.loaded.cue);
    try testing.expectEqual(@as(i64, 3000) << 32, held.deck.platter.held.anchor_frame);
    try testing.expectEqual(40 * tracker.one, held.deck.platter.held.anchor_count);

    // a playing deck's nudge keeps nothing of the place the deck left
    var nudged = play(longTrack()).deck;
    nudged.platter = .{ .nudge = .{ .way = 1 } };
    const jumped = padDown(nudged, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), jumped.cut);
    try testing.expectEqual(nudged.platter, jumped.deck.platter);

    // the marks of a longer track than the deck holds: the point is held to the track
    const short = loadedDeck();
    const far = padDown(short, &marks, 1, false);
    try testing.expectEqual(Position{ .frame = track_frames - 1 }, far.deck.track.loaded.at);
}

/// A track's marks with a grid of one tempo: a beat `beat_frames` frames long, the first on
/// the track's first frame.
fn marksAt(beat_frames: u32) Marks {
    return .{ .grid = .{ .grid = grid.Anchors.of(&.{0}, &.{0}, @as(u64, beat_frames) << 32) catch unreachable } };
}

/// A command sent a deck whose track has `marks`.
fn commandWith(deck: D.Deck, marks: *const Marks, sent: D.Command) D.Next {
    return nextOf(deck, marks, &idle, deck_limits, .{ .command = sent }, 0);
}

test "no beat's length before the file's marks are read is a grid to come, and after them none" {
    const deck = playingAt384();
    var marks: TrackMarks = .{};
    try testing.expectEqual(@as(?Refused, .grid_to_come), D.next(deck, &marks, &idle, deck_limits, .{ .command = .four_beat }, 0).refused);
    _ = D.next(deck, &marks, &idle, deck_limits, .{ .marks = &no_marks }, 0);
    try testing.expectEqual(@as(?Refused, .no_grid), D.next(deck, &marks, &idle, deck_limits, .{ .command = .four_beat }, 0).refused);
    // the file gone before its marks were read: none will come
    marks = .{};
    const gone = D.next(deck, &marks, &idle, deck_limits, .{ .remains = &thereOf(&.{.{ .in = 0, .out = 9000 }}) }, 0).deck;
    try testing.expectEqual(@as(?Refused, .no_grid), D.next(gone, &marks, &idle, deck_limits, .{ .command = .four_beat }, 0).refused);
}

/// A playing deck three blocks into the long track: at frame 384.
fn playingAt384() D.Deck {
    var deck = play(longTrack()).deck;
    _ = renderBlocks(&deck, 3);
    return deck;
}

test "a loop of beats is from where the deck is, that many of the grid's beats long, and the deck loops at once; asked again at its length the deck leaves it, the loop still set; of another length it is a new loop from where the deck is" {
    // a beat of 256 frames: two blocks
    const marks = marksAt(256);
    var deck = playingAt384();
    const four = beatLoopPad(deck, &marks, 2);
    try testing.expectEqual(@as(?Refused, null), four.refused);
    try testing.expectEqual(@as(?Cut, null), four.cut);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 1024 } }, four.deck.track.loaded.loop);
    // the deck goes on as it was, and round: eight blocks on it is at the loop's start
    try testing.expectEqual(deck.track.loaded.at, four.deck.track.loaded.at);
    deck = four.deck;
    _ = renderBlocks(&deck, 8);
    try testing.expectEqual(@as(u32, 384), firstFrame(&deck));

    // a quarter of a beat, from where the deck is now: a new loop
    const quarter = beatLoopPad(deck, &marks, -2);
    try testing.expectEqual(Loop{ .looping = .{ .in = 512, .out = 512 + 64 } }, quarter.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, null), quarter.cut);

    // four beats asked of the deck that loops four: out of the loop, which stays set
    const left = beatLoopPad(deck, &marks, 2);
    try testing.expectEqual(Loop{ .set = .{ .in = 384, .out = 384 + 1024 } }, left.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, null), left.cut);
    try testing.expectEqual(@as(?Refused, null), left.refused);
    // and asked again of the deck that left it: a loop of four beats from where the deck is
    const again = beatLoopPad(left.deck, &marks, 2);
    try testing.expectEqual(Loop{ .looping = .{ .in = 512, .out = 512 + 1024 } }, again.deck.track.loaded.loop);
}

test "a loop of beats refused, and nothing changed: an empty deck, no grid, an end past the track's; with a tempo alone it is the tempo's beats from where the deck is" {
    const marks = marksAt(256);
    const deck = playingAt384();
    var late = deck;
    late.track.loaded.at = .{ .frame = long_frames - 1000 };
    for ([_]struct { D.Deck, *const Marks, i8, Refused }{
        .{ .{}, &marks, 2, .no_track },
        .{ deck, &no_marks, 2, .no_grid },
        // 32 beats are 8,192 frames: from 1,000 frames short of the track's end, past it
        .{ late, &marks, 5, .out_of_track },
    }) |case| {
        const refused = beatLoopPad(case[0], case[1], case[2]);
        try testing.expectEqual(@as(?Refused, case[3]), refused.refused);
        var as_it_was = case[0];
        as_it_was.pads = .beat_loop;
        try testing.expectEqual(as_it_was, refused.deck);
    }
    // 32 beats end inside the track
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 8192 } }, beatLoopPad(deck, &marks, 5).deck.track.loaded.loop);

    const tempo_only: Marks = .{ .grid = .{ .tempo = 256 << 32 } };
    const looped = beatLoopPad(deck, &tempo_only, 2);
    try testing.expectEqual(@as(?Refused, null), looped.refused);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 1024 } }, looped.deck.track.loaded.loop);
    // and that loop is known for four beats: asked again, the deck leaves it
    try testing.expectEqual(Loop{ .set = .{ .in = 384, .out = 384 + 1024 } }, beatLoopPad(looped.deck, &tempo_only, 2).deck.track.loaded.loop);
}

test "4 BEAT is a loop of four beats, with SHIFT or without; on a looping deck it doubles the loop, and with SHIFT halves it; a deck left past the halved loop's end is where it would have been in it, a cut" {
    const marks = marksAt(256);
    var deck = playingAt384();
    const shifted = commandWith(told(deck, .{ .shift = true }), &marks, .four_beat);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 1024 } }, shifted.deck.track.loaded.loop);
    const four = commandWith(told(deck, .{ .shift = false }), &marks, .four_beat);
    try testing.expectEqual(shifted.deck.track, four.deck.track);
    try testing.expectEqual(@as(?Refused, .no_grid), commandWith(told(deck, .{ .shift = false }), &no_marks, .four_beat).refused);
    try testing.expectEqual(@as(?Refused, .no_track), commandWith(told(.{}, .{ .shift = false }), &marks, .four_beat).refused);

    const doubled = commandWith(told(four.deck, .{ .shift = false }), &marks, .four_beat);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 2048 } }, doubled.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, null), doubled.cut);
    const halved = commandWith(told(doubled.deck, .{ .shift = true }), &marks, .four_beat);
    try testing.expectEqual(four.deck.track, halved.deck.track);

    // six blocks into the loop of four beats, three beats past its start: halved to two beats
    // under the deck, which is then one beat past the start, on the beat still
    deck = four.deck;
    _ = renderBlocks(&deck, 6);
    try testing.expectEqual(Position{ .frame = 384 + 768 }, deck.track.loaded.at);
    const under = commandWith(told(deck, .{ .shift = true }), &marks, .four_beat);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 512 } }, under.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, .reloop), under.cut);
    deck = under.deck;
    try testing.expectEqual(@as(u32, 384 + 256), firstFrame(&deck));
}

test "IN held: a loop of four beats from the start IN set, the deck looping on; a deck already past its end is where it would have been in it, a cut; IN still down, its start is the jog's to move; on a looping deck nothing; refused with no start set" {
    const marks = marksAt(256);
    var deck = commandWith(playingAt384(), &marks, .loop_in).deck;
    try testing.expectEqual(Loop{ .started = 384 }, deck.track.loaded.loop);
    _ = renderBlocks(&deck, 2);
    const held = inHeld(deck, &marks);
    try testing.expectEqual(@as(?Refused, null), held.refused);
    try testing.expectEqual(@as(?Cut, null), held.cut);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 1024 } }, held.deck.track.loaded.loop);
    try testing.expectEqual(deck.track.loaded.at, held.deck.track.loaded.at);

    // ten blocks after IN the deck is a beat past the loop's end: one beat into it
    _ = renderBlocks(&deck, 8);
    const late = inHeld(deck, &marks);
    try testing.expectEqual(@as(?Cut, .reloop), late.cut);
    try testing.expectEqual(Position{ .frame = 384 + 256 }, late.deck.track.loaded.at);

    // IN is down still: the loop made, the jog moves its start (IN ADJUST)
    try testing.expectEqual(@as(?Adjusting, .{ .end = .in }), held.deck.track.loaded.adjusting);
    // and let go before its time, nothing is made of it
    const let_go = commandWith(commandWith(deck, &marks, .loop_in).deck, &marks, .loop_in_up).deck;
    try testing.expectEqual(let_go, nextOf(let_go, &marks, &idle, deck_limits, .wake, 700 * ms).deck);
    try testing.expect(!let_go.holds.waiting());

    // a looping deck's IN held is the adjustment's alone
    const looping_ = inHeld(held.deck, &marks);
    try testing.expectEqual(held.deck, looping_.deck);
    try testing.expectEqual(@as(?Refused, null), looping_.refused);

    for ([_]D.Deck{ .{}, playingAt384(), commandWith(held.deck, &marks, .reloop).deck }, [_]Refused{ .no_track, .nothing_there, .nothing_there }) |no_start, why| {
        const refused = inHeld(no_start, &marks);
        try testing.expectEqual(@as(?Refused, why), refused.refused);
        try testing.expectEqual(no_start.track, refused.deck.track);
    }
    // a start with no beat's length for four of them: refused, the start kept
    try testing.expectEqual(@as(?Refused, .no_grid), inHeld(deck, &no_marks).refused);
}

test "a manual loop is halved and doubled by its frames, with no grid: its end moved and its start kept; halved to one frame and no further; doubled past the track's end, refused" {
    var deck: D.Deck = undefined;
    _ = looping(&deck);
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 640 }, loopOf(deck));
    // a block round the loop the deck is 128 frames into it, inside the loop halved: no cut
    _ = renderBlocks(&deck, 1);
    var halved = halve(deck, &no_marks);
    try testing.expectEqual(@as(?Cut, null), halved.cut);
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 256 + 192 }, loopOf(halved.deck));
    const doubled = double(halved.deck, &no_marks);
    try testing.expectEqual(deck, doubled.deck);
    // 384, 192, 96, 48, 24, 12, 6, 3, 1 frames, and no shorter
    for ([_]u32{ 192, 96, 48, 24, 12, 6, 3, 1 }) |length| {
        halved = halve(deck, &no_marks);
        try testing.expectEqual(@as(?Refused, null), halved.refused);
        deck = halved.deck;
        try testing.expectEqual(sinc.Loop{ .in = 256, .out = 256 + length }, loopOf(deck));
    }
    const least = halve(deck, &no_marks);
    try testing.expectEqual(@as(?Refused, .too_short), least.refused);
    try testing.expectEqual(deck, least.deck);

    _ = looping(&deck);
    // 384 frames doubled: 768, 1,536, 3,072, and 6,144 would end past the track's 4,096
    for (0..3) |_| deck = double(deck, &no_marks).deck;
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 256 + 3072 }, loopOf(deck));
    const past = double(deck, &no_marks);
    try testing.expectEqual(@as(?Refused, .out_of_track), past.refused);
    try testing.expectEqual(deck, past.deck);
}

test "a loop of beats halved and doubled is the grid's loop of half and twice the beats from its start: a quarter of a beat to 32 beats and back exactly, on a tempo no beat of which is a whole frame; made of two beats' frames by IN and OUT it is one too" {
    // 128 beats a minute at 44,100: 20,671.875 frames a beat, the first at frame 1,234
    var marks: Marks = .{ .grid = .{ .grid = grid.Anchors.of(&.{1_234}, &.{0}, units.beatFramesFromMicroBpm(44_100, 128_000_000)) catch unreachable } };
    const frames = 4_000_000;
    var deck = play(command_(.{}, .{ .load = .{ .of = lane0, .frames = frames } }).deck).deck;
    _ = renderBlocks(&deck, 3);
    deck = beatLoopPad(deck, &marks, -2).deck;
    var exp: i8 = -2;
    while (exp < 5) : (exp += 1) {
        try testing.expectEqual(try marks.grid.loopOf(384, grid.beatsOf(exp).?, frames), points.Loop{ .in = loopOf(deck).in, .out = loopOf(deck).out });
        deck = double(deck, &marks).deck;
    }
    // doubled seven times by its frames it would be 128 quarters of 5,168 frames, 4 frames
    // past the grid's 32 beats
    try testing.expectEqual(@as(u32, 384 + 661_500), loopOf(deck).out);
    while (exp > grid.loop_min_exp) : (exp -= 1) {
        try testing.expectEqual(try marks.grid.loopOf(384, grid.beatsOf(exp).?, frames), points.Loop{ .in = loopOf(deck).in, .out = loopOf(deck).out });
        deck = halve(deck, &marks).deck;
    }
    // the shortest the grid gives, a 64th of a beat, 323 frames: halved from there by its frames
    try testing.expectEqual(@as(u32, 384 + 323), loopOf(deck).out);
    try testing.expectEqual(@as(u32, 384 + 161), loopOf(halve(deck, &marks).deck).out);

    // IN on beat 2's frame and OUT on beat 6's: four beats, halved to the grid's two
    const a = &marks.grid.grid;
    var manual = command_(.{}, .{ .load = .{ .of = lane0, .frames = frames } }).deck;
    manual.track.loaded.at = .{ .frame = @intCast(a.frameAt(2 * units.beat).?) };
    manual = commandWith(manual, &marks, .loop_in).deck;
    manual.track.loaded.at = .{ .frame = @intCast(a.frameAt(6 * units.beat).?) };
    manual = commandWith(manual, &marks, .loop_out).deck;
    manual = halve(manual, &marks).deck;
    try testing.expectEqual(@as(u32, @intCast(a.frameAt(4 * units.beat).?)), loopOf(manual).out);
    // asked for two beats, the deck that loops them leaves the loop
    try testing.expect(beatLoopPad(manual, &marks, 1).deck.track.loaded.loop == .set);
}

test "a loop halved under a hand: the hold goes on anchored where the deck was put, where the platter is; a nudge goes on" {
    const marks = marksAt(256);
    const turned: D.Tracker = .{ .count = 40 };
    var deck = beatLoopPad(playingAt384(), &marks, 2).deck;
    _ = renderBlocks(&deck, 6);
    deck.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 0, .follow = 0, .rest = null, .by = .touch } };
    deck.shift = true;
    const held = nextOf(deck, &marks, &turned, deck_limits, .{ .command = .four_beat }, 0);
    try testing.expectEqual(@as(?Cut, .reloop), held.cut);
    try testing.expectEqual(Position{ .frame = 384 + 256 }, held.deck.track.loaded.at);
    try testing.expectEqual(@as(i64, 384 + 256) << 32, held.deck.platter.held.anchor_frame);
    try testing.expectEqual(40 * tracker.one, held.deck.platter.held.anchor_count);

    deck.platter = .{ .nudge = .{ .way = 1 } };
    try testing.expectEqual(deck.platter, halve(deck, &marks).deck.platter);
}

test "a hand turning the record of a looping deck goes round the loop with it: left at rest the deck is inside the loop, where the counts put it round the loop, and the hold's place is there" {
    var deck: D.Deck = undefined;
    var h = looping(&deck);
    const l = loopOf(deck);
    const length: i64 = @as(i64, l.out - l.in) << 32;
    _ = h.block_(&deck, 0);
    h.press(&deck, 1 * ms, true);
    try testing.expect(deck.platter == .held);
    const began = heldPlace(deck);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    // 300 counts, three a millisecond: 3,675 frames, nine and a half times round 384
    for (0..100) |_| {
        t += 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, 3, periodFor(833));
        // never outside the loop by more than the block that took it there
        try testing.expect(deck.track.loaded.at.frame < l.out + block_frames);
    }
    for (0..300) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    const at: i64 = @intCast(deck.track.loaded.at.fixed());
    try testing.expect(at >= @as(i64, l.in) << 32 and at < @as(i64, l.out) << 32);
    try testing.expect(@abs(heldPlace(deck) - at) <= 2 * D.Platter.count_frames);
    const low = @as(i64, l.in) << 32;
    const turned = @mod(began - low + D.Platter.framesOfPlace(300 * tracker.one), length) + low;
    try testing.expect(@abs(at - turned) <= 2 * D.Platter.count_frames);

    // and turned back the same 300 counts, round the loop the other way: where it began
    for (0..100) |_| {
        t = @max(t, wake) + 1 * ms;
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
        h.reply(&deck, t, -3, periodFor(833));
    }
    for (0..300) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    const back: i64 = @intCast(deck.track.loaded.at.fixed());
    try testing.expect(back >= low and back < @as(i64, l.out) << 32);
    try testing.expect(@abs(heldPlace(deck) - back) <= 2 * D.Platter.count_frames);
    const away = @abs(back - (@mod(began - low, length) + low));
    try testing.expect(@min(away, @abs(length) - away) <= 2 * D.Platter.count_frames);
}

/// QUANTIZE pressed on a deck with it off.
fn quantized(deck: D.Deck) D.Deck {
    return told(deck, .{ .quantize = true });
}

test "with QUANTIZE on a point set is on the grid's nearest beat: a hot cue, a loop's start and its end, a beat loop's start; a deck past an end put behind it is where it would have been in the loop; with QUANTIZE off, or no beat's place, a point is where the deck is" {
    // a beat of 300 frames: from frame 384 the nearest is behind, at 300; from 512, ahead at 600
    const marks = marksAt(300);
    var deck = quantized(playingAt384());
    try testing.expect(deck.quantize);
    try testing.expectEqual(@as(?u64, 300), hotAfter(deck, &marks, 0));
    try testing.expectEqual(Loop{ .looping = .{ .in = 300, .out = 600 } }, beatLoopPad(deck, &marks, 0).deck.track.loaded.loop);
    const in = commandWith(deck, &marks, .loop_in).deck;
    try testing.expectEqual(Loop{ .started = 300 }, in.track.loaded.loop);
    // OUT where the nearest beat is the start's own: no loop
    try testing.expectEqual(@as(?Refused, .too_short), commandWith(in, &marks, .loop_out).refused);

    // a block on, at 512: the nearest beat is ahead, and the deck plays up to it
    deck = in;
    _ = renderBlocks(&deck, 1);
    try testing.expectEqual(@as(?u64, 600), hotAfter(deck, &marks, 0));
    const ahead = commandWith(deck, &marks, .loop_out);
    try testing.expectEqual(Loop{ .looping = .{ .in = 300, .out = 600 } }, ahead.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, null), ahead.cut);
    try testing.expectEqual(Position{ .frame = 512 }, ahead.deck.track.loaded.at);
    // a beat loop from the beat ahead: the deck plays into it
    try testing.expectEqual(Loop{ .looping = .{ .in = 600, .out = 900 } }, beatLoopPad(deck, &marks, 0).deck.track.loaded.loop);

    // another block on, at 640: the nearest beat, 600, is behind the deck, which is 340 frames
    // past the start of a loop of 300: 40 into it
    _ = renderBlocks(&deck, 1);
    const behind = commandWith(deck, &marks, .loop_out);
    try testing.expectEqual(Loop{ .looping = .{ .in = 300, .out = 600 } }, behind.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, .reloop), behind.cut);
    try testing.expectEqual(Position{ .frame = 340 }, behind.deck.track.loaded.at);

    // a tempo alone has no beat's place, and QUANTIZE off asks none
    const tempo_only: Marks = .{ .grid = .{ .tempo = 300 << 32 } };
    try testing.expectEqual(@as(?u64, 640), hotAfter(deck, &tempo_only, 0));
    try testing.expectEqual(@as(?u64, 384), hotAfter(playingAt384(), &marks, 0));
    try testing.expectEqual(Loop{ .started = 384 }, commandWith(playingAt384(), &marks, .loop_in).deck.track.loaded.loop);
}

/// A track's marks with a beat of 300 frames, hot cue 0 at frame 3,000 and hot cue 1 at 5,000.
fn beatsAndCues() Marks {
    var marks = marksAt(300);
    marks.points.set(.{ .hot_cue = 0 }, 3000, long_frames) catch unreachable;
    marks.points.set(.{ .hot_cue = 1 }, 5000, long_frames) catch unreachable;
    return marks;
}

test "a hot cue played on a playing deck with QUANTIZE on waits for its beat: the deck plays on, and the block that would reach the beat begins on the point less the frames still to go, a cut the block's step says; the beat lands on the point, and the cue point went with it" {
    const marks = beatsAndCues();
    var deck = quantized(playingAt384());
    const pressed = padDown(deck, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, null), pressed.cut);
    try testing.expectEqual(@as(?Refused, null), pressed.refused);
    try testing.expectEqual(@as(?Waiting, .{ .beat = 600, .to = 3000, .since = 384, .what = .hot_cue }), pressed.deck.track.loaded.waiting);
    try testing.expectEqual(deck.track.loaded.at, pressed.deck.track.loaded.at);
    try testing.expectEqual(@as(u32, 0), pressed.deck.track.loaded.cue);
    deck = pressed.deck;
    // the block from 384 ends at 512, short of the beat at 600: the deck plays on
    var r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, null), r.taken);
    try testing.expectEqual(@as(?u32, 384), r.first);
    deck = r.deck;
    // the block from 512 would reach it, 88 frames in: it begins 88 frames before the point
    r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(@as(?u32, 3000 - 88), r.first);
    deck = r.deck;
    try testing.expectEqual(Position{ .frame = 3000 - 88 + block_frames }, deck.track.loaded.at);
    try testing.expectEqual(@as(?Waiting, null), deck.track.loaded.waiting);
    try testing.expectEqual(@as(u32, 3000), deck.track.loaded.cue);
    try testing.expectEqual(Transport.playing, deck.track.loaded.transport);
    r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, null), r.taken);

    // a deck on its beat's frame goes at its next block, onto the point
    var on = quantized(playingAt384());
    on.track.loaded.at = .{ .frame = 600 };
    on = padDown(on, &marks, 0, false).deck;
    r = render(on, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(@as(?u32, 3000), r.first);
}

test "one jump waits at a time, a second replacing the first; CUE ends the wait; a deck stopped, held or taken back by its loop before the beat waits no longer and is put on the point; a scrub ends the wait with no jump" {
    const marks = beatsAndCues();
    const waiting = padDown(quantized(playingAt384()), &marks, 0, false).deck;
    // the other pad before the beat: its point is the one the beat lands on
    const second = padDown(waiting, &marks, 1, false).deck;
    try testing.expectEqual(@as(?Waiting, .{ .beat = 600, .to = 5000, .since = 384, .what = .hot_cue }), second.track.loaded.waiting);

    // CUE: back to the cue point and stopped, the wait gone
    const cued = cueDown(waiting);
    try testing.expectEqual(@as(?Cut, .cue), cued.cut);
    try testing.expectEqual(@as(?Waiting, null), cued.deck.track.loaded.waiting);

    // PLAY, a stop: the deck is put on the point, stopped there
    var r = render(play(waiting).deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(Position{ .frame = 3000 }, r.deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, r.deck.track.loaded.transport);
    try testing.expectEqual(@as(u32, 3000), r.deck.track.loaded.cue);

    // a hand on the record: on the point, the hold anchored there
    var held = waiting;
    held.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 384 << 32, .follow = 0, .rest = 0, .by = .touch } };
    r = render(held, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(@as(i64, 3000) << 32, r.deck.platter.held.anchor_frame);

    // a loop that ends before the beat, 384 to 500, would take the deck back before it
    // reached it: the deck is put on the point at its next block
    var looped = waiting;
    looped.track.loaded.loop = .{ .looping = .{ .in = 384, .out = 500 } };
    r = render(looped, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(@as(?u32, 3000), r.first);
    // the point is outside that loop: the deck left it, the loop still set
    try testing.expectEqual(Loop{ .set = .{ .in = 384, .out = 500 } }, r.deck.track.loaded.loop);
    // pressed in such a loop, the pad is taken at once, as with no QUANTIZE
    const in_loop = padDown(looped_before: {
        var d_ = quantized(playingAt384());
        d_.track.loaded.loop = .{ .looping = .{ .in = 384, .out = 500 } };
        break :looped_before d_;
    }, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), in_loop.cut);
    try testing.expectEqual(@as(?Waiting, null), in_loop.deck.track.loaded.waiting);

    // a deck found before where the wait last saw it has been taken back: on the point
    var back = waiting;
    back.track.loaded.at = .{ .frame = 383 };
    r = render(back, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(@as(?u32, 3000), r.first);

    // a scrub: the wait ends and nothing jumps
    var scrubbed = waiting;
    scrubbed.platter = .{ .scrub = .{ .last = 0 } };
    r = render(scrubbed, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, null), r.taken);
    try testing.expectEqual(@as(?Waiting, null), r.deck.track.loaded.waiting);
    try testing.expectEqual(@as(u32, 0), r.deck.track.loaded.cue);
}

test "RELOOP with QUANTIZE on, on a playing deck: the deck plays on to its beat, and that beat lands on the loop's start, looping; with no beat's place, stopped, or under a hand a jump is at once as without QUANTIZE, and the platter is told" {
    const marks = beatsAndCues();
    // a loop of a beat from 300, left: the deck at 640 and playing on
    var deck = quantized(playingAt384());
    deck = beatLoopPad(deck, &marks, 0).deck;
    deck = commandWith(deck, &marks, .reloop).deck;
    _ = renderBlocks(&deck, 2);
    try testing.expectEqual(Loop{ .set = .{ .in = 300, .out = 600 } }, deck.track.loaded.loop);
    try testing.expectEqual(Position{ .frame = 640 }, deck.track.loaded.at);
    const pressed = commandWith(deck, &marks, .reloop);
    try testing.expectEqual(@as(?Cut, null), pressed.cut);
    try testing.expectEqual(@as(?Waiting, .{ .beat = 900, .to = 300, .since = 640, .what = .reloop }), pressed.deck.track.loaded.waiting);
    try testing.expectEqual(Loop{ .set = .{ .in = 300, .out = 600 } }, pressed.deck.track.loaded.loop);
    deck = pressed.deck;
    // 640, then 768 whose block ends at 896, short of the beat at 900; the block from 896
    // would reach it, 4 frames in: it begins 4 frames before the loop's start
    var r = renderBlocks(&deck, 2);
    try testing.expectEqual(@as(?Cut, null), r.taken);
    r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .reloop), r.taken);
    try testing.expectEqual(@as(?u32, 296), r.first);
    try testing.expectEqual(Loop{ .looping = .{ .in = 300, .out = 600 } }, r.deck.track.loaded.loop);

    // a tempo alone: at once, as without QUANTIZE
    const tempo_only: Marks = .{ .grid = .{ .tempo = 300 << 32 } };
    const at_once = commandWith(pressed.deck, &tempo_only, .reloop);
    try testing.expectEqual(@as(?Cut, .reloop), at_once.cut);
    try testing.expectEqual(Position{ .frame = 300 }, at_once.deck.track.loaded.at);
    try testing.expectEqual(@as(?Waiting, null), at_once.deck.track.loaded.waiting);
    var with_cue = tempo_only;
    with_cue.points.set(.{ .hot_cue = 0 }, 3000, long_frames) catch unreachable;
    const hot = padDown(quantized(playingAt384()), &with_cue, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), hot.cut);
    try testing.expectEqual(Position{ .frame = 3000 }, hot.deck.track.loaded.at);

    // a stopped deck, and one under a hand: at once
    var stopped = play(deck).deck;
    stopped.track.loaded.waiting = null;
    const still = commandWith(stopped, &marks, .reloop);
    try testing.expectEqual(@as(?Cut, .reloop), still.cut);
    try testing.expectEqual(@as(?Waiting, null), still.deck.track.loaded.waiting);
    var held = pressed.deck;
    held.track.loaded.waiting = null;
    held.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 640 << 32, .follow = 0, .rest = null, .by = .touch } };
    const under = nextOf(held, &marks, &idle, deck_limits, .{ .command = .reloop }, 0);
    try testing.expectEqual(@as(?Cut, .reloop), under.cut);
    try testing.expectEqual(@as(i64, 300) << 32, under.deck.platter.held.anchor_frame);
    // a nudge goes on at the jump
    var nudged = held;
    nudged.quantize = false;
    nudged.platter = .{ .nudge = .{ .way = 1 } };
    try testing.expectEqual(nudged.platter, commandWith(nudged, &marks, .reloop).deck.platter);
}

/// A track's marks with a beat of 256 frames and these stored loops, each a place and its ends.
fn marksWithLoops(loops: []const struct { u8, u32, u32 }) Marks {
    var marks = marksAt(256);
    for (loops) |l| marks.points.setLoop(l[0], l[1], l[2], 1 << 30) catch unreachable;
    return marks;
}

test "MEMORY keeps the deck's loop in the first of the track's places not in use, and DELETE clears the place the deck's loop is kept in, the deck unchanged; refused: no loop, every place in use, a loop kept already, a loop that is none of them" {
    var marks: TrackMarks = .{ .marks = marksWithLoops(&.{.{ 0, 5000, 6000 }}) };
    var deck: D.Deck = undefined;
    _ = looping(&deck);
    const stored = D.next(deck, &marks, &idle, deck_limits, .{ .command = .loop_store }, 0);
    try testing.expectEqual(@as(?Refused, null), stored.refused);
    try testing.expectEqual(deck, stored.deck);
    try testing.expectEqual(@as(?points.Loop, .{ .in = 256, .out = 640 }), marks.marks.points.loopAt(1));
    // kept already
    try testing.expectEqual(@as(?Refused, .stored_already), commandWith(deck, &marks.marks, .loop_store).refused);
    // a loop set and not played is kept the same; with every place in use, refused
    const set = command_(halve(deck, &no_marks).deck, .reloop).deck;
    var kept = marks;
    try testing.expectEqual(@as(?Refused, null), D.next(set, &kept, &idle, deck_limits, .{ .command = .loop_store }, 0).refused);
    try testing.expectEqual(@as(?points.Loop, .{ .in = 256, .out = 448 }), kept.marks.points.loopAt(2));
    var full = marks;
    for (2..points.loops) |i| full.marks.points.setLoop(@intCast(i), 100 * @as(u32, @intCast(i)), 4000, track_frames) catch unreachable;
    try testing.expectEqual(@as(?Refused, .full), commandWith(set, &full.marks, .loop_store).refused);
    for ([_]D.Deck{ .{}, loadedDeck(), command_(loadedDeck(), .loop_in).deck }, [_]Refused{ .no_track, .nothing_there, .nothing_there }) |no_loop, why| {
        try testing.expectEqual(@as(?Refused, why), commandWith(no_loop, &marks.marks, .loop_store).refused);
        try testing.expectEqual(@as(?Refused, why), commandWith(no_loop, &marks.marks, .loop_delete).refused);
    }

    // DELETE: the deck loops the loop in place 1
    const deleted = D.next(deck, &marks, &idle, deck_limits, .{ .command = .loop_delete }, 0);
    try testing.expectEqual(deck, deleted.deck);
    try testing.expectEqual(@as(?points.Loop, null), marks.marks.points.loopAt(1));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 5000, .out = 6000 }), marks.marks.points.loopAt(0));
    // its loop is none of the track's now
    try testing.expectEqual(@as(?Refused, .nothing_there), commandWith(deck, &marks.marks, .loop_delete).refused);
}

test "CALL goes to the stored loop next after, or last before, where the deck is: the deck stops on its start, the cue point with it, a cut when it played; PLAY plays into the loop and it loops; refused with none that way, for a loop not of this track, on an empty deck and under a scrub" {
    // by their starts: 1,000 (place 3), 3,000 (place 0), and one that ends past this track
    const marks = marksWithLoops(&.{ .{ 0, 3000, 3256 }, .{ 3, 1000, 1500 }, .{ 5, 6000, 20_000 } });
    var deck = playingAt384();
    const next = commandWith(deck, &marks, .{ .loop_call = .next });
    try testing.expectEqual(@as(?Refused, null), next.refused);
    try testing.expectEqual(@as(?Cut, .cue), next.cut);
    deck = next.deck;
    try testing.expectEqual(Position{ .frame = 1000 }, deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(@as(u32, 1000), deck.track.loaded.cue);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1000, .out = 1500 } }, deck.track.loaded.loop);
    // PLAY: from its start, and round: four blocks are 512 frames, 12 past its start again
    var played = play(deck).deck;
    try testing.expectEqual(@as(u32, 1000), firstFrame(&played));
    _ = renderBlocks(&played, 3);
    try testing.expectEqual(@as(u32, 1012), firstFrame(&played));

    // on from the first: the second, no cut on a stopped deck; on from there none of this track's
    const second = commandWith(deck, &marks, .{ .loop_call = .next });
    try testing.expectEqual(@as(?Cut, null), second.cut);
    try testing.expectEqual(Loop{ .looping = .{ .in = 3000, .out = 3256 } }, second.deck.track.loaded.loop);
    try testing.expectEqual(Position{ .frame = 3000 }, second.deck.track.loaded.at);
    const none_on = commandWith(second.deck, &marks, .{ .loop_call = .next });
    try testing.expectEqual(@as(?Refused, .nothing_there), none_on.refused);
    try testing.expectEqual(second.deck, none_on.deck);
    // back: the first again, and none before it
    const back = commandWith(second.deck, &marks, .{ .loop_call = .previous });
    try testing.expectEqual(Loop{ .looping = .{ .in = 1000, .out = 1500 } }, back.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Refused, .nothing_there), commandWith(back.deck, &marks, .{ .loop_call = .previous }).refused);

    try testing.expectEqual(@as(?Refused, .no_track), commandWith(.{}, &marks, .{ .loop_call = .next }).refused);
    var scrubbed = playingAt384();
    scrubbed.platter = .{ .scrub = .{ .last = 0 } };
    try testing.expectEqual(@as(?Refused, .moved), commandWith(scrubbed, &marks, .{ .loop_call = .next }).refused);

    // under a hand: the hold goes on anchored on the loop's start
    var held = longTrack();
    held.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 0, .follow = 0, .rest = 0, .by = .touch } };
    const under = commandWith(held, &marks, .{ .loop_call = .next });
    try testing.expectEqual(@as(i64, 1000) << 32, under.deck.platter.held.anchor_frame);
    // a jump that waited is gone with the stop
    var waiting = playingAt384();
    waiting.track.loaded.waiting = .{ .beat = 512, .to = 9000, .since = 384, .what = .hot_cue };
    try testing.expectEqual(@as(?Waiting, null), commandWith(waiting, &marks, .{ .loop_call = .next }).deck.track.loaded.waiting);
}

test "a jump of beats: the deck goes that many of the grid's beats on or back at once, a cut, its part of a frame kept, held to the track's first and last frame; the loop that plays moves with it; a tempo alone gives its beats; refused with no beat's length, a length there is none of, a loop that would leave the track, an empty deck, a scrub" {
    const marks = marksAt(256);
    var deck = playingAt384();
    deck.track.loaded.at.part = 0x4000_0000;
    const on = jumpPad(deck, &marks, 2, false);
    try testing.expectEqual(@as(?Refused, null), on.refused);
    try testing.expectEqual(@as(?Cut, .jump), on.cut);
    try testing.expectEqual(Position{ .frame = 384 + 1024, .part = 0x4000_0000 }, on.deck.track.loaded.at);
    try testing.expectEqual(Transport.playing, on.deck.track.loaded.transport);
    // a beat back
    try testing.expectEqual(Position{ .frame = 128, .part = 0x4000_0000 }, jumpPad(deck, &marks, 0, true).deck.track.loaded.at);
    // four beats back from a beat and a half in: the track's first frame; eight on from 500
    // frames short of its end: its last
    try testing.expectEqual(Position{ .frame = 0 }, jumpPad(deck, &marks, 2, true).deck.track.loaded.at);
    var late = deck;
    late.track.loaded.at = .{ .frame = long_frames - 500 };
    try testing.expectEqual(Position{ .frame = long_frames - 1 }, jumpPad(late, &marks, 3, false).deck.track.loaded.at);

    // a loop of four beats from 384, the deck two blocks into it: four beats on, the loop
    // is four beats on and the deck two blocks into it
    var looped = beatLoopPad(playingAt384(), &marks, 2).deck;
    _ = renderBlocks(&looped, 2);
    const moved = jumpPad(looped, &marks, 2, false);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384 + 1024, .out = 384 + 2048 } }, moved.deck.track.loaded.loop);
    try testing.expectEqual(Position{ .frame = 640 + 1024 }, moved.deck.track.loaded.at);
    // back past the track's start, or on past its end, the loop cannot go: refused
    var at_end = looped;
    at_end.track.loaded.loop = .{ .looping = .{ .in = long_frames - 1500, .out = long_frames - 476 } };
    at_end.track.loaded.at = .{ .frame = long_frames - 1000 };
    for ([_]struct { D.Deck, bool }{ .{ looped, true }, .{ at_end, false } }) |case| {
        const refused = jumpPad(case[0], &marks, 2, case[1]);
        try testing.expectEqual(@as(?Refused, .out_of_track), refused.refused);
        var as_it_was = case[0];
        as_it_was.pads = .beat_jump;
        try testing.expectEqual(as_it_was, refused.deck);
    }
    // a loop set and not played stays where it is
    const set = commandWith(looped, &marks, .reloop).deck;
    try testing.expectEqual(set.track.loaded.loop, jumpPad(set, &marks, 2, false).deck.track.loaded.loop);

    // a tempo alone: its beats, in frames
    const tempo_only: Marks = .{ .grid = .{ .tempo = 300 << 32 } };
    try testing.expectEqual(Position{ .frame = 384 + 600, .part = 0x4000_0000 }, jumpPad(deck, &tempo_only, 1, false).deck.track.loaded.at);
    try testing.expectEqual(Position{ .frame = 0 }, jumpPad(deck, &tempo_only, 1, true).deck.track.loaded.at);

    var scrubbed = deck;
    scrubbed.platter = .{ .scrub = .{ .last = 0 } };
    for ([_]struct { D.Deck, *const Marks, Refused }{
        .{ .{}, &marks, .no_track },
        .{ deck, &no_marks, .no_grid },
        .{ scrubbed, &marks, .moved },
    }) |case| {
        const refused = jumpPad(case[0], case[1], 0, false);
        try testing.expectEqual(@as(?Refused, case[2]), refused.refused);
        var as_it_was = case[0];
        as_it_was.pads = .beat_jump;
        try testing.expectEqual(as_it_was, refused.deck);
    }

    // under a hand the hold goes on from where the deck landed; a jump that waited is replaced
    var held = deck;
    held.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 384 << 32, .follow = 0, .rest = 0, .by = .touch } };
    try testing.expectEqual(@as(i64, 384 + 1024) << 32, jumpPad(held, &marks, 2, false).deck.platter.held.anchor_frame);
    var waiting = deck;
    waiting.track.loaded.waiting = .{ .beat = 512, .to = 9000, .since = 384, .what = .hot_cue };
    try testing.expectEqual(@as(?Waiting, null), jumpPad(waiting, &marks, 0, false).deck.track.loaded.waiting);
}

test "a jump that waits is looked at again each block: a deck taken back behind where the last block found it is put on the point, and a hand finds its hold's place on the point from that block" {
    const marks = beatsAndCues();
    // the beat a block and more away: a beat of 3000 frames, the point at 5000
    var far = marksAt(3000);
    far.points.set(.{ .hot_cue = 0 }, 5000, long_frames) catch unreachable;
    var deck = padDown(quantized(playingAt384()), &far, 0, false).deck;
    try testing.expectEqual(@as(?Waiting, .{ .beat = 3000, .to = 5000, .since = 384, .what = .hot_cue }), deck.track.loaded.waiting);
    var r = renderBlocks(&deck, 2);
    try testing.expectEqual(@as(?Cut, null), r.taken);
    try testing.expectEqual(@as(u32, 512), deck.track.loaded.waiting.?.since);
    // back to 400: past where it was at the press, behind where the last block began
    deck.track.loaded.at = .{ .frame = 400 };
    r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(@as(?u32, 5000), r.first);

    // under a hand the jump is made before the platter is read: the place the block is
    // held to is the point's, and nothing of the way there is given up
    var held = padDown(quantized(playingAt384()), &marks, 0, false).deck;
    held.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 384 << 32, .follow = 0, .rest = null, .by = .touch } };
    const stepped = D.step(held, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), stepped.taken);
    try testing.expectEqual(@as(?i64, 3000 << 32), stepped.held_place);
    try testing.expectEqual(Position{ .frame = 3000 }, stepped.deck.track.loaded.at);
}

test "a point nearer the track's start than the frames still to go to the beat is taken by the first block at or past the beat: the beat still lands on the point" {
    var marks = marksAt(300);
    marks.points.set(.{ .hot_cue = 0 }, 10, long_frames) catch unreachable;
    var deck = quantized(playingAt384());
    _ = renderBlocks(&deck, 1);
    // at 512, the beat at 600 is 88 frames on: 10 less 88 is before the track
    deck = padDown(deck, &marks, 0, false).deck;
    var r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, null), r.taken);
    try testing.expectEqual(@as(?u32, 512), r.first);
    // the block from 640, 40 frames past the beat, begins 40 frames past the point
    r = render(r.deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), r.taken);
    try testing.expectEqual(@as(?u32, 50), r.first);
    try testing.expectEqual(@as(u32, 10), r.deck.track.loaded.cue);
}

test "what a held block gives up past the greatest step is the nearer way round the loop the deck plays, never the loop's length with it" {
    // a loop from 1000 to 9000, the deck at 8000 and the hand's place 1504 frames on, past
    // the loop's end; the block at the greatest step went round to 1024
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 8000 };
    deck.track.loaded.loop = .{ .looping = .{ .in = 1000, .out = 9000 } };
    deck.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 9504 << 32, .follow = 0, .rest = null, .by = .touch } };
    var stepped = D.step(deck, &idle, deck_limits, 0);
    stepped.deck.platter = deck.platter;
    stepped.held_place = 9504 << 32;
    const left = D.after(deck, stepped, .{ .at = .{ .frame = 1024 }, .held = true, .ended = false });
    try testing.expectEqual(@as(u32, 480), left.given_up);
    // the hold's place is the deck's, a turn of the loop on
    try testing.expectEqual(@as(i64, 9024) << 32, heldPlace(left.deck));
}

test "a loop of beats made on a beat behind the deck, QUANTIZE on, short of where the deck is: the deck is where it would have been in the loop, a cut" {
    const marks = marksAt(3000);
    var deck = quantized(playingAt384());
    deck.track.loaded.at = .{ .frame = 3900 };
    // a quarter of a beat from the beat at 3000: 750 frames, and the deck 900 past its start
    const made = beatLoopPad(deck, &marks, -2);
    try testing.expectEqual(Loop{ .looping = .{ .in = 3000, .out = 3750 } }, made.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, .reloop), made.cut);
    try testing.expectEqual(Position{ .frame = 3150 }, made.deck.track.loaded.at);
}

test "what ends a jump that waits beside its beat: a scrub on a stopped deck, with no jump; IN, for a RELOOP that waits; CUE on a deck it finds stopped" {
    const marks = beatsAndCues();
    const waiting = padDown(quantized(playingAt384()), &marks, 0, false).deck;

    var scrubbed = play(waiting).deck;
    try testing.expectEqual(Transport.stopped, scrubbed.track.loaded.transport);
    scrubbed.platter = .{ .scrub = .{ .last = 0 } };
    const r = render(scrubbed, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, null), r.taken);
    try testing.expectEqual(@as(?Waiting, null), r.deck.track.loaded.waiting);
    try testing.expectEqual(@as(u32, 0), r.deck.track.loaded.cue);

    // a loop set, RELOOP waiting for its beat, then IN: a new start, and nothing to go back to
    var deck = quantized(playingAt384());
    deck = beatLoopPad(deck, &marks, 0).deck;
    deck = commandWith(deck, &marks, .reloop).deck;
    _ = renderBlocks(&deck, 2);
    deck = commandWith(deck, &marks, .reloop).deck;
    try testing.expectEqual(Waiting.What.reloop, deck.track.loaded.waiting.?.what);
    const in = commandWith(deck, &marks, .loop_in).deck;
    try testing.expectEqual(@as(?Waiting, null), in.track.loaded.waiting);
    try testing.expect(in.track.loaded.loop == .started);
    // a hot cue that waits is not IN's to end
    try testing.expect(commandWith(waiting, &marks, .loop_in).deck.track.loaded.waiting != null);

    // PLAY stops the deck and CUE is pressed before a block: the wait is gone with it
    const stopped = nextOf(play(waiting).deck, &marks, &idle, deck_limits, .{ .reply = .{ .pressed = .{ .cue = true }, .ns = 0 } }, 0).deck;
    try testing.expectEqual(@as(?Waiting, null), stopped.track.loaded.waiting);
}

test "a pad on a track of no frames is refused: there is no frame for a point; SHIFT and IN on a looping deck under a hand tells the platter; a jump of beats on a stopped deck is no cut" {
    const empty = command_(.{}, .{ .load = .{ .of = lane0, .frames = 0 } }).deck;
    const pad = padDown(empty, &no_marks, 0, false);
    try testing.expectEqual(@as(?Refused, .nothing_there), pad.refused);

    var deck: D.Deck = undefined;
    _ = looping(&deck);
    const l = loopOf(deck);
    deck.shift = true;
    deck.platter = .{ .held = .{ .anchor_count = 0, .anchor_frame = 0, .follow = 0, .rest = null, .by = .touch } };
    // as the event is applied, before IN down takes the jog for the loop's start
    const back = D.taken(deck, &no_marks, &idle, deck_limits, .{ .command = .loop_in }, 0);
    try testing.expectEqual(@as(?Cut, .reloop), back.cut);
    try testing.expectEqual(@as(i64, l.in) << 32, back.deck.platter.held.anchor_frame);

    const marks = marksAt(256);
    const stopped = longTrack();
    const jumped = jumpPad(stopped, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, null), jumped.cut);
    try testing.expectEqual(Position{ .frame = 256 }, jumped.deck.track.loaded.at);
}

test "IN held past the hold time makes a loop, and a jump that waits is gone with no jump, as at OUT and at a loop of beats" {
    const marks = beatsAndCues();
    var deck = quantized(playingAt384());
    deck = commandWith(deck, &marks, .loop_in).deck;
    deck = padDown(deck, &marks, 0, false).deck;
    try testing.expect(deck.track.loaded.waiting != null);
    const held = inHeld(deck, &marks).deck;
    try testing.expect(held.track.loaded.loop == .looping);
    try testing.expectEqual(@as(?Waiting, null), held.track.loaded.waiting);
}

test "the jog's link lost while a loop's end is held: the end stays and is still held; what the platter turned while the link was away is not the end's, and the next count is" {
    var deck: D.Deck = undefined;
    var h = looping(&deck);
    deck = told(deck, .loop_out);
    h.reply(&deck, 1 * ms, 8, periodFor(500));
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 738 }, loopOf(deck));
    // the link goes: nothing of the loop moves, the end is held still, the platter free
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = h.jog.lost(.from(2 * ms)), .ns = 2 * ms } }, 2 * ms).deck;
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 738 }, loopOf(deck));
    try testing.expectEqual(Adjusting{ .end = .out }, deck.track.loaded.adjusting.?);
    try testing.expect(deck.platter == .free);
    // it answers again, the platter ten counts on: they are not owed to the end
    h.raw +%= 10;
    const back: Sample = .{ .down = false, .touch = false, .count = h.raw, .period = null };
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = h.jog.feed(back, .from(30 * ms), 0), .ns = 30 * ms } }, 30 * ms).deck;
    try testing.expectEqual(sinc.Loop{ .in = 256, .out = 738 }, loopOf(deck));
    // and the next count moves it, 12.25 frames
    h.reply(&deck, 31 * ms, 1, periodFor(500));
    try testing.expectEqual(@as(u32, 750), loopOf(deck).out);
}

test "a loop's start moved forwards past the deck: no cut, the deck plays on into its loop and loops at its end; a hand holding it still there holds it before its loop" {
    var deck: D.Deck = undefined;
    var h = looping(&deck);
    try testing.expectEqual(@as(u32, 256), firstFrame(&deck));
    // the deck at 384; the start turned twenty counts on, to 501
    deck = told(deck, .loop_in);
    const moved = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = .{ .moved = 20 }, .ns = 1 * ms } }, 1 * ms);
    try testing.expectEqual(@as(?Cut, null), moved.cut);
    try testing.expectEqual(sinc.Loop{ .in = 501, .out = 640 }, loopOf(moved.deck));
    try testing.expectEqual(Position{ .frame = 384 }, moved.deck.track.loaded.at);
    // let go: it plays on to the loop's end and from its start, then round it
    deck = told(moved.deck, .loop_in_up);
    try testing.expectEqual(@as(u32, 384), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 512), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 501), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 629), firstFrame(&deck));

    // the same deck before its loop, a hand on the record as IN is let go: held where it is,
    // nothing taking it into the loop while the record is still
    deck = moved.deck;
    h.touch = true;
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .loop_in_up }, 2 * ms).deck;
    h.press(&deck, 3 * ms, true);
    try testing.expect(deck.platter == .held);
    var wake: u64 = 4 * ms;
    for (0..50) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expectEqual(Position{ .frame = 384 }, deck.track.loaded.at);
}

/// SLIP pressed on a deck with it off.
fn slipOn(deck: D.Deck) D.Deck {
    return told(deck, .slip);
}

test "with SLIP on a hand holds a playing deck away: its motor goes on underneath, and the hand off the deck is where it would have been, a cut, at the motor's step, the spin ended; with SLIP off the hand's let-go is a spin from where the record is" {
    var deck = slipOn(playingAt384());
    var h = handAt(&deck, 0);
    _ = h.block_(&deck, 0);
    try testing.expectEqual(@as(?Away, null), awayOf(deck));
    h.press(&deck, 1 * ms, true);
    try testing.expect(deck.platter == .held);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 512 }, .hand = true }), awayOf(deck));
    // a hundred blocks under a still hand: the record where it was held, the motor 12,800
    // frames on
    var wake: u64 = 4 * ms;
    for (0..100) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expectEqual(@as(u32, 512), deck.track.loaded.at.frame);
    try testing.expectEqual(Position{ .frame = 512 + 100 * block_frames }, deck.track.loaded.slip.?);
    // the hand off
    h.touch = false;
    const off: Sample = .{ .down = false, .touch = false, .count = h.raw, .period = h.period };
    const let_go = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .reply = .{ .edges = h.jog.feed(off, .from(wake), h.seq), .ns = wake } }, wake);
    try testing.expectEqual(@as(?Cut, .slip), let_go.cut);
    try testing.expectEqual(@as(?Away, null), awayOf(let_go.deck));
    try testing.expectEqual(Position{ .frame = 512 + 100 * block_frames }, let_go.deck.track.loaded.at);
    try testing.expectEqual(platter.State{ .free = .{ .coasting = true } }, let_go.deck.platter);
    deck = let_go.deck;
    const first = h.block_(&deck, wake);
    try testing.expectEqual(@as(?u32, 512 + 100 * block_frames), first.first);
    try testing.expectEqual(unit, first.step);

    // SLIP off: nothing goes on underneath, and the let-go is the platter's own
    var plain = playingAt384();
    var g = handAt(&plain, 0);
    _ = g.block_(&plain, 0);
    g.press(&plain, 1 * ms, true);
    try testing.expectEqual(@as(?Away, null), awayOf(plain));
    g.press(&plain, 2 * ms, false);
    try testing.expect(plain.platter == .spin);
    try testing.expectEqual(@as(u32, 512), plain.track.loaded.at.frame);
}

test "with SLIP on a loop holds a playing deck away: the place underneath plays on past the loop's end, and the deck out of its loop is put on it, a cut, the loop still set; with SLIP off, on a stopped deck, and for a loop that played before SLIP was on, nothing is underneath" {
    // a beat of 256 frames
    const marks = marksAt(256);
    var deck = slipOn(playingAt384());
    const looped = beatLoopPad(deck, &marks, 0);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 640 } }, looped.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 384 }, .loop = true }), awayOf(looped.deck));
    try testing.expectEqual(@as(?Cut, null), looped.cut);
    deck = looped.deck;
    // five blocks: the deck twice round its loop and half a beat into it, the motor 640
    // frames on
    _ = renderBlocks(&deck, 5);
    try testing.expectEqual(Position{ .frame = 512 }, deck.track.loaded.at);
    try testing.expectEqual(Position{ .frame = 1024 }, deck.track.loaded.slip.?);
    // RELOOP/EXIT
    const left = commandWith(deck, &marks, .reloop);
    try testing.expectEqual(@as(?Cut, .slip), left.cut);
    try testing.expectEqual(Loop{ .set = .{ .in = 384, .out = 640 } }, left.deck.track.loaded.loop);
    try testing.expectEqual(Position{ .frame = 1024 }, left.deck.track.loaded.at);
    try testing.expectEqual(@as(?Away, null), awayOf(left.deck));
    deck = left.deck;
    try testing.expectEqual(@as(u32, 1024), firstFrame(&deck));
    try testing.expectEqual(@as(u32, 1152), firstFrame(&deck));
    // RELOOP into the loop set is a loop begun: from where the deck is then, 1280
    const again = commandWith(deck, &marks, .reloop);
    try testing.expectEqual(@as(?Cut, .reloop), again.cut);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 1280 }, .loop = true }), awayOf(again.deck));
    // and the loop's own length asked again leaves it: back underneath, where the deck
    // would have been two blocks on
    deck = again.deck;
    _ = renderBlocks(&deck, 2);
    const asked = beatLoopPad(deck, &marks, 0);
    try testing.expectEqual(@as(?Cut, .slip), asked.cut);
    try testing.expectEqual(Position{ .frame = 1280 + 2 * block_frames }, asked.deck.track.loaded.at);

    // QUANTIZE on: RELOOP waits for its beat, and the loop the block's jump begins is
    // slip's, from where the deck was, gone on through that block
    var waited = commandWith(quantized(left.deck), &marks, .reloop).deck;
    try testing.expect(waited.track.loaded.waiting != null);
    try testing.expectEqual(@as(?Away, null), awayOf(waited));
    var was = waited.track.loaded.at;
    for (0..8) |_| {
        if (waited.track.loaded.loop == .looping) break;
        was = waited.track.loaded.at;
        _ = renderBlocks(&waited, 1);
    }
    try testing.expect(waited.track.loaded.loop == .looping);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = was.frame + block_frames }, .loop = true }), awayOf(waited));

    // SLIP off: a loop left is left where the deck is
    var plain = beatLoopPad(playingAt384(), &marks, 0).deck;
    try testing.expectEqual(@as(?Away, null), awayOf(plain));
    _ = renderBlocks(&plain, 5);
    const out = commandWith(plain, &marks, .reloop);
    try testing.expectEqual(@as(?Cut, null), out.cut);
    try testing.expectEqual(Position{ .frame = 512 }, out.deck.track.loaded.at);
    // SLIP turned on while that loop plays: the loop is not slip's
    const late = commandWith(slipOn(plain), &marks, .reloop);
    try testing.expectEqual(@as(?Cut, null), late.cut);
    try testing.expectEqual(@as(?Away, null), awayOf(slipOn(plain)));
    // a stopped deck: its loop of beats holds nothing away
    const stopped = beatLoopPad(slipOn(longTrack()), &marks, 0);
    try testing.expect(stopped.deck.track.loaded.loop == .looping);
    try testing.expectEqual(@as(?Away, null), awayOf(stopped.deck));
}

test "with SLIP on a hot cue's pad holds a playing deck on its point's side for as long as it is held, and let go the deck is where it would have been; a jump that still waits for its beat at the let-go is not made" {
    var marks = marksWith(&.{.{ 0, 4000 }});
    var deck = slipOn(playingAt384());
    const down = padDown(deck, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), down.cut);
    try testing.expectEqual(Position{ .frame = 4000 }, down.deck.track.loaded.at);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 384 }, .key = .hotCue(0) }), awayOf(down.deck));
    // the deck plays on from the point, its transport playing: no key sounds it
    try testing.expectEqual(Preview.none, previewOf(down.deck));
    deck = down.deck;
    _ = renderBlocks(&deck, 4);
    try testing.expectEqual(Position{ .frame = 4000 + 4 * block_frames }, deck.track.loaded.at);
    // another pad's let-go is not its
    try testing.expectEqual(deck, padUp(deck, &marks, 1).deck);
    const up = padUp(deck, &marks, 0);
    try testing.expectEqual(@as(?Cut, .slip), up.cut);
    try testing.expectEqual(Position{ .frame = 384 + 4 * block_frames }, up.deck.track.loaded.at);
    try testing.expectEqual(@as(?Away, null), awayOf(up.deck));
    try testing.expectEqual(Transport.playing, up.deck.track.loaded.transport);
    // the cue point went with the deck to the point, as without slip
    try testing.expectEqual(@as(u32, 4000), up.deck.track.loaded.cue);

    // QUANTIZE on, a beat of 256 frames: the press waits for the beat at 512, and let go
    // before it the deck plays on as it was, no cut and no jump
    marks.grid = marksAt(256).grid;
    const waits = padDown(slipOn(quantized(playingAt384())), &marks, 0, false);
    try testing.expect(waits.deck.track.loaded.waiting != null);
    try testing.expectEqual(@as(?Cut, null), waits.cut);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 384 }, .key = .hotCue(0) }), awayOf(waits.deck));
    const early = padUp(waits.deck, &marks, 0);
    try testing.expectEqual(@as(?Cut, null), early.cut);
    // another mode's key while the pad is held and its jump waits: as the pad's let-go
    const chosen = commandWith(waits.deck, &marks, .{ .pad_mode = .beat_loop });
    var as_let_go = early;
    as_let_go.deck.pads = .beat_loop;
    try testing.expectEqual(as_let_go, chosen);
    try testing.expectEqual(@as(?Waiting, null), early.deck.track.loaded.waiting);
    try testing.expectEqual(@as(?Away, null), awayOf(early.deck));
    try testing.expectEqual(Position{ .frame = 384 }, early.deck.track.loaded.at);

    // a stopped deck: the pad sounds it from the point as without slip
    const sounded = padDown(slipOn(longTrack()), &marks, 0, false);
    try testing.expectEqual(@as(?Away, null), awayOf(sounded.deck));
    try testing.expectEqual(Preview{ .how = .held, .by = .hotCue(0) }, previewOf(sounded.deck));
}

test "a SLIP LOOP pad, whatever SLIP is: a loop of its beats for as long as it is held, the motor going on underneath, and let go the deck leaves the loop, still set, and is where it would have been; a pad pressed meanwhile has the hold; refused on a deck that is empty or not playing, and with no grid of" {
    const marks = marksAt(256);
    var deck = playingAt384();
    const down = padIn(deck, &marks, .slip_loop, slipPad(0));
    try testing.expectEqual(@as(?Refused, null), down.refused);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 640 } }, down.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 384 }, .loop = true, .key = .slipLoop(0) }), awayOf(down.deck));
    deck = down.deck;
    _ = renderBlocks(&deck, 3);
    try testing.expectEqual(Position{ .frame = 512 }, deck.track.loaded.at);
    // the pad of half a beat, pressed while the first is held: a new loop from where the
    // deck is, and the hold is its
    const half = padIn(deck, &marks, .slip_loop, slipPad(-1));
    try testing.expectEqual(Loop{ .looping = .{ .in = 512, .out = 640 } }, half.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 768 }, .loop = true, .key = .slipLoop(-1) }), awayOf(half.deck));
    deck = half.deck;
    // the first pad let go: nothing
    try testing.expectEqual(deck, commandWith(deck, &marks, .{ .pad_up = slipPad(0) }).deck);
    _ = renderBlocks(&deck, 2);
    const up = commandWith(deck, &marks, .{ .pad_up = slipPad(-1) });
    try testing.expectEqual(@as(?Cut, .slip), up.cut);
    try testing.expectEqual(Loop{ .set = .{ .in = 512, .out = 640 } }, up.deck.track.loaded.loop);
    try testing.expectEqual(Position{ .frame = 768 + 2 * block_frames }, up.deck.track.loaded.at);
    try testing.expectEqual(@as(?Away, null), awayOf(up.deck));

    // RELOOP/EXIT while the pad is held: the loop is left, the deck back, and the pad holds
    // nothing more
    const exited = commandWith(down.deck, &marks, .reloop);
    try testing.expectEqual(@as(?Away, null), awayOf(exited.deck));
    try testing.expectEqual(exited.deck, commandWith(exited.deck, &marks, .{ .pad_up = slipPad(0) }).deck);

    // refused, and nothing changed
    const playing = playingAt384();
    inline for (.{
        .{ D.Deck{}, &marks, Refused.no_track },
        .{ longTrack(), &marks, Refused.must_play },
        .{ playing, &no_marks, Refused.no_grid },
    }) |case| {
        const refused = padIn(case[0], case[1], .slip_loop, slipPad(0));
        try testing.expectEqual(@as(?Refused, case[2]), refused.refused);
        var as_it_was: D.Deck = case[0];
        as_it_was.pads = .slip_loop;
        try testing.expectEqual(as_it_was, refused.deck);
    }
}

test "slip's place goes round a loop that is not slip's, and waits for the last of what holds the deck away; SLIP turned off meanwhile changes nothing of it; CUE ends it with no return; it rests on the track's end" {
    const marks = marksAt(256);
    // a loop made with SLIP off, 384 to 640, then SLIP on and a hand on the record: the
    // motor would have gone round the loop
    var deck = slipOn(beatLoopPad(playingAt384(), &marks, 0).deck);
    var h = handAt(&deck, 0);
    _ = h.block_(&deck, 0);
    h.press(&deck, 1 * ms, true);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 512 }, .hand = true }), awayOf(deck));
    var wake: u64 = 4 * ms;
    for (0..5) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    // 512 and five blocks, round 384 to 640: 384 + (768 mod 256) = 384
    try testing.expectEqual(Position{ .frame = 384 }, deck.track.loaded.slip.?);
    // so the track, a short one, does not run out there, and nor does it in a rev slip
    // round that loop; round a loop that is slip's it does
    const Lights = @import("lights.zig").Of(D.View, rate);
    try testing.expect(!Lights.ending(&D.view(&deck)));
    const rev = revSlipDown(beatLoopPad(playingAt384(), &marks, 0).deck).deck;
    try testing.expect(rev.track.loaded.slip != null and !Lights.ending(&D.view(&rev)));
    try testing.expect(Lights.ending(&D.view(&revSlipDown(playingAt384()).deck)));
    for ([_]D.Deck{ beatLoopPad(slipOn(playingAt384()), &marks, 0).deck, padIn(playingAt384(), &marks, .slip_loop, slipPad(0)).deck }) |away| {
        try testing.expect(Lights.ending(&D.view(&away)));
    }

    // a loop with SLIP on, then a hot cue outside it held: the loop is left, and the pad
    // still holds the deck away; SLIP turned off meanwhile; the pad let go, the deck is back
    var pads = marksWith(&.{.{ 0, 4000 }});
    pads.grid = marks.grid;
    deck = beatLoopPad(slipOn(playingAt384()), &pads, 0).deck;
    _ = renderBlocks(&deck, 1);
    const down = padDown(deck, &pads, 0, false);
    try testing.expectEqual(Loop{ .set = .{ .in = 384, .out = 640 } }, down.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Away, .{ .under = .{ .frame = 512 }, .key = .hotCue(0) }), awayOf(down.deck));
    try testing.expectEqual(Position{ .frame = 4000 }, down.deck.track.loaded.at);
    deck = told(down.deck, .slip);
    try testing.expect(!deck.slip);
    _ = renderBlocks(&deck, 2);
    const up = padUp(deck, &pads, 0);
    try testing.expectEqual(@as(?Cut, .slip), up.cut);
    try testing.expectEqual(Position{ .frame = 512 + 2 * block_frames }, up.deck.track.loaded.at);

    // a hot cue played with SLIP off while a SLIP LOOP pad holds the deck away: the deck is
    // where the press put it, nothing underneath, and the pad's let-go finds nothing
    deck = padIn(playingAt384(), &pads, .slip_loop, slipPad(0)).deck;
    const played = padDown(deck, &pads, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), played.cut);
    try testing.expectEqual(@as(?Away, null), awayOf(played.deck));
    try testing.expectEqual(Position{ .frame = 4000 }, played.deck.track.loaded.at);
    try testing.expectEqual(played.deck, commandWith(played.deck, &pads, .{ .pad_up = slipPad(0) }).deck);

    // CUE on a deck that is away: back to the cue point and stopped, nothing underneath
    deck = beatLoopPad(slipOn(playingAt384()), &marks, 0).deck;
    _ = renderBlocks(&deck, 2);
    const cued = cueDown(deck);
    try testing.expectEqual(@as(?Cut, .cue), cued.cut);
    try testing.expectEqual(@as(?Away, null), awayOf(cued.deck));
    try testing.expectEqual(Position{ .frame = 0 }, cued.deck.track.loaded.at);

    // the place rests on the track's end: 16,384 frames, the deck looping 125 blocks more
    deck = beatLoopPad(slipOn(playingAt384()), &marks, 0).deck;
    _ = renderBlocks(&deck, 130);
    try testing.expectEqual(Position{ .frame = long_frames }, deck.track.loaded.slip.?);
    // and out of its loop the deck is put there, where the next block ends it
    deck = commandWith(deck, &marks, .reloop).deck;
    try testing.expectEqual(Position{ .frame = long_frames }, deck.track.loaded.at);
    const ended = renderBlocks(&deck, 1);
    try testing.expect(ended.ended);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
}

test "events are applied in the order sent: SHIFT down, IN, SHIFT up cuts to the loop's start; IN before SHIFT does not; SHIFT let go before TEMPO RESET resets where SHIFT held locks" {
    var deck: D.Deck = undefined;
    _ = looping(&deck);
    _ = renderBlocks(&deck, 1);
    const l = loopOf(deck);
    const cut = command_(told(deck, .{ .shift = true }), .loop_in);
    try testing.expectEqual(@as(?Cut, .reloop), cut.cut);
    try testing.expectEqual(Position{ .frame = l.in }, told(cut.deck, .{ .shift = false }).track.loaded.at);
    const kept = command_(deck, .loop_in);
    try testing.expectEqual(@as(?Cut, null), kept.cut);
    try testing.expectEqual(deck.track.loaded.at, told(told(kept.deck, .{ .shift = true }), .{ .shift = false }).track.loaded.at);

    const tempo = sliderAt(.{}, 30_000);
    try testing.expect(command_(told(tempo, .{ .shift = true }), .tempo_reset).deck.tempo.locked);
    const reset = command_(told(told(tempo, .{ .shift = true }), .{ .shift = false }), .tempo_reset).deck;
    try testing.expect(!reset.tempo.locked);
    try testing.expectEqual(@as(i32, 0), reset.tempo.ppm);
}

test "released lets go every pad the deck took as held, as the pad's own let-go does: a hot cue's that sounds a stopped deck, a SLIP LOOP's, a hot cue's with SLIP on; CUE's hold and a deck that holds none are as they were" {
    var marks = marksWith(&.{.{ 0, 3000 }});
    // a stopped deck sounding from its hot cue: back at the point and stopped
    const sounding = padDown(longTrack(), &marks, 0, false).deck;
    try testing.expectEqual(padUp(sounding, &marks, 0), commandWith(sounding, &marks, .released));
    try testing.expectEqual(@as(?Cut, .hot_cue), commandWith(sounding, &marks, .released).cut);
    // CUE held is the jog's: not let go
    const cued = cueDown(longTrack()).deck;
    try testing.expectEqual(cued, commandWith(cued, &marks, .released).deck);
    // a deck that holds no pad
    try testing.expectEqual(playingAt384(), commandWith(playingAt384(), &marks, .released).deck);
    try testing.expectEqual(D.Deck{}, commandWith(.{}, &marks, .released).deck);
    // a SLIP LOOP pad held: the loop left, still set, the deck where it would have been
    marks = marksAt(256);
    var looped = padIn(playingAt384(), &marks, .slip_loop, slipPad(0)).deck;
    _ = renderBlocks(&looped, 3);
    try testing.expectEqual(commandWith(looped, &marks, .{ .pad_up = slipPad(0) }), commandWith(looped, &marks, .released));
    try testing.expectEqual(@as(?Cut, .slip), commandWith(looped, &marks, .released).cut);
    // a hot cue's pad held with SLIP on, waiting for its beat: the jump is not made
    marks.points = marksWith(&.{.{ 0, 4000 }}).points;
    const waits = padDown(slipOn(quantized(playingAt384())), &marks, 0, false).deck;
    try testing.expect(waits.track.loaded.waiting != null);
    try testing.expectEqual(padUp(waits, &marks, 0), commandWith(waits, &marks, .released));
}

/// A turn's wake at `at_ms` with nothing else in it.
fn wakeAt(deck: D.Deck, marks: *const Marks, at_ms: u64) D.Next {
    return nextOf(deck, marks, &idle, deck_limits, .wake, at_ms * ms);
}

test "the deck times its own holds: 4 BEAT held its time from a press on a deck that was not looping is eight beats, once; let go before, the loop left before, or pressed on a looping deck, nothing comes of the hold; IN held its time is four beats from its start" {
    const marks = marksAt(256);
    const hold = description.loop_hold_ms;
    // 4 BEAT down at the clock's start on a playing deck: four beats, and the hold waits
    const four = commandWith(playingAt384(), &marks, .four_beat).deck;
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 1024 } }, four.track.loaded.loop);
    try testing.expect(four.holds.waiting());
    // a wake short of the time: nothing
    try testing.expectEqual(four, wakeAt(four, &marks, hold - 1).deck);
    // at the time: eight beats, and nothing more waits; a later wake changes nothing
    const eight = wakeAt(four, &marks, hold);
    try testing.expectEqual(@as(?Refused, null), eight.refused);
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 2048 } }, eight.deck.track.loaded.loop);
    try testing.expect(!eight.deck.holds.waiting());
    try testing.expectEqual(eight.deck, wakeAt(eight.deck, &marks, 2 * hold).deck);
    // let go before the time: four beats still
    const let_go = commandWith(four, &marks, .four_beat_up).deck;
    try testing.expect(!let_go.holds.waiting());
    try testing.expectEqual(let_go, wakeAt(let_go, &marks, hold).deck);
    // RELOOP/EXIT with the key still down: the loop is left, and the hold doubles nothing
    const left = commandWith(four, &marks, .reloop).deck;
    try testing.expectEqual(Loop{ .set = .{ .in = 384, .out = 384 + 1024 } }, left.track.loaded.loop);
    const after = wakeAt(left, &marks, hold);
    try testing.expectEqual(left.track, after.deck.track);
    try testing.expectEqual(@as(?Refused, null), after.refused);
    try testing.expect(!after.deck.holds.waiting());
    // pressed on the looping deck: doubled at the press, and no hold
    const again = commandWith(let_go, &marks, .four_beat).deck;
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 2048 } }, again.track.loaded.loop);
    try testing.expect(!again.holds.waiting());

    // IN down at the clock's start: the loop's start, and held its time four beats from it
    const in = commandWith(playingAt384(), &marks, .loop_in).deck;
    try testing.expectEqual(Loop{ .started = 384 }, in.track.loaded.loop);
    try testing.expectEqual(in, wakeAt(in, &marks, hold - 1).deck);
    const held = wakeAt(in, &marks, hold).deck;
    try testing.expectEqual(Loop{ .looping = .{ .in = 384, .out = 384 + 1024 } }, held.track.loaded.loop);
    // IN is down still: on the deck now looping the jog moves the loop's start
    try testing.expectEqual(@as(?Adjusting, .{ .end = .in }), held.track.loaded.adjusting);
    try testing.expectEqual(@as(?Adjusting, null), commandWith(held, &marks, .loop_in_up).deck.track.loaded.adjusting);
}

test "a hold is of its own press: 4 BEAT's waits no more once its loop is left, though another is begun inside the time; a hold a thread stood still past is let lapse; a load, an unload and released let go of every key, and a wake after finds nothing" {
    const marks = marksAt(256);
    const hold = description.loop_hold_ms;
    const four = commandWith(playingAt384(), &marks, .four_beat).deck;
    // out of the loop and into it again inside the time: the hold was the first loop's
    const left = commandWith(four, &marks, .reloop).deck;
    try testing.expect(!left.holds.waiting());
    const back = commandWith(left, &marks, .reloop).deck;
    try testing.expect(back.track.loaded.loop == .looping);
    try testing.expectEqual(back, wakeAt(back, &marks, hold).deck);
    // the first wake after the press twice the time on: the hold lapses, the loop as it was
    const lapsed = wakeAt(four, &marks, 2 * hold).deck;
    try testing.expect(!lapsed.holds.waiting());
    try testing.expectEqual(four.track, lapsed.track);
    const in = commandWith(playingAt384(), &marks, .loop_in).deck;
    const in_lapsed = wakeAt(in, &marks, 2 * hold).deck;
    try testing.expect(!in_lapsed.holds.waiting() and in_lapsed.holds.on(.loop_in));
    try testing.expectEqual(in.track, in_lapsed.track);
    // a load, an unload and released: no key held, and the hold's time brings nothing
    const down = commandWith(commandWith(in, &marks, .loop_out).deck, &marks, .four_beat).deck;
    try testing.expect(down.holds.waiting());
    for ([_]D.Command{ .{ .load = .{ .of = lane0, .frames = long_frames } }, .unload, .released }) |event| {
        const after = commandWith(down, &marks, event).deck;
        try testing.expectEqual(Holds{}, after.holds);
        const woken = wakeAt(after, &marks, hold);
        try testing.expectEqual(after, woken.deck);
        try testing.expectEqual(@as(?Refused, null), woken.refused);
    }
}

test "the track's marks are the deck's: a point it sets is there for its next event; its file's marks fill what it has not set and leave what it has; a load and an unload empty them" {
    var marks: TrackMarks = .{};
    var deck = play(longTrack()).deck;
    _ = renderBlocks(&deck, 3);
    const at = deck.track.loaded.at.frame;
    // the pad sets its point; pressed again a block on, the deck goes to it
    deck = D.next(deck, &marks, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0).deck;
    try testing.expectEqual(@as(?u64, at), marks.marks.points.hotCue(0));
    _ = renderBlocks(&deck, 1);
    const again = D.next(deck, &marks, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0);
    try testing.expectEqual(@as(?Cut, .hot_cue), again.cut);
    try testing.expectEqual(Position{ .frame = at }, again.deck.track.loaded.at);
    // the file's marks, read after: its point 0 gives way to the deck's, its point 1 is taken
    const file = marksWith(&.{ .{ 0, 7000 }, .{ 1, 8000 } });
    const filled = D.next(again.deck, &marks, &idle, deck_limits, .{ .marks = &file }, 0);
    try testing.expectEqual(again.deck, filled.deck);
    try testing.expectEqual(@as(?u64, at), marks.marks.points.hotCue(0));
    try testing.expectEqual(@as(?u64, 8000), marks.marks.points.hotCue(1));
    // another track, and none: no mark of this one's is left
    for ([_]D.Command{ .{ .load = .{ .of = lane0, .frames = long_frames } }, .unload }) |event| {
        var own = marks;
        _ = D.next(filled.deck, &own, &idle, deck_limits, .{ .command = event }, 0);
        try testing.expectEqual(TrackMarks{}, own);
    }
}

test "the file's marks, read late: a point the deck set then cleared stays cleared, a loop it stored keeps its place and one it stored then deleted stays out, the grid and the rest are taken; an untouched deck takes them whole; they are taken once, and an empty deck takes none" {
    var file = marksWithLoops(&.{ .{ 0, 1000, 1200 }, .{ 1, 1400, 1600 } });
    file.points.set(.{ .hot_cue = 0 }, 700, track_frames) catch unreachable;
    file.points.set(.{ .hot_cue = 1 }, 800, track_frames) catch unreachable;

    // a deck that did nothing to its marks holds its file's
    var whole: TrackMarks = .{};
    const untouched = D.next(loadedDeck(), &whole, &idle, deck_limits, .{ .marks = &file }, 0);
    try testing.expectEqual(loadedDeck(), untouched.deck);
    try testing.expectEqual(file.points, whole.marks.points);
    try testing.expectEqual(file.grid, whole.marks.grid);

    var marks: TrackMarks = .{};
    var deck: D.Deck = undefined;
    _ = looping(&deck);
    // hot cue 0 set and cleared; the loop stored: it takes place 0
    _ = D.next(deck, &marks, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0);
    try testing.expect(marks.marks.points.hotCue(0) != null);
    _ = D.next(told(deck, .{ .shift = true }), &marks, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0);
    _ = D.next(deck, &marks, &idle, deck_limits, .{ .command = .loop_store }, 0);
    var deleted = marks;
    _ = D.next(deck, &deleted, &idle, deck_limits, .{ .command = .loop_delete }, 0);

    _ = D.next(deck, &marks, &idle, deck_limits, .{ .marks = &file }, 0);
    try testing.expectEqual(@as(?u64, null), marks.marks.points.hotCue(0));
    try testing.expectEqual(@as(?u64, 800), marks.marks.points.hotCue(1));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 256, .out = 640 }), marks.marks.points.loopAt(0));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 1400, .out = 1600 }), marks.marks.points.loopAt(1));
    try testing.expectEqual(file.grid, marks.marks.grid);

    _ = D.next(deck, &deleted, &idle, deck_limits, .{ .marks = &file }, 0);
    try testing.expectEqual(@as(?points.Loop, null), deleted.marks.points.loopAt(0));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 1400, .out = 1600 }), deleted.marks.points.loopAt(1));

    // once: a point cleared after the fill does not come back with marks sent again
    _ = D.next(told(deck, .{ .shift = true }), &marks, &idle, deck_limits, .{ .command = .{ .pad = 1 } }, 0);
    const before = marks;
    _ = D.next(deck, &marks, &idle, deck_limits, .{ .marks = &file }, 0);
    try testing.expectEqual(before.marks.points, marks.marks.points);

    // a deck with no track holds no marks, and the track loaded after takes its own
    var none: TrackMarks = .{};
    const empty = D.next(.{}, &none, &idle, deck_limits, .{ .marks = &file }, 0);
    try testing.expectEqual(D.Deck{}, empty.deck);
    try testing.expectEqual(TrackMarks{}, none);

    // a load empties what the deck set and what it took, and the next track's marks fill
    _ = D.next(deck, &marks, &idle, deck_limits, .{ .command = .{ .load = .{ .of = lane0, .frames = long_frames } } }, 0);
    try testing.expectEqual(TrackMarks{}, marks);
    _ = D.next(longTrack(), &marks, &idle, deck_limits, .{ .marks = &file }, 0);
    try testing.expectEqual(file.points, marks.marks.points);
}

test "a deck's view: empty; loaded and on its cue point; CUE sounding it; playing with its levels; the tempo's lock and the slider's catch; a loop started, looping and set, by its ends; where slip's motor has gone; a stop off the cue point, by a part of a frame too" {
    try testing.expectEqual(D.View{}, D.view(&D.Deck{}));

    var deck = longTrack();
    var v = D.view(&deck);
    try testing.expectEqual(@as(?Lane, lane0), v.of);
    try testing.expectEqual(@as(u32, long_frames), v.frames);
    try testing.expect(v.on_cue and v.transport == .stopped);
    try testing.expect(!v.locked and v.caught);
    try testing.expectEqual(@as(?u32, null), v.slip);
    // CUE held on the cue point: the deck sounds, by CUE's key
    const cued = cueDown(deck).deck;
    v = D.view(&cued);
    try testing.expect(!v.on_cue and v.transport == .playing);
    // playing, with its levels
    deck = told(told(told(play(deck).deck, .slip), .{ .quantize = true }), .{ .pad_mode = .beat_jump });
    deck = told(told(deck, .{ .shift = true }), .{ .slide = 300_000 });
    _ = renderBlocks(&deck, 3);
    v = D.view(&deck);
    try testing.expect(v.transport == .playing and !v.on_cue and v.slip_on and v.quantize and v.shift);
    try testing.expectEqual(command.PadMode.beat_jump, v.pads);
    try testing.expectEqual(deck.tempo.ppm, v.tempo);
    try testing.expectEqual(deck.track.loaded.at, v.at);
    // a loop started, then looping: its state and ends
    deck = told(told(deck, .{ .shift = false }), .loop_in);
    try testing.expectEqual(LoopView{ .state = .started, .in = deck.track.loaded.loop.started }, D.view(&deck).loop);
    var looped: D.Deck = undefined;
    _ = looping(&looped);
    try testing.expectEqual(LoopView{ .state = .looping, .in = 256, .out = 640 }, D.view(&looped).loop);
    // left by RELOOP/EXIT, the loop is set and not played
    try testing.expectEqual(LoopView{ .state = .set, .in = 256, .out = 640 }, D.view(&command_(looped, .reloop).deck).loop);
    // TEMPO RESET with SHIFT locks the tempo; without, it unlocks, and a slider never read has
    // caught nothing
    const locked = command_(told(longTrack(), .{ .shift = true }), .tempo_reset).deck;
    try testing.expect(D.view(&locked).locked);
    const unlocked = D.view(&command_(told(locked, .{ .shift = false }), .tempo_reset).deck);
    try testing.expect(!unlocked.locked and !unlocked.caught);
    // a hand on a playing deck with SLIP on: where the motor has gone on to
    var slipping = told(play(longTrack()).deck, .slip);
    _ = renderBlocks(&slipping, 4);
    var h = handAt(&slipping, 0);
    _ = h.block_(&slipping, 0);
    h.press(&slipping, 1 * ms, true);
    try testing.expectEqual(@as(?u32, @intCast(slipping.track.loaded.slip.?.frame)), D.view(&slipping).slip);
    try testing.expect(D.view(&slipping).slip != null);
    // stopped on the cue's frame but a part of a frame past it: not on the cue point
    var off = longTrack();
    off.track.loaded.at = .{ .frame = off.track.loaded.cue, .part = 1 };
    try testing.expect(!D.view(&off).on_cue);
}

test "the pads' mode is the deck's: hot cues at first, chosen by a mode's key, kept across a load; a mode's key lets go every pad the deck holds as that pad's own let-go does, the mode's own key none; a pad not held, or one there is none of, is passed over" {
    var marks = marksWith(&.{.{ 0, 1000 }});
    marks.grid = marksAt(256).grid;
    var deck: D.Deck = .{};
    try testing.expectEqual(command.PadMode.hot_cue, deck.pads);
    deck = told(deck, .{ .pad_mode = .beat_jump });
    deck = told(deck, .{ .load = .{ .of = lane0, .frames = long_frames } });
    try testing.expectEqual(command.PadMode.beat_jump, deck.pads);
    try testing.expectEqual(command.PadMode.beat_jump, told(deck, .unload).pads);

    // a hot cue's pad held on a stopped deck sounds it; another mode's key lets it go
    const held = padDown(longTrack(), &marks, 0, false).deck;
    try testing.expect(previewOf(held).how == .held);
    try testing.expectEqual(held, commandWith(held, &marks, .{ .pad_mode = .hot_cue }).deck);
    const chosen = commandWith(held, &marks, .{ .pad_mode = .beat_loop });
    var let_go = padUp(held, &marks, 0);
    try testing.expectEqual(let_go.cut, chosen.cut);
    let_go.deck.pads = .beat_loop;
    try testing.expectEqual(let_go.deck, chosen.deck);
    // the pad's own let-go after it is nothing; nor is a pad there is none of, down or up
    try testing.expectEqual(chosen.deck, commandWith(chosen.deck, &marks, .{ .pad_up = 0 }).deck);
    try testing.expectEqual(chosen.deck, commandWith(chosen.deck, &marks, .{ .pad = command.pads }).deck);
    try testing.expectEqual(chosen.deck, commandWith(chosen.deck, &marks, .{ .pad_up = command.pads }).deck);

    // a slip loop's pad held, and HOT CUE's key: the loop is left as at the pad's let-go
    const looped = padIn(playingAt384(), &marks, .slip_loop, slipPad(0)).deck;
    try testing.expect(looped.track.loaded.loop == .looping);
    var up = commandWith(looped, &marks, .{ .pad_up = slipPad(0) }).deck;
    up.pads = .hot_cue;
    try testing.expectEqual(up, commandWith(looped, &marks, .{ .pad_mode = .hot_cue }).deck);

    // each mode's pads: a loop of a quarter of a beat to 32, a jump of 1, 2, 4 and 8 beats
    try testing.expectEqual(@as(i8, -2), command.PadMode.beats(0));
    try testing.expectEqual(@as(i8, 5), command.PadMode.beats(command.pads - 1));
    try testing.expectEqual(command.BeatJump{ .exp = 0, .back = true }, command.PadMode.jump(0));
    try testing.expectEqual(command.BeatJump{ .exp = 3, .back = false }, command.PadMode.jump(command.pads - 1));
}

test "the loop keys are the deck's: each is down from its press to its let-go, IN's end before OUT's for the jog, and released lets go of all of them" {
    var deck: D.Deck = .{};
    try testing.expectEqual(command.Adjust.none, deck.holds.adjust());
    deck = told(deck, .loop_out);
    try testing.expectEqual(command.Adjust.out, deck.holds.adjust());
    deck = told(deck, .loop_in);
    try testing.expectEqual(command.Adjust.in, deck.holds.adjust());
    deck = told(deck, .loop_in_up);
    try testing.expectEqual(command.Adjust.out, deck.holds.adjust());
    deck = told(told(deck, .loop_in), .four_beat);
    try testing.expect(deck.holds.waiting());
    deck = told(deck, .released);
    try testing.expectEqual(Holds{}, deck.holds);
    // a let-go of a key the deck does not hold is passed over, on an empty deck and a loaded one
    for ([_]D.Deck{ deck, loadedDeck() }) |as_it_was| {
        var after = as_it_was;
        for ([_]D.Command{ .loop_in_up, .loop_out_up, .four_beat_up }) |up| after = told(after, up);
        try testing.expectEqual(as_it_was, after);
    }
}

test "SLIP is the deck's to turn over, and QUANTIZE is set" {
    var deck: D.Deck = .{};
    try testing.expect(!deck.slip and !deck.quantize);
    deck = told(deck, .slip);
    try testing.expect(deck.slip and !deck.quantize);
    for (0..2) |_| {
        deck = told(deck, .{ .quantize = true });
        try testing.expect(deck.slip and deck.quantize);
    }
    deck = told(told(deck, .slip), .{ .quantize = false });
    try testing.expect(!deck.slip and !deck.quantize);
}

test "marks filled from a file's: the points not set and the grid when there is none; a point set and a grid held stay" {
    var mine: TrackMarks = .{};
    try mine.set(.{ .hot_cue = 0 }, 7, 1_000);
    var file: Marks = .{ .grid = .{ .tempo = 22_050 << 32 } };
    try file.points.set(.{ .hot_cue = 0 }, 9, 1_000);
    try file.points.set(.{ .hot_cue = 3 }, 30, 1_000);
    mine.fill(&file);
    try testing.expectEqual(@as(?u64, 7), mine.marks.points.hotCue(0));
    try testing.expectEqual(@as(?u64, 30), mine.marks.points.hotCue(3));
    try testing.expectEqual(grid.Grid{ .tempo = 22_050 << 32 }, mine.marks.grid);
    // a grid held is not replaced
    var with_grid: TrackMarks = .{ .marks = .{ .grid = .{ .tempo = 11_025 << 32 } } };
    with_grid.fill(&file);
    try testing.expectEqual(grid.Grid{ .tempo = 11_025 << 32 }, with_grid.marks.grid);
}

test "the file's marks do not replace what the holder set or cleared, a loop stored keeps its place, and they are taken once" {
    var file: Marks = .{};
    try file.points.set(.cue, 5, 1_000);
    try file.points.set(.{ .hot_cue = 0 }, 9, 1_000);
    try file.points.set(.{ .hot_cue = 1 }, 19, 1_000);
    try file.points.set(.{ .hot_cue = 2 }, 29, 1_000);
    try file.points.setLoop(0, 100, 200, 1_000);
    try file.points.setLoop(1, 300, 400, 1_000);

    var mine: TrackMarks = .{};
    try mine.set(.{ .hot_cue = 0 }, 7, 1_000);
    // cleared with nothing there, and set then cleared: neither comes from the file
    try mine.clear(.{ .hot_cue = 1 });
    try mine.set(.cue, 6, 1_000);
    try mine.clear(.cue);
    try mine.setLoop(0, 500, 600, 1_000);
    mine.fill(&file);
    try testing.expectEqual(@as(?u64, 7), mine.marks.points.hotCue(0));
    try testing.expectEqual(@as(?u64, null), mine.marks.points.hotCue(1));
    try testing.expectEqual(@as(?u64, 29), mine.marks.points.hotCue(2));
    try testing.expectEqual(@as(?u64, null), mine.marks.points.cuePoint());
    try testing.expectEqual(@as(?points.Loop, .{ .in = 500, .out = 600 }), mine.marks.points.loopAt(0));
    try testing.expectEqual(@as(?points.Loop, .{ .in = 300, .out = 400 }), mine.marks.points.loopAt(1));

    // once: a point cleared after the fill is not taken again, nor is anything else
    try mine.clear(.{ .hot_cue = 2 });
    const before = mine;
    var other: Marks = .{ .grid = .{ .tempo = 11_025 << 32 } };
    try other.points.set(.{ .hot_cue = 5 }, 50, 1_000);
    mine.fill(&other);
    try testing.expectEqual(before.marks.points, mine.marks.points);
    try testing.expectEqual(before.touched, mine.touched);

    // marks nobody set anything in are the file's
    var untouched: TrackMarks = .{};
    untouched.fill(&file);
    try testing.expectEqual(file.points, untouched.marks.points);
}

/// What the other deck's presses made of a set that began as `file`.
fn changed(file: *const Marks, edits: []const shared.Edit) shared.Change {
    var set: shared.Set = .{ .frames = track_frames };
    set.fill(&file.points);
    for (edits, 1..) |what, ns| _ = set.act(what, .of(.right, ns * ms), ns * ms);
    return set.change(set.touched);
}

test "another deck's change of the track's points: a loop that plays, a jump that waits and a pad held go by the point as it was, and the next press by what it is now" {
    var file = marksWithLoops(&.{.{ 0, 1024, 2048 }});
    file.points.set(.{ .hot_cue = 0 }, 700, track_frames) catch unreachable;
    const gone = changed(&file, &.{ .{ .clear = .{ .index = 0, .in = 1024, .out = 2048 } }, .{ .hot_cue = .{ .index = 0, .frame = 3000 } } });
    var marks: TrackMarks = .{};
    _ = D.next(loadedDeck(), &marks, &idle, deck_limits, .{ .marks = &file }, 0);

    // called and played round
    var looped = D.next(loadedDeck(), &marks, &idle, deck_limits, .{ .command = .{ .loop_call = .next } }, 0).deck;
    looped = play(looped).deck;
    _ = renderBlocks(&looped, 2);
    // a pad's jump that waits for its beat, and a stopped deck sounded from the pad's point
    var waits = play(told(loadedDeck(), .{ .quantize = true })).deck;
    _ = renderBlocks(&waits, 1);
    waits = D.next(waits, &marks, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0).deck;
    try testing.expect(waits.track.loaded.waiting != null);
    const held = D.next(loadedDeck(), &marks, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0).deck;
    try testing.expect(held.holds.on(.preview));

    for ([_]D.Deck{ looped, waits, held, loadedDeck() }) |deck| {
        var own = marks;
        const after = D.next(deck, &own, &idle, deck_limits, .{ .points = &gone }, 0);
        try testing.expectEqual(D.Next{ .deck = deck }, after);
        try testing.expectEqual(@as(?u64, 3000), own.marks.points.hotCue(0));
        try testing.expectEqual(@as(?points.Loop, null), own.marks.points.loopAt(0));
    }
    // let go, the deck that the pad sounded goes back to the point it was sounded from
    const back = D.next(held, &marks, &idle, deck_limits, .{ .points = &gone }, 0).deck;
    const up = D.next(back, &marks, &idle, deck_limits, .{ .command = .{ .pad_up = 0 } }, 0).deck;
    try testing.expectEqual(@as(u32, 700), up.track.loaded.at.frame);
    // and the next press goes to the point as it is now
    const again = D.next(up, &marks, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0).deck;
    try testing.expectEqual(@as(u32, 3000), again.track.loaded.at.frame);
    try testing.expectEqual(@as(?Refused, .nothing_there), D.next(up, &marks, &idle, deck_limits, .{ .command = .{ .loop_call = .next } }, 0).refused);

    // a deck with no track takes none
    var none: TrackMarks = .{};
    try testing.expectEqual(D.Next{ .deck = .{} }, D.next(.{}, &none, &idle, deck_limits, .{ .points = &gone }, 0));
    try testing.expectEqual(TrackMarks{}, none);
}

test "a press on the track's points says what it did, and one that is refused or goes to a point says nothing" {
    var marks: TrackMarks = .{ .by = .right };
    var deck: D.Deck = undefined;
    _ = looping(&deck);
    const pad = D.Event{ .command = .{ .pad = 2 } };
    const at = deck.track.loaded.at.frame;
    const set = D.next(deck, &marks, &idle, deck_limits, pad, 7 * ms);
    try testing.expectEqual(@as(?shared.Edit, .{ .hot_cue = .{ .index = 2, .frame = at } }), set.edit);
    try testing.expectEqual(shared.Stamp.of(.right, 7 * ms), marks.own[shared.hotSlot(2)]);
    try testing.expectEqual(@as(?shared.Edit, null), D.next(deck, &marks, &idle, deck_limits, pad, 8 * ms).edit);
    try testing.expectEqual(shared.Stamp.of(.right, 7 * ms), marks.own[shared.hotSlot(2)]);
    const shifted = told(deck, .{ .shift = true });
    try testing.expectEqual(@as(?shared.Edit, .{ .hot_cue = .{ .index = 2, .frame = null } }), D.next(shifted, &marks, &idle, deck_limits, pad, 9 * ms).edit);
    try testing.expectEqual(@as(?shared.Edit, null), D.next(shifted, &marks, &idle, deck_limits, pad, 9 * ms).edit);
    const l: shared.Edit.Named = .{ .index = 0, .in = 256, .out = 640 };
    try testing.expectEqual(@as(?shared.Edit, .{ .store = l }), D.next(deck, &marks, &idle, deck_limits, .{ .command = .loop_store }, 10 * ms).edit);
    try testing.expectEqual(@as(?shared.Edit, null), D.next(deck, &marks, &idle, deck_limits, .{ .command = .loop_store }, 11 * ms).edit);
    try testing.expectEqual(@as(?shared.Edit, .{ .clear = l }), D.next(deck, &marks, &idle, deck_limits, .{ .command = .loop_delete }, 12 * ms).edit);
    try testing.expectEqual(shared.Stamp.of(.right, 12 * ms), marks.own[shared.loopSlot(0)]);
    // another track's marks are still that deck's
    _ = D.next(deck, &marks, &idle, deck_limits, .{ .command = .{ .load = .{ .of = lane0, .frames = long_frames } } }, 13 * ms);
    try testing.expectEqual(TrackMarks{ .by = .right }, marks);
}

/// A loaded deck's track at frame 300 and 5 parts, its cue point frame 10, away with slip
/// under a hand, a jump waiting for its beat.
fn movable(loop: Loop) D.Playing {
    var playing = loadedDeck().track.loaded;
    playing.at = .{ .frame = 300, .part = 5 };
    playing.cue = 10;
    playing.loop = loop;
    playing.slip = .{ .frame = 900 };
    playing.waiting = .{ .beat = 50, .to = 60, .since = 0, .what = .hot_cue };
    return playing;
}

test "the move is the one writer of a deck's place: each reason's rule for the cue, a loop, slip, a jump that waits, the platter and the cut" {
    const l: sinc.Loop = .{ .in = 100, .out = 200 };
    const elsewhere: sinc.Loop = .{ .in = 400, .out = 500 };
    const Row = struct {
        why: D.Why,
        to: Position,
        loop: Loop = .{ .looping = l },
        // after it
        cue: u32 = 10,
        loop_after: Loop = .{ .looping = l },
        /// The pad that holds the deck away with slip, beside the hand.
        key: Key = .none,
        slip: bool,
        waits: bool = false,
        told: bool = true,
        cut: ?Cut,
    };
    const rows = [_]Row{
        // CUE, a preview let go: the cue and the loop stay, slip ends
        .{ .why = .cue, .to = .{ .frame = 10 }, .slip = false, .cut = .cue },
        // CUE on a stopped deck: the cue point is where the deck stands
        .{ .why = .cue_set, .to = .{ .frame = 300 }, .cue = 300, .slip = true, .cut = null },
        // a hot cue, SLIP off: the cue moves to it, a loop it is outside is left, slip ends
        .{ .why = .{ .hot_cue = .{ .point = 700, .slip_on = false } }, .to = .{ .frame = 700 }, .cue = 700, .loop_after = .{ .set = l }, .slip = false, .cut = .hot_cue },
        // SLIP on: slip stays; a point inside the loop leaves it played
        .{ .why = .{ .hot_cue = .{ .point = 150, .slip_on = true } }, .to = .{ .frame = 150 }, .cue = 150, .slip = true, .cut = .hot_cue },
        // a hot cue that waited: the place is the point less what was still to go; the
        // press holds nothing with slip, so slip ends
        .{ .why = .{ .hot_cue_waited = 700 }, .to = .{ .frame = 699, .part = 9 }, .cue = 700, .loop_after = .{ .set = l }, .slip = false, .cut = .hot_cue },
        // held away by a hot cue's pad: slip stays; the loop is judged by the point, here
        // its first frame, though the place is before it
        .{ .why = .{ .hot_cue_waited = 100 }, .to = .{ .frame = 99, .part = 9 }, .key = .hotCue(2), .cue = 100, .slip = true, .cut = .hot_cue },
        // held away by a SLIP LOOP pad: no hot cue's, slip ends
        .{ .why = .{ .hot_cue_waited = 150 }, .to = .{ .frame = 150 }, .key = .slipLoop(2), .cue = 150, .slip = false, .cut = .hot_cue },
        // SLIP off, the point in the loop: the loop is played on
        .{ .why = .{ .hot_cue = .{ .point = 150, .slip_on = false } }, .to = .{ .frame = 150 }, .cue = 150, .slip = false, .cut = .hot_cue },
        // RELOOP on a deck that loops already, or has none: the loop as it is
        .{ .why = .reloop, .to = .{ .frame = 100 }, .slip = true, .cut = .reloop },
        .{ .why = .reloop, .to = .{ .frame = 100 }, .loop = .none, .loop_after = .none, .slip = true, .cut = .reloop },
        // RELOOP: the loop set is played
        .{ .why = .reloop, .to = .{ .frame = 100 }, .loop = .{ .set = l }, .slip = true, .cut = .reloop },
        // a loop's seam: nothing but the place, and a jump that waits waits on
        .{ .why = .seam, .to = .{ .frame = 120, .part = 5 }, .slip = true, .waits = true, .cut = .reloop },
        // a loop's end moved by the jog before the deck: the jog is the loop's, the platter is not told
        .{ .why = .end_moved, .to = .{ .frame = 100 }, .slip = true, .waits = true, .told = false, .cut = .reloop },
        // CALL: the cue point the loop's start, the loop the deck's, slip ends
        .{ .why = .{ .loop_call = elsewhere }, .to = .{ .frame = 400 }, .cue = 400, .loop_after = .{ .looping = elsewhere }, .slip = false, .cut = .cue },
        // a jump of beats: the loop moves with it, slip stays
        .{ .why = .{ .jump = elsewhere }, .to = .{ .frame = 600, .part = 5 }, .loop_after = .{ .looping = elsewhere }, .slip = true, .cut = .jump },
        .{ .why = .{ .jump = null }, .to = .{ .frame = 600, .part = 5 }, .loop = .{ .set = l }, .loop_after = .{ .set = l }, .slip = true, .cut = .jump },
        // slip's return: slip ends; a cut when the place is not where the deck is
        .{ .why = .slip, .to = .{ .frame = 900 }, .slip = false, .cut = .slip },
        .{ .why = .slip, .to = .{ .frame = 300, .part = 5 }, .slip = false, .cut = null },
        // the platter's own place, a hold at rest and a scrub's counts: the place alone
        .{ .why = .platter, .to = .{ .frame = 310 }, .slip = true, .waits = true, .told = false, .cut = null },
    };
    for (rows) |row| {
        errdefer std.debug.print("the row of {s} to frame {d}\n", .{ @tagName(row.why), row.to.frame });
        var now = movable(row.loop);
        var holds: Holds = .{};
        holds.begin(.hand, .down);
        if (row.key != Key.none) holds.begin(.pad, .keyed(row.key));
        var state: platter.State = .{ .spin = .{ .ref = .{ .speed = 0, .time = .from(0), .count = 0, .frame = 0 } } };
        try testing.expectEqual(row.cut, D.move(&now, &holds, &state, &idle, row.why, row.to));
        try testing.expectEqual(row.to, now.at);
        try testing.expectEqual(row.cue, now.cue);
        try testing.expectEqual(row.loop_after, now.loop);
        try testing.expectEqual(row.slip, now.slip != null);
        // what holds a deck away ends with slip, and with nothing else
        try testing.expectEqual(row.slip, holds.away());
        try testing.expectEqual(row.waits, now.waiting != null);
        try testing.expectEqual(row.told, state == .free);
    }
}

test "a place is taken round a loop the way it goes: at or past the end forwards, as far past the start; before the start in reverse, as far before the end" {
    const l: sinc.Loop = .{ .in = 100, .out = 200 };
    const at = struct {
        fn at(frame: i64, part: i64) i64 {
            return (frame << 32) + part;
        }
    }.at;
    const round = sinc.position.round;
    try testing.expectEqual(at(199, 7), round(at(199, 7), unit, l));
    try testing.expectEqual(at(100, 0), round(at(200, 0), unit, l));
    try testing.expectEqual(at(130, 7), round(at(430, 7), unit, l));
    // before the loop: a deck playing into it
    try testing.expectEqual(at(40, 0), round(at(40, 0), unit, l));
    // a place that does not move is taken round as one going forwards
    try testing.expectEqual(at(130, 7), round(at(430, 7), 0, l));
    // in reverse, one before its start is as far before its end, less whole lengths; a place
    // before the track's first frame too; one past its end is where it is
    try testing.expectEqual(at(199, 0), round(at(99, 0), -unit, l));
    try testing.expectEqual(at(170, 0), round(at(-130, 0), -unit, l));
    try testing.expectEqual(at(100, 0), round(at(100, 0), -unit, l));
    try testing.expectEqual(at(430, 7), round(at(430, 7), -unit, l));
    // and a still one before the loop is where it is
    try testing.expectEqual(at(40, 0), round(at(40, 0), 0, l));
}

test "the move tells a held platter the place's frame, slip's return too, whose place ends with slip" {
    var now = movable(.none);
    var state: platter.State = .{ .held = .{ .anchor_count = 0, .anchor_frame = 0, .follow = 0, .by = .touch } };
    const under = now.slip.?;
    var holds: Holds = .{};
    try testing.expectEqual(@as(?Cut, .slip), D.move(&now, &holds, &state, &idle, .slip, now.slip.?));
    try testing.expectEqual(under, now.at);
    try testing.expectEqual(@as(i64, under.frame) << 32, state.held.anchor_frame);
}

test "a jog reply on a deck whose loop was left while an end was held moves no end and is no hold: the adjustment ends, and the jog is the platter's again" {
    // as a pad's jump made on its beat leaves it: out of the loop, the end still held
    var deck = play(loadedDeck()).deck;
    deck.holds.begin(.loop_in, .down);
    deck.track.loaded.loop = .{ .set = .{ .in = 100, .out = 200 } };
    deck.track.loaded.adjusting = .{ .end = .in };
    deck.platter = .{ .free = .{ .coasting = true } };
    const turned = nextOf(deck, &no_marks, &idle, deck_limits, .{ .reply = .{ .edges = .{ .moved = 3 }, .ns = 0 } }, 0);
    try testing.expectEqual(@as(?Cut, null), turned.cut);
    try testing.expectEqual(Loop{ .set = .{ .in = 100, .out = 200 } }, turned.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Adjusting, null), turned.deck.track.loaded.adjusting);
    // the turn was the loop's: the platter takes nothing of it, and a turn quick enough
    // for a hold by motion is none and is not noted
    var held = play(longTrack()).deck;
    var h = handAt(&held, 0);
    var wake: u64 = 3 * ms;
    for (0..10) |_| {
        _ = h.block_(&held, wake);
        wake += block_ns;
    }
    h.reply(&held, wake, 1, null);
    h.reply(&held, wake + 4 * ms, 1, periodFor(140));
    held.holds.begin(.loop_in, .down);
    held.track.loaded.loop = .{ .set = .{ .in = 100, .out = 200 } };
    held.track.loaded.adjusting = .{ .end = .in };
    held.platter = .{ .free = .{} };
    h.noted = null;
    h.reply(&held, wake + 5 * ms, 4, periodFor(1000));
    try testing.expectEqual(@as(?platter.Noted, null), h.noted);
    try testing.expect(held.platter == .free);
    try testing.expectEqual(@as(?Adjusting, null), held.track.loaded.adjusting);
}

test "the holds: a place for each, begun and ended alone; a hold keeps its key or the wake it began at; away is the hand, a loop, a pad or a rev slip; a deck's holds are 20 bytes" {
    var holds: Holds = .{};
    try testing.expect(!holds.away() and !holds.waiting());
    try testing.expectEqual(command.Adjust.none, holds.adjust());
    // a key of each kind comes back as it went in, with the hold's one more fact beside it
    holds.begin(.preview, .keyed(.hotCue(7)));
    try testing.expectEqual(Key.hotCue(7), holds.of(.preview).key());
    holds.begin(.pad, .keyed(.slipLoop(grid.loop_max_exp)));
    try testing.expectEqual(Key.slipLoop(grid.loop_max_exp), holds.of(.pad).key());
    holds.begin(.pad, .keyed(.slipLoop(grid.loop_min_exp)));
    try testing.expectEqual(Key.slipLoop(grid.loop_min_exp), holds.of(.pad).key());
    try testing.expect(Key.slipLoop(grid.loop_min_exp) != Key.slipLoop(grid.loop_min_exp + 1));
    try testing.expect(Key.slipLoop(grid.loop_min_exp) != Key.hotCue(0) and Key.cue != Key.hotCue(0));
    try testing.expect(holds.away() and !holds.waiting());
    // a hold that waits keeps its wake, to the last of its 14 bits
    holds.begin(.loop_in, .timed(std.math.maxInt(Holds.Ms)));
    try testing.expectEqual(@as(Holds.Ms, std.math.maxInt(Holds.Ms)), holds.of(.loop_in).since());
    try testing.expect(holds.waiting());
    try testing.expectEqual(command.Adjust.in, holds.adjust());
    // one ended leaves the others
    holds.end(.pad);
    try testing.expect(!holds.away() and holds.on(.preview) and holds.on(.loop_in));
    holds.begin(.loop_out, .down);
    holds.end(.loop_in);
    try testing.expectEqual(command.Adjust.out, holds.adjust());
    try testing.expect(!holds.waiting());
    holds.begin(.hand, .down);
    holds.begin(.loop, .down);
    holds.endAway();
    try testing.expect(!holds.away() and holds.on(.preview) and holds.on(.loop_out));
    try testing.expectEqual(20, @sizeOf(Holds));
}

test "a deck away that runs onto its track's end is away no longer: the place underneath and what held it away end together" {
    var deck = play(longTrack()).deck;
    deck.track.loaded.at = .{ .frame = long_frames - block_frames / 2 };
    deck.track.loaded.slip = .{ .frame = 100 };
    deck.holds.begin(.pad, .keyed(.hotCue(0)));
    const r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(Transport.stopped, r.deck.track.loaded.transport);
    try testing.expectEqual(@as(?Away, null), awayOf(r.deck));
}

test "a load and an unload end every hold: the key that sounds the deck and what holds it away as the loop keys" {
    var deck = play(longTrack()).deck;
    deck.track.loaded.slip = .{ .frame = 100 };
    deck.holds.begin(.preview, .keyed(.cue));
    deck.holds.begin(.hand, .down);
    deck.holds.begin(.loop, .down);
    deck.holds.begin(.pad, .keyed(.slipLoop(0)));
    deck.holds.begin(.loop_out, .down);
    try testing.expectEqual(Holds{}, command_(deck, .{ .load = .{ .of = lane0, .frames = track_frames } }).deck.holds);
    try testing.expectEqual(Holds{}, command_(deck, .unload).deck.holds);
}

test "REV turns a deck's direction, its own level: a playing deck is at the tempo's step in reverse, at once with no times, and back; the view says which; a load is forward" {
    var deck = play(told(told(longTrack(), .{ .brake_ms = 0 }), .{ .start_ms = 0 })).deck;
    deck.track.loaded.at = .{ .frame = 8000 };
    try testing.expect(!D.view(&deck).reverse);
    const turned = command_(deck, .reverse);
    try testing.expectEqual(@as(?Cut, null), turned.cut);
    deck = turned.deck;
    try testing.expect(deck.reverse and D.view(&deck).reverse);
    try testing.expectEqual(-unit, renderBlocks(&deck, 1).step);
    try testing.expectEqual(Position{ .frame = 8000 - block_frames }, deck.track.loaded.at);
    // a tempo is the same part of the step either way
    deck = sliderAt(deck, 100_000);
    try testing.expectEqual(-D.stepOf(100_000), renderBlocks(&deck, 1).step);
    deck = told(sliderAt(deck, 0), .reverse);
    try testing.expect(!deck.reverse);
    try testing.expectEqual(unit, renderBlocks(&deck, 1).step);
    try testing.expect(!command_(told(deck, .reverse), .{ .load = .{ .of = lane0, .frames = track_frames } }).deck.reverse);
    // an empty deck has the level too
    try testing.expect(told(.{}, .reverse).reverse);
}

test "with times a change of direction passes through rest and is no cut: the step falls by the brake's share a block to nothing, then goes by the start's share to the tempo's the other way" {
    var deck = play(told(told(longTrack(), .{ .brake_ms = 50 }), .{ .start_ms = 100 })).deck;
    deck.track.loaded.at = .{ .frame = 8000 };
    _ = renderBlocks(&deck, 60);
    try testing.expectEqual(unit, deck.track.loaded.motor);
    deck = told(deck, .reverse);
    var last: Step = unit;
    var down: u32 = 0;
    while (last != 0) : (down += 1) {
        const r = renderBlocks(&deck, 1);
        try testing.expectEqual(@max(0, last - perBlock(50)), r.step);
        last = r.step;
    }
    try testing.expectEqual(@as(u32, 18), down);
    var up: u32 = 0;
    while (last != -unit) : (up += 1) {
        const r = renderBlocks(&deck, 1);
        try testing.expectEqual(@max(-unit, last - perBlock(100)), r.step);
        last = r.step;
    }
    try testing.expectEqual(@as(u32, 35), up);
    // and forward again the same way
    deck = told(deck, .reverse);
    try testing.expectEqual(-unit + perBlock(50), renderBlocks(&deck, 1).step);
}

test "a deck playing in reverse onto its track's start is stopped on its first frame and says so once; PLAY there, still in reverse, stays there" {
    var deck = told(play(told(told(loadedDeck(), .{ .brake_ms = 0 }), .{ .start_ms = 0 })).deck, .reverse);
    deck.track.loaded.at = .{ .frame = 300 };
    var ends: u32 = 0;
    for (0..6) |_| ends += @intFromBool(renderBlocks(&deck, 1).ended);
    try testing.expectEqual(@as(u32, 1), ends);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(Position{ .frame = 0 }, deck.track.loaded.at);
    try testing.expect(deck.reverse);
    deck = play(deck).deck;
    try testing.expect(renderBlocks(&deck, 1).ended);
    try testing.expectEqual(Position{ .frame = 0 }, deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
}

test "CUE sounds a reversed deck forward from its cue point; a nudge bends a reversed deck's speed the hand's way" {
    var deck = told(told(told(loadedDeck(), .{ .brake_ms = 0 }), .{ .start_ms = 0 }), .reverse);
    deck = cueDown(deck).deck;
    try testing.expectEqual(unit, renderBlocks(&deck, 1).step);
    try testing.expectEqual(Position{ .frame = block_frames }, deck.track.loaded.at);
    // forward on the rim: a deck going forward faster, one in reverse slower
    try testing.expectEqual(unit + @divTrunc(unit, 25), D.bend(unit, 40_000));
    try testing.expectEqual(-unit + @divTrunc(unit, 25), D.bend(-unit, 40_000));
    try testing.expectEqual(@as(Step, 0), D.bend(0, 40_000));
}

test "in reverse the place underneath goes back with the motor, round a loop that is not slip's from its start to its end; a jump with QUANTIZE on is at once" {
    var deck = told(play(told(told(longTrack(), .{ .brake_ms = 0 }), .{ .start_ms = 0 })).deck, .reverse);
    deck.track.loaded.at = .{ .frame = 9000 };
    // a block for the motor to be at its step
    _ = renderBlocks(&deck, 1);
    deck.track.loaded.slip = .{ .frame = 5000 };
    deck.holds.begin(.pad, .keyed(.hotCue(0)));
    _ = renderBlocks(&deck, 1);
    try testing.expectEqual(@as(?Position, .{ .frame = 5000 - block_frames }), deck.track.loaded.slip);
    // round the loop the deck plays: 10 frames above its start, a block back is 118 below its end
    deck.track.loaded.at = .{ .frame = 4500 };
    deck.track.loaded.loop = .{ .looping = .{ .in = 4000, .out = 5000 } };
    deck.track.loaded.slip = .{ .frame = 4010 };
    _ = renderBlocks(&deck, 1);
    try testing.expectEqual(@as(?Position, .{ .frame = 5000 - (block_frames - 10) }), deck.track.loaded.slip);
    // QUANTIZE: forward this press would wait for its beat
    const marks = beatsAndCues();
    var playing = told(quantized(playingAt384()), .reverse);
    playing.track.loaded.at = .{ .frame = 1000 };
    // turned: its motor goes back
    _ = renderBlocks(&playing, 1);
    const pressed = padDown(playing, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), pressed.cut);
    try testing.expectEqual(@as(?Waiting, null), pressed.deck.track.loaded.waiting);
    try testing.expectEqual(Position{ .frame = 3000 }, pressed.deck.track.loaded.at);
}

/// SHIFT down and REV pressed; and REV let go.
fn revSlipDown(deck: D.Deck) D.Next {
    return command_(told(deck, .{ .shift = true }), .reverse);
}
fn revSlipUp(deck: D.Deck) D.Next {
    return command_(deck, .reverse_up);
}

test "SHIFT and REV held is rev slip, whatever SLIP is: the deck plays in reverse from where it was, at once, the place underneath going on forward; let go, the deck is on that place, a cut, forward" {
    var deck = play(longTrack()).deck;
    deck.track.loaded.at = .{ .frame = 8000 };
    _ = renderBlocks(&deck, 1);
    const from = deck.track.loaded.at;
    try testing.expect(!deck.slip);
    const down = revSlipDown(deck);
    try testing.expectEqual(@as(?Cut, null), down.cut);
    try testing.expectEqual(@as(?Refused, null), down.refused);
    deck = down.deck;
    // the direction is the deck's still: rev slip is a hold, no level
    try testing.expect(!deck.reverse and deck.holds.on(.rev_slip) and deck.holds.away());
    try testing.expectEqual(@as(?Position, from), deck.track.loaded.slip);
    try testing.expectEqual(-unit, renderBlocks(&deck, 1).step);
    _ = renderBlocks(&deck, 2);
    try testing.expectEqual(Position{ .frame = from.frame - 3 * block_frames }, deck.track.loaded.at);
    try testing.expectEqual(@as(?Position, .{ .frame = from.frame + 3 * block_frames }), deck.track.loaded.slip);
    // SHIFT let go first changes nothing: the hold is REV's
    deck = told(deck, .{ .shift = false });
    try testing.expect(deck.holds.on(.rev_slip));
    const up = revSlipUp(deck);
    try testing.expectEqual(@as(?Cut, .slip), up.cut);
    deck = up.deck;
    try testing.expect(!deck.holds.away());
    try testing.expectEqual(@as(?Position, null), deck.track.loaded.slip);
    try testing.expectEqual(Position{ .frame = from.frame + 3 * block_frames }, deck.track.loaded.at);
    try testing.expectEqual(unit, renderBlocks(&deck, 1).step);
    // REV let go with no rev slip held is nothing
    try testing.expectEqual(deck, revSlipUp(deck).deck);
}

test "REV held with SLIP on is rev slip on a deck that plays forward: back at the let-go to where it would have been, its direction forward throughout; SLIP is read at the press alone" {
    for ([_]bool{ false, true }) |turned_off| {
        var deck = told(play(longTrack()).deck, .slip);
        deck.track.loaded.at = .{ .frame = 8000 };
        _ = renderBlocks(&deck, 1);
        const from = deck.track.loaded.at.frame;
        deck = told(deck, .reverse);
        try testing.expect(!deck.reverse and deck.holds.on(.rev_slip) and D.view(&deck).rev_slip);
        try testing.expectEqual(-unit, renderBlocks(&deck, 1).step);
        try testing.expectEqual(Position{ .frame = from - block_frames }, deck.track.loaded.at);
        if (turned_off) deck = told(deck, .slip);
        _ = renderBlocks(&deck, 3);
        try testing.expectEqual(Position{ .frame = from - 4 * block_frames }, deck.track.loaded.at);
        const up = revSlipUp(deck);
        try testing.expectEqual(@as(?Cut, .slip), up.cut);
        try testing.expectEqual(Position{ .frame = from + 4 * block_frames }, up.deck.track.loaded.at);
        try testing.expect(!up.deck.reverse and !D.view(&up.deck).rev_slip);
    }
    // SLIP turned on while REV is down begins nothing: the press turned the direction
    const later = told(told(play(longTrack()).deck, .reverse), .slip);
    try testing.expect(later.reverse and !later.holds.away());
    try testing.expectEqual(later, revSlipUp(later).deck);
}

test "REV with SLIP on turns the direction of a deck in reverse, one that does not play, one a key sounds from a point and an empty one; its let-go and a PLAY while it is down do nothing more" {
    const back = told(told(play(longTrack()).deck, .reverse), .slip);
    const stopped = told(longTrack(), .slip);
    const sounding = cueDown(told(longTrack(), .slip)).deck;
    const empty = told(@as(D.Deck, .{}), .slip);
    for ([_]D.Deck{ back, stopped, sounding, empty }) |was| {
        const n = command_(was, .reverse);
        try testing.expectEqual(@as(?Refused, null), n.refused);
        try testing.expectEqual(!was.reverse, n.deck.reverse);
        try testing.expect(!n.deck.holds.on(.rev_slip) and !n.deck.holds.away());
        try testing.expectEqual(n.deck, revSlipUp(n.deck).deck);
    }
    const played = play(told(stopped, .reverse)).deck;
    try testing.expect(played.reverse and !played.holds.on(.rev_slip));
    // with SHIFT it is rev slip on a deck in reverse too
    const held = revSlipDown(back).deck;
    try testing.expect(held.reverse and held.holds.on(.rev_slip));
}

test "REV with SLIP on goes by the deck's direction while its motor still turns to it: in reverse it turns forward, forward it is rev slip, the direction forward at the let-go" {
    var deck = told(play(longTrack()).deck, .slip);
    deck.track.loaded.at = .{ .frame = 8000 };
    _ = renderBlocks(&deck, 1);
    deck.times = .{ .start_ms = 50, .brake_ms = 50, .lift_ms = deck.times.lift_ms };
    // the direction reverse, the motor forward still
    deck.reverse = true;
    _ = renderBlocks(&deck, 1);
    try testing.expect(deck.track.loaded.motor > 0);
    const forward = told(deck, .reverse);
    try testing.expect(!forward.reverse and !forward.holds.on(.rev_slip));
    // the direction forward, the motor going back still
    _ = renderBlocks(&deck, 60);
    try testing.expectEqual(-unit, deck.track.loaded.motor);
    deck.reverse = false;
    _ = renderBlocks(&deck, 1);
    try testing.expect(deck.track.loaded.motor < 0);
    deck = told(deck, .reverse);
    try testing.expect(!deck.reverse and deck.holds.on(.rev_slip));
    deck = revSlipUp(deck).deck;
    _ = renderBlocks(&deck, 60);
    try testing.expect(!deck.reverse);
    try testing.expectEqual(unit, deck.track.loaded.motor);
}

test "rev slip is refused on a deck that does not play, one a key sounds from a point, and an empty one; REV alone with SHIFT up is the direction; released ends a rev slip" {
    try testing.expectEqual(@as(?Refused, .must_play), revSlipDown(longTrack()).refused);
    try testing.expectEqual(@as(?Refused, .no_track), revSlipDown(.{}).refused);
    try testing.expectEqual(@as(?Refused, .must_play), revSlipDown(cueDown(longTrack()).deck).refused);
    try testing.expect(!revSlipDown(longTrack()).deck.reverse and !revSlipDown(longTrack()).deck.holds.on(.rev_slip));
    var deck = play(longTrack()).deck;
    deck.track.loaded.at = .{ .frame = 8000 };
    _ = renderBlocks(&deck, 1);
    deck = revSlipDown(deck).deck;
    _ = renderBlocks(&deck, 2);
    const lost = command_(deck, .released);
    try testing.expectEqual(@as(?Cut, .slip), lost.cut);
    try testing.expect(!lost.deck.holds.on(.rev_slip));
    try testing.expectEqual(Position{ .frame = 8000 + 3 * block_frames }, lost.deck.track.loaded.at);
}

test "rev slip on a deck in reverse plays it forward, the place underneath going back; CUE in a rev slip ends it with slip; at the track's start a deck in rev slip rests on its first frame, ends nothing, and is back on its place at the let-go" {
    var deck = told(play(longTrack()).deck, .reverse);
    deck.track.loaded.at = .{ .frame = 8000 };
    _ = renderBlocks(&deck, 1);
    const from = deck.track.loaded.at.frame;
    deck = revSlipDown(deck).deck;
    try testing.expectEqual(unit, renderBlocks(&deck, 1).step);
    try testing.expectEqual(Position{ .frame = from + block_frames }, deck.track.loaded.at);
    try testing.expectEqual(@as(?Position, .{ .frame = from - block_frames }), deck.track.loaded.slip);
    // CUE: back to the cue point, stopped, and nothing holds the deck away
    const cued = nextOf(deck, &no_marks, &idle, deck_limits, .{ .reply = .{ .pressed = .{ .cue = true }, .ns = 0 } }, 0);
    try testing.expectEqual(@as(?Cut, .cue), cued.cut);
    try testing.expect(!cued.deck.holds.away());
    try testing.expectEqual(@as(?Cut, null), revSlipUp(cued.deck).cut);
    // the start
    var early = play(longTrack()).deck;
    early.track.loaded.at = .{ .frame = 200 };
    _ = renderBlocks(&early, 1);
    early = revSlipDown(early).deck;
    var ends: u32 = 0;
    for (0..6) |_| ends += @intFromBool(renderBlocks(&early, 1).ended);
    try testing.expectEqual(@as(u32, 0), ends);
    try testing.expectEqual(Transport.playing, early.track.loaded.transport);
    try testing.expectEqual(Position{ .frame = 0 }, early.track.loaded.at);
    const back = revSlipUp(early);
    try testing.expectEqual(@as(?Cut, .slip), back.cut);
    try testing.expectEqual(Position{ .frame = 200 + 7 * block_frames }, back.deck.track.loaded.at);
    // the end: a deck in reverse, in rev slip, is heard forward onto it, and rests there
    var late = told(play(longTrack()).deck, .reverse);
    late.track.loaded.at = .{ .frame = long_frames - 200 };
    _ = renderBlocks(&late, 1);
    late = revSlipDown(late).deck;
    ends = 0;
    for (0..6) |_| ends += @intFromBool(renderBlocks(&late, 1).ended);
    try testing.expectEqual(@as(u32, 0), ends);
    try testing.expectEqual(Transport.playing, late.track.loaded.transport);
    const forth = revSlipUp(late);
    try testing.expectEqual(@as(?Cut, .slip), forth.cut);
    try testing.expectEqual(Position{ .frame = long_frames - 200 - 7 * block_frames }, forth.deck.track.loaded.at);
}

test "the place underneath of a deck that is still is taken into the loop the deck plays, as a going one's" {
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 3128 };
    deck.track.loaded.loop = .{ .looping = .{ .in = 3128, .out = 4152 } };
    deck.track.loaded.slip = .{ .frame = 6320 };
    deck.holds.begin(.pad, .keyed(.hotCue(0)));
    _ = renderBlocks(&deck, 1);
    try testing.expectEqual(@as(?Position, .{ .frame = 3248 }), deck.track.loaded.slip);
}

test "PLAY in a rev slip ends it: the deck is on its place underneath and stops there, and a key that then sounds it from a point sounds it forward" {
    var deck = play(longTrack()).deck;
    deck.track.loaded.at = .{ .frame = 8000 };
    _ = renderBlocks(&deck, 1);
    deck = revSlipDown(deck).deck;
    _ = renderBlocks(&deck, 2);
    const stopped = play(told(deck, .{ .shift = false }));
    try testing.expectEqual(@as(?Cut, .slip), stopped.cut);
    try testing.expect(!stopped.deck.holds.on(.rev_slip) and !stopped.deck.holds.away());
    deck = stopped.deck;
    try testing.expectEqual(@as(Step, 0), renderBlocks(&deck, 1).step);
    try testing.expectEqual(Position{ .frame = 8000 + 3 * block_frames }, deck.track.loaded.at);
    // REV let go after it is nothing
    try testing.expectEqual(deck, revSlipUp(deck).deck);
    // CUE sets the cue point here, and pressed again sounds the deck from it
    deck = cueDown(cueUp(cueDown(deck).deck).deck).deck;
    try testing.expect(deck.holds.on(.preview) and !deck.holds.on(.rev_slip));
    try testing.expectEqual(unit, renderBlocks(&deck, 1).step);
}

test "a jump on a deck that travels backward is at once, whatever its direction says: in a rev slip, and while a deck turned forward still goes back; a jump that waits when a rev slip begins is made at the next block and ends the rev slip" {
    const marks = beatsAndCues();
    // a rev slip on a forward deck
    var turned = quantized(playingAt384());
    turned.track.loaded.at = .{ .frame = 4510 };
    turned = revSlipDown(turned).deck;
    const in_rev_slip = padDown(turned, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), in_rev_slip.cut);
    try testing.expectEqual(@as(?Waiting, null), in_rev_slip.deck.track.loaded.waiting);
    try testing.expectEqual(Position{ .frame = 3000 }, in_rev_slip.deck.track.loaded.at);
    try testing.expect(!in_rev_slip.deck.holds.on(.rev_slip));
    // and on a deck in reverse, heard forward: at once too, and the next block is the motor's
    var forward = told(quantized(playingAt384()), .reverse);
    forward.track.loaded.at = .{ .frame = 4510 };
    _ = renderBlocks(&forward, 1);
    forward = padDown(revSlipDown(forward).deck, &marks, 0, false).deck;
    try testing.expectEqual(@as(?Waiting, null), forward.track.loaded.waiting);
    try testing.expectEqual(Position{ .frame = 3000 }, forward.track.loaded.at);
    try testing.expectEqual(-unit, renderBlocks(&forward, 1).step);
    // a deck started in reverse whose motor still rests goes by its direction
    var starting = told(told(quantized(longTrack()), .{ .start_ms = 300 }), .reverse);
    starting.track.loaded.at = .{ .frame = 4510 };
    starting = play(starting).deck;
    try testing.expectEqual(@as(?Waiting, null), padDown(starting, &marks, 0, false).deck.track.loaded.waiting);
    // a deck in reverse turned forward: its motor still goes back for the brake's time
    var turning = told(told(quantized(playingAt384()), .{ .brake_ms = 50 }), .reverse);
    turning.track.loaded.at = .{ .frame = 8000 };
    _ = renderBlocks(&turning, 30);
    try testing.expectEqual(-unit, turning.track.loaded.motor);
    turning = told(turning, .reverse);
    try testing.expect(!turning.reverse);
    const back = padDown(turning, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), back.cut);
    try testing.expectEqual(@as(?Waiting, null), back.deck.track.loaded.waiting);
    try testing.expectEqual(Position{ .frame = 3000 }, back.deck.track.loaded.at);
    // a jump that waits, and then a rev slip
    var waiting = padDown(quantized(playingAt384()), &marks, 0, false).deck;
    try testing.expect(waiting.track.loaded.waiting != null);
    waiting = revSlipDown(waiting).deck;
    const made_ = renderBlocks(&waiting, 1);
    try testing.expect(made_.taken != null);
    try testing.expectEqual(@as(?Waiting, null), waiting.track.loaded.waiting);
    try testing.expect(!waiting.holds.on(.rev_slip));
    try testing.expectEqual(unit, made_.step);
    try testing.expectEqual(Position{ .frame = 3000 + block_frames }, waiting.track.loaded.at);
}

test "a change of the tempo on a deck playing in reverse is at once, an exact step, as forward" {
    var deck = told(play(told(longTrack(), .{ .start_ms = 300 })).deck, .reverse);
    deck.track.loaded.at = .{ .frame = 16_000 };
    _ = renderBlocks(&deck, 120);
    try testing.expectEqual(-unit, deck.track.loaded.motor);
    deck = sliderAt(deck, 80_000);
    const moved_ = renderBlocks(&deck, 1);
    try testing.expectEqual(-D.stepOf(80_000), moved_.step);
    try testing.expect(!moved_.deck.track.loaded.slid);
}

test "a hand let go of a deck in rev slip spins it to the rev slip's speed, the motor's the other way" {
    var deck = play(told(longTrack(), .{ .lift_ms = 50 })).deck;
    deck.track.loaded.at = .{ .frame = 12_000 };
    var h = handAt(&deck, 0);
    _ = h.block_(&deck, 0);
    deck = revSlipDown(deck).deck;
    h.press(&deck, 1 * ms, true);
    try testing.expect(deck.platter == .held);
    var wake: u64 = 4 * ms;
    for (0..10) |_| {
        _ = h.block_(&deck, wake);
        wake += block_ns;
    }
    h.press(&deck, wake, false);
    try testing.expect(deck.platter == .spin);
    var last: Rendered = undefined;
    for (0..40) |_| {
        last = h.block_(&deck, wake);
        wake += block_ns;
    }
    try testing.expectEqual(-unit, last.step);
    try testing.expect(deck.platter == .free);
    // a rev slip begun under a hand is one too: the hand has the deck
    h.press(&deck, wake, true);
    deck = revSlipUp(deck).deck;
    const under = revSlipDown(deck);
    try testing.expectEqual(@as(?Refused, null), under.refused);
    try testing.expect(under.deck.holds.on(.rev_slip) and under.deck.platter == .held);
}

/// A SEARCH key going down and coming up at `at_ms` on the turn's clock.
fn searchDown(deck: D.Deck, marks: *const Marks, way: command.Search, at_ms: u64) D.Next {
    return nextOf(deck, marks, &idle, deck_limits, .{ .command = .{ .search = way } }, at_ms * ms);
}
fn searchUp(deck: D.Deck, marks: *const Marks, way: command.Search, at_ms: u64) D.Next {
    return nextOf(deck, marks, &idle, deck_limits, .{ .command = .{ .search_up = way } }, at_ms * ms);
}

/// A SEARCH key tapped: down, and up 100 ms later.
fn tap(deck: D.Deck, marks: *const Marks, way: command.Search) D.Next {
    return searchUp(searchDown(deck, marks, way, 1000).deck, marks, way, 1100);
}

/// A track of `frames` frames, loaded.
fn trackOf(frames: u32) D.Deck {
    return command_(.{}, .{ .load = .{ .of = lane0, .frames = frames } }).deck;
}

test "a SEARCH key tapped on a playing deck is a jump of four of the grid's beats, a cut, the part of a frame kept, and back the same; the press alone moves nothing and waits its time" {
    const marks = marksAt(300);
    var deck = playingAt384();
    deck.track.loaded.at.part = 7;
    const down = searchDown(deck, &marks, .forward, 1000);
    try testing.expectEqual(@as(?Cut, null), down.cut);
    try testing.expectEqual(deck.track.loaded.at, down.deck.track.loaded.at);
    try testing.expect(down.deck.holds.on(.search_forward) and down.deck.holds.waiting());
    const up = searchUp(down.deck, &marks, .forward, 1100);
    try testing.expectEqual(@as(?Cut, .jump), up.cut);
    try testing.expectEqual(Position{ .frame = 384 + 4 * 300, .part = 7 }, up.deck.track.loaded.at);
    try testing.expect(!up.deck.holds.on(.search_forward) and !up.deck.holds.waiting());
    const back = tap(up.deck, &marks, .back);
    try testing.expectEqual(@as(?Cut, .jump), back.cut);
    try testing.expectEqual(Position{ .frame = 384, .part = 7 }, back.deck.track.loaded.at);
}

test "a tap on a playing deck whose track has no grid is two seconds; a tap is held to the track's ends" {
    var deck = play(trackOf(400_000)).deck;
    deck.track.loaded.at = .{ .frame = 100_000 };
    const on = tap(deck, &no_marks, .forward);
    try testing.expectEqual(Position{ .frame = 100_000 + 2 * 44_100 }, on.deck.track.loaded.at);
    try testing.expectEqual(Position{ .frame = 100_000 }, tap(on.deck, &no_marks, .back).deck.track.loaded.at);
    deck.track.loaded.at = .{ .frame = 399_000, .part = 9 };
    try testing.expectEqual(Position{ .frame = 399_999 }, tap(deck, &no_marks, .forward).deck.track.loaded.at);
    deck.track.loaded.at = .{ .frame = 1000, .part = 9 };
    try testing.expectEqual(Position{ .frame = 0 }, tap(deck, &no_marks, .back).deck.track.loaded.at);
}

test "a tap on a paused deck is one step of a hundred and fiftieth of a second, no cut; with SHIFT a tap is twenty seconds, playing or paused" {
    const marks = marksAt(300);
    var deck = trackOf(2_000_000);
    deck.track.loaded.at = .{ .frame = 100_000 };
    const step_ = tap(deck, &marks, .forward);
    try testing.expectEqual(@as(?Cut, null), step_.cut);
    try testing.expectEqual(Position{ .frame = 100_294 }, step_.deck.track.loaded.at);
    try testing.expectEqual(Position{ .frame = 100_000 }, tap(step_.deck, &marks, .back).deck.track.loaded.at);
    const large = tap(told(deck, .{ .shift = true }), &marks, .forward);
    try testing.expectEqual(@as(?Cut, null), large.cut);
    try testing.expectEqual(Position{ .frame = 100_000 + 20 * 44_100 }, large.deck.track.loaded.at);
    var playing = play(deck).deck;
    playing = told(playing, .{ .shift = true });
    const far_ = tap(playing, &marks, .forward);
    try testing.expectEqual(@as(?Cut, .jump), far_.cut);
    try testing.expectEqual(Position{ .frame = 100_000 + 20 * 44_100 }, far_.deck.track.loaded.at);
    try testing.expectEqual(Position{ .frame = 100_000 }, tap(far_.deck, &marks, .back).deck.track.loaded.at);
}

test "a SEARCH key held its time is no tap: its let-go moves nothing, with a wake between or none; released ends the hold, and the let-go after it is nothing" {
    const marks = marksAt(300);
    const deck = playingAt384();
    const hold: u64 = description.search.hold_ms;
    const down = searchDown(deck, &marks, .back, 1000).deck;
    // a wake before its time leaves it waiting; one at its time makes it a hold
    const early = nextOf(down, &marks, &idle, deck_limits, .wake, (1000 + hold - 1) * ms).deck;
    try testing.expect(early.holds.waiting());
    try testing.expectEqual(@as(?Cut, .jump), searchUp(early, &marks, .back, 1000 + hold - 1).cut);
    const held = nextOf(down, &marks, &idle, deck_limits, .wake, (1000 + hold) * ms).deck;
    try testing.expect(held.holds.on(.search_back) and !held.holds.waiting());
    const up = searchUp(held, &marks, .back, 1000 + hold + 50);
    try testing.expectEqual(@as(?Cut, null), up.cut);
    try testing.expectEqual(deck.track.loaded.at, up.deck.track.loaded.at);
    try testing.expect(!up.deck.holds.on(.search_back));
    // no wake between: the let-go reads the time itself
    const late = searchUp(down, &marks, .back, 1000 + hold);
    try testing.expectEqual(deck.track.loaded.at, late.deck.track.loaded.at);
    // the other key's let-go is not this one's
    try testing.expect(searchUp(down, &marks, .forward, 1100).deck.holds.on(.search_back));
    // released
    const lost = command_(down, .released).deck;
    try testing.expect(!lost.holds.on(.search_back));
    try testing.expectEqual(deck.track.loaded.at, searchUp(lost, &marks, .back, 1100).deck.track.loaded.at);
}

test "a tap takes the loop the deck plays with it, and is refused where the loop would leave the track; a SEARCH key is refused on an empty deck, on a scrubbing one and while the jog moves a loop's end" {
    const marks = marksAt(300);
    var deck = playingAt384();
    deck.track.loaded.loop = .{ .looping = .{ .in = 300, .out = 900 } };
    const on = tap(deck, &marks, .forward);
    try testing.expectEqual(Position{ .frame = 384 + 1200 }, on.deck.track.loaded.at);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1500, .out = 2100 } }, on.deck.track.loaded.loop);
    const back = tap(deck, &marks, .back);
    try testing.expectEqual(@as(?Refused, .out_of_track), back.refused);
    try testing.expectEqual(deck.track.loaded.at, back.deck.track.loaded.at);
    try testing.expectEqual(deck.track.loaded.loop, back.deck.track.loaded.loop);
    // SHIFT: the loop goes twenty seconds with the deck, which this track has not
    try testing.expectEqual(@as(?Refused, .out_of_track), tap(told(deck, .{ .shift = true }), &marks, .forward).refused);
    // an empty deck: the press is refused and holds nothing
    const empty = searchDown(.{}, &marks, .forward, 1000);
    try testing.expectEqual(@as(?Refused, .no_track), empty.refused);
    try testing.expect(!empty.deck.holds.on(.search_forward));
    // LOOP IN held on a looping deck: the jog moves the loop's start, and the keys are not built to
    const adjusting = commandWith(deck, &marks, .loop_in).deck;
    try testing.expect(adjusting.holds.adjust() == .in);
    try testing.expectEqual(@as(?Refused, .moved), tap(adjusting, &marks, .forward).refused);
}

test "a paused deck's step leaves the loop the deck plays where it is; a tap leaves a loop that is set and not played; a tempo's grid with no beat's place is a grid" {
    const marks = marksAt(300);
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 450 };
    deck.track.loaded.loop = .{ .looping = .{ .in = 0, .out = 1200 } };
    const on = tap(deck, &marks, .forward);
    try testing.expectEqual(Position{ .frame = 744 }, on.deck.track.loaded.at);
    try testing.expectEqual(deck.track.loaded.loop, on.deck.track.loaded.loop);
    const back = tap(deck, &marks, .back);
    try testing.expectEqual(@as(?Refused, null), back.refused);
    try testing.expectEqual(Position{ .frame = 156 }, back.deck.track.loaded.at);
    // set, not played: it stays set and where it is
    var set = playingAt384();
    set.track.loaded.loop = .{ .set = .{ .in = 300, .out = 900 } };
    try testing.expectEqual(set.track.loaded.loop, tap(set, &marks, .forward).deck.track.loaded.loop);
    // a tempo alone: four of its beats, not the two seconds of a track with none
    const tempo: Marks = .{ .grid = .{ .tempo = @as(u64, 300) << 32 } };
    try testing.expectEqual(Position{ .frame = 384 + 1200 }, tap(playingAt384(), &tempo, .forward).deck.track.loaded.at);
}

test "a tap's loop may land on the track's first frame and end on its last, and no further; a deck at rest past its end taps back from its last frame" {
    const marks = marksAt(300);
    var deck = play(trackOf(3000)).deck;
    deck.track.loaded.at = .{ .frame = 1300 };
    deck.track.loaded.loop = .{ .looping = .{ .in = 1200, .out = 1800 } };
    const first = tap(deck, &marks, .back);
    try testing.expectEqual(Loop{ .looping = .{ .in = 0, .out = 600 } }, first.deck.track.loaded.loop);
    const last = tap(deck, &marks, .forward);
    try testing.expectEqual(Loop{ .looping = .{ .in = 2400, .out = 3000 } }, last.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Refused, .out_of_track), tap(last.deck, &marks, .forward).refused);
    // a frame shorter, the loop would end past the track
    var short = deck;
    short.track.loaded.frames = 2999;
    try testing.expectEqual(@as(?Refused, .out_of_track), tap(short, &marks, .forward).refused);
    // at rest past the end
    var ended = play(trackOf(3000)).deck;
    ended.track.loaded.at = .{ .frame = 3000 };
    try testing.expectEqual(Position{ .frame = 2999 - 1200 }, tap(ended, &marks, .back).deck.track.loaded.at);
}

test "each SEARCH key is held and timed alone: a wake makes each a hold, released and a load end both, a second press times the key anew, and SHIFT is read when the key comes up; a scrubbing deck's tap is refused" {
    const marks = marksAt(300);
    const deck = playingAt384();
    const hold: u64 = description.search.hold_ms;
    var both = searchDown(deck, &marks, .forward, 1000).deck;
    both = searchDown(both, &marks, .back, 1000).deck;
    const held = nextOf(both, &marks, &idle, deck_limits, .wake, (1000 + hold) * ms).deck;
    try testing.expect(held.holds.on(.search_forward) and held.holds.on(.search_back) and !held.holds.waiting());
    try testing.expectEqual(deck.track.loaded.at, searchUp(held, &marks, .forward, 1400).deck.track.loaded.at);
    const lost = command_(both, .released).deck;
    try testing.expect(!lost.holds.on(.search_forward) and !lost.holds.on(.search_back));
    const loaded = command_(both, .{ .load = .{ .of = lane0, .frames = long_frames } }).deck;
    try testing.expect(!loaded.holds.on(.search_forward) and !loaded.holds.on(.search_back));
    // pressed again with no let-go seen: timed from the second press
    const again = searchDown(searchDown(deck, &marks, .forward, 1000).deck, &marks, .forward, 1000 + hold);
    try testing.expectEqual(@as(?Cut, .jump), searchUp(again.deck, &marks, .forward, 1000 + hold + 100).cut);
    // SHIFT down after the press: the large jump; up before the let-go: the beats
    const down = searchDown(told(deck, .{ .shift = true }), &marks, .forward, 1000).deck;
    try testing.expectEqual(Position{ .frame = 384 + 1200 }, searchUp(told(down, .{ .shift = false }), &marks, .forward, 1100).deck.track.loaded.at);
    var huge = play(trackOf(2_000_000)).deck;
    huge.track.loaded.at = .{ .frame = 100_000 };
    huge = searchDown(huge, &marks, .forward, 1000).deck;
    try testing.expectEqual(Position{ .frame = 100_000 + 20 * 44_100 }, searchUp(told(huge, .{ .shift = true }), &marks, .forward, 1100).deck.track.loaded.at);
    // a scrub
    var scrubbing = deck;
    scrubbing.platter = .{ .scrub = .{ .last = 0 } };
    const refused = tap(scrubbing, &marks, .forward);
    try testing.expectEqual(@as(?Refused, .moved), refused.refused);
    try testing.expectEqual(deck.track.loaded.at, refused.deck.track.loaded.at);
}

test "a paused deck stepped to or past the end of the loop it plays leaves the loop, still set, and plays from where it was put; with SHIFT its loop goes with it; a step back onto the track's first frame keeps its part" {
    const marks = marksAt(300);
    var deck = longTrack();
    deck.track.loaded.at = .{ .frame = 1100 };
    deck.track.loaded.loop = .{ .looping = .{ .in = 0, .out = 1200 } };
    const out = tap(deck, &marks, .forward).deck;
    try testing.expectEqual(Position{ .frame = 1394 }, out.track.loaded.at);
    try testing.expectEqual(Loop{ .set = .{ .in = 0, .out = 1200 } }, out.track.loaded.loop);
    var played = play(out).deck;
    _ = renderBlocks(&played, 1);
    try testing.expectEqual(Position{ .frame = 1394 + block_frames }, played.track.loaded.at);
    // SHIFT on a paused deck: twenty seconds, the loop with it
    var huge = trackOf(2_000_000);
    huge.track.loaded.at = .{ .frame = 100_100 };
    huge.track.loaded.loop = .{ .looping = .{ .in = 100_000, .out = 101_200 } };
    const far_ = tap(told(huge, .{ .shift = true }), &marks, .forward).deck;
    try testing.expectEqual(Position{ .frame = 100_100 + 882_000 }, far_.track.loaded.at);
    try testing.expectEqual(Loop{ .looping = .{ .in = 100_000 + 882_000, .out = 101_200 + 882_000 } }, far_.track.loaded.loop);
    // exactly onto the first frame
    var early = longTrack();
    early.track.loaded.at = .{ .frame = 294, .part = 7 };
    try testing.expectEqual(Position{ .frame = 0, .part = 7 }, tap(early, &marks, .back).deck.track.loaded.at);
}

test "a tap whose beats land past every track is held to the track's last frame, as a jump of beats is" {
    const far_marks: Marks = .{ .grid = .{ .grid = grid.Anchors.of(&.{ 0, std.math.maxInt(u64) - 1 }, &.{ 0, 1 }, @as(u64, 300) << 32) catch unreachable } };
    const landed = tap(playingAt384(), &far_marks, .forward);
    try testing.expectEqual(@as(?Refused, null), landed.refused);
    try testing.expectEqual(Position{ .frame = long_frames - 1 }, landed.deck.track.loaded.at);
}

test "a paused step leaves the loop by the end the deck's direction wraps at, exactly on it too, and not by the other; leaving it ends slip where the deck is, with no cut" {
    const marks = marksAt(300);
    var deck = longTrack();
    deck.track.loaded.loop = .{ .looping = .{ .in = 600, .out = 1800 } };
    // exactly onto the loop's end
    deck.track.loaded.at = .{ .frame = 1506 };
    const onto = tap(deck, &marks, .forward).deck;
    try testing.expectEqual(Position{ .frame = 1800 }, onto.track.loaded.at);
    try testing.expectEqual(Loop{ .set = .{ .in = 600, .out = 1800 } }, onto.track.loaded.loop);
    // before its start, forward: the deck plays into the loop, which stays
    deck.track.loaded.at = .{ .frame = 700 };
    const before = tap(deck, &marks, .back).deck;
    try testing.expectEqual(Position{ .frame = 406 }, before.track.loaded.at);
    try testing.expectEqual(deck.track.loaded.loop, before.track.loaded.loop);
    // in reverse the ends change places
    const reversed = told(deck, .reverse);
    const below = tap(reversed, &marks, .back).deck;
    try testing.expectEqual(Position{ .frame = 406 }, below.track.loaded.at);
    try testing.expectEqual(Loop{ .set = .{ .in = 600, .out = 1800 } }, below.track.loaded.loop);
    var high = reversed;
    high.track.loaded.at = .{ .frame = 1700 };
    try testing.expectEqual(deck.track.loaded.loop, tap(high, &marks, .forward).deck.track.loaded.loop);
    // away with slip in the loop: the step out ends slip where the deck is
    var away = deck;
    away.track.loaded.at = .{ .frame = 1700 };
    away.track.loaded.slip = .{ .frame = 3008 };
    away.holds.begin(.loop, .down);
    const inside = tap(away, &marks, .back);
    try testing.expectEqual(@as(?Position, .{ .frame = 3008 }), inside.deck.track.loaded.slip);
    try testing.expect(inside.deck.holds.on(.loop));
    const left = tap(away, &marks, .forward);
    try testing.expectEqual(@as(?Cut, null), left.cut);
    try testing.expectEqual(Position{ .frame = 1994 }, left.deck.track.loaded.at);
    try testing.expectEqual(@as(?Position, null), left.deck.track.loaded.slip);
    try testing.expect(!left.deck.holds.away());
    // a pad's hold standing from when the deck played ends with it: its let-go takes the deck nowhere
    var padded = deck;
    padded.track.loaded.at = .{ .frame = 1700 };
    padded.track.loaded.slip = .{ .frame = 3008 };
    padded.holds.begin(.pad, .keyed(.hotCue(0)));
    var stepped = tap(padded, &marks, .forward).deck;
    try testing.expect(!stepped.holds.away());
    _ = renderBlocks(&stepped, 1);
    try testing.expectEqual(@as(?Position, null), stepped.track.loaded.slip);
    try testing.expectEqual(Position{ .frame = 1994 }, stepped.track.loaded.at);
    // in reverse, exactly onto the loop's start is in the loop still
    var onto_start = reversed;
    onto_start.track.loaded.at = .{ .frame = 894 };
    const start = tap(onto_start, &marks, .back).deck;
    try testing.expectEqual(Position{ .frame = 600 }, start.track.loaded.at);
    try testing.expectEqual(deck.track.loaded.loop, start.track.loaded.loop);
}

/// A SEARCH key down at 1000 ms and held its time: the wake that makes it a hold.
fn searchHeld(deck: D.Deck, marks: *const Marks, way: command.Search) D.Next {
    const down = searchDown(deck, marks, way, 1000).deck;
    return nextOf(down, marks, &idle, deck_limits, .wake, (1000 + @as(u64, description.search.hold_ms)) * ms);
}

/// The blocks a scan is heard for before it skips, and its skips in frames.
const heard_blocks = (description.search.scan_heard_ms * rate / 1000 + block_frames - 1) / block_frames;
const scan_forward = description.search.scan_forward_ms * rate / 1000;
const scan_back = description.search.scan_back_ms * rate / 1000;

test "a SEARCH key held its time scans a playing deck: heard at the tempo's step for the scan's blocks, then a skip the key's way, a cut, again; let go, the deck plays on from where it is" {
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 100_000 };
    _ = renderBlocks(&deck, 1);
    const from = deck.track.loaded.at.frame;
    const held = searchHeld(deck, &no_marks, .forward);
    try testing.expectEqual(@as(?Cut, null), held.cut);
    try testing.expectEqual(@as(?Refused, null), held.refused);
    deck = held.deck;
    try testing.expect(deck.holds.scanning() and !deck.holds.waiting());
    for (0..heard_blocks) |_| {
        const heard = renderBlocks(&deck, 1);
        try testing.expectEqual(unit, heard.step);
        try testing.expectEqual(@as(?Cut, null), heard.taken);
    }
    try testing.expectEqual(Position{ .frame = from + heard_blocks * block_frames }, deck.track.loaded.at);
    const skipped = renderBlocks(&deck, 1);
    try testing.expectEqual(@as(?Cut, .jump), skipped.taken);
    try testing.expectEqual(unit, skipped.step);
    try testing.expectEqual(Position{ .frame = from + heard_blocks * block_frames + scan_forward + block_frames }, deck.track.loaded.at);
    // heard again for as long, then the next skip
    _ = renderBlocks(&deck, heard_blocks - 1);
    try testing.expectEqual(@as(?Cut, .jump), renderBlocks(&deck, 1).taken);
    const up = searchUp(deck, &no_marks, .forward, 5000);
    try testing.expectEqual(@as(?Cut, null), up.cut);
    try testing.expect(!up.deck.holds.scanning());
    deck = up.deck;
    const at = deck.track.loaded.at.frame;
    const on = renderBlocks(&deck, 1);
    try testing.expectEqual(@as(?Cut, null), on.taken);
    try testing.expectEqual(Position{ .frame = at + block_frames }, deck.track.loaded.at);
}

test "a scan back skips back, further than a scan forward; a paused deck is heard while it scans, and is silent where it is at the let-go; released ends a scan" {
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 1_000_000 };
    _ = renderBlocks(&deck, 1);
    const from = deck.track.loaded.at.frame;
    deck = searchHeld(deck, &no_marks, .back).deck;
    _ = renderBlocks(&deck, heard_blocks);
    try testing.expectEqual(@as(?Cut, .jump), renderBlocks(&deck, 1).taken);
    try testing.expectEqual(Position{ .frame = from + heard_blocks * block_frames - scan_back + block_frames }, deck.track.loaded.at);
    try testing.expect(!command_(deck, .released).deck.holds.scanning());
    // paused
    var paused = trackOf(2_000_000);
    paused.track.loaded.at = .{ .frame = 100_000 };
    paused = searchHeld(paused, &no_marks, .forward).deck;
    try testing.expectEqual(Transport.stopped, paused.track.loaded.transport);
    try testing.expectEqual(unit, renderBlocks(&paused, 1).step);
    _ = renderBlocks(&paused, heard_blocks - 1);
    const skipped = renderBlocks(&paused, 1);
    try testing.expectEqual(@as(?Cut, .jump), skipped.taken);
    try testing.expectEqual(Position{ .frame = 100_000 + heard_blocks * block_frames + scan_forward + block_frames }, paused.track.loaded.at);
    paused = searchUp(paused, &no_marks, .forward, 5000).deck;
    const at = paused.track.loaded.at;
    try testing.expectEqual(@as(Step, 0), renderBlocks(&paused, 1).step);
    try testing.expectEqual(at, paused.track.loaded.at);
    try testing.expectEqual(Transport.stopped, paused.track.loaded.transport);
}

test "a scan's start leaves the loop the deck plays, still set, ends slip where the deck is and a jump that waits, and has the motor at its step at once; refused while the jog moves a loop's end, the key then held and no scan" {
    const marks = beatsAndCues();
    var deck = slipOn(quantized(playingAt384()));
    deck.track.loaded.loop = .{ .looping = .{ .in = 300, .out = 900 } };
    deck.track.loaded.slip = .{ .frame = 5000 };
    deck.holds.begin(.loop, .down);
    deck.track.loaded.waiting = .{ .beat = 600, .to = 3000, .since = 384, .what = .hot_cue };
    const held = searchHeld(deck, &marks, .forward).deck;
    try testing.expect(held.holds.scanning() and !held.holds.away());
    try testing.expectEqual(Loop{ .set = .{ .in = 300, .out = 900 } }, held.track.loaded.loop);
    try testing.expectEqual(@as(?Position, null), held.track.loaded.slip);
    try testing.expectEqual(@as(?Waiting, null), held.track.loaded.waiting);
    try testing.expectEqual(deck.track.loaded.at, held.track.loaded.at);
    // a brake in progress: the scan is at the tempo's step from its first block
    var braking = play(told(playingAt384(), .{ .brake_ms = 2000 })).deck;
    _ = renderBlocks(&braking, 3);
    braking = searchHeld(braking, &marks, .forward).deck;
    try testing.expectEqual(unit, renderBlocks(&braking, 1).step);
    // and a start: let go after one block, the deck is at its tempo's step, the start over
    var starting = play(told(longTrack(), .{ .start_ms = 2000 })).deck;
    _ = renderBlocks(&starting, 3);
    starting = searchHeld(starting, &marks, .forward).deck;
    _ = renderBlocks(&starting, 1);
    starting = searchUp(starting, &marks, .forward, 5000).deck;
    try testing.expectEqual(unit, renderBlocks(&starting, 1).step);
    // LOOP IN held on a looping deck
    var adjusting = playingAt384();
    adjusting.track.loaded.loop = .{ .looping = .{ .in = 300, .out = 900 } };
    adjusting = commandWith(adjusting, &marks, .loop_in).deck;
    const refused = searchHeld(adjusting, &marks, .forward);
    try testing.expectEqual(@as(?Refused, .moved), refused.refused);
    try testing.expect(refused.deck.holds.on(.search_forward) and !refused.deck.holds.scanning() and !refused.deck.holds.waiting());
    try testing.expectEqual(adjusting.track.loaded.loop, refused.deck.track.loaded.loop);
}

test "a scan stops at the track's ends: forward, the deck is paused on its last frame; back, it is on its first and goes on as it was; the key still down scans no more" {
    var deck = play(trackOf(400_000)).deck;
    deck.track.loaded.at = .{ .frame = 200_000 };
    _ = renderBlocks(&deck, 1);
    var forward = searchHeld(deck, &no_marks, .forward).deck;
    _ = renderBlocks(&forward, heard_blocks);
    const end = renderBlocks(&forward, 1);
    try testing.expectEqual(@as(?Cut, .jump), end.taken);
    try testing.expectEqual(@as(Step, 0), end.step);
    try testing.expectEqual(Position{ .frame = 399_999 }, forward.track.loaded.at);
    try testing.expectEqual(Transport.stopped, forward.track.loaded.transport);
    try testing.expect(forward.holds.on(.search_forward) and !forward.holds.scanning());
    var back = searchHeld(deck, &no_marks, .back).deck;
    _ = renderBlocks(&back, heard_blocks);
    const start = renderBlocks(&back, 1);
    try testing.expectEqual(@as(?Cut, .jump), start.taken);
    try testing.expectEqual(Position{ .frame = block_frames }, back.track.loaded.at);
    try testing.expectEqual(Transport.playing, back.track.loaded.transport);
    try testing.expect(back.holds.on(.search_back) and !back.holds.scanning());
    _ = renderBlocks(&back, heard_blocks + 2);
    try testing.expectEqual(Position{ .frame = (heard_blocks + 3) * block_frames }, back.track.loaded.at);
}

test "in a scan a jump is at once, with QUANTIZE on: a place sought by ear waits for no beat" {
    const marks = beatsAndCues();
    const deck = searchHeld(quantized(playingAt384()), &marks, .forward).deck;
    const pressed = padDown(deck, &marks, 0, false);
    try testing.expectEqual(@as(?Cut, .hot_cue), pressed.cut);
    try testing.expectEqual(@as(?Waiting, null), pressed.deck.track.loaded.waiting);
    try testing.expectEqual(Position{ .frame = 3000 }, pressed.deck.track.loaded.at);
    try testing.expect(pressed.deck.holds.scanning());
}

test "a loop made or a rev slip begun in a scan lasts until its next skip: the skip leaves the loop, still set, and ends slip and its hold where the deck is, at the track's end too" {
    const marks = marksAt(300);
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 100_000 };
    _ = renderBlocks(&deck, 1);
    deck = searchHeld(deck, &marks, .forward).deck;
    _ = renderBlocks(&deck, 3);
    deck = commandWith(deck, &marks, .four_beat).deck;
    const loop = deck.track.loaded.loop.looping;
    _ = renderBlocks(&deck, heard_blocks - 3);
    try testing.expectEqual(@as(?Cut, .jump), renderBlocks(&deck, 1).taken);
    try testing.expectEqual(Loop{ .set = loop }, deck.track.loaded.loop);
    try testing.expect(deck.track.loaded.at.frame > loop.out + scan_forward - 2 * loop.out + 2 * loop.in);
    try testing.expect(deck.track.loaded.at.frame > loop.out + scan_forward / 2);
    // a rev slip begun in a scan, and the track's end: the deck is stopped with no place underneath
    var turned = play(trackOf(400_000)).deck;
    turned.track.loaded.at = .{ .frame = 200_000 };
    _ = renderBlocks(&turned, 1);
    turned = searchHeld(turned, &no_marks, .forward).deck;
    _ = renderBlocks(&turned, 2);
    turned = revSlipDown(turned).deck;
    try testing.expect(turned.holds.on(.rev_slip));
    // heard forward still: a rev slip turns no scan
    try testing.expectEqual(unit, renderBlocks(&turned, 1).step);
    _ = renderBlocks(&turned, heard_blocks - 3);
    _ = renderBlocks(&turned, 1);
    try testing.expectEqual(Position{ .frame = 399_999 }, turned.track.loaded.at);
    try testing.expect(!turned.holds.away());
    try testing.expectEqual(@as(?Position, null), turned.track.loaded.slip);
    const up = revSlipUp(turned);
    try testing.expectEqual(@as(?Cut, null), up.cut);
    try testing.expectEqual(Position{ .frame = 399_999 }, up.deck.track.loaded.at);
}

test "a scan back onto the track's first frame leaves a paused deck there, silent from that block; a deck in reverse is stopped on its start by its own motor" {
    var paused = trackOf(2_000_000);
    paused.track.loaded.at = .{ .frame = 100_000 };
    paused = searchHeld(paused, &no_marks, .back).deck;
    _ = renderBlocks(&paused, heard_blocks);
    const end = renderBlocks(&paused, 1);
    try testing.expectEqual(@as(?Cut, .jump), end.taken);
    try testing.expectEqual(@as(Step, 0), end.step);
    try testing.expectEqual(Position{ .frame = 0 }, paused.track.loaded.at);
    try testing.expect(!paused.holds.scanning());
    // one frame of track: the deck stays on it
    var one = searchHeld(trackOf(1), &no_marks, .back).deck;
    _ = renderBlocks(&one, heard_blocks + 1);
    try testing.expect(!one.holds.scanning() and one.track.loaded.at.frame <= 1);
    // in reverse: no block forward from the start
    var reversed = play(told(trackOf(2_000_000), .reverse)).deck;
    reversed.track.loaded.at = .{ .frame = 100_000 };
    reversed = searchHeld(reversed, &no_marks, .back).deck;
    _ = renderBlocks(&reversed, heard_blocks);
    const start = renderBlocks(&reversed, 1);
    try testing.expectEqual(Position{ .frame = 0 }, reversed.track.loaded.at);
    try testing.expectEqual(Transport.stopped, reversed.track.loaded.transport);
    try testing.expect(start.ended);
}

test "a scanning deck that plays onto the track's end is stopped there and scans no more, the key still down" {
    var deck = play(trackOf(400_000)).deck;
    deck.track.loaded.at = .{ .frame = 398_000 };
    deck = searchHeld(deck, &no_marks, .forward).deck;
    var ends: u32 = 0;
    for (0..20) |_| ends += @intFromBool(renderBlocks(&deck, 1).ended);
    try testing.expectEqual(@as(u32, 1), ends);
    try testing.expect(deck.holds.on(.search_forward) and !deck.holds.scanning());
    const at = deck.track.loaded.at;
    for (0..heard_blocks + 2) |_| {
        const block = renderBlocks(&deck, 1);
        try testing.expectEqual(@as(?Cut, null), block.taken);
        try testing.expectEqual(@as(Step, 0), block.step);
    }
    try testing.expectEqual(at, deck.track.loaded.at);
}

test "PLAY in a scan cuts nothing, with no brake or start time: the scan is heard whatever the transport" {
    var deck = play(told(told(trackOf(2_000_000), .{ .brake_ms = 0 }), .{ .start_ms = 0 })).deck;
    deck.track.loaded.at = .{ .frame = 100_000 };
    deck = searchHeld(deck, &no_marks, .forward).deck;
    const stopped = play(deck);
    try testing.expectEqual(@as(?Cut, null), stopped.cut);
    try testing.expectEqual(Transport.stopped, stopped.deck.track.loaded.transport);
    const started = play(stopped.deck);
    try testing.expectEqual(@as(?Cut, null), started.cut);
    try testing.expectEqual(Transport.playing, started.deck.track.loaded.transport);
}

test "TRACK SEARCH back puts a deck further in than two seconds on its track's start, playing on or stopped as it was; the loop it plays is left and its slip over; nearer the start, empty, or moved through its track it is refused" {
    const near = description.search.track_start_ms * rate / 1000;
    var playing = play(trackOf(2_000_000)).deck;
    playing.track.loaded.at = .{ .frame = near + 1, .part = 77 };
    playing.track.loaded.cue = 500_000;
    playing.track.loaded.loop = .{ .looping = .{ .in = near, .out = near + 4_000 } };
    playing.holds.begin(.loop, .down);
    playing.track.loaded.slip = .{ .frame = 300_000 };
    const back = command_(playing, .track_back);
    try testing.expectEqual(@as(?Cut, .jump), back.cut);
    const there = back.deck.track.loaded;
    try testing.expectEqual(Position{ .frame = 0 }, there.at);
    try testing.expectEqual(Transport.playing, there.transport);
    try testing.expectEqual(@as(u32, 500_000), there.cue);
    try testing.expectEqual(Loop{ .set = .{ .in = near, .out = near + 4_000 } }, there.loop);
    try testing.expect(there.slip == null and !back.deck.holds.away());

    var stopped = trackOf(2_000_000);
    stopped.track.loaded.at = .{ .frame = 900_000 };
    const stood = command_(stopped, .track_back);
    try testing.expectEqual(@as(?Cut, null), stood.cut);
    try testing.expectEqual(Position{ .frame = 0 }, stood.deck.track.loaded.at);
    try testing.expectEqual(Transport.stopped, stood.deck.track.loaded.transport);

    stopped.track.loaded.at = .{ .frame = near };
    playing.track.loaded.at = .{ .frame = 900_000 };
    playing.platter = .{ .scrub = .{ .last = 0 } };
    for ([_]D.Deck{ stopped, playing, .{} }, [_]Refused{ .nothing_there, .moved, .no_track }) |deck, why| {
        const refused = command_(deck, .track_back);
        try testing.expectEqual(@as(?Refused, why), refused.refused);
        try testing.expectEqualDeep(deck, refused.deck);
    }
}

test "a key down scans nothing before its time, and a deck moved through its track refuses a scan" {
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 100_000 };
    // before its time: the deck plays on, and no block is counted
    var early = searchDown(deck, &no_marks, .forward, 1000).deck;
    _ = renderBlocks(&early, heard_blocks + 2);
    try testing.expectEqual(Position{ .frame = 100_000 + (heard_blocks + 2) * block_frames }, early.track.loaded.at);
    try testing.expect(!early.holds.scanning());
    try testing.expectEqual(@as(?D.Searched, null), early.searched);
    var scrubbing = deck;
    scrubbing.platter = .{ .scrub = .{ .last = 0 } };
    const refused = searchHeld(scrubbing, &no_marks, .forward);
    try testing.expectEqual(@as(?Refused, .moved), refused.refused);
    try testing.expect(!refused.deck.holds.scanning());
    try testing.expectEqual(scrubbing.platter, refused.deck.platter);
}

/// A deck in the middle of a long track with a SEARCH key held its time, and its jog's hand.
fn searchedBy(h: *Hand, way: command.Search, touch: bool) D.Deck {
    var deck = play(trackOf(8_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 4_000_000 };
    h.* = handAt(&deck, 1000 * ms);
    if (touch) h.press(&deck, 1001 * ms, true);
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .search = way } }, 1002 * ms).deck;
    return nextOf(deck, &no_marks, &h.jog, deck_limits, .wake, (1002 + @as(u64, description.search.hold_ms)) * ms).deck;
}

/// The jog turned by `moved` counts while the deck is heard, then the skip: how far it went, in
/// ms of the track, to the nearest.
fn skipAfter(h: *Hand, deck: *D.Deck, moved: i32) !i64 {
    var left = moved;
    var blocks: u32 = 0;
    while (true) : (blocks += 1) {
        try testing.expect(blocks <= heard_blocks);
        const some: i32 = std.math.clamp(left, -100, 100);
        left -= some;
        h.reply(deck, 2000 * ms + h.seq * ms, some, 289);
        const was = deck.track.loaded.at;
        const made = h.block_(deck, 2000 * ms + h.seq * ms);
        try testing.expectEqual(unit, made.step);
        if (made.taken == null) continue;
        try testing.expectEqual(@as(?Cut, .jump), made.taken);
        try testing.expectEqual(@as(i32, 0), left);
        const by = @as(i64, deck.track.loaded.at.frame) - block_frames - was.frame;
        return @divFloor(by * 1000 + rate / 2, rate);
    }
}

test "in a search the jog picks the way and the length of a skip, its top touched or not: the faster it turns the longer, to the most; at rest the key's length, the way it last turned" {
    const s = description.search;
    // the counts of a jog at the record's speed while the deck is heard, and at the fastest read
    const turn = 480;
    const most = turn * 23 / 10;
    for ([_]bool{ false, true }) |touch| for ([_]command.Search{ .forward, .back }) |key| {
        var h: Hand = .{};
        var deck = searchedBy(&h, key, touch);
        const own: i64 = if (key == .forward) s.scan_forward_ms else -@as(i64, s.scan_back_ms);
        // not turned: the key's own
        try testing.expectEqual(own, try skipAfter(&h, &deck, 0));
        // less than a turn of it: a tremble
        try testing.expectEqual(own, try skipAfter(&h, &deck, if (key == .forward) -20 else 20));
        // at the record's speed, either way: longer by as much as it is of the fastest
        try testing.expectApproxEqAbs(@as(f64, 6_570.0 + 11_330.0 / 2.3), @as(f64, @floatFromInt(try skipAfter(&h, &deck, turn))), 2);
        // at rest: the way it turned, and no longer
        try testing.expectEqual(@as(i64, s.scan_forward_ms), try skipAfter(&h, &deck, 0));
        try testing.expectApproxEqAbs(@as(f64, -7_030.0 - 10_870.0 / 2.3), @as(f64, @floatFromInt(try skipAfter(&h, &deck, -turn))), 2);
        try testing.expectEqual(-@as(i64, s.scan_back_ms), try skipAfter(&h, &deck, 0));
        try testing.expectEqual(@as(i64, s.scan_most_ms), try skipAfter(&h, &deck, most));
        try testing.expectEqual(-@as(i64, s.scan_most_ms), try skipAfter(&h, &deck, -2 * most));
    };
}

test "a search has the jog: a hand that holds the record has nothing of the deck until the let-go, then holds it where it is; a platter that turns on is waited for" {
    var h: Hand = .{};
    var deck = searchedBy(&h, .forward, true);
    try testing.expect(deck.platter == .free);
    _ = try skipAfter(&h, &deck, 300);
    try testing.expect(deck.platter == .free and !deck.holds.away());
    const up = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .search_up = .forward } }, 3000 * ms).deck;
    try testing.expectEqual(@as(?D.Searched, null), up.searched);
    try testing.expectEqual(@as(i64, deck.track.loaded.at.frame) << 32, up.platter.held.anchor_frame);
    // no hand on it: the motor's at once, and its turning on is no nudge
    h.press(&deck, 3001 * ms, false);
    var free = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .search_up = .forward } }, 3002 * ms).deck;
    h.reply(&free, 3003 * ms, 4, 289);
    try testing.expect(free.platter.free.coasting);
    // a skip onto the track's end is a search's end too, and the hand there holds the last frame
    h = .{};
    deck = searchedBy(&h, .forward, true);
    deck.track.loaded.at = .{ .frame = 7_900_000 };
    _ = h.block_(&deck, 2000 * ms);
    for (0..heard_blocks) |_| _ = h.block_(&deck, 2000 * ms);
    try testing.expectEqual(Position{ .frame = 7_999_999 }, deck.track.loaded.at);
    try testing.expect(!deck.holds.scanning() and deck.searched == null);
    try testing.expectEqual(@as(i64, 7_999_999) << 32, deck.platter.held.anchor_frame);
}

test "a scan that passes from one SEARCH key to the other reads the jog's speed from the blocks it was heard for" {
    const turn = 480;
    for ([_]command.Search{ .forward, .back }) |first| {
        const other: command.Search = if (first == .forward) .back else .forward;
        var h: Hand = .{};
        var deck = searchedBy(&h, first, false);
        // both keys down and scanning, then the first let go in the middle of a skip's blocks
        deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .search = other } }, 1900 * ms).deck;
        deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .wake, (1950 + @as(u64, description.search.hold_ms)) * ms).deck;
        for (0..heard_blocks / 2) |_| _ = h.block_(&deck, 1960 * ms);
        deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .search_up = first } }, 1970 * ms).deck;
        try testing.expect(deck.holds.scanning());
        try testing.expectEqual(@as(u16, heard_blocks / 2), deck.searched.?.blocks);
        h.reply(&deck, 1980 * ms, turn, 289);
        const was = deck.track.loaded.at.frame;
        for (0..heard_blocks / 2) |_| _ = h.block_(&deck, 1980 * ms);
        const made = h.block_(&deck, 1980 * ms);
        try testing.expectEqual(@as(?Cut, .jump), made.taken);
        const by = @as(i64, deck.track.loaded.at.frame) - was - (heard_blocks / 2 + 1) * block_frames;
        try testing.expectApproxEqAbs(@as(f64, 6_570.0 + 11_330.0 / 2.3), @as(f64, @floatFromInt(@divFloor(by * 1000, rate))), 3);
    }
}

test "a search begun as the deck's own run off the track's end has ended another is a new one: its own key's way, and its blocks counted from its start" {
    var h: Hand = .{};
    var deck = searchedBy(&h, .forward, false);
    h.reply(&deck, 1400 * ms, 480, 289);
    for (0..heard_blocks + 1) |_| _ = h.block_(&deck, 1401 * ms);
    try testing.expectEqual(@as(?command.Search, .forward), deck.searched.?.way);
    // the other key down, and the deck heard to the track's last frame before its time
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .{ .search = .back } }, 1402 * ms).deck;
    deck.track.loaded.at = .{ .frame = 8_000_000 - 10 * block_frames };
    for (0..12) |_| _ = h.block_(&deck, 1403 * ms);
    try testing.expect(!deck.holds.scanning());
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .wake, 2000 * ms).deck;
    try testing.expect(deck.holds.scanning());
    try testing.expectEqualDeep(@as(?D.Searched, .{}), deck.searched);
}

test "with slip on, a search that ends at the track's start under a hand leaves slip's place there, not where the skip began" {
    var h: Hand = .{};
    var deck = searchedBy(&h, .back, true);
    deck = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .slip }, 1990 * ms).deck;
    deck.track.loaded.at = .{ .frame = 100_000 };
    for (0..heard_blocks + 1) |_| _ = h.block_(&deck, 2000 * ms);
    try testing.expect(deck.searched == null and deck.platter == .held);
    const under = deck.track.loaded.slip orelse return error.NoSlip;
    try testing.expect(under.frame <= block_frames);
}

test "both SEARCH keys down at the track's end: the skip that ends the scan ends it for both, and the deck stands there" {
    var deck = play(trackOf(400_000)).deck;
    deck.track.loaded.at = .{ .frame = 300_000 };
    deck = searchDown(searchDown(deck, &no_marks, .back, 1000).deck, &no_marks, .forward, 1000).deck;
    deck = nextOf(deck, &no_marks, &idle, deck_limits, .wake, 2000 * ms).deck;
    try testing.expect(deck.holds.scanning() and deck.searched != null);
    _ = renderBlocks(&deck, 3 * heard_blocks);
    try testing.expect(!deck.holds.scanning() and deck.searched == null);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
}

test "JOG MODE in a search changes the mode and nothing of the jog, which is the search's until its end" {
    var h: Hand = .{};
    var deck = searchedBy(&h, .forward, true);
    // to the second way and back: with the hand on the top neither takes the jog from the search
    for ([_]bool{ true, false }) |rim| {
        const pressed = nextOf(deck, &no_marks, &h.jog, deck_limits, .{ .command = .jog_mode }, 1990 * ms).deck;
        try testing.expectEqual(rim, pressed.rim);
        try testing.expectEqualDeep(deck.platter, pressed.platter);
        try testing.expectEqualDeep(deck.searched, pressed.searched);
        deck = pressed;
    }
}

test "the counts a jog stands at on its link's first reply, or after a loss, are no turn of it in a search" {
    var h: Hand = .{};
    var deck = searchedBy(&h, .forward, false);
    _ = h.jog.lost(.from(1990 * ms));
    h.raw +%= 480;
    try testing.expectEqual(@as(i64, description.search.scan_forward_ms), try skipAfter(&h, &deck, 0));
    try testing.expectEqual(@as(?command.Search, null), deck.searched.?.way);
}

test "TRACK SEARCH back is refused where the track can no longer be read and its start is not there" {
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 900_000 };
    const unread = remaining(deck, &no_marks, 500_000, 1_500_000);
    const refused = command_(unread, .track_back);
    try testing.expectEqual(@as(?Refused, .unreadable), refused.refused);
    try testing.expectEqualDeep(unread, refused.deck);
    const there = command_(remaining(deck, &no_marks, 0, 1_500_000), .track_back);
    try testing.expectEqual(@as(?Refused, null), there.refused);
    try testing.expectEqual(Position{ .frame = 0 }, there.deck.track.loaded.at);
}

test "TRACK SEARCH back on a deck that brakes to a stop leaves it still at the start; its sound is cut" {
    var deck = play(play(told(trackOf(2_000_000), .{ .brake_ms = 2000 })).deck).deck;
    deck.track.loaded.at = .{ .frame = 900_000 };
    deck.track.loaded.motor = unit;
    _ = renderBlocks(&deck, 2);
    const back = command_(deck, .track_back);
    try testing.expectEqual(@as(?Cut, .jump), back.cut);
    var there = back.deck;
    _ = renderBlocks(&there, 4);
    try testing.expectEqual(Position{ .frame = 0 }, there.track.loaded.at);
}

test "a skip keeps the part of a frame and an end drops it; forward's key scans when both are held; a deck in reverse is scanned forward and skipped the key's way; a scan's start ends a pad's hold" {
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 100_000, .part = 1 << 30 };
    var parted = searchHeld(deck, &no_marks, .forward).deck;
    _ = renderBlocks(&parted, heard_blocks);
    parted.track.loaded.at.part = 1 << 30;
    try testing.expectEqual(Position{ .frame = 100_000 + heard_blocks * block_frames + scan_forward, .part = 1 << 30 }, D.step(parted, &idle, deck_limits, 0).deck.track.loaded.at);
    var ending = play(trackOf(400_000)).deck;
    ending.track.loaded.at = .{ .frame = 200_000, .part = 1 << 30 };
    ending = searchHeld(ending, &no_marks, .forward).deck;
    _ = renderBlocks(&ending, heard_blocks);
    ending.track.loaded.at.part = 1 << 30;
    try testing.expectEqual(Position{ .frame = 399_999 }, D.step(ending, &idle, deck_limits, 0).deck.track.loaded.at);
    var starting = ending;
    starting.holds = searchHeld(play(trackOf(400_000)).deck, &no_marks, .back).deck.holds;
    starting.searched = .{ .blocks = heard_blocks };
    starting.track.loaded.at = .{ .frame = 1000, .part = 1 << 30 };
    try testing.expectEqual(Position{ .frame = 0 }, D.step(starting, &idle, deck_limits, 0).deck.track.loaded.at);
    // both keys held their time in one wake
    var both = searchDown(searchDown(deck, &no_marks, .back, 1000).deck, &no_marks, .forward, 1000).deck;
    both = nextOf(both, &no_marks, &idle, deck_limits, .wake, 2000 * ms).deck;
    _ = renderBlocks(&both, heard_blocks + 1);
    try testing.expect(both.track.loaded.at.frame > 100_000);
    // reverse: heard forward, the back key's skip back
    var reversed = play(told(trackOf(2_000_000), .reverse)).deck;
    reversed.track.loaded.at = .{ .frame = 1_000_000 };
    reversed = searchHeld(reversed, &no_marks, .back).deck;
    try testing.expectEqual(unit, renderBlocks(&reversed, 1).step);
    _ = renderBlocks(&reversed, heard_blocks);
    try testing.expectEqual(Position{ .frame = 1_000_000 + (heard_blocks + 1) * block_frames - scan_back }, reversed.track.loaded.at);
    // let go, it plays backward at its tempo's step at once
    reversed = searchUp(reversed, &no_marks, .back, 5000).deck;
    try testing.expectEqual(-unit, renderBlocks(&reversed, 1).step);
    // a pad's hold
    var padded = deck;
    padded.track.loaded.slip = .{ .frame = 5000 };
    padded.holds.begin(.pad, .keyed(.hotCue(0)));
    try testing.expect(!searchHeld(padded, &no_marks, .forward).deck.holds.away());
}

test "a scan has the motor at its step at once on a braking deck and on one that turns; a SEARCH key down before its time lets a jump wait for its beat" {
    const marks = beatsAndCues();
    // braking to a stop: let go, the deck is silent at once
    var braking = play(play(told(trackOf(2_000_000), .{ .brake_ms = 2000 })).deck).deck;
    braking.track.loaded.at = .{ .frame = 100_000 };
    braking.track.loaded.motor = unit;
    _ = renderBlocks(&braking, 2);
    braking = searchHeld(braking, &no_marks, .forward).deck;
    _ = renderBlocks(&braking, 1);
    try testing.expectEqual(@as(Step, 0), braking.track.loaded.motor);
    braking = searchUp(braking, &no_marks, .forward, 5000).deck;
    try testing.expectEqual(@as(Step, 0), renderBlocks(&braking, 1).step);
    // turning into reverse: let go, the deck plays backward at its tempo's step
    var turning = play(told(trackOf(2_000_000), .{ .brake_ms = 2000 })).deck;
    turning.track.loaded.at = .{ .frame = 100_000 };
    turning.track.loaded.motor = unit;
    turning = told(turning, .reverse);
    _ = renderBlocks(&turning, 2);
    turning = searchHeld(turning, &no_marks, .forward).deck;
    _ = renderBlocks(&turning, 1);
    try testing.expectEqual(-unit, turning.track.loaded.motor);
    // down, not yet its time: QUANTIZE still holds a hot cue to its beat
    const early = searchDown(quantized(playingAt384()), &marks, .forward, 1000).deck;
    const pressed = padDown(early, &marks, 0, false);
    try testing.expect(pressed.deck.track.loaded.waiting != null);
}

test "4 BEAT held in a scan: the skip that leaves its loop ends its hold, and its time says nothing; a track's end ends both keys' scans and no key's wait" {
    const marks = marksAt(300);
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 100_000 };
    deck = searchHeld(deck, &marks, .forward).deck;
    deck = nextOf(deck, &marks, &idle, deck_limits, .{ .command = .four_beat }, 2000 * ms).deck;
    try testing.expect(deck.holds.of(.four_beat).flag);
    _ = renderBlocks(&deck, heard_blocks + 1);
    try testing.expect(!deck.holds.on(.four_beat));
    const woken = nextOf(deck, &marks, &idle, deck_limits, .wake, 2700 * ms);
    try testing.expectEqual(@as(?Refused, null), woken.refused);
    // both keys scanning, and a third deck's key down before its time, at the track's end
    var both = play(trackOf(400_000)).deck;
    both.track.loaded.at = .{ .frame = 398_000 };
    both = searchDown(searchDown(both, &no_marks, .back, 1000).deck, &no_marks, .forward, 1000).deck;
    both = nextOf(both, &no_marks, &idle, deck_limits, .wake, 2000 * ms).deck;
    _ = renderBlocks(&both, 20);
    try testing.expectEqual(@as(u14, 0), both.holds.of(.search_forward).value);
    try testing.expectEqual(@as(u14, 0), both.holds.of(.search_back).value);
    var early = play(trackOf(400_000)).deck;
    early.track.loaded.at = .{ .frame = 398_000 };
    early = searchDown(early, &no_marks, .forward, 1000).deck;
    const since = early.holds.of(.search_forward).value;
    _ = renderBlocks(&early, 20);
    try testing.expect(early.holds.of(.search_forward).flag);
    try testing.expectEqual(since, early.holds.of(.search_forward).value);
}

test "a waited RELOOP made by a block under a 4 BEAT hold with no loop of its own ends the hold: there is no loop of its press to double" {
    const marks = beatsAndCues();
    var deck = quantized(playingAt384());
    deck.track.loaded.loop = .{ .set = .{ .in = 300, .out = 900 } };
    deck.holds.begin(.four_beat, .timed(0));
    deck = commandWith(deck, &marks, .reloop).deck;
    try testing.expect(deck.track.loaded.waiting != null and deck.holds.of(.four_beat).flag);
    var blocks: u32 = 0;
    while (deck.track.loaded.waiting != null and blocks < 8) : (blocks += 1) _ = renderBlocks(&deck, 1);
    try testing.expectEqual(Loop{ .looping = .{ .in = 300, .out = 900 } }, deck.track.loaded.loop);
    try testing.expect(!deck.holds.on(.four_beat));
}

test "SHIFT and SLIP turn instant start, SLIP standing as it is: while on, PLAY is a start with no time, a cut, at the tempo's step from the first block, and the brake keeps its time; it is kept across a load" {
    var deck = told(told(longTrack(), .{ .start_ms = 2000 }), .{ .brake_ms = 2000 });
    const on = command_(told(deck, .{ .shift = true }), .slip).deck;
    try testing.expect(on.instant and !on.slip);
    try testing.expect(D.view(&on).instant);
    deck = told(on, .{ .shift = false });
    const started = play(deck);
    try testing.expectEqual(@as(?Cut, .start), started.cut);
    deck = started.deck;
    try testing.expectEqual(unit, renderBlocks(&deck, 1).step);
    // the brake's time stands: no cut, and the step falls a block's share
    const stopped = play(deck);
    try testing.expectEqual(@as(?Cut, null), stopped.cut);
    deck = stopped.deck;
    try testing.expectEqual(unit - perBlock(2000), renderBlocks(&deck, 1).step);
    // a load keeps it; SLIP alone turns slip and not it; SHIFT and SLIP again turn it off
    const loaded = command_(deck, .{ .load = .{ .of = lane0, .frames = 16_384 } }).deck;
    try testing.expect(loaded.instant);
    const slipped = command_(loaded, .slip).deck;
    try testing.expect(slipped.instant and slipped.slip);
    const off = command_(told(slipped, .{ .shift = true }), .slip).deck;
    try testing.expect(!off.instant and off.slip);
    var slow = play(told(off, .{ .shift = false }));
    try testing.expectEqual(@as(?Cut, null), slow.cut);
    try testing.expectEqual(perBlock(2000), renderBlocks(&slow.deck, 1).step);
}

test "instant start in reverse and at a turn: a turn brakes over its time and starts the other way at once" {
    var deck = told(told(longTrack(), .{ .start_ms = 2000 }), .{ .brake_ms = 0 });
    deck.track.loaded.at = .{ .frame = 8000 };
    deck = told(command_(told(deck, .{ .shift = true }), .slip).deck, .{ .shift = false });
    deck = play(deck).deck;
    _ = renderBlocks(&deck, 1);
    deck = command_(deck, .reverse).deck;
    try testing.expectEqual(-unit, renderBlocks(&deck, 1).step);
}

test "instant start and a turn with a brake time: the deck brakes over its time, rests one block, and is at the tempo's step the other way from the next; an unload keeps the level" {
    var deck = told(told(longTrack(), .{ .start_ms = 2000 }), .{ .brake_ms = 30 });
    deck.track.loaded.at = .{ .frame = 8000 };
    deck = told(command_(told(deck, .{ .shift = true }), .slip).deck, .{ .shift = false });
    deck = play(deck).deck;
    _ = renderBlocks(&deck, 1);
    deck = command_(deck, .reverse).deck;
    // the brake's time is the setting's: the first block of the turn is a block's share down
    try testing.expectEqual(unit - perBlock(30), renderBlocks(&deck, 1).step);
    var blocks: u32 = 1;
    while (renderBlocks(&deck, 1).step > 0) blocks += 1;
    try testing.expect(blocks > 5);
    // at rest for that block, then the other way at once
    try testing.expectEqual(@as(Step, 0), deck.track.loaded.step);
    try testing.expectEqual(-unit, renderBlocks(&deck, 1).step);
    try testing.expect(command_(deck, .unload).deck.instant);
}

/// What there is of a track, as a program says it.
fn thereOf(runs: []const sinc.Loop) There {
    var there: There = .{ .count = @intCast(runs.len) };
    @memcpy(there.runs[0..runs.len], runs);
    return there;
}

/// A deck told that no more of its track will come, and what there is.
fn remaining(deck: D.Deck, marks: *const Marks, in: u32, out: u32) D.Deck {
    return nextOf(deck, marks, &idle, deck_limits, .{ .remains = &thereOf(&.{.{ .in = in, .out = out }}) }, 0).deck;
}

/// The long track played at its own speed from `from`, a whole frame.
fn playingFrom(from: u32) D.Deck {
    var deck = playingAt384();
    deck.track.loaded.at = .{ .frame = from };
    return deck;
}

test "a playing deck whose track can no longer be read plays what there is, and then goes round its last four beats, each pass on the beat and nothing outside read" {
    const marks = marksAt(256);
    var deck = remaining(playingFrom(384), &marks, 0, 3000);
    var heard: u32 = 384;
    for (0..200) |_| {
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expectEqual(heard, r.first.?);
        try testing.expectEqual(@as(?Cut, null), r.taken);
        deck = r.deck;
        heard += block_frames;
        if (heard >= 3000) heard -= 1024;
        // made as the deck comes to the end, and not before
        const made = r.first.? + block_frames >= 3000;
        if (deck.track.loaded.loop == .none) try testing.expect(!made);
    }
    try testing.expectEqual(Loop{ .looping = .{ .in = 1976, .out = 3000 } }, deck.track.loaded.loop);
    try testing.expectEqual(Transport.playing, deck.track.loaded.transport);
}

test "the loop at the end of what there is: two beats, one or a half where there is no room for four, all there is where that is less, and two seconds with no beat's length" {
    const beats = marksAt(256);
    const Case = struct { marks: *const Marks, in: u32, out: u32, last: u32, first: u32 };
    for ([_]Case{
        .{ .marks = &beats, .in = 2000, .out = 3024, .last = 2000, .first = 3024 },
        .{ .marks = &beats, .in = 2000, .out = 3023, .last = 2511, .first = 2512 },
        .{ .marks = &beats, .in = 2000, .out = 2511, .last = 2255, .first = 2256 },
        .{ .marks = &beats, .in = 2000, .out = 2255, .last = 2127, .first = 2128 },
        .{ .marks = &beats, .in = 2000, .out = 2127, .last = 2000, .first = 2127 },
        .{ .marks = &no_marks, .in = 2000, .out = 3000, .last = 2000, .first = 3000 },
    }) |case| {
        const r = remaining(playingFrom(2010), case.marks, case.in, case.out).track.loaded.remains.?;
        try testing.expectEqual(Remains{ .in = case.in, .out = case.out, .last = case.last, .first = case.first }, r);
    }
    const long = command_(.{}, .{ .load = .{ .of = lane0, .frames = 10 * rate } }).deck;
    const r = remaining(long, &no_marks, 100, 5 * rate).track.loaded.remains.?;
    try testing.expectEqual(@as(u32, 3 * rate), r.last);
    try testing.expectEqual(@as(u32, 100 + 2 * rate), r.first);
}

test "a grid read after the track was lost makes the loop the grid's" {
    var own: TrackMarks = .{};
    const marks = marksAt(256);
    var deck = D.next(playingFrom(384), &own, &idle, deck_limits, .{ .remains = &thereOf(&.{.{ .in = 0, .out = 3000 }}) }, 0).deck;
    try testing.expectEqual(@as(u32, 0), deck.track.loaded.remains.?.last);
    deck = D.next(deck, &own, &idle, deck_limits, .{ .marks = &marks }, 0).deck;
    try testing.expectEqual(@as(u32, 1976), deck.track.loaded.remains.?.last);
}

test "in reverse the loop is at the other end of what there is, and REV pressed in a loop goes round it backward" {
    const marks = marksAt(256);
    var deck = remaining(playingFrom(2000), &marks, 200, 3000);
    deck = command_(deck, .reverse).deck;
    _ = renderBlocks(&deck, 200);
    try testing.expectEqual(Loop{ .looping = .{ .in = 200, .out = 1224 } }, deck.track.loaded.loop);
    try testing.expect(deck.track.loaded.motor < 0 and deck.track.loaded.transport == .playing);
    var on = remaining(playingFrom(2900), &marks, 200, 3000);
    _ = renderBlocks(&on, 2);
    on = command_(on, .reverse).deck;
    for (0..300) |_| {
        const r = render(on, &idle, deck_limits, 0);
        try testing.expect(r.first.? >= 1976 and r.first.? < 3000);
        on = r.deck;
    }
}

test "an end that is the track's own makes no loop: the deck plays to it and is stopped there" {
    const marks = marksAt(256);
    var deck = remaining(playingFrom(15_000), &marks, 9000, long_frames);
    _ = renderBlocks(&deck, 20);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(Loop.none, deck.track.loaded.loop);
    try testing.expectEqual(@as(u32, long_frames), deck.track.loaded.at.frame);
    // and in reverse onto its first frame
    var back = command_(remaining(playingFrom(1000), &marks, 0, 3000), .reverse).deck;
    _ = renderBlocks(&back, 100);
    try testing.expectEqual(Transport.stopped, back.track.loaded.transport);
    try testing.expectEqual(Loop.none, back.track.loaded.loop);
    try testing.expectEqual(@as(u32, 0), back.track.loaded.at.frame);
}

test "a loop of the person's inside what there is plays on; one that reaches past it gives way at the end; and a loop left is made again at the end" {
    const marks = marksAt(256);
    var deck = remaining(playingFrom(1000), &marks, 0, 3000);
    deck.track.loaded.loop = .{ .looping = .{ .in = 900, .out = 1412 } };
    _ = renderBlocks(&deck, 100);
    try testing.expectEqual(Loop{ .looping = .{ .in = 900, .out = 1412 } }, deck.track.loaded.loop);
    deck.track.loaded.loop = .{ .looping = .{ .in = 900, .out = 3100 } };
    _ = renderBlocks(&deck, 100);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1976, .out = 3000 } }, deck.track.loaded.loop);
    // one that would go back to before what there is gives way too, at its end
    var early = remaining(playingFrom(1000), &marks, 800, 3000);
    early.track.loaded.loop = .{ .looping = .{ .in = 500, .out = 1500 } };
    for (0..100) |_| {
        const r = render(early, &idle, deck_limits, 0);
        try testing.expect(r.first.? >= 1000 and r.first.? < 3000);
        // never taken outside and put back, which would be a cut
        try testing.expectEqual(@as(?Cut, null), r.taken);
        early = r.deck;
    }
    // left by its key, the deck plays to the end and round again
    deck = command_(deck, .reloop).deck;
    try testing.expect(deck.track.loaded.loop == .set);
    for (0..100) |_| {
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expect(r.first.? < 3000);
        deck = r.deck;
    }
    try testing.expect(deck.track.loaded.loop == .looping);
}

test "a pad, CALL, RELOOP and SEARCH to a place that can no longer be read are refused and the deck is as it was, now or on a beat to come; to a place that is there they are as ever" {
    var marks = marksAt(256);
    marks.points.set(.{ .hot_cue = 0 }, 9000, long_frames) catch unreachable;
    marks.points.set(.{ .hot_cue = 1 }, 600, long_frames) catch unreachable;
    marks.points.setLoop(0, 9000, 9500, long_frames) catch unreachable;
    for ([_]bool{ false, true }) |plays| {
        var deck = remaining(playingFrom(1000), &marks, 0, 3000);
        if (!plays) deck = play(deck).deck;
        if (!plays) _ = renderBlocks(&deck, 50);
        for ([_]bool{ false, true }) |quantize| {
            deck.quantize = quantize;
            const far = commandWith(deck, &marks, .{ .pad = 0 });
            try testing.expectEqual(@as(?Refused, .unreadable), far.refused);
            try testing.expectEqual(deck, far.deck);
            try testing.expectEqual(@as(?Refused, null), commandWith(deck, &marks, .{ .pad = 1 }).refused);
        }
        try testing.expectEqual(@as(?Refused, .unreadable), commandWith(deck, &marks, .{ .loop_call = .next }).refused);
        var set = deck;
        set.track.loaded.loop = .{ .set = .{ .in = 9000, .out = 9500 } };
        try testing.expectEqual(@as(?Refused, .unreadable), commandWith(set, &marks, .reloop).refused);
        // with SHIFT a tap of SEARCH is 20 s: past what there is
        var shifted = deck;
        shifted.shift = true;
        shifted = commandWith(shifted, &marks, .{ .search = .forward }).deck;
        const tapped = commandWith(shifted, &marks, .{ .search_up = .forward });
        try testing.expectEqual(@as(?Refused, .unreadable), tapped.refused);
        try testing.expect(!tapped.deck.holds.on(.search_forward));
        try testing.expectEqual(deck.track, tapped.deck.track);
    }
}

test "a stopped deck makes no loop; played from a place that can no longer be read it is put inside by whole lengths of the beats at that end, a cut: before the first frame there it plays on from there, and past the last it is in the loop; and told the track can be read again it plays on past" {
    const marks = marksAt(256);
    var deck = play(playingFrom(5000)).deck;
    _ = renderBlocks(&deck, 50);
    deck.track.loaded.at = .{ .frame = 100 };
    deck = remaining(deck, &marks, 2000, 6000);
    _ = renderBlocks(&deck, 10);
    try testing.expectEqual(Loop.none, deck.track.loaded.loop);
    try testing.expectEqual(@as(u32, 100), deck.track.loaded.at.frame);
    deck = play(deck).deck;
    const r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .reloop), r.taken);
    // two lengths of the first four beats on from 100, and all of what there is to play
    try testing.expectEqual(@as(?u32, 2148), r.first);
    try testing.expectEqual(Loop.none, r.deck.track.loaded.loop);
    try testing.expectEqual(@as(?Cut, null), render(r.deck, &idle, deck_limits, 0).taken);

    var far = play(playingFrom(7300)).deck;
    _ = renderBlocks(&far, 50);
    far.track.loaded.at = .{ .frame = 7300 };
    far = play(remaining(far, &marks, 2000, 6000)).deck;
    const in = render(far, &idle, deck_limits, 0);
    try testing.expectEqual(@as(?Cut, .reloop), in.taken);
    // 1,300 past the end: 276 past the start of the loop after one length of it
    try testing.expectEqual(@as(?u32, 4976 + 276), in.first);
    try testing.expectEqual(Loop{ .looping = .{ .in = 4976, .out = 6000 } }, in.deck.track.loaded.loop);
    // the same of a deck in reverse, each end the other's
    for ([_]struct { u32, u32, Loop }{
        .{ 7300, 4976 + 276, .none },
        .{ 1900, 3024 - 100, .{ .looping = .{ .in = 2000, .out = 3024 } } },
    }) |case| {
        const from, const first, const loop = case;
        var back = command_(playingFrom(from), .reverse).deck;
        _ = renderBlocks(&back, 1);
        back.track.loaded.at = .{ .frame = from };
        const put = render(remaining(back, &marks, 2000, 6000), &idle, deck_limits, 0);
        try testing.expectEqual(@as(?Cut, .reloop), put.taken);
        try testing.expectEqual(first, put.first.?);
        try testing.expectEqual(loop, put.deck.track.loaded.loop);
    }

    var back = remaining(playingFrom(2900), &marks, 0, 3000);
    back = nextOf(back, &marks, &idle, deck_limits, .{ .remains = null }, 0).deck;
    _ = renderBlocks(&back, 10);
    try testing.expectEqual(Loop.none, back.track.loaded.loop);
    try testing.expect(back.track.loaded.at.frame > 3000);
}

test "a deck stopped as it comes to the end of what there is runs down past it and makes no loop" {
    const marks = marksAt(256);
    var deck = command_(playingFrom(2900), .{ .brake_ms = 200 }).deck;
    deck = play(remaining(deck, &marks, 0, 3000)).deck;
    _ = renderBlocks(&deck, 200);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expect(deck.track.loaded.at.frame > 3000);
    try testing.expectEqual(Loop.none, deck.track.loaded.loop);
}

test "slip's place underneath gone past what there is: the deck let go of is in the loop, and not silent" {
    const marks = marksAt(256);
    var deck = playingFrom(2000);
    deck.slip = true;
    deck = command_(deck, .reverse).deck;
    try testing.expect(deck.holds.on(.rev_slip));
    deck = remaining(deck, &marks, 0, 3000);
    _ = renderBlocks(&deck, 12);
    // round the last four beats once it is at their end: 536 past it
    try testing.expectEqual(@as(u32, 2000 + 12 * block_frames - 1024), deck.track.loaded.slip.?.frame);
    deck = command_(deck, .reverse_up).deck;
    for (0..50) |_| {
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expect(r.first.? < 3000);
        deck = r.deck;
    }
}

test "a load has all of its track to come; frames that are none of the track's say nothing" {
    const marks = marksAt(256);
    const deck = remaining(playingFrom(384), &marks, 0, 3000);
    try testing.expectEqual(@as(?Remains, null), command_(deck, .{ .load = .{ .of = lane0, .frames = long_frames } }).deck.track.loaded.remains);
    try testing.expectEqual(@as(?Remains, null), remaining(playingFrom(384), &marks, 3000, 3000).track.loaded.remains);
    try testing.expectEqual(@as(?Remains, null), remaining(playingFrom(384), &marks, 0, long_frames + 1).track.loaded.remains);
    try testing.expectEqual(deck, remaining(deck, &marks, 0, long_frames + 1));
    try testing.expectEqual(D.Deck{}, remaining(.{}, &marks, 0, 3000));
}

test "slip's return with what there is ahead of it is where it would have been, though the rev slip or the hand came to the other end, where it rests, silent; no loop is made there" {
    const marks = marksAt(256);
    var deck = playingFrom(3000);
    deck.slip = true;
    deck = command_(remaining(deck, &marks, 2000, 9000), .reverse).deck;
    for (0..12) |_| {
        const r = render(deck, &idle, deck_limits, 0);
        if (r.step != 0) try testing.expect(r.first.? >= 2000);
        deck = r.deck;
    }
    try testing.expect(deck.track.loaded.at.frame >= 2000 and deck.track.loaded.at.frame < 2000 + block_frames);
    try testing.expectEqual(@as(Step, 0), deck.track.loaded.step);
    try testing.expectEqual(Loop.none, deck.track.loaded.loop);
    deck = command_(deck, .reverse_up).deck;
    try testing.expectEqual(@as(u32, 3000 + 12 * block_frames), deck.track.loaded.at.frame);
    try testing.expectEqual(unit, renderBlocks(&deck, 1).step);

    // a hand that pulls the record back to there, holds on, and lets go: the deck plays on, all of it
    var pulled = remaining(playingFrom(3000), &marks, 2000, 9000);
    var h = handAt(&pulled, 0);
    h.press(&pulled, 1 * ms, true);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    for ([_]i32{ -7, 0 }) |counts| for (0..100) |_| {
        t += 1 * ms;
        h.reply(&pulled, t, counts, if (counts == 0) null else 145);
        while (wake < t) : (wake += block_ns) {
            const r = h.block_(&pulled, wake);
            if (r.step != 0) try testing.expect(r.first.? >= 2000);
        }
    };
    try testing.expectEqual(Position{ .frame = 2000 }, pulled.track.loaded.at);
    try testing.expectEqual(Loop.none, pulled.track.loaded.loop);
    h.press(&pulled, t, false);
    for (0..60) |_| {
        _ = h.block_(&pulled, wake);
        wake += block_ns;
    }
    try testing.expectEqual(Loop.none, pulled.track.loaded.loop);
    try testing.expect(pulled.track.loaded.at.frame > 2000 + 1024);
}

test "a scan keeps to what there is: at its end the scan is over, and the deck loops there, or plays on from its first frame" {
    var deck = play(trackOf(2_000_000)).deck;
    deck.track.loaded.at = .{ .frame = 1_800_000 };
    _ = renderBlocks(&deck, 1);
    deck = remaining(deck, &no_marks, 1_000_000, 1_900_000);
    var on = searchHeld(deck, &no_marks, .forward).deck;
    for (0..200) |_| {
        const r = render(on, &idle, deck_limits, 0);
        try testing.expect(r.first.? >= 1_000_000 and r.first.? < 1_900_000);
        on = r.deck;
    }
    try testing.expectEqual(Transport.playing, on.track.loaded.transport);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1_900_000 - 2 * rate, .out = 1_900_000 } }, on.track.loaded.loop);
    var back = deck;
    back.track.loaded.at = .{ .frame = 1_050_000 };
    back = searchHeld(back, &no_marks, .back).deck;
    for (0..200) |_| {
        const r = render(back, &idle, deck_limits, 0);
        try testing.expect(r.first.? >= 1_000_000 and r.first.? < 1_900_000);
        back = r.deck;
    }
    try testing.expectEqual(Transport.playing, back.track.loaded.transport);
    try testing.expectEqual(Loop.none, back.track.loaded.loop);
}

test "a jump with QUANTIZE on to a point near the first frame there is taken at the beat or the block after, and is the point's jump; one whose beat is past what there is is at once, and RELOOP's loop is the one played" {
    var marks = marksAt(256);
    marks.points.set(.{ .hot_cue = 0 }, 2048, long_frames) catch unreachable;
    var deck = playingFrom(5000);
    deck.quantize = true;
    const near = commandWith(remaining(deck, &marks, 2000, 9000), &marks, .{ .pad = 0 });
    try testing.expectEqual(@as(?Refused, null), near.refused);
    var now = near.deck;
    var cuts: u32 = 0;
    for (0..8) |_| {
        const r = render(now, &idle, deck_limits, 0);
        if (r.taken) |cut| {
            try testing.expectEqual(Cut.hot_cue, cut);
            // on the beat to the frame: as far past the point as the deck was past its beat
            try testing.expectEqual(@as(u32, 0), (r.first.? - 2048 + 5120 - now.track.loaded.at.frame) % 256);
            cuts += 1;
        }
        now = r.deck;
    }
    try testing.expectEqual(@as(u32, 1), cuts);
    try testing.expectEqual(Loop.none, now.track.loaded.loop);

    var late = playingFrom(2570);
    late.quantize = true;
    late.track.loaded.loop = .{ .set = .{ .in = 1024, .out = 1536 } };
    const again = commandWith(remaining(late, &marks, 0, 2600), &marks, .reloop);
    try testing.expectEqual(@as(?Cut, .reloop), again.cut);
    try testing.expectEqual(@as(u32, 1024), again.deck.track.loaded.at.frame);
    now = again.deck;
    _ = renderBlocks(&now, 40);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1024, .out = 1536 } }, now.track.loaded.loop);
    // a beat in the last block there: the jump, and no loop in its place
    var last = playingFrom(2400);
    last.quantize = true;
    last.track.loaded.loop = .{ .set = .{ .in = 1024, .out = 1536 } };
    now = commandWith(remaining(last, &marks, 0, 2570), &marks, .reloop).deck;
    try testing.expect(now.track.loaded.waiting != null);
    _ = renderBlocks(&now, 40);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1024, .out = 1536 } }, now.track.loaded.loop);
}

test "a loop that reaches outside is left where the deck would go round it, still set: with the end the track's own the deck plays to that end and is stopped there" {
    const marks = marksAt(256);
    var deck = remaining(playingFrom(9500), &marks, 9000, long_frames);
    deck.track.loaded.loop = .{ .looping = .{ .in = 8500, .out = 9600 } };
    _ = renderBlocks(&deck, 2);
    try testing.expectEqual(Loop{ .set = .{ .in = 8500, .out = 9600 } }, deck.track.loaded.loop);
    _ = renderBlocks(&deck, 60);
    try testing.expectEqual(Transport.stopped, deck.track.loaded.transport);
    try testing.expectEqual(@as(u32, long_frames), deck.track.loaded.at.frame);
    var back = command_(remaining(playingFrom(2900), &marks, 0, 3000), .reverse).deck;
    back.track.loaded.loop = .{ .looping = .{ .in = 2000, .out = 3500 } };
    for (0..60) |_| {
        const r = render(back, &idle, deck_limits, 0);
        try testing.expectEqual(@as(?Cut, null), r.taken);
        back = r.deck;
    }
    try testing.expectEqual(Transport.stopped, back.track.loaded.transport);
    try testing.expectEqual(@as(u32, 0), back.track.loaded.at.frame);
    // with SLIP on such a loop holds the deck away: left, the deck is where it would have been
    var away = playingFrom(2500);
    away.slip = true;
    away = commandWith(remaining(away, &marks, 2300, 9000), &marks, .loop_in).deck;
    away.track.loaded.loop = .{ .looping = .{ .in = 2200, .out = 2800 } };
    away.holds.begin(.loop, .down);
    away.track.loaded.slip = .{ .frame = 2500 };
    _ = renderBlocks(&away, 10);
    try testing.expectEqual(@as(?Position, null), away.track.loaded.slip);
    try testing.expectEqual(@as(u32, 2500 + 10 * block_frames), away.track.loaded.at.frame);
}

test "4 BEAT held as its loop gives way ends the hold: the loop made in its place is not doubled" {
    const marks = marksAt(256);
    var deck = commandWith(remaining(playingFrom(2700), &marks, 0, 3000), &marks, .four_beat).deck;
    try testing.expect(deck.holds.of(.four_beat).flag);
    _ = renderBlocks(&deck, 6);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1976, .out = 3000 } }, deck.track.loaded.loop);
    try testing.expect(!deck.holds.of(.four_beat).flag);
}

test "4 BEAT held as its loop is left for what there is, and held from a press that made no loop as the last beats are looped, is a hold of neither loop" {
    const marks = marksAt(256);
    // 1300 to 2324, whose start goes: left at its end, and nothing made there
    var left = commandWith(playingFrom(1300), &marks, .four_beat).deck;
    _ = renderBlocks(&left, 3);
    left = remaining(left, &marks, 1500, 9000);
    try testing.expect(left.holds.of(.four_beat).flag);
    _ = renderBlocks(&left, 6);
    try testing.expectEqual(Loop{ .set = .{ .in = 1300, .out = 2324 } }, left.track.loaded.loop);
    try testing.expect(!left.holds.of(.four_beat).flag);

    // no grid, no loop: the key is down all the same
    const pressed = commandWith(playingFrom(2700), &no_marks, .four_beat);
    try testing.expectEqual(@as(?Refused, .no_grid), pressed.refused);
    var made = remaining(pressed.deck, &marks, 0, 3000);
    try testing.expect(made.holds.of(.four_beat).flag);
    _ = renderBlocks(&made, 6);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1976, .out = 3000 } }, made.track.loaded.loop);
    try testing.expect(!made.holds.of(.four_beat).flag);
}

test "what there is said while a jump waits to go elsewhere ends the wait; and a stopped deck on a hot cue, a loop's start or a stored loop that is not there is not sounded from it" {
    var marks = marksAt(256);
    marks.points.set(.{ .hot_cue = 0 }, 9000, long_frames) catch unreachable;
    var deck = playingFrom(2700);
    deck.quantize = true;
    deck = commandWith(deck, &marks, .{ .pad = 0 }).deck;
    try testing.expect(deck.track.loaded.waiting != null);
    deck = remaining(deck, &marks, 0, 3000);
    try testing.expectEqual(null, deck.track.loaded.waiting);
    _ = renderBlocks(&deck, 20);
    try testing.expectEqual(@as(u32, 0), deck.track.loaded.cue);

    var still = play(playingFrom(5000)).deck;
    _ = renderBlocks(&still, 50);
    still.track.loaded.at = .{ .frame = 9000 };
    still.track.loaded.loop = .{ .set = .{ .in = 9000, .out = 9500 } };
    still = remaining(still, &marks, 0, 3000);
    for ([_]D.Command{ .{ .pad = 0 }, .reloop }) |sent| {
        const n = commandWith(still, &marks, sent);
        try testing.expectEqual(@as(?Refused, .unreadable), n.refused);
        try testing.expectEqual(still, n.deck);
    }
    // a point set where it stands is no jump
    try testing.expectEqual(@as(?Refused, null), commandWith(still, &marks, .{ .pad = 1 }).refused);
}

test "a block that turns round inside it keeps to what there is at both ends" {
    const marks = marksAt(256);
    for ([_]struct { Step, Step, u32 }{
        .{ -unit >> 3, 8 * unit, 2990 },
        .{ 8 * unit, -unit >> 3, 2990 },
        .{ unit >> 3, -8 * unit, 1010 },
        .{ -8 * unit, unit >> 3, 1010 },
    }) |case| for ([_]bool{ false, true }) |forward| {
        const from, const to, const at = case;
        var now = remaining(playingFrom(at), &marks, 1000, 3000).track.loaded;
        var holds: Holds = .{};
        const rests = D.keptThere(&now, &holds, from, to, forward);
        try testing.expectEqual(!forward == (at == 2990), rests);
        try testing.expectEqual(!rests, now.loop == .looping);
    };
    // nor is a block that turns taken round a loop the deck has not come to
    for ([_]struct { Step, Step, u32, bool }{
        .{ unit, -unit, 1010, true },
        .{ unit, -unit, 1200, false },
        .{ -unit, unit, 2990, true },
        .{ -unit, unit, 2700, false },
    }) |case| {
        const from, const to, const at, const rests = case;
        var now = remaining(playingFrom(at), &marks, 1000, 3000).track.loaded;
        const loop: Loop = .{ .looping = .{ .in = 2000, .out = 2256 } };
        now.loop = loop;
        var holds: Holds = .{};
        try testing.expectEqual(rests, D.keptThere(&now, &holds, from, to, true));
        try testing.expectEqual(loop, now.loop);
    }
}

test "a deck outside what there is with a loop played out there leaves the loop, still set, and is put inside" {
    const marks = marksAt(256);
    var deck = playingFrom(1000);
    deck.track.loaded.loop = .{ .looping = .{ .in = 900, .out = 1412 } };
    deck = remaining(deck, &marks, 2000, 6000);
    for (0..100) |n| {
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expect(r.first.? >= 2000 and r.first.? < 6000);
        try testing.expectEqual(if (n == 0) Cut.reloop else null, r.taken);
        deck = r.deck;
    }
}

test "a deck outside what there is with a loop played inside it is put in that loop, by whole lengths of it, from either side" {
    const marks = marksAt(256);
    const loop: Loop = .{ .looping = .{ .in = 2000, .out = 2256 } };
    for ([_][2]u32{ .{ 5000, 2184 }, .{ 500, 2036 } }) |case| {
        var deck = remaining(playingFrom(1500), &marks, 1000, 3000);
        deck.track.loaded.loop = loop;
        deck.track.loaded.at = .{ .frame = case[0] };
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expectEqual(@as(?Cut, .reloop), r.taken);
        try testing.expectEqual(case[1], r.first.?);
        try testing.expectEqual(loop, r.deck.track.loaded.loop);
    }
}

test "SLIP does not hold a deck away by the loop it is put in from outside what there is" {
    const marks = marksAt(256);
    var deck = remaining(playingFrom(1500), &marks, 1000, 3000);
    deck.slip = true;
    deck.track.loaded.at = .{ .frame = 5000 };
    deck = render(deck, &idle, deck_limits, 0).deck;
    try testing.expectEqual(Loop{ .looping = .{ .in = 1976, .out = 3000 } }, deck.track.loaded.loop);
    try testing.expectEqual(@as(?Position, null), deck.track.loaded.slip);
}

test "a hand let go at the end of what there is, its record pulled far past it, is off the deck once the platter is still" {
    const marks = marksAt(256);
    var deck = remaining(playingFrom(3000), &marks, 2000, 9000);
    var h = handAt(&deck, 0);
    h.press(&deck, 1 * ms, true);
    var t: u64 = 1 * ms;
    var wake: u64 = 4 * ms;
    for (0..400) |n| {
        t += 1 * ms;
        // pulled back, let go as it turns, and still soon after
        if (n == 100) h.press(&deck, t, false);
        h.reply(&deck, t, if (n < 110) -7 else 0, if (n < 110) 145 else null);
        while (wake < t) : (wake += block_ns) _ = h.block_(&deck, wake);
    }
    try testing.expect(deck.platter == .free);
    try testing.expect(deck.track.loaded.at.frame > 2000);
}

test "of a track with several runs there, a deck loops at the end of the one it is in; a pad, CUE and SEARCH go to another, at once with QUANTIZE on, and it is the deck's from then" {
    var own: TrackMarks = .{ .marks = marksAt(256) };
    own.marks.points.set(.{ .hot_cue = 0 }, 9000, long_frames) catch unreachable;
    own.marks.points.set(.{ .hot_cue = 1 }, 7000, long_frames) catch unreachable;
    const S = struct {
        var marks: *TrackMarks = undefined;
        fn next(deck: D.Deck, event: D.Event) D.Next {
            return D.next(deck, marks, &idle, deck_limits, event, 0);
        }
    };
    S.marks = &own;
    const there = thereOf(&.{ .{ .in = 9000, .out = 12_000 }, .{ .in = 0, .out = 3000 }, .{ .in = 5, .out = 5 } });
    var deck = S.next(playingFrom(1000), .{ .remains = &there }).deck;
    try testing.expectEqual(@as(u8, 2), own.there.count);
    try testing.expectEqual(@as(u32, 3000), deck.track.loaded.remains.?.out);
    _ = renderBlocks(&deck, 30);
    try testing.expectEqual(Loop{ .looping = .{ .in = 1976, .out = 3000 } }, deck.track.loaded.loop);
    deck.quantize = true;
    // to a place in neither
    const none = S.next(deck, .{ .command = .{ .pad = 1 } });
    try testing.expectEqual(@as(?Refused, .unreadable), none.refused);
    try testing.expectEqual(deck, none.deck);
    const far = S.next(deck, .{ .command = .{ .pad = 0 } });
    try testing.expectEqual(@as(?Cut, .hot_cue), far.cut);
    try testing.expectEqual(null, far.deck.track.loaded.waiting);
    try testing.expect(far.deck.quantize);
    try testing.expectEqual(Position{ .frame = 9000 }, far.deck.track.loaded.at);
    try testing.expectEqual(Remains{ .in = 9000, .out = 12_000, .last = 10_976, .first = 10_024 }, far.deck.track.loaded.remains.?);
    deck = far.deck;
    for (0..100) |n| {
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expectEqual(@as(?Cut, null), r.taken);
        if (n < 20) try testing.expectEqual(@as(u32, 9000) + @as(u32, @intCast(n)) * block_frames, r.first.?);
        deck = r.deck;
    }
    try testing.expectEqual(Loop{ .looping = .{ .in = 10_976, .out = 12_000 } }, deck.track.loaded.loop);
    // within the run a jump waits for its beat as ever
    deck.track.loaded.loop = .none;
    deck.track.loaded.at = .{ .frame = 10_000 };
    try testing.expect(S.next(deck, .{ .command = .{ .pad = 0 } }).deck.track.loaded.waiting != null);
    // and back to the first with CUE
    deck.track.loaded.cue = 100;
    deck = S.next(deck, .{ .reply = .{ .pressed = .{ .cue = true }, .ns = 0 } }).deck;
    try testing.expectEqual(@as(u32, 100), deck.track.loaded.at.frame);
    try testing.expectEqual(@as(u32, 3000), deck.track.loaded.remains.?.out);
    // another load has none of it
    _ = S.next(deck, .{ .command = .{ .load = .{ .of = lane0, .frames = long_frames } } });
    try testing.expectEqual(There{}, own.there);
}

test "a deck in no run is the nearest's; no more runs are taken than there is room for" {
    const there = thereOf(&.{ .{ .in = 100, .out = 200 }, .{ .in = 1000, .out = 2000 } });
    for ([_]struct { u32, u32 }{ .{ 0, 100 }, .{ 150, 100 }, .{ 599, 100 }, .{ 600, 1000 }, .{ 1999, 1000 }, .{ 9000, 1000 } }) |case|
        try testing.expectEqual(case[1], there.near(case[0]).?.in);
    try testing.expectEqual(null, there.at(200));
    try testing.expectEqual(null, (There{}).near(0));
    var full: There = .{};
    for (0..There.most + 1) |n| full.add(.{ .in = @intCast(10 * n), .out = @intCast(10 * n + 5) }, 1000);
    try testing.expectEqual(@as(u8, There.most), full.count);
}

test "with SLIP on a jump to another run of what there is ends slip: the deck plays on there when its pad comes up; and slip whose place is not in the deck's run ends as the runs are said" {
    var own: TrackMarks = .{ .marks = marksAt(256) };
    own.marks.points.set(.{ .hot_cue = 0 }, 1000, long_frames) catch unreachable;
    const there = thereOf(&.{ .{ .in = 0, .out = 3000 }, .{ .in = 9000, .out = 12_000 } });
    var deck = playingFrom(9500);
    deck.slip = true;
    const away = D.next(deck, &own, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0).deck;
    try testing.expect(away.track.loaded.slip != null);
    deck = D.next(deck, &own, &idle, deck_limits, .{ .remains = &there }, 0).deck;
    deck = D.next(deck, &own, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0).deck;
    try testing.expectEqual(null, deck.track.loaded.slip);
    try testing.expect(!deck.holds.away());
    _ = renderBlocks(&deck, 5);
    const up = D.next(deck, &own, &idle, deck_limits, .{ .command = .{ .pad_up = 0 } }, 0);
    try testing.expectEqual(@as(?Cut, null), up.cut);
    try testing.expectEqual(@as(u32, 1000 + 5 * block_frames), up.deck.track.loaded.at.frame);
    const said = D.next(away, &own, &idle, deck_limits, .{ .remains = &there }, 0).deck;
    try testing.expectEqual(null, said.track.loaded.slip);
    try testing.expect(!said.holds.away());
}

test "with SLIP on a loop that reaches past the end is left there: slip puts the deck where it would have been, and the loop made at the end holds nothing away" {
    const marks = marksAt(256);
    var deck = playingFrom(2500);
    deck.slip = true;
    deck = commandWith(remaining(deck, &marks, 0, 3000), &marks, .four_beat).deck;
    _ = renderBlocks(&deck, 1);
    try testing.expect(deck.holds.on(.loop));
    for (0..30) |_| {
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expect(r.first.? < 3000);
        deck = r.deck;
    }
    try testing.expectEqual(Loop{ .looping = .{ .in = 1976, .out = 3000 } }, deck.track.loaded.loop);
    try testing.expect(!deck.holds.away());
}

test "RELOOP/EXIT leaves the loop of a stopped deck that stands outside" {
    const marks = marksAt(256);
    var deck = play(playingFrom(100)).deck;
    _ = renderBlocks(&deck, 50);
    deck.track.loaded.at = .{ .frame = 100 };
    deck.track.loaded.loop = .{ .looping = .{ .in = 2000, .out = 3000 } };
    const left = commandWith(remaining(deck, &marks, 2000, 3000), &marks, .reloop);
    try testing.expectEqual(@as(?Refused, null), left.refused);
    try testing.expectEqual(Loop{ .set = .{ .in = 2000, .out = 3000 } }, left.deck.track.loaded.loop);
}

test "a deck whose motor still turns round at the end behind it rests there and then plays on, no loop made; its place underneath waits there too" {
    const marks = marksAt(256);
    for ([_]bool{ false, true }) |slips| {
        var deck = playingFrom(2144);
        deck = command_(deck, .reverse).deck;
        _ = renderBlocks(&deck, 1);
        deck.track.loaded.at = .{ .frame = 2144 };
        deck = command_(deck, .{ .brake_ms = 100 }).deck;
        deck = command_(remaining(deck, &marks, 2000, 9000), .reverse).deck;
        if (slips) {
            deck.track.loaded.slip = deck.track.loaded.at;
            deck.holds.begin(.pad, .keyed(.hotCue(0)));
        }
        for (0..200) |_| {
            const r = render(deck, &idle, deck_limits, 0);
            try testing.expect(r.first.? >= 2000);
            deck = r.deck;
            if (deck.track.loaded.slip) |under| try testing.expect(under.frame >= 2000 and under.frame < 9000);
            if (deck.track.loaded.at.frame > 4000) break;
        }
        try testing.expectEqual(Loop.none, deck.track.loaded.loop);
        try testing.expect(deck.track.loaded.at.frame > 4000);
    }
}

test "PLAY with a hand at rest on a deck outside puts it inside as without the hand, a cut" {
    const marks = marksAt(256);
    for ([_]struct { u32, u32 }{ .{ 3500, 3500 - 2 * 256 }, .{ 1300, 1300 + 1024 } }) |case| {
        const from, const to = case;
        for ([_]bool{ false, true }) |hand| {
            var deck = play(playingFrom(from)).deck;
            _ = renderBlocks(&deck, 50);
            deck.track.loaded.at = .{ .frame = from };
            deck = remaining(deck, &marks, 2000, 3000);
            var h = handAt(&deck, 0);
            if (hand) h.press(&deck, 1 * ms, true);
            for (0..20) |n| _ = h.block_(&deck, 1 * ms + n * block_ns);
            try testing.expectEqual(from, deck.track.loaded.at.frame);
            deck = play(deck).deck;
            const r = h.block_(&deck, 1 * ms + 20 * block_ns);
            try testing.expectEqual(@as(?Cut, .reloop), r.taken);
            try testing.expectEqual(to, r.first.?);
        }
    }
}

test "SHIFT and LOOP IN to a loop's start in another run ends a jump that waits" {
    var own: TrackMarks = .{ .marks = marksAt(256) };
    own.marks.points.set(.{ .hot_cue = 0 }, 9200, long_frames) catch unreachable;
    const there = thereOf(&.{ .{ .in = 0, .out = 3000 }, .{ .in = 9000, .out = 12_000 } });
    var deck = playingFrom(9700);
    deck.quantize = true;
    deck.track.loaded.loop = .{ .looping = .{ .in = 2000, .out = 9800 } };
    deck = D.next(deck, &own, &idle, deck_limits, .{ .remains = &there }, 0).deck;
    for ([_]D.Command{ .{ .pad = 0 }, .{ .shift = true }, .loop_in }) |sent| deck = D.next(deck, &own, &idle, deck_limits, .{ .command = sent }, 0).deck;
    try testing.expectEqual(@as(u32, 2000), deck.track.loaded.at.frame);
    try testing.expectEqual(@as(u32, 3000), deck.track.loaded.remains.?.out);
    try testing.expectEqual(null, deck.track.loaded.waiting);
}

test "a jump whose beat is in the last block of what there is, to a point as near its first frame, is made in that block: no loop is made in its place" {
    var own: TrackMarks = .{ .marks = marksAt(256) };
    own.marks.points.set(.{ .hot_cue = 0 }, 2010, long_frames) catch unreachable;
    const there = thereOf(&.{.{ .in = 2000, .out = 2820 }});
    var deck = playingFrom(2780);
    deck.quantize = true;
    deck = D.next(deck, &own, &idle, deck_limits, .{ .remains = &there }, 0).deck;
    deck = D.next(deck, &own, &idle, deck_limits, .{ .command = .{ .pad = 0 } }, 0).deck;
    try testing.expectEqual(@as(u32, 2816), deck.track.loaded.waiting.?.beat);
    const r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(u32, 2000), r.first.?);
    try testing.expectEqual(Loop.none, r.deck.track.loaded.loop);
    try testing.expectEqual(null, r.deck.track.loaded.waiting);
}

test "a place underneath that the motor takes to the end behind it, turning round, rests just before that end: the deck put back there plays on, no second cut" {
    const marks = marksAt(256);
    var deck = commandWith(playingFrom(8800), &marks, .{ .brake_ms = 150 }).deck;
    deck = remaining(deck, &marks, 2000, 9000);
    deck.track.loaded.slip = deck.track.loaded.at;
    deck.holds.begin(.pad, .keyed(.hotCue(0)));
    deck = command_(deck, .reverse).deck;
    for (0..200) |_| {
        deck = render(deck, &idle, deck_limits, 0).deck;
        const under = deck.track.loaded.slip.?;
        try testing.expect(under.frame < 9000);
        if (deck.track.loaded.motor < 0) break;
    }
    try testing.expect(deck.track.loaded.motor < 0);
    const back = command_(deck, .{ .pad_up = 0 });
    try testing.expect(back.deck.track.loaded.at.frame > 9000 - 2 * block_frames);
    try testing.expectEqual(@as(?Cut, null), render(back.deck, &idle, deck_limits, 0).taken);
}

test "a stopped deck put outside its run of what there is has the nearest one: PLAY begins there" {
    const marks = marksAt(256);
    var own: TrackMarks = .{ .marks = marks };
    const there = thereOf(&.{ .{ .in = 0, .out = 3000 }, .{ .in = 9000, .out = 12_000 } });
    var deck = playingFrom(100);
    deck.track.loaded.cue = 8900;
    deck = D.next(deck, &own, &idle, deck_limits, .{ .remains = &there }, 0).deck;
    deck = D.next(deck, &own, &idle, deck_limits, .{ .reply = .{ .pressed = .{ .cue = true }, .ns = 0 } }, 0).deck;
    try testing.expectEqual(@as(u32, 8900), deck.track.loaded.at.frame);
    try testing.expectEqual(@as(u32, 9000), deck.track.loaded.remains.?.in);
}

test "slip begun on a deck outside before its first block has its place put inside with the deck, by the same lengths: the two stay on one beat" {
    const marks = marksAt(256);
    var deck = play(playingFrom(1300)).deck;
    _ = renderBlocks(&deck, 50);
    deck.track.loaded.at = .{ .frame = 1300 };
    deck = play(remaining(deck, &marks, 2000, 3000)).deck;
    deck.track.loaded.slip = deck.track.loaded.at;
    deck.holds.begin(.pad, .keyed(.hotCue(0)));
    const r = render(deck, &idle, deck_limits, 0);
    try testing.expectEqual(@as(u32, 1300 + 1024), r.first.?);
    // the motor's first block takes the place underneath half as far as the deck
    try testing.expectEqual(@as(u32, 1300 + 1024 + block_frames / 2), r.deck.track.loaded.slip.?.frame);
}

test "what there is said again leaves slip whose place rests on the track's end" {
    var own: TrackMarks = .{ .marks = marksAt(256) };
    const there = thereOf(&.{.{ .in = 2000, .out = long_frames }});
    var deck = playingFrom(3000);
    deck.track.loaded.slip = .{ .frame = long_frames };
    deck.holds.begin(.pad, .keyed(.hotCue(0)));
    for (0..2) |_| deck = D.next(deck, &own, &idle, deck_limits, .{ .remains = &there }, 0).deck;
    try testing.expectEqual(Position{ .frame = long_frames }, deck.track.loaded.slip.?);
    try testing.expect(deck.holds.away());
}

test "a loop that reaches past the end of what there is is left in the block that comes to that end, which goes on round the loop made there: no cut, and nothing outside heard" {
    const marks = marksAt(256);
    var deck = commandWith(remaining(playingFrom(2500), &marks, 0, 3000), &marks, .four_beat).deck;
    try testing.expect(deck.track.loaded.loop.played().?.out > 3000);
    var at: u32 = 2500;
    for (0..30) |_| {
        const r = render(deck, &idle, deck_limits, 0);
        try testing.expectEqual(@as(?Cut, null), r.taken);
        try testing.expectEqual(at, r.first.?);
        at += block_frames;
        if (at >= 3000) at -= 1024;
        deck = r.deck;
    }
}
