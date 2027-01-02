//! What a deck's band says for a while of a press that did nothing (docs/spec/ui.md, "A press
//! that did nothing"). Its words are the scene's (src/scene/decks.zig).
const Refused = @import("../deck/model.zig").Refused;

pub const Said = union(What) {
    none,
    /// A source's eject let go before its time, with a drive there that it would let go.
    keep_stop,
    /// A source's eject where its drive could not be let go.
    stuck,
    /// A press that the deck's state refused, and why.
    refused: Refused,

    pub const What = enum(u8) { none, keep_stop, stuck, refused };
};
