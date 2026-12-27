//! The interface's state and what changes it, the same on every target (docs/spec/ui.md).
pub const Input = @import("ui/input.zig").Input;
pub const keys = @import("ui/keys.zig");

test {
    _ = Input;
    _ = keys;
}
