//! The data model: what is known of a track beside its audio, and what a device says of itself.
//! docs/README.md names each one's page.
pub const waveform = @import("model/waveform.zig");
pub const grid = @import("model/grid.zig");
pub const points = @import("model/points.zig");
pub const marks = @import("model/marks.zig");
pub const device = @import("model/device.zig");

test {
    _ = waveform;
    _ = grid;
    _ = points;
    _ = marks;
    _ = device;
}
