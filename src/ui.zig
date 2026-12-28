//! The interface's state and what changes it, the same on every target (docs/spec/ui.md).
pub const Input = @import("ui/input.zig").Input;
pub const keys = @import("ui/keys.zig");
pub const model = @import("ui/model.zig");
pub const Model = model.Model;
pub const step = model.step;

test {
    _ = Input;
    _ = keys;
    _ = model;
}
