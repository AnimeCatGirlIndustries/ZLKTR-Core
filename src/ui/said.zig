//! What a deck's band says for a while of a press that did nothing (docs/spec/ui.md, "A press
//! that did nothing"): which word, as the scene has its letters.
pub const Said = enum(u8) {
    none,
    /// A source's eject let go before its time, with that source's drive in use.
    keep_stop,
};
