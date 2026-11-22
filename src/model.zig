//! The data model: what a library holds and what a device says of itself.
//! docs/spec/model.md.
pub const enums = @import("model/enums.zig");
pub const library = @import("model/library.zig");
pub const waveform = @import("model/waveform.zig");

test {
    _ = enums;
    _ = library;
    _ = waveform;
}
