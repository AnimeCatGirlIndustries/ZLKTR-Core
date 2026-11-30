//! The windowed-sinc resampler: a track's frames become output frames at a step, forwards
//! or backwards, from a stop to a greatest step, pitch following speed; or a file at one
//! rate becomes frames at another. Pure, holding no state. docs/spec/sinc.md.
//!
//! This file is the map: one line a file.
//!
//!   shape     the numbers a kernel and a walk are made at; the one both programs play with
//!   window    the Kaiser window and the Bessel function it is made of
//!   kernel    the windowed sinc as one table at a shape; one output frame from the frames round a place
//!   position  a place in a track and a step through it, as whole numbers; a step's line; a block's walk
//!   reach     the walk made once, its places kept, and the frames it reads named
//!   resample  what a caller calls: a block's walk, then its fill
pub const shape = @import("sinc/shape.zig");
pub const window = @import("sinc/window.zig");
pub const kernel = @import("sinc/kernel.zig");
pub const position = @import("sinc/position.zig");
pub const reach = @import("sinc/reach.zig");
pub const resample = @import("sinc/resample.zig");

pub const Shape = shape.Shape;
pub const Kernel = kernel.Kernel;
pub const Resampler = resample.Resampler;
pub const Position = position.Position;
pub const Step = position.Step;
pub const unit = position.unit;
pub const Loop = position.Loop;

test {
    _ = shape;
    _ = window;
    _ = kernel;
    _ = position;
    _ = reach;
    _ = resample;
}
