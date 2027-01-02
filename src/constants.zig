//! Every number and name the library fixes, once. docs/spec/constants.md says which kind
//! of fact belongs here; nothing else in `src/` holds a literal for a size, a count, a
//! limit, a rate or a name on a drive.
//!
//! What is here is a fact of a FORMAT (what is stored on a drive or sent between devices)
//! or of the SYSTEM (true on every device that takes part). A fact of one MACHINE (how many
//! decks, lanes, the audio rate, a page, a queue's length) is the program's, and reaches the
//! library's generic types as a compile-time parameter. It is here only where a second
//! program must agree with it, and is then said to be whose it is.
//!
//! Each value says what it bounds and where it comes from. `PROVISIONAL` marks one that a
//! decision still open may change; docs/plan.md lists them, "Not decided".
const std = @import("std");

/// How far the audio readers look (audio/), and what a file must be for a deck to play
/// it: the umbrella's ../docs/specs/audio/files-that-play.md. docs/spec/audio.md,
/// docs/spec/convert.md.
pub const audio = struct {
    /// Chunks of a WAV or an AIFF looked at, by the header readers, the picture find and
    /// the tag readers alike. A file with more before what is looked for is refused.
    pub const max_chunks = 64;
    /// Metadata blocks of a FLAC looked at, by the same three.
    pub const max_blocks = 64;
    /// The most samples a FLAC frame may hold for a deck to play the file: four times the
    /// format's subset limit at these rates, 4,608 (the deck's choice, kept). A file whose
    /// header says more is refused `unsupported_block`.
    pub const flac_max_block = 16_384;
    /// The samples an MP3 decoder gives before the first it was given: its filter bank's
    /// delay, which every decoder of the format has (the LAME project's figure, which
    /// minimp3's gapless reader uses).
    pub const mp3_decoder_delay = 529;
    /// Bytes after an MP3's tag its first frame is looked for in: some taggers leave
    /// zeros, or the end of a longer tag, behind theirs. A choice: room for both, and a bound.
    pub const mp3_looked_over = 64 * 1024;
    /// The most ID3v2 tags one behind the other at an MP3's start that are passed over. A choice: a
    /// second is seen, more are not expected, and the walk is to have a bound.
    pub const mp3_front_tags = 4;
    /// Bits in a sample as a word: what a deck's page holds, what a deck's card takes, and
    /// what a file converted for a deck is written at. Full scale is 2^(bits - 1)
    /// (audio/sample.zig).
    pub const word_bits = 24;
    /// The rates of the files a deck takes, in hertz: 44,100, 48,000 and twice each, and
    /// MPEG's lower ones, 32,000 and those of MPEG-2 and 2.5, which an MP3 may be at. A deck converts
    /// each to its own rate (audio/convert.zig) and refuses a file at any other at its
    /// load, by name; a desktop serves converted only a file at one of these
    /// (docs/spec/audio-form.md). A set: its order means nothing. The deck's choice, which
    /// zlktr-xz's list names.
    pub const file_rates_hz = [_]u32{ 44_100, 48_000, 88_200, 96_000, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000 };
};

/// How far the tag readers look (tags.zig): every walk over a tag's frames or a FLAC's
/// comments stops at these, and over a file's chunks or blocks at `audio`'s, so a damaged
/// file costs a bounded number of reads. docs/spec/tags.md.
pub const tags = struct {
    /// Frames of an ID3v2 tag looked at.
    pub const max_frames = 256;
    /// Comments of a FLAC's comment block looked at.
    pub const max_comments = 512;
    /// The longest comment value read from a FLAC: Serato's largest object read, in base64,
    /// with room over.
    pub const comment_bytes = 6144;
    /// The most bytes read of one of Serato's objects for a track's marks: what a comment's
    /// value of `comment_bytes` decodes to.
    pub const object_bytes = comment_bytes / 4 * 3;
    /// Entries of Serato's markers read for a track's marks: its eight cues and eight loops
    /// twice over. An object with more is not read.
    pub const max_entries = 32;
    /// The most bytes read of one text for a track's row (`tags.texts`): a title, a
    /// comment. A longer one is cut and said to be. Even, so that no UTF-16 unit lies
    /// across it.
    pub const text_bytes = 4096;
    /// Pairs of a role and a name looked at in an ID3v2 list of the people involved, for
    /// the one whose role is a producer.
    pub const max_people = 16;
    /// The longest MIME type read of an embedded picture; one that names a longer type is
    /// passed over.
    pub const picture_mime_bytes = 64;
};

/// A track's defined points. docs/spec/marks.md.
pub const points = struct {
    /// Hot cues and saved loops a track may define. Serato's format, which the first
    /// markers are read from, has eight of each.
    pub const hot_cues = 8;
    pub const loops = 8;
};

/// A beat grid. docs/spec/grid.md.
pub const grid = struct {
    /// The most anchors a stored grid holds. A source with more is no grid: it is never
    /// cut short. The deck's `config.stream.grid_anchors`.
    pub const max_anchors = 256;
    /// The most sections a stored grid holds, each with its signature. A first value.
    pub const max_sections = 16;
    /// The shortest and the longest loop of beats, each a power of two of a beat: a 64th of
    /// a beat, the least a whole count of micro-beats gives, to 65,536 beats, more than an
    /// hour holds at the fastest tempo.
    pub const loop_min_exp = -6;
    pub const loop_max_exp = 16;
    /// The fewest and the most frames a beat is long in a grid that holds, in any of its
    /// stretches: a frame, and 2^24 frames, which is 87 seconds at 192,000 Hz. No tempo a
    /// clock may have is outside them at any rate a file has; they are what bounds the
    /// grid's arithmetic, so that a source's nonsense is no grid and never an overflow.
    pub const beat_frames_min = 1;
    pub const beat_frames_max = 1 << 24;
};

/// Musical time. docs/spec/units.md.
pub const tempo = struct {
    /// Micro-beats in a beat: the unit of a musical position, and the Link SDK's own.
    pub const micro_per_beat = 1_000_000;
    /// The fraction's bits of a tempo held as frames a beat (32.32 fixed point).
    pub const beat_frames_fraction_bits = 32;
    /// The slowest and the fastest tempo a clock may have, in beats a minute: the Link
    /// SDK's own range, so a fact of anything that can join a Link session.
    pub const min_bpm = 20;
    pub const max_bpm = 999;
};

/// A time signature, as a grid's section stores it. docs/spec/bars.md.
pub const signature = struct {
    /// The most units in a bar, and the shortest note a unit is.
    pub const max_count = 32;
    pub const max_unit = 32;
    /// The most groups a bar is felt in.
    pub const max_groups = 8;
};

/// A deck kept to a clock: first values. docs/spec/clock-join.md.
pub const sync = struct {
    /// The beats of the clock a slide into the beat can take, the first the one it begins as.
    pub const slide_beats = [_]u8{ 8, 16, 32, 4 };
    /// A distance from the beat, in micro-beats, that is closed by a small change of speed
    /// whatever the setting says: 1/32 of a beat.
    pub const near = tempo.micro_per_beat / 32;
    /// The most that change is, in parts a million of the speed.
    pub const near_speed = 20_000;
    /// A tempo so near the clock's that a deck near the beat takes it at once, in parts a
    /// million.
    pub const near_tempo = 1_000;
    /// Frames over which it would close what is left, were it not to get less.
    pub const near_frames = 4_096;
};

/// Waveforms, as they are kept. docs/spec/waveform.md; a column's bands,
/// docs/spec/waveform-bands.md; its small picture, docs/spec/waveform-value.md.
pub const waveform = struct {
    /// Bytes in one column: a peak and three band levels.
    pub const column_bytes = 4;
    /// Columns of the overview: the whole track, whatever its length.
    pub const overview_columns = 1024;
    /// Rows of the detail waveform in a second of the track's own audio. Time, not frames:
    /// where a row begins is `model.waveform.rowFrame`'s. Kept rows are by it: another
    /// number is another form of them.
    pub const detail_rows_per_second = 200;
    /// Where a column's low band ends and its mid begins, and its mid ends and its high
    /// begins, Hz. Kept columns are by these: another pair is another form of them.
    pub const low_edge_hz = 300;
    pub const high_edge_hz = 2_800;
    /// Columns of the small picture, a list's row's: the whole track too.
    pub const small_columns = 96;
    /// A small picture's spectral value: the transforms a second, the frequencies its scale
    /// goes from and to, and the power of the frequency that a bin's power is weighed by.
    pub const spectral = struct {
        pub const per_second = 100;
        pub const low_hz = 40;
        pub const high_hz = 16_000;
        pub const weight = 0.8;
        /// A transform's points, up to each rate. Over the last there is none.
        pub const transforms = [_]struct { rate_most_hz: u32, points: u32 }{
            .{ .rate_most_hz = 48_000, .points = 2048 },
            .{ .rate_most_hz = 96_000, .points = 4096 },
            .{ .rate_most_hz = 192_000, .points = 8192 },
        };
    };
};

/// A track in a deck's page form, as a file (audio/form.zig). docs/spec/audio-form.md.
pub const audio_form = struct {
    /// The form's rate, Hz: a deck's page's.
    pub const rate_hz = 44_100;
    /// The chunk of the conversion's mark, the layout of its body written here, and that
    /// body's bytes.
    pub const mark_chunk = "zlkm".*;
    pub const mark_layout = 1;
    pub const mark_bytes = 40;
    /// The chunk of the waveform, the layout of its body written here, and the bytes of
    /// that body's own head, before the overview.
    pub const waveform_chunk = "zlkw".*;
    pub const waveform_layout = 2;
    pub const waveform_head_bytes = 16;
    /// The most bytes of the `id3 ` chunk's body before the audio: the source's tags as
    /// carried. With it the first sample is at most 65,636 bytes into a file.
    pub const tags_bytes_max = 65_536;
    /// The converter's version, in a file's mark: another whenever the bytes a conversion
    /// makes of the same source are other bytes (a decoder, the conversion, the tags or
    /// the pictures carried, how the waveform is made). How much of the waveform is known is
    /// not among them: the waveform's own head says it. A reader keeps nothing of a served file
    /// across a change of it.
    pub const converter_version = 5;
};

/// The audio key: what identifies a file's audio. docs/spec/audio-key.md.
pub const audio_key = struct {
    /// Bytes in one window of the audio region.
    pub const window_bytes = 64 * 1024;
    /// Windows read of a region long enough to hold them apart: start, middle, end.
    pub const windows = 3;
    /// XxHash64's seed.
    pub const seed = 0;
};

/// A table of columns as an Arrow file (arrow.zig). docs/spec/store.md.
pub const arrow = struct {
    /// Room for the file's footer, or for a batch's head, in bytes.
    pub const metadata_bytes = 32 * 1024;
    /// The most columns of a table.
    pub const columns_most = 96;
    /// A table's most rows: a track's number is below it.
    pub const rows_most = 1 << 24;
};

/// The library's database. docs/spec/schema.md, "The trial".
pub const schema = struct {
    /// SQLite's `application_id`: "ZLKT".
    pub const application_id = 0x5A4C4B54;
    /// SQLite's `user_version`. A trial's are from 1,000,001 on, so that no library whose
    /// tables were approved is ever taken for one.
    pub const version = 1_000_001;
    pub const page_bytes = 4096;
    /// None: a drive's free pages stay inside its file.
    pub const auto_vacuum = 0;
    /// The rollback journal a connection keeps, in bytes (`journal_size_limit`). A guess.
    pub const journal_limit_bytes = 4 * 1024 * 1024;
    /// The bytes in which a store is written, and the seed of the XxHash64 of its file.
    pub const write_bytes = 1024 * 1024;
    pub const store_seed = 0;
};

/// A library's tracks as one Arrow file (store.zig). docs/spec/store.md.
pub const store = struct {
    /// What its columns are and mean. Another form is never read, and a store is made anew.
    pub const form = "zlktr tracks, trial 1";
    /// The sorted keys read at a time as one is looked for: 4 KiB of them.
    pub const keys_read = 512;
    /// The most rows that a search goes through which have the key that is looked for.
    pub const matches_most = 64;
    /// The greatest number of a pack.
    pub const packs_most = 9999;
};

/// A pack of what can be made again from a track's sound (pack.zig). docs/spec/pack.md.
pub const pack = struct {
    /// What an entry begins with, and the layout of its head written here.
    pub const mark = "zlkp".*;
    pub const layout = 1;
    /// An entry begins on one, and each of its body has a hash, in bytes.
    pub const block_bytes = 4096;
    /// The most bytes of an entry's body.
    pub const body_bytes_most = 8 * 1024 * 1024;
    /// A pack's most bytes, and the step by which its file grows. First values.
    pub const pack_bytes = 1024 * 1024 * 1024;
    pub const grow_bytes = 16 * 1024 * 1024;
    /// XxHash64's seed.
    pub const seed = 0;
};

/// The small waveforms of a library in one file (small.zig). docs/spec/waveform-sizes.md.
pub const small = struct {
    pub const mark = "zlks".*;
    pub const form = 1;
    /// The step by which the file grows, in bytes.
    pub const grow_bytes = 1024 * 1024;
    /// A track's number in the file is below it: a library's most tracks.
    pub const places_most = arrow.rows_most;
    /// XxHash64's seed.
    pub const seed = 0;
};

/// A controller's identity. docs/spec/units.md, A player's uid.
pub const device = struct {
    /// What a controller's uid is hashed under, before its factory values.
    pub const uid_context = "zlktr device uid v1";
    /// Bytes of an Ethernet address.
    pub const ethernet_address_bytes = 6;
};

/// A sort key: text folded so that a plain comparison of bytes orders it.
/// docs/spec/sort-key.md.
pub const sort_key = struct {
    /// The longest key, in bytes; a longer one is cut at a code point's boundary.
    pub const max_bytes = 64;
    /// The most constant table the fold may carry, in bytes: the deck's image is tight.
    pub const max_table_bytes = 32 * 1024;
};

/// A drive's settings file, at its root. docs/spec/config-file.md; where it lies,
/// docs/spec/drive.md.
pub const drive = struct {
    pub const settings_file = "deck.conf";
    /// The longest settings file read. The deck's configuration plan.
    pub const settings_max_bytes = 16 * 1024;
};

/// A list of tracks. docs/spec/list.md. Choices.
pub const list = struct {
    /// The number of the form that a list's file is written in. Another is not read.
    pub const form = 1;
    /// The most entries of a list.
    pub const entries_most = 500;
    /// Every entry's paths together, a drive's own copies' among them.
    pub const paths_bytes = 64 * 1024;
    /// The longest title and artist an entry keeps, to show when its file cannot be opened.
    pub const title_bytes = 128;
    pub const artist_bytes = 96;
};

/// A browser's page. docs/spec/browser.md. Choices.
pub const browser = struct {
    /// The bytes kept of a row's name, for the screen, whose line shows fewer.
    pub const name_bytes = 64;
    /// The most rows of a page.
    pub const rows_most = 32;
};

/// A path's limits, on a drive and between devices alike (files/op.zig): the longest a
/// device asks for, sends or is asked to hold. The aim is that a path one device names
/// another can hold; a program whose own buffer is shorter falls short of it until it takes
/// these. A limit on the text alone: a system may still refuse to open a path within it.
/// docs/spec/files.md.
pub const files = struct {
    /// The longest name a path may hold between two `/`: what exFAT allows, 255 UTF-16
    /// units, which is at most three bytes each as UTF-8.
    pub const name_bytes = 255 * 3;
    /// The longest path, from a volume's root: the longer of the two programs' own limits,
    /// the deck's, kept.
    pub const path_bytes = 4096;
};

/// 9P2000 between devices. docs/spec/ninep.md; the port, docs/spec/discovery.md; the code a
/// person types, docs/spec/pairing.md.
pub const ninep = struct {
    pub const version = "9P2000";
    /// The least message size ever accepted: one page of a deck's arena and its header must
    /// be one message.
    pub const msize_min = 32 * 1024;
    /// DNS-SD service a device announces.
    pub const service = "_zlktr._tcp";
    /// The unprivileged TCP port a device's program serves its tree on unless it is
    /// configured otherwise, a deck and a desktop alike. The program binds it; a client
    /// takes the port from the announcement, never from this.
    pub const port: u16 = 5640;
    /// The code a serving device shows and a person types on the device that wants
    /// access (src/ninep/pairing.zig). Six digits: what a person reads off a screen and
    /// types on a jog. Shown for a minute, and spent after three wrong responses, so a
    /// guess on the wire has three chances in a million.
    pub const pairing = struct {
        pub const code_digits = 6;
        pub const code_life_ns: u64 = 60 * std.time.ns_per_s;
        pub const code_tries: u8 = 3;
    };
};

/// What counts as a play: every device counts alike, so a count written back means one thing.
/// docs/spec/plays.md.
pub const play = struct {
    /// A load counts once it has been heard this long in total. Cueing and previewing are not
    /// heard, and do not count.
    pub const counted_heard_ms: u32 = 30 * std.time.ms_per_s;
    /// The most one look at a deck credits, in milliseconds: a choice, several times as long as
    /// any program goes between two, so that a stall is not taken for music.
    pub const gap_most_ms: u32 = 200;
};

/// Multicast DNS wire facts and the discovery profile's bounded representation.
/// A size is in bytes and a mask is of a 16-bit word. Where no source is named it is RFC 1035's
/// or RFC 6762's. docs/spec/mdns.md.
pub const mdns = struct {
    pub const header_bytes = 12;
    /// RFC 6762 appendix C includes 255 octets plus the terminating zero.
    pub const name_bytes = 256;
    pub const label_bytes = 63;
    /// Receive-buffer bound, retained from both consumers; not an MTU promise.
    pub const datagram_bytes = 9000;
    /// The profile's copied TXT bound, not the DNS protocol's RDATA limit.
    pub const txt_bytes = 255;
    /// The mDNS group, 224.0.0.251 (RFC 6762 section 3).
    pub const group: [4]u8 = .{ 224, 0, 0, 251 };
    pub const port: u16 = 5353;
    pub const ip_ttl: u8 = 255;
    pub const class_in: u16 = 1;
    pub const class_any: u16 = 255;
    pub const class_mask: u16 = 0x7fff;
    pub const top_bit: u16 = 0x8000;
    pub const response_flags: u16 = 0x8400;
    pub const unsupported_flags: u16 = 0x780f; // OPCODE and RCODE must be zero.
    pub const pointer_bits: u16 = 0xc000;
    pub const pointer_limit: u16 = 0x4000;
};

/// The windowed-sinc resampler's shape both programs play with (sinc.zig, `shape.shared`),
/// so that what the desktop previews sounds as the deck plays: a fact of the SYSTEM. Each is
/// PROVISIONAL: proposed, and not settled (docs/plan.md). What each
/// gives is docs/spec/sinc.md's.
pub const sinc = struct {
    /// Source frames the kernel reads at a step up to 1. PROVISIONAL: "the number to build
    /// on", not heard against 64.
    pub const taps = 32;
    /// The Kaiser window's stop band, in decibels. PROVISIONAL.
    pub const stop_band_db = 80;
    /// The kernel's table entries a source frame: the line between two entries errs by
    /// -92 dB, below the stop band, in a table of 8 KiB. PROVISIONAL.
    pub const table_entries_per_frame = 128;
    /// The step above which the kernel is stretched no further. PROVISIONAL.
    pub const narrowing = 4;
    /// The greatest step either way. PROVISIONAL.
    pub const greatest_step = 8;
};

/// A deck's times that a program does not choose. docs/spec/deck-lights.md.
pub const deck = struct {
    /// The last of a track, in seconds as it is heard, in which the player says that it runs
    /// out.
    pub const ending_s = 30;
};

/// Time.
pub const time = struct {
    pub const ns_per_ms = std.time.ns_per_ms;
    pub const ms_per_s = std.time.ms_per_s;
};

/// The interface's sizes and times. docs/spec/ui.md, docs/spec/selection.md,
/// docs/spec/question.md.
pub const ui = struct {
    /// One input: its time, its tag and twelve bytes.
    pub const input_bytes = 24;
    /// The most a model may take, so that its copy to each reader is a stated cost.
    pub const model_most_bytes = 1024;
    /// The most tabs a menu has: a model holds each one's count of rows.
    pub const menu_tabs_most = 8;
    /// The room for what one input leaves to be done.
    pub const effects_most = 16;
    /// The counts of a pointing device's motion along one axis that move the selection one
    /// place that way. PROVISIONAL: a first value for the owner's hand on the unit's ball; it
    /// stands in for the settings row `pointer.speed`, whose place to be kept is open
    /// (docs/spec/settings-store.md).
    pub const motion_step = 24;
    /// The most places one `motion` input moves the selection: what a longer motion has
    /// beyond them is dropped, so a step's work is bounded.
    pub const motion_steps_most = 8;
    /// The least time between two `motion` inputs a caller sends for motion alone, in
    /// milliseconds: a panel refresh. A caller sums a pointing device's motion between them,
    /// so that a device's reports of motion, up to 1,000 a second, are at most 63 `motion`
    /// inputs a second. A button's change or a notch sends the sum before it at once
    /// besides, however soon after the last.
    /// PROVISIONAL: a first value, unmeasured on the unit.
    pub const motion_ms = 16;
    /// How long a question has been in sight, with no deck's panel over it, before its act
    /// takes a press, in milliseconds: the second tap of a double tap, and a push meant for
    /// what was there before, are no yes.
    /// PROVISIONAL: a first value for the owner's hand on the unit.
    pub const question_guard_ms = 400;
    /// How long a socket's STOP key is kept down before that socket's drive is let go, in
    /// milliseconds: the unit's user manual has two seconds.
    pub const eject_hold_ms = 2_000;
    /// How long a deck's band says what a press that did nothing wants, in milliseconds.
    /// PROVISIONAL: a first value for the owner's eye on the unit.
    pub const refusal_ms = 1_000;
    /// How long BACK is kept down in the browser before its first page, the sources, is asked
    /// for, in milliseconds.
    /// PROVISIONAL: a first value for the owner's hand on the unit.
    pub const back_hold_ms = 1_000;
    /// How long the question's box says why it ended by itself, in milliseconds.
    /// PROVISIONAL: a first value for the owner's hand on the unit.
    pub const question_said_ms = 3_000;
};

/// The primitives between threads. docs/spec/realtime.md.
pub const rt = struct {
    /// A published value's generation before anything was published. Never a generation
    /// of a value: the counter skips it when it wraps.
    pub const never_published = 0;
    /// The widest atomic the library uses, in bits: the deck's processor has no 64-bit
    /// atomics.
    pub const atomic_bits = 32;
};

test "the tempo limits are a range" {
    try std.testing.expect(tempo.min_bpm > 0 and tempo.min_bpm < tempo.max_bpm);
}
