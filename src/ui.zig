//! The interface's state and what changes it, the same on every target (docs/spec/ui.md).
pub const Action = @import("ui/input.zig").Action;
pub const Input = @import("ui/input.zig").Input;
pub const Key = keys.Key;
pub const With = keys.With;
const keys = @import("ui/keys.zig");
const model = @import("ui/model.zig");
pub const Model = model.Model;
pub const step = model.step;
pub const listed = model.listed;
pub const refused = model.refused;
pub const unheld = model.unheld;
pub const used = model.used;
pub const said = model.said;
pub const Said = @import("ui/said.zig").Said;
pub const adjusted = model.adjusted;
pub const paired = model.paired;
pub const questioned = model.questioned;
pub const unanswered = model.unanswered;
pub const questionTakes = model.questionTakes;
pub const progressed = model.progressed;
pub const progressTakes = model.progressTakes;
pub const browsed = model.browsed;
pub const focused = model.focused;
pub const Target = @import("ui/target.zig").Target;
pub const Pairing = model.Pairing;
pub const Asking = model.Asking;
pub const Question = model.Question;
pub const Progress = @import("ui/target.zig").Showing.Progress;
pub const Listing = @import("ui/browser.zig").Listing;
pub const Effect = @import("ui/effect.zig").Effect;
pub const Effects = @import("ui/effect.zig").Effects;

test {
    _ = Input;
    _ = keys;
    _ = model;
    _ = Effects;
}
