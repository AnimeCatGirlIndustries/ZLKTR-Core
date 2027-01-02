//! SEARCH's numbers: how long a key is down before it is a hold and no tap, how far a
//! tap takes a deck, and how a held key scans. docs/spec/deck-search.md. First values, one definition
//! for every program that plays a deck: a program's deck takes them as they stand
//! (`deck.Description.search`).

pub const Numbers = struct {
    /// How long a key is down before it is a hold and no tap, in ms.
    hold_ms: u16 = 330,
    /// A paused deck's tap is one step, this many to a second of the track: 294 frames at
    /// 44,100 Hz. Fine enough to set a cue by ear.
    steps_a_second: u16 = 150,
    /// A playing deck's tap, in the grid's beats.
    tap_beats: u8 = 4,
    /// A playing deck's tap on a track with no grid, in ms.
    tap_no_grid_ms: u32 = 2_000,
    /// SHIFT and a tap, the large jump, in ms.
    large_ms: u32 = 20_000,
    /// A scan, the key held: how long the track is heard at the tempo's step before each
    /// skip, and how far a skip goes forward and back, in ms of the track. About fifty
    /// times the record's speed either way, the place still found by ear.
    scan_heard_ms: u32 = 133,
    scan_forward_ms: u32 = 6_570,
    scan_back_ms: u32 = 7_030,
    /// The jog turned while a key is held: a skip is longer the faster it turns, from those
    /// above to this at `jog_most_ppm` of the record's speed, about 135 times that speed. A
    /// jog slower than `jog_least_ppm` is at rest.
    scan_most_ms: u32 = 17_900,
    jog_most_ppm: u32 = 2_300_000,
    jog_least_ppm: u32 = 50_000,
    /// TRACK SEARCH back puts a deck that is further than this into its track, in ms, on the
    /// track's start.
    track_start_ms: u32 = 2_000,
};
