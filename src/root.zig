//! zlktr-core: the data and state every zlktr program shares, and the pure functions over
//! them. docs/README.md is the way in; docs/architecture.md says what belongs here.
//!
//! This file is the map and nothing else.
//!
//!   constants   every number and name the library fixes, once
//!   units       frames, the two kinds of time, musical time and tempo, colour
//!   ids         Uid, AudioKey, Drive
//!   text        text held in a value, at most so many bytes of it
//!   refusal     the one closed set of refusals, by word
//!   model       a track's grid, points, marks and waveform, and what a device says of itself
//!   audio_key   what identifies a file's audio
//!   arrow       a table of columns as an Arrow file, written whole and read a value at a time
//!   pack        what can be made again from a track's sound, as a file's entries with their checks
//!   small       a library's small waveforms, together in a file
//!   store       a library's tracks as an Arrow file, and a track found in it
//!   tags        where an audio file's tags are and what they hold
//!   audio       an audio file's header, where its audio lies, its embedded picture
//!   serato      Serato's beat grid and its cues and loops, in Serato's own values
//!   record      the model's values in a fixed layout, for the tree and for sync
//!   config_file a drive's deck.conf: the settings a DJ chose, over a program's table
//!   settings    the settings a DJ chooses, as one table every program uses
//!   rt          what threads share without waiting: the ring, the published value
//!   ninep       9P2000 between devices: the codec over whole messages
//!   ctl         a device's ctl: the commands another device writes to it, parsed and written
//!   plays       when a load counts as a play, its report, and what its file's holder keeps
//!   listing     a directory's entries as values, whatever holds the directory; a folder's names kept
//!   list        a list of tracks as a value, its edits, and two machines' changes put together
//!   browser     a page of a browser: its rows, what each is, how a socket's drive stands
//!   files       an act on a file as a value, what is in flight, a file written whole
//!   mdns        bounded DNS messages for local discovery, with no socket or clock
//!   discovery   one device's side of discovery: its records announced, the others' kept
//!   sinc        the windowed-sinc resampler: frames at a step, or from one rate to another
//!   draw        a frame as a list of draw commands, apart from any display
//!   scene       the screen as data: a frame's draw list from a model of plain fields
//!   jog         a turntable's platter read from a jog, and the platter's state machine
//!   deck        a deck's model: its state, what it is sent, an event applied, a block's step
//!   timing      musical time: a time signature, a clock as a value and a board of them, who is master, and the audio clock against the processor's
//!   sortkey     text folded so that bytes order it
//!   import      a music file's facts, read for a list of tracks
//!   control     what a deck's controls mean: catch-up, a key held, a tempo slider, vinyl times
//!   ui          the interface's state, what changes it, and what it leaves to be done
//!
//! Rules that hold for everything here (docs/development.md, "Rules"): no I/O, no clock, no
//! thread, no global state, no allocation the caller did not hand over; every size fixed
//! at compile time; no atomic wider than 32 bits; no C library.
pub const constants = @import("constants.zig");
pub const units = @import("units.zig");
pub const ids = @import("ids.zig");
pub const text = @import("text.zig");
pub const refusal = @import("refusal.zig");
pub const model = @import("model.zig");
pub const audio_key = @import("audio_key.zig");
pub const arrow = @import("arrow.zig");
pub const pack = @import("pack.zig");
pub const small = @import("small.zig");
pub const store = @import("store.zig");
pub const tags = @import("tags.zig");
pub const audio = @import("audio.zig");
pub const serato = @import("serato.zig");
pub const config_file = @import("config_file.zig");
pub const settings = @import("settings.zig");
pub const record = @import("record.zig");
pub const rt = @import("rt.zig");
pub const ninep = @import("ninep.zig");
pub const ctl = @import("ctl.zig");
pub const plays = @import("plays.zig");
pub const listing = @import("listing.zig");
pub const list = @import("list.zig");
pub const browser = @import("browser.zig");
pub const files = @import("files.zig");
pub const import = @import("import.zig");
pub const mdns = @import("mdns.zig");
pub const discovery = @import("discovery.zig");
pub const sinc = @import("sinc.zig");
pub const draw = @import("draw.zig");
pub const scene = @import("scene.zig");
pub const jog = @import("jog.zig");
pub const deck = @import("deck.zig");
pub const timing = @import("timing.zig");
pub const sortkey = @import("sortkey.zig");
pub const control = @import("control.zig");
pub const ui = @import("ui.zig");

pub const Refusal = refusal.Refusal;

test {
    _ = constants;
    _ = units;
    _ = ids;
    _ = text;
    _ = refusal;
    _ = model;
    _ = audio_key;
    _ = arrow;
    _ = pack;
    _ = small;
    _ = store;
    _ = tags;
    _ = audio;
    _ = serato;
    _ = import;
    _ = config_file;
    _ = settings;
    _ = record;
    _ = rt;
    _ = ninep;
    _ = ctl;
    _ = plays;
    _ = listing;
    _ = list;
    _ = browser;
    _ = files;
    _ = mdns;
    _ = discovery;
    _ = sinc;
    _ = draw;
    _ = scene;
    _ = jog;
    _ = deck;
    _ = timing;
    _ = sortkey;
    _ = control;
    _ = ui;
}
