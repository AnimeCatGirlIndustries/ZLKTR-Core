//! The numbers a kernel and a walk are made at (`Shape`), and the one both programs play
//! with (`shared`), so that what the desktop previews sounds as the deck plays.
const constants = @import("../constants.zig");

pub const Shape = struct {
    /// Source frames the kernel reads at a step up to 1, half on each side of a place.
    taps: u32,
    /// How far down the kernel's window puts the stop band, in decibels.
    stop_band_db: u32,
    /// Entries of the kernel's table a source frame; a value between two entries is the
    /// line between them. A power of two.
    table_entries_per_frame: u32,
    /// The step (source frames an output frame) above which the kernel is stretched no
    /// further: above it what is over the output's band folds.
    narrowing: u32,
    /// The greatest step either way; a greater one is held at it, so a block's travel has a
    /// bound.
    greatest_step: u32,
};

/// The shape both programs play with (`constants.sinc`).
pub const shared: Shape = .{
    .taps = constants.sinc.taps,
    .stop_band_db = constants.sinc.stop_band_db,
    .table_entries_per_frame = constants.sinc.table_entries_per_frame,
    .narrowing = constants.sinc.narrowing,
    .greatest_step = constants.sinc.greatest_step,
};
