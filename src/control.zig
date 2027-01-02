//! What a deck's controls mean, with no controller's bytes in it: an absolute control that
//! catches up with the value it sets, a key held with a cool-down, a tempo slider's reading
//! as where it stands and the tempo's ranges, and a deck's vinyl times, their lock and the presets. Every
//! machine number is the caller's. docs/spec/control.md.
//!
//! This file is the map and nothing else.
//!
//!   catchup  `Line`, `Curve`, `value`, `Catch`, `Turned`: an absolute control and its catch-up
//!   hold     `Hold`: up, down, or cooling until a time
//!   search   `Numbers`: SEARCH's hold time and how far a tap goes
//!   tempo    `Calibration`, `place`, `over`, `next`: a slider's reading as where it stands, the tempo it asks, and the ranges
//!   vinyl    `Knob`, `Times`, `Preset`, `presets`, `Kept`, `Vinyl`: the brake, start and lift, the lock, the presets
pub const catchup = @import("control/catchup.zig");
pub const hold = @import("control/hold.zig");
pub const search = @import("control/search.zig");
pub const tempo = @import("control/tempo.zig");
pub const vinyl = @import("control/vinyl.zig");

pub const Hold = hold.Hold;
pub const Vinyl = vinyl.Vinyl;

test {
    _ = catchup;
    _ = hold;
    _ = tempo;
    _ = vinyl;
}
