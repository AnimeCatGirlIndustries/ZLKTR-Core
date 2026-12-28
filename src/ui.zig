//! The interface's state and what changes it, the same on every target (docs/spec/ui.md).
pub const Input = @import("ui/input.zig").Input;
pub const keys = @import("ui/keys.zig");
pub const model = @import("ui/model.zig");
pub const Model = model.Model;
pub const step = model.step;
pub const listed = model.listed;
pub const refused = model.refused;
pub const adjusted = model.adjusted;
pub const paired = model.paired;
pub const Pairing = model.Pairing;
pub const Listing = @import("ui/browser.zig").Listing;
/// The most rows a `Listing` says anything of.
pub const rows_most = @import("ui/browser.zig").rows_most;
pub const Effect = @import("ui/effect.zig").Effect;
pub const Effects = @import("ui/effect.zig").Effects;
pub const Target = @import("ui/target.zig").Target;
pub const Showing = @import("ui/target.zig").Showing;

test {
    _ = Input;
    _ = keys;
    _ = model;
    _ = Effects;
}
