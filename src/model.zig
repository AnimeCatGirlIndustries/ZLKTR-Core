//! The data model: what a library holds and what a device says of itself.
//! docs/spec/model.md.
pub const enums = @import("model/enums.zig");
pub const library = @import("model/library.zig");
pub const waveform = @import("model/waveform.zig");
pub const grid = @import("model/grid.zig");
pub const points = @import("model/points.zig");

test {
    _ = enums;
    _ = library;
    _ = waveform;
    _ = grid;
    _ = points;
}
