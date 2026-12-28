//! Every number and name the library fixes, once. docs/spec/constants.md says which kind
//! of fact belongs here; nothing else in `src/` holds a literal for a size, a count, a
//! limit, a rate or a name on a drive.
//!
//! What is here is a fact of a FORMAT (what is stored on a drive or sent between devices)
//! or of the SYSTEM (true on every device that takes part). A fact of one MACHINE (how many
//! decks, lanes, the audio rate, a page, a queue's length) is never here: it is the
//! program's, and reaches the library's generic types as a compile-time parameter.
//!
//! Each value says what it bounds and where it comes from. `PROVISIONAL` marks one that a
//! decision still open may change; docs/open.md lists them.
const std = @import("std");

/// How far the audio readers look (audio/), and what a file must be for a deck to play
/// it. docs/spec/audio.md.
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
    /// Bits in a sample as a word: what a deck's page holds, what a deck's card takes, and
    /// what a file converted for a deck is written at. Full scale is 2^(bits - 1)
    /// (audio/sample.zig).
    pub const word_bits = 24;
    /// The rates of the files a deck takes, in hertz: 44,100, 48,000 and twice each, and
    /// MPEG's lower ones, 32,000 and those of MPEG-2 and 2.5, which an MP3 may be at. A deck converts
    /// each to its own rate (audio/convert.zig) and refuses a file at any other at its
    /// load, by name; a desktop serves converted only a file at one of these
    /// (docs/spec/audio-form.md). A set: its order means nothing. The deck's choice, kept;
    /// until the deck's own list names this one the two are equal by reading alone.
    pub const file_rates_hz = [_]u32{ 44_100, 48_000, 88_200, 96_000, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000 };
};

/// How far the tag readers look (tags.zig): every walk over a tag's frames or a FLAC's
/// comments stops at these, and over a file's chunks or blocks at `audio`'s, so a damaged
/// file costs a bounded number of reads.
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

/// A track's defined points.
pub const points = struct {
    /// Hot cues and saved loops a track may define. Serato's format, which the first
    /// markers are read from, has eight of each.
    pub const hot_cues = 8;
    pub const loops = 8;
};

/// A stem set. PROVISIONAL: the deck's deck-kinds plan ties eight to a deck's lanes, and its
/// decisions wait on the owner (docs/open.md, O3).
pub const stems = struct {
    /// Stems one item may hold; a plain file is a set of one.
    pub const max = 8;
};

/// A beat grid.
pub const grid = struct {
    /// The most anchors a stored grid holds. A source with more is no grid: it is never
    /// cut short. The deck's `config.stream.grid_anchors`.
    pub const max_anchors = 256;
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

/// Musical time.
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

/// Waveforms, as the analysis file stores them.
pub const waveform = struct {
    /// Bytes in one column: a peak and three band levels.
    pub const column_bytes = 4;
    /// Columns of the overview: the whole track, whatever its length.
    pub const overview_columns = 1024;
    /// Columns of the browser's row waveform, one a library row. The desktop's view.
    pub const row_columns = 256;
    /// Rows of the detail waveform in a second of the track's own audio: a row is the
    /// file's rate over this, in frames. Time, not frames: 441 at 44,100 Hz, 480 at 48,000.
    pub const detail_rows_per_second = 100;
    /// Rows in one stored chunk of the detail waveform. PROVISIONAL: a first figure, with
    /// the container (docs/open.md, O10).
    pub const detail_chunk_rows = 1024;
};

/// The palette, as far as it is shared: only the swatches a point's colour indexes.
/// Roles beyond these are data (settings rows), never a list here.
pub const palette = struct {
    /// Point swatch `n` is the role `swatch_<n>` of the palette in force.
    pub const swatches = 16;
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
    pub const waveform_layout = 1;
    pub const waveform_head_bytes = 16;
    /// The most bytes of the `id3 ` chunk's body before the audio: the source's tags as
    /// carried. With it the first sample is at most 65,636 bytes into a file.
    pub const tags_bytes_max = 65_536;
    /// The converter's version, in a file's mark: another whenever the bytes a conversion
    /// makes of the same source are other bytes (a decoder, the conversion, the tags or
    /// the pictures carried, the waveform or its absence). A reader keeps nothing of a
    /// served file across a change of it.
    pub const converter_version = 4;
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

/// A controller's identity. docs/spec/units.md, A controller's uid.
pub const device = struct {
    /// What a controller's uid is hashed under, before its factory values.
    pub const uid_context = "zlktr device uid v1";
    /// Bytes of an Ethernet address.
    pub const ethernet_address_bytes = 6;
};

/// The library's database.
pub const schema = struct {
    /// SQLite's `application_id`: "ZLKT".
    pub const application_id = 0x5A4C4B54;
    /// SQLite's `user_version`. A device refuses, by name, a version it does not know.
    pub const version = 1;
    /// SQLite's page size, fixed when a library is made: a deck may make one,
    /// so it is a format fact. 4 KiB measured best on the unit by the database benchmark.
    pub const page_bytes = 4096;
    /// SQLite's `auto_vacuum`, fixed when a library is made: 0, none. PROVISIONAL:
    /// a drive's free pages stay inside its file, grown ahead in steps, so a write
    /// while a set plays allocates nothing and moves no page; the desktop compacts with
    /// `VACUUM`. To measure on the unit.
    pub const auto_vacuum = 0;
    /// The rollback journal a drive's connection keeps, in bytes (`journal_size_limit`).
    /// PROVISIONAL: the deck's open as built, a guess.
    pub const drive_journal_limit_bytes = 4 * 1024 * 1024;
    /// The most rows one transaction writes, in any library a deck may read, by any writer
    /// (D21): the least `changes_rows` a device may state, so an answer that never splits a
    /// rev stays within every device's. Each transaction is whole on its own: what a row
    /// names is committed in the same one or an earlier one. PROVISIONAL: to measure on the
    /// unit.
    pub const transaction_rows = 256;
    /// How far apart `list_track.position` values are on insert, so a move writes one row.
    pub const list_position_step = 1024;
    /// `track.quality` of a lossless file is `lossless_base + depth_bits * depth_weight +
    /// rate in kHz`; of a lossy one, its bit rate in kbit/s.
    pub const quality_lossless_base = 1_000_000;
    pub const quality_depth_weight = 1_000;
    /// The longest public key a library's row holds, of any `KeyAlgorithm`: it sizes the
    /// deck's fixed field. docs/spec/device-keys.md, A library's key.
    pub const sign_key_max_bytes = 64;
};

/// Names a person gives that a deck draws in its header: checked by the desktop before it
/// sends one and enforced by the deck. UTF-8 in NFC. docs/spec/device-keys.md, A venue's visit.
pub const names = struct {
    /// A venue's name.
    pub const venue_max_bytes = 48;
    /// A controller's label, and a visitor's display name.
    pub const label_max_bytes = 32;
};

/// A sort key: text folded so that a plain comparison of bytes orders it.
/// docs/spec/schema.md, Sorting text.
pub const sort_key = struct {
    /// The fold's version, written in a library's `meta` beside the keys it made. A new
    /// table or rule is a new version, and the desktop rewrites a drive's keys for it.
    pub const version = 1;
    /// The longest key, in bytes; a longer one is cut at a code point's boundary. A key
    /// is in every index entry of its column: at this length a 4 KiB page holds about
    /// forty, and the library's index stays three levels deep.
    pub const max_bytes = 64;
    /// The most constant table the fold may carry, in bytes: the deck's image is tight.
    pub const max_table_bytes = 32 * 1024;
    /// The most articles a library's list holds, and their bytes in all, so that the list
    /// is read into a fixed field at open. A file with more is refused by name.
    pub const max_articles = 16;
    pub const max_articles_bytes = 256;
    /// The most ranges of keys one typed prefix becomes: one for each length a number it
    /// ends in could still grow to.
    pub const max_prefix_ranges = 9;
};

/// What a drive holds of ours, all under one dot directory (one database
/// file a library, assets a table pointing to files, and a container of our own for what
/// can be made again from the audio; the container's form is docs/open.md, O10). The container's name and
/// form come with its spec.
pub const drive = struct {
    pub const directory = ".zlktr";
    pub const database = "library.db";
    pub const incoming_directory = "incoming";
    pub const settings_file = "deck.conf";
    /// The longest settings file read. The deck's configuration plan.
    pub const settings_max_bytes = 16 * 1024;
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
pub const files = struct {
    /// The longest name a path may hold between two `/`: what exFAT allows, 255 UTF-16
    /// units, which is at most three bytes each as UTF-8.
    pub const name_bytes = 255 * 3;
    /// The longest path, from a volume's root: the longer of the two programs' own limits,
    /// the deck's, kept.
    pub const path_bytes = 4096;
};

/// 9P2000 between devices.
pub const ninep = struct {
    pub const version = "9P2000";
    /// The message size asked for, and the least ever accepted: one page of a deck's
    /// arena and its header must be one message.
    pub const msize_asked = 1024 * 1024;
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
pub const play = struct {
    /// A load counts once it has been heard this long in total. Cueing and previewing are not
    /// heard, and do not count.
    pub const counted_heard_ms: u32 = 30 * std.time.ms_per_s;
    /// The most one look at a deck credits, in milliseconds: a choice, several times as long as
    /// any program goes between two, so that a stall is not taken for music.
    pub const gap_most_ms: u32 = 200;
};

/// Multicast DNS wire facts and the discovery profile's bounded representation.
pub const mdns = struct {
    pub const header_bytes = 12;
    /// RFC 6762 appendix C includes 255 octets plus the terminating zero.
    pub const name_bytes = 256;
    pub const label_bytes = 63;
    /// Receive-buffer bound, retained from both consumers; not an MTU promise.
    pub const datagram_bytes = 9000;
    /// The profile's copied TXT bound, not the DNS protocol's RDATA limit.
    pub const txt_bytes = 255;
    /// The IPv4 mDNS group, 224.0.0.251 (RFC 6762 section 3).
    pub const group: [4]u8 = .{ 224, 0, 0, 251 };
    /// The IPv6 mDNS group, ff02::fb, link-local scope (RFC 6762 section 3). The same port.
    pub const group6: [16]u8 = .{ 0xff, 0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xfb };
    pub const port: u16 = 5353;
    pub const ip_ttl: u8 = 255;
    pub const class_in: u16 = 1;
    pub const class_any: u16 = 255;
    pub const class_mask: u16 = 0x7fff;
    pub const top_bit: u16 = 0x8000;
    pub const response_flags: u16 = 0x8400;
    pub const truncated_flag: u16 = 0x0200;
    pub const unsupported_flags: u16 = 0x780f; // OPCODE and RCODE must be zero.
    pub const pointer_bits: u16 = 0xc000;
    pub const pointer_limit: u16 = 0x4000;
};

/// Time.
/// The windowed-sinc resampler's shape both programs play with (sinc.zig, `shape.shared`),
/// so that what the desktop previews sounds as the deck plays: a fact of the SYSTEM. Each is
/// PROVISIONAL: a proposal of the deck's owner, never settled (docs/open.md). What each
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

pub const time = struct {
    pub const ns_per_ms = std.time.ns_per_ms;
    pub const ms_per_s = std.time.ms_per_s;
};

/// The interface's sizes and times (docs/spec/ui.md).
pub const ui = struct {
    /// One input: its time, its tag and twelve bytes.
    pub const input_bytes = 24;
    /// The parts of a pixel a cursor's place is kept in, and `pointer.speed` counts in: at
    /// a speed of this many, one count of a pointing device's motion is a pixel.
    pub const cursor_parts = 5;
    /// The most a model may take, so that its copy to each reader is a stated cost.
    pub const model_most_bytes = 1024;
    /// The most effects one input leaves.
    pub const effects_most = 16;
    /// How long after its last motion or press the cursor is hidden, in ms. PROVISIONAL: a guess.
    pub const cursor_hide_ms = 3_000;
    /// The rows of a list a wheel's notch scrolls. PROVISIONAL: a guess.
    pub const wheel_rows = 3;
};

/// The primitives between threads.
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

test "the message sizes are a range, and a row waveform is one kibibyte" {
    try std.testing.expect(ninep.msize_min <= ninep.msize_asked);
    try std.testing.expectEqual(waveform.row_columns * waveform.column_bytes, 1024);
}
