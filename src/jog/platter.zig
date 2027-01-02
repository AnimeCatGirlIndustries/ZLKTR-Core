//! The platter's state machine: what the platter is doing, which gates every input of a
//! deck. docs/spec/jog.md. Pure; a deck calls it with each edge of its jog's reply and each
//! SHIFT change, and once a block for what the clock alone moves. Its state persists: a
//! let-go does not forget the platter, and the tracker never starts again.
//!
//! What it needs of the deck is `Seen`: where the deck is, the step it last made, its motor,
//! the turn's wake and the thresholds. What it gives back is the state after, and what is to
//! be counted. The state's types are values of no jog; the transitions are `Of(jog, rate)`'s,
//! a jog's tracker and the rate of the deck's frames.
const std = @import("std");
const sinc = @import("../sinc.zig");
const units = @import("../units.zig");
const tracker = @import("tracker.zig");

const Step = sinc.position.Step;
const unit = sinc.position.unit;
const MonoNs = units.MonoNs;
const one = tracker.one;
const ns_per_ms = std.time.ns_per_ms;

/// What the platter is doing.
pub const Tag = enum(u8) {
    /// Not acted on: the motor is heard.
    free,
    /// Turned untouched from rest, slowly and one way, while the motor runs: the rim.
    nudge,
    /// The record under the hand.
    held,
    /// Let go of: the record carried on, returning to the motor.
    spin,
    /// Turned with SHIFT held.
    scrub,
};

/// The platter's state, and what each state keeps: nothing is read in a state it does not
/// belong to.
pub const State = union(Tag) {
    free: Free,
    nudge: Nudge,
    held: Held,
    spin: Spin,
    scrub: Scrub,
};

pub const Free = struct {
    /// The platter has not been still since the last let-go or scrub: it is coasting from the
    /// hand, and its turn nudges nothing.
    coasting: bool = false,
};

pub const Nudge = struct {
    /// The way the platter left its rest.
    way: i2,
};

/// How a hold began.
pub const By = enum { touch, motion };

pub const Held = struct {
    /// Where the hold took the platter and the track, set once: moved only by the place given up
    /// past the greatest step.
    anchor_count: i64,
    anchor_frame: i64,
    /// The follow point, in `one`s: the platter's place while it moves, exactly; the rest
    /// point while it rests.
    follow: i64,
    /// The platter has come to rest here, in `one`s: the band is centred on it, and what the
    /// count does within the band is a resting hand, not heard. Null while it moves.
    rest: ?i64 = null,
    by: By,
    /// On a motor at rest, the touch went off then: let go, the deck goes on following the
    /// platter exactly, the record carried on by the hand's spin, until it is still.
    off: ?MonoNs = null,
    /// Untouched (let go, or a hold by motion): the platter still since then.
    still_since: ?MonoNs = null,
};

pub const Spin = struct {
    /// Begun at a switch-off on a running motor, not yet the release time ago: a touch again
    /// before then is a fresh hold, nothing repaid.
    provisional_until: ?MonoNs = null,
    /// The platter's speed some time ago, to see a hand braking it.
    ref: Ref,
};

/// A sight of the coasting platter: its speed, when, its count, and where the deck was.
pub const Ref = struct {
    speed: Step,
    time: MonoNs,
    count: i64,
    frame: i64,
};

pub const Scrub = struct {
    /// The count the last block had, whole.
    last: i64,
};

/// The machine's thresholds (first guesses, to be set from a
/// recording): one value, given at run time, so that a replay tries them against one
/// recording without rebuilding.
pub const Limits = struct {
    /// How long the touch must be off before a let-go is taken, in milliseconds.
    release_ms: u32,
    /// The hand's speed, in parts a million of the record's: on a running motor an untouched
    /// movement faster than it, or turned round, is a hand; slower and one way, the rim.
    hand_speed_ppm: u32,
    /// A hand catching a spin: more than this share of its speed lost within the window, in
    /// parts a million, or turned round.
    grab_drop_ppm: u32,
    grab_window_ms: u32,
    /// The hold's band, in counts: within it of the rest point a resting hand is not heard.
    hold_band: u32,
    /// The held platter's correction: its error over this many milliseconds of frames, held
    /// to the greater of the floor and a share of the platter's speed, in parts a million.
    correction_ms: u32,
    correction_floor_ppm: u32,
    correction_share_ppm: u32,
    /// A nudge's bend: parts a million a turn a second, held to the most.
    nudge_ppm_a_turn_a_second: u32,
    nudge_most_ppm: u32,
};

/// What the machine needs of the deck at an event, and its thresholds.
pub const Seen = struct {
    limits: Limits,
    /// Where the deck is: where its next block starts, in 2^-32 of a frame; 0 when empty.
    at: i64,
    /// The step the last block ended at.
    step: Step,
    /// The motor's step: not 0 is a running motor, whatever the transport.
    motor: Step,
    /// The deck is set to play: its motor runs, though it passes through rest as it turns
    /// round or has not had its first block.
    plays: bool = false,
    /// The turn's wake, the clock the jog's replies are stamped by.
    wake: MonoNs,
    /// SHIFT held.
    shift: bool,
    /// The whole wheel is a rim (the jog's second way): a touch is not felt, and a turn on a
    /// running motor bends it however fast and whichever way.
    rim: bool = false,
    /// The first and the last place the deck can be put on, in 2^-32 of a frame: its track's
    /// ends, or those of what there is of it. Both 0 when the deck is empty.
    low: i64 = 0,
    high: i64 = 0,

    fn running(seen: Seen) bool {
        return seen.plays or seen.motor != 0;
    }

    /// Whether a hand on the jog is on the record.
    fn felt(seen: Seen, touch: bool) bool {
        return touch and !seen.rim;
    }
};

/// What is counted of a transition.
pub const Noted = enum {
    /// A hold begun by motion, before any touch.
    hold_by_motion,
    /// A hold by motion that ended with no touch confirming it.
    hold_unconfirmed,
    /// A provisional let-go taken back by a touch within the release time.
    letgo_taken_back,
};

pub const Moved = struct {
    state: State,
    noted: ?Noted = null,
};

/// The deck's frames at `rate` a second, a jog of `jog`'s numbers: the transitions, and what
/// a place in counts is in frames.
pub fn Of(comptime jog: tracker.Jog, comptime rate: u32) type {
    return struct {
        /// The jog's tracker, which every transition reads.
        pub const Tracker = tracker.Tracker(jog);

        /// A turn's frames at the record's speed.
        const turn_frames: i64 = @intCast(@divTrunc(@as(u128, jog.turn_ps) * rate, 1_000_000_000_000));

        /// Where the deck was at `time`: where it is less what it has played since, at its
        /// last step (its steps are its own).
        fn atTime(seen: Seen, time: MonoNs) i64 {
            const since: i128 = @divTrunc(@as(i128, seen.wake.since(time)) * rate, std.time.ns_per_s);
            return seen.at - @as(i64, @intCast(@as(i128, seen.step) * since));
        }

        /// The hand's speed as a step.
        fn handSpeed(limits: Limits) Step {
            return tracker.partsOf(unit, limits.hand_speed_ppm);
        }

        /// Where a held platter's follow point is, seen at `p` with the platter `still` or
        /// not. While it moves the follow point is the exact count. When it comes to rest
        /// under a hand the band is centred on the rest point, and what the count does within
        /// it is the hand's jitter, held still. A count leaving the band ends the rest, and the
        /// follow point is the exact count again, with no lag carried. A rest ends by the band
        /// alone: a resting hand rocking a few counts one way may read as a speed, and is still
        /// a resting hand. A hand is known by its touch: let go, or held by motion before any
        /// touch, the follow point is the exact count until the hold ends, every count
        /// followed.
        pub fn follow(limits: Limits, held: Held, p: i64, still: bool) Held {
            const band = @as(i64, limits.hold_band) * one;
            var after = held;
            if (held.by != .touch or held.off != null) {
                after.follow = p;
                after.rest = null;
                return after;
            }
            if (held.rest) |centre| {
                if (@abs(p - centre) <= band) {
                    after.follow = centre;
                    return after;
                }
                after.rest = null;
            }
            after.follow = p;
            if (still) after.rest = p;
            return after;
        }

        /// The correction that keeps a held deck locked to its place. While the platter moves:
        /// 0 within a count's frames, so that a platter at a count's edge does not make the
        /// deck hunt, and past it the error less a count over `correction_ms` of frames, rising
        /// from 0 at the dead band's edge. With the platter still its place stands, and there
        /// is nothing to hunt: the whole error over them, so that the deck settles onto its
        /// place, a silent crawl at the last. Either is held either way to the greater of the
        /// floor and a share of the platter's speed. `e` in 2^-32 of a frame; the correction a
        /// step.
        pub fn correction(limits: Limits, e: i64, speed: Step) Step {
            const frames: i64 = @divTrunc(@as(i64, limits.correction_ms) * rate, 1000);
            if (speed != 0 and @abs(e) <= count_frames) return 0;
            const less = if (speed == 0) e else e - std.math.sign(e) * count_frames;
            const c = @divTrunc(less, frames);
            const floor = tracker.partsOf(unit, limits.correction_floor_ppm);
            const share = tracker.partsOf(@intCast(@abs(speed)), limits.correction_share_ppm);
            const most: i64 = @max(floor, share);
            return std.math.clamp(c, -most, most);
        }

        /// The parts a million a nudge bends the motor by, from the platter's speed: a turn a
        /// second `nudge_ppm_a_turn_a_second`, held to `nudge_most_ppm`.
        pub fn nudgePpm(limits: Limits, speed: Step) i64 {
            // turns a second: the speed in records' speeds over a turn's time
            const turn_ms: i128 = @divTrunc(@as(i128, jog.turn_ps), 1_000_000_000);
            const ppm: i64 = @intCast(@divTrunc(@as(i128, speed) * limits.nudge_ppm_a_turn_a_second * 1000, @as(i128, unit) * turn_ms));
            return std.math.clamp(ppm, -@as(i64, limits.nudge_most_ppm), limits.nudge_most_ppm);
        }

        /// A hold by the switch, anchored where the deck is now: at rest from its start when the
        /// platter is still, so that a resting hand's jitter is not heard.
        fn holdHere(jog_: *const Tracker, at: i64, wake: MonoNs) Held {
            const count = jog_.count * one;
            const still = jog_.at(wake).speed == 0;
            return .{ .anchor_count = count, .anchor_frame = at, .follow = count, .rest = if (still) count else null, .by = .touch };
        }

        /// A let-go on a motor at rest, or a spin whose deck has stopped: the platter followed from
        /// where the deck is, untouched, until it is still (a spin is "a continuation of the
        /// scratch state").
        pub fn released(jog_: *const Tracker, seen: Seen) Held {
            var held = holdHere(jog_, seen.at, seen.wake);
            held.rest = null;
            held.off = seen.wake;
            return held;
        }

        /// A record held when its deck plays and its jog is all rim: PLAY pressed with the wheel
        /// turning. It goes to the motor's speed from the one it has.
        pub fn takenUp(jog_: *const Tracker, seen: Seen) Spin {
            return spinFrom(jog_, seen, false);
        }

        /// A hold by motion, anchored at a reply and where the deck was then.
        fn holdAt(count: i64, frame: i64) Held {
            return .{ .anchor_count = count, .anchor_frame = frame, .follow = count, .by = .motion };
        }

        /// An untouched turn that is a hand's: held from the count before it, and from where the
        /// deck was at its reply.
        fn byMotion(jog_: *const Tracker, seen: Seen, moved: i32, time: MonoNs) Moved {
            return .{ .state = .{ .held = holdAt((jog_.count - moved) * one, atTime(seen, time)) }, .noted = .hold_by_motion };
        }

        /// A spin begun now, the platter's speed at the let-go its first sight.
        fn spinFrom(jog_: *const Tracker, seen: Seen, provisional: bool) Spin {
            return .{
                .provisional_until = if (provisional) seen.wake.after(@as(u64, seen.limits.release_ms) * ns_per_ms) else null,
                .ref = .{ .speed = jog_.speed, .time = seen.wake, .count = jog_.count * one, .frame = seen.at },
            };
        }

        /// The touch went on or off: nothing to a jog that is all rim.
        pub fn touched(state: State, jog_: *const Tracker, seen: Seen, on: bool) Moved {
            if (seen.rim) return .{ .state = state };
            if (on) return switch (state) {
                .free, .nudge => .{ .state = .{ .held = holdHere(jog_, seen.at, seen.wake) } },
                .held => |held| .{ .state = .{ .held = confirmed(held) } },
                .spin => |spin| .{
                    .state = .{ .held = holdHere(jog_, seen.at, seen.wake) },
                    .noted = if (spin.provisional_until != null) .letgo_taken_back else null,
                },
                // kept for after: the tracker has it
                .scrub => .{ .state = state },
            };
            return switch (state) {
                .held => |held| if (seen.running())
                    // the let-go begins at the switch-off, provisionally
                    .{ .state = .{ .spin = spinFrom(jog_, seen, true) } }
                else blk: {
                    // no hand: nothing of a rest under it is kept
                    var waiting = held;
                    waiting.off = seen.wake;
                    waiting.rest = null;
                    break :blk .{ .state = .{ .held = waiting } };
                },
                .free, .nudge, .spin, .scrub => .{ .state = state },
            };
        }

        /// The jog's way changed, to all rim (`rim`) or back: a record held is let go as if the
        /// hand left it, held by a touch or by motion; and back, a hand on the top then holds it,
        /// and a wheel that turns is judged anew, from its next turn. `seen` in either way.
        pub fn wayChanged(state: State, jog_: *const Tracker, seen: Seen, rim: bool) Moved {
            var felt_ = seen;
            felt_.rim = false;
            if (rim) return if (state == .held) touched(state, jog_, felt_, false) else .{ .state = state };
            if (jog_.touch) return touched(state, jog_, felt_, true);
            return .{ .state = if (state == .nudge) .{ .free = .{} } else state };
        }

        /// A hold that a touch confirms: by the switch from here, nothing waiting to let go.
        fn confirmed(held: Held) Held {
            var by_touch = held;
            by_touch.by = .touch;
            by_touch.off = null;
            by_touch.still_since = null;
            return by_touch;
        }

        /// A reply that moved the count by `moved`, at `time`. With SHIFT held it is a scrub's
        /// turn; a touched one is followed by the hold; an untouched one is gated by the state.
        pub fn turned(state: State, jog_: *const Tracker, seen: Seen, moved: i32, time: MonoNs) Moved {
            if (seen.shift) return switch (state) {
                .scrub => .{ .state = state },
                // a spin ends; whatever was, the platter scrubs from the count before this turn
                .free, .nudge, .held, .spin => .{ .state = .{ .scrub = .{ .last = jog_.count - moved } } },
            };
            if (seen.felt(jog_.touch)) return .{ .state = state };
            const way: i2 = if (moved > 0) 1 else -1;
            return switch (state) {
                // all rim, a running motor is bent by whatever the wheel does, a coast too
                .free => |free| if (free.coasting and !(seen.rim and seen.running()))
                    .{ .state = state }
                else if (!seen.running() or (!seen.rim and @abs(jog_.speed) > handSpeed(seen.limits)))
                    byMotion(jog_, seen, moved, time)
                else
                    .{ .state = .{ .nudge = .{ .way = way } } },
                .nudge => |nudge| if (!seen.rim and (way != nudge.way or @abs(jog_.speed) > handSpeed(seen.limits)))
                    byMotion(jog_, seen, moved, time)
                else
                    .{ .state = state },
                .held => |held| blk: {
                    // a hold by motion that moves again is not still
                    var moving = held;
                    moving.still_since = null;
                    break :blk .{ .state = .{ .held = moving } };
                },
                .spin => |spin| blk: {
                    const now = jog_.speed;
                    const was = spin.ref;
                    // a hand braking the coasting platter: much of its speed lost within the
                    // window, or turned round. Only a platter that was turning faster than a hand's
                    // speed is a spin to catch: the drift a lifting hand leaves is slower, and dies
                    // by itself
                    if (!seen.rim and @abs(was.speed) > handSpeed(seen.limits) and time.since(was.time) <= @as(u64, seen.limits.grab_window_ms) * ns_per_ms) {
                        const kept = tracker.partsOf(@intCast(@abs(was.speed)), 1_000_000 - @as(i64, seen.limits.grab_drop_ppm));
                        const turned_round = (now > 0) != (was.speed > 0) and now != 0;
                        if (turned_round or @abs(now) < kept)
                            break :blk .{ .state = .{ .held = holdAt(was.count, was.frame) }, .noted = .hold_by_motion };
                    }
                    var watching = spin;
                    if (time.since(was.time) > @as(u64, seen.limits.grab_window_ms) * ns_per_ms)
                        watching.ref = .{ .speed = now, .time = time, .count = jog_.count * one, .frame = atTime(seen, time) };
                    break :blk .{ .state = .{ .spin = watching } };
                },
                .scrub => .{ .state = state },
            };
        }

        /// SHIFT let go: a scrub ends, held if touched, else free with the scrub's coast ignored.
        pub fn unshifted(state: State, jog_: *const Tracker, seen: Seen) State {
            return switch (state) {
                .scrub => resumed(jog_, seen),
                .free, .nudge, .held, .spin => state,
            };
        }

        /// The jog given back to the platter after something else had it (a scrub, a search, a
        /// loop's end moved): held where the deck is if touched, else free with the platter's turning on
        /// ignored until it has been still.
        pub fn resumed(jog_: *const Tracker, seen: Seen) State {
            return if (seen.felt(jog_.touch)) .{ .held = holdHere(jog_, seen.at, seen.wake) } else .{ .free = .{ .coasting = true } };
        }

        /// A hold gone on with at `frame`, anchored where the platter is now: the follow point
        /// is moved only by a loaded deck's blocks, so on a deck that was empty it is the count
        /// the hold began at.
        fn anchoredAt(held: Held, jog_: *const Tracker, frame: u32) State {
            var moved = held;
            const count = jog_.count * one;
            moved.anchor_frame = @as(i64, frame) << 32;
            moved.anchor_count = count;
            moved.follow = count;
            moved.rest = if (held.rest != null) count else null;
            return .{ .held = moved };
        }

        /// A load or an unload: a spin ends, held if touched (anchored at the new track's
        /// first frame, at rest there if the platter is still then), else free; a hold's place is
        /// the new track's first frame; anything else goes on. The load stops the motor that a
        /// nudge bent, and the next block ends the nudge with it (`tick`).
        pub fn loaded(state: State, jog_: *const Tracker, seen: Seen) State {
            return switch (state) {
                .spin => if (seen.felt(jog_.touch)) .{ .held = holdHere(jog_, 0, seen.wake) } else .{ .free = .{ .coasting = true } },
                .held => |held| anchoredAt(held, jog_, 0),
                .free, .nudge, .scrub => state,
            };
        }

        /// A press put the deck on `cue_frame`: CUE back to its cue point, a cue marked where it
        /// stands, or a jump to a point. A hold goes on, anchored at that frame where the platter
        /// is, so the hand moves the record from there and a coast goes on from it; a spin ends,
        /// Free and coasting; anything else goes on. A nudge keeps nothing of the place the deck
        /// left: it bends the deck on from the new one, or ends with the motor (`tick`).
        pub fn cued(state: State, jog_: *const Tracker, cue_frame: u32) State {
            return switch (state) {
                // the platter turns on from the spin: ignored until it has been still, as at a load
                .spin => .{ .free = .{ .coasting = true } },
                .held => |held| anchoredAt(held, jog_, cue_frame),
                .free, .nudge, .scrub => state,
            };
        }

        /// What the clock alone moves, at the block's time `t` on the platter: a nudge or a coast
        /// ending when the platter is still; a nudge whose motor has come to rest a coast, so that
        /// a paused deck stands where it was paused; an untouched hold (let go on a motor at rest, or begun
        /// by motion) ending once the platter has been still for the release time, Free on a motor
        /// at rest and a spin to the tempo on a running one; a provisional spin confirmed.
        pub fn tick(state: State, jog_: *const Tracker, seen: Seen, t: MonoNs) Moved {
            const still = jog_.at(t).speed == 0;
            return switch (state) {
                .free => |free| .{ .state = .{ .free = .{ .coasting = free.coasting and !still } } },
                .nudge => .{ .state = if (still or !seen.running()) .{ .free = .{ .coasting = !still } } else state },
                .held => |held| blk: {
                    const release = @as(u64, seen.limits.release_ms) * ns_per_ms;
                    if (!seen.felt(jog_.touch) and (held.off != null or held.by == .motion)) {
                        if (!still) {
                            var moving = held;
                            moving.still_since = null;
                            break :blk .{ .state = .{ .held = moving } };
                        }
                        const was_still = held.still_since orelse {
                            var resting = held;
                            resting.still_since = seen.wake;
                            break :blk .{ .state = .{ .held = resting } };
                        };
                        // still, and its count standing: a coast's last counts, under the still
                        // speed and ever further apart, are each followed
                        const since: MonoNs = .from(@max(was_still.value(), jog_.moved.value()));
                        // and the deck on its place, within a frame: a hold untouched ends where
                        // the platter is, never short of it or past it, so that a hold the next
                        // counts begin anchors where the last one left the track (at rest the
                        // deck's block puts it on its place: the deck's block)
                        const place = std.math.clamp(held.anchor_frame + framesOfPlace(held.follow - held.anchor_count), seen.low, seen.high);
                        if (seen.wake.since(since) >= release and @abs(place - seen.at) <= settled) {
                            const noted: ?Noted = if (held.off == null) .hold_unconfirmed else null;
                            // still: on a running motor (a hold by motion) the record returns to
                            // the tempo at the lift ramp; on a motor at rest it is Free and stopped
                            if (seen.running()) break :blk .{ .state = .{ .spin = spinFrom(jog_, seen, false) }, .noted = noted };
                            break :blk .{ .state = .{ .free = .{} }, .noted = noted };
                        }
                    }
                    break :blk .{ .state = state };
                },
                .spin => |spin| blk: {
                    var confirmed_spin = spin;
                    if (spin.provisional_until) |until| if (seen.wake.value() >= until.value()) {
                        confirmed_spin.provisional_until = null;
                    };
                    break :blk .{ .state = .{ .spin = confirmed_spin } };
                },
                .scrub => .{ .state = state },
            };
        }

        /// A count's frames, in 2^-32 of a frame: 12.25.
        pub const count_frames: i64 = framesOfPlace(one);

        /// A deck settled on a still platter's place: within a frame of it.
        pub const settled: i64 = 1 << 32;

        /// The frames of a place in counts (`one`s), in 2^-32 of a frame.
        pub fn framesOfPlace(counts: i64) i64 {
            return @intCast(@divTrunc(@as(i128, counts) * (@as(i128, turn_frames) << 32), @as(i128, jog.counts_a_turn) * one));
        }
    };
}

const testing = std.testing;

/// The jog the cases read: 6,480 counts a turn of 1.8 s, a tick of 1.92 us and a period of
/// two counts, still under 0.05 of the record's speed, its frames at 44,100 a second.
const P = Of(.{ .counts_a_turn = 6_480, .turn_ps = 1_800_000_000_000, .period_tick_ps = 1_920_000, .counts_a_period = 2, .still_ppm = 50_000, .cadence_most_ms = 10, .look_back_ms = 2, .rest_after_ms = 10, .recent = 8 }, 44_100);

/// The thresholds the cases read: the release 25 ms, a hand at a quarter of the record's
/// speed, a grab losing a quarter of a spin's speed within 20 ms, a band of 24 counts, the
/// correction over 50 ms held to 3% or 15% of the platter's speed, a nudge of 250,000 ppm a
/// turn a second held to 4%.
const test_limits: Limits = .{ .release_ms = 25, .hand_speed_ppm = 250_000, .grab_drop_ppm = 250_000, .grab_window_ms = 20, .hold_band = 24, .correction_ms = 50, .correction_floor_ppm = 30_000, .correction_share_ppm = 150_000, .nudge_ppm_a_turn_a_second = 250_000, .nudge_most_ppm = 40_000 };

fn mono(ns: u64) MonoNs {
    return .from(ns);
}

/// A sample of the case's, touched, counting up.
fn touchedReply(count: u16, period: ?u16) tracker.Sample {
    return .{ .down = false, .touch = true, .count = count, .period = period };
}

test "a load that ends a touched spin judges the platter at the load's time; a nudge is the next block's to end" {
    var jog_: P.Tracker = .{};
    _ = jog_.feed(touchedReply(1000, null), mono(1000 * ns_per_ms), 0);
    _ = jog_.feed(touchedReply(1004, 289), mono(1001 * ns_per_ms), 1);
    _ = jog_.feed(touchedReply(1008, 289), mono(1002 * ns_per_ms), 2);
    const seen: Seen = .{ .limits = test_limits, .at = 0, .step = 0, .motor = 0, .wake = mono(1002 * ns_per_ms), .shift = false };
    // turning at the load: the hold is not at rest, as it would be judged at the oldest reply
    const held = P.loaded(.{ .spin = undefined }, &jog_, seen).held;
    try testing.expectEqual(@as(?i64, null), held.rest);
    try testing.expectEqual(@as(i64, 1008 * one), held.anchor_count);
    try testing.expectEqual(State{ .nudge = .{ .way = 1 } }, P.loaded(.{ .nudge = .{ .way = 1 } }, &jog_, seen));
}

test "the follow point is the exact count while the platter moves; at rest the band holds its jitter; leaving the band, the exact count again with no lag" {
    const band = @as(i64, test_limits.hold_band) * one;
    var held: Held = .{ .anchor_count = 0, .anchor_frame = 0, .follow = 0, .by = .touch };
    // moving: exactly the count
    held = P.follow(test_limits, held, 100 * one, false);
    try testing.expectEqual(@as(i64, 100 * one), held.follow);
    try testing.expectEqual(@as(?i64, null), held.rest);
    // still there: the rest point
    held = P.follow(test_limits, held, 101 * one, true);
    try testing.expectEqual(@as(?i64, 101 * one), held.rest);
    // jitter within the band either way, moving or not: held at the rest point
    held = P.follow(test_limits, held, 101 * one + band, false);
    try testing.expectEqual(@as(i64, 101 * one), held.follow);
    held = P.follow(test_limits, held, 101 * one - band, true);
    try testing.expectEqual(@as(i64, 101 * one), held.follow);
    // past the band: the exact count, the rest over
    held = P.follow(test_limits, held, 101 * one + band + one, false);
    try testing.expectEqual(101 * one + band + one, held.follow);
    try testing.expectEqual(@as(?i64, null), held.rest);
}

test "while the platter moves the correction is 0 within a count and past it the error less a count over 50 ms; still, the whole error; held to the greater of 3% and 15% of the platter's speed" {
    try testing.expectEqual(@as(Step, 0), P.correction(test_limits, -P.count_frames, unit));
    try testing.expectEqual(@as(Step, 0), P.correction(test_limits, 0, 0));
    // still, inside a count too: the deck settles onto its place
    try testing.expectEqual(@divTrunc(P.count_frames, 2205), P.correction(test_limits, P.count_frames, 0));
    // fifty frames off, a platter at the record's speed: (50 - 12.25) frames over 2,205
    try testing.expectEqual(@divTrunc((50 << 32) - P.count_frames, 2205), P.correction(test_limits, 50 << 32, unit));
    // a platter still: the whole fifty over 2,205, 2.3%, under the floor, so that the deck
    // crosses into the dead band and stops in it; a hair outside it, still a push in
    try testing.expectEqual(@divTrunc(50 << 32, 2205), P.correction(test_limits, 50 << 32, 0));
    try testing.expectEqual(-@divTrunc(P.count_frames + 1, 2205), P.correction(test_limits, -P.count_frames - 1, 0));
    // ten thousand frames off: held to 3% of the record's speed while still, to 15% of a
    // platter at 3
    try testing.expectEqual(@divTrunc(@as(Step, unit) * 30_000, 1_000_000), P.correction(test_limits, 10_000 << 32, 0));
    try testing.expectEqual(-@divTrunc(3 * @as(Step, unit) * 150_000, 1_000_000), P.correction(test_limits, -10_000 << 32, -3 * unit));
}

test "a count is 12.25 frames: a turn's 1.8 s of 44,100 over 6,480 counts" {
    try testing.expectEqual(@as(i64, 12 << 32 | 1 << 30), P.count_frames);
}

test "a nudge bends by 250,000 parts a million for a turn a second, held to 4%" {
    // a platter at the record's speed is a turn in 1.8 s: 138,888 ppm, held to 40,000
    try testing.expectEqual(@as(i64, test_limits.nudge_most_ppm), P.nudgePpm(test_limits, unit));
    // a tenth of that: 13,888
    const tenth = P.nudgePpm(test_limits, @divTrunc(unit, 10));
    try testing.expect(tenth > 13_800 and tenth < 13_900);
    try testing.expectEqual(-tenth, P.nudgePpm(test_limits, -@divTrunc(unit, 10)));
}

test "CUE, or a jump to a point: a spin ends, Free and coasting; a hold goes on anchored at the point where the platter is; a nudge goes on" {
    const jog_: P.Tracker = .{ .count = 40 };
    try testing.expectEqual(State{ .free = .{ .coasting = true } }, P.cued(.{ .spin = undefined }, &jog_, 1_000));
    const held: Held = .{ .anchor_count = 5 * one, .anchor_frame = 7 << 32, .follow = 9 * one, .rest = 9 * one, .by = .touch };
    const moved = P.cued(.{ .held = held }, &jog_, 1_000).held;
    try testing.expectEqual(@as(i64, 1_000) << 32, moved.anchor_frame);
    try testing.expectEqual(40 * one, moved.anchor_count);
    try testing.expectEqual(40 * one, moved.follow);
    try testing.expectEqual(@as(?i64, 40 * one), moved.rest);
    try testing.expectEqual(State{ .free = .{ .coasting = true } }, P.cued(.{ .free = .{ .coasting = true } }, &jog_, 1_000));
    // a nudge keeps nothing of the place the deck left, and goes on
    try testing.expectEqual(State{ .nudge = .{ .way = 1 } }, P.cued(.{ .nudge = .{ .way = 1 } }, &jog_, 1_000));
}
