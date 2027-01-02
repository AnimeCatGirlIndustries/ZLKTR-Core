//! A place of the screen something can be done at, by its name (docs/spec/ui.md, "Targets").
//! Where each is, is `scene.targets`' to say: its `at` finds the one at a place.
pub const Target = extern struct {
    kind: Kind = .none,
    /// The deck it belongs to, by its number; 0 for one that is no deck's.
    deck: u8 = 0,
    /// Which of its kind: a part, a button or a tab by its number, a row counted from the
    /// top of those shown. 0 for a kind with one.
    index: u8 = 0,

    pub const Kind = enum(u8) {
        /// Nothing is done here.
        none,
        /// The block on a deck's flank that opens its brake, start and lift panel.
        opener,
        /// A part of that panel (`targets.Part`).
        part,
        /// The panel off its parts, which keeps what is beneath from being pressed.
        panel,
        /// The pairing box's parts (`targets.PairingPart`).
        pairing,
        /// The question box's parts (`targets.QuestionPart`).
        question,
        /// A progress's button (`targets.ProgressPart`).
        progress,
        browser_button,
        browser_row,
        /// A row's right end: on the first page, where a stick is ejected.
        browser_row_end,
        menu_tab,
        menu_row,
    };
};

comptime {
    @import("layout.zig").whole(Target);
}

/// A way the selection moves on the screen.
pub const Way = enum(u8) { up, down, left, right };

/// What is over the decks now, which decides what a place is.
pub const Showing = struct {
    /// Each deck's brake, start and lift panel, by the deck's number, when whole.
    panels: u8 = 0,
    pairing: bool = false,
    question: Question = .none,
    progress: Progress = .none,
    /// There are decks beneath: their blocks and panels are there.
    decks: bool = true,
    over: Over = .none,

    pub const Over = enum(u8) { none, menu, browser };

    /// The question box: not up, asking, or saying why its question ended by itself.
    pub const Question = enum(u8) { none, stands, ended };

    /// A tool's progress, which covers all else: not up, at work, at work and may be stopped,
    /// told to stop, and ended, with a way out.
    pub const Progress = enum(u8) { none, runs, stoppable, stopping, ended };

    /// A box or a progress is over the view that is up, and has the selection.
    pub fn covered(showing: Showing) bool {
        return showing.pairing or showing.question != .none or showing.progress != .none;
    }

    pub fn panelOf(showing: Showing, deck: u8) bool {
        return showing.panels >> @intCast(deck) & 1 != 0;
    }
};
