# The model: a track's data, and refusals

[`src/model/`](../../src/model), [`src/refusal.zig`](../../src/refusal.zig). What a library's
rows are to hold is a proposal, and is [tables.md](tables.md)'s.

## Refusals

[`refusal.zig`](../../src/refusal.zig): `Refusal`, the one closed set for everything
asked of a device and refused. A refusal's word is its tag's name: what a log line says
and what 9P's `error` reply carries, so the two ends say one thing.

| Group | Numbers | From |
|---|---|---|
| A file and its place | 1.. | the deck's disk thread |
| A file's format | 32.. | the same |
| A device's capacity | 64.. | the same; UI/Interaction |
| An act asked of a deck | 96.. | UI/Interaction |
| A library, and the drive it is on | 128.. | the desktop's `LibraryPresence`; the deck's sockets |
| Transfer | 160.. | [tree.md](tree.md) |
| The protocol | 192.. | the 9P codec ([ninep.md](ninep.md)); `not_paired` is an attach with no pairing that succeeded on its connection |

A case is here when a program says it. One that no program says any more is taken out, and its
number is not used again. The server has no words here: it speaks HTTP, and its answers are its
own.

A configuration's refusals (`not_a_setting`, `wrong_value`, a file too
long, and the rest) get a group of their own, with a word for the file's length that is
not `too_long`, when the tree's settings file is written.

Left out on purpose: the deck's lane-shaped refusals (`no_such_lane`, `lane_in_use`,
`no_path`), which change when a load names a deck and an item. Sets that are reasons and
not refusals of a request stay their own: a grid's `Why`, a settings file's.

### A socket's drive, and the mappings

Why what is in a deck's socket is not a drive is a `Refusal` too, in the library's group:

| Word | Said when |
|---|---|
| `not_exfat` (131) | its first sector is not exFAT's: another file system, an encrypted volume, nothing |
| `unreadable` (133) | its first sector could not be read |
| `not_mounted` (139) | it holds exFAT and could not be mounted |

A screen writes a refusal by `capitals`: its word in capitals with the parts spaced, `NOT
MOUNTED`. A buffer of `max_word_bytes` holds any of them whole.

The deck says a socket's by it: its state in `xz:disk/volume.zig`, INFO's row, and the log.

An error becomes a refusal where its input is known. No step is mapped in two
places:

| From | To | Where |
|---|---|---|
| a kernel's error | a file op's `Fault` | `xz:files/Files.zig`, `fault`: Linux's numbers are the deck's |
| a far end's `Refusal` | a `Fault` | [`files.peer.faultOf`](ninep.md#a-session-as-a-volume) |
| an audio header's error | a `Refusal` | `audio.refusal`. The deck's loader says `incomplete` itself for a header longer than its load window |
| a page form's mark that is not right | `unsupported_encoding` or `incomplete` | `xz:disk/Loader.zig`, `formOf` |
| a `Fault` in a load | `open_failed` or `read_failed` | `xz:disk/Loader.zig`: the word is the step that failed, which a `Fault` alone does not know. The log has the `Fault` |
| a `Fault` on a socket's first sector | `unreadable` | `xz:threads/Disk.zig`; its log has the `Fault` |
| a mount that failed | `not_mounted` | `xz:disk/volume.zig`; the mounter's log has the kernel's error, or that the root did not open |
| Desktop's system errors | a `Refusal` | `dt:src/app/net/Serve.zig`, at the act that failed. Desktop makes no `Fault` |

A load's `no_stick` comes of no error: its drive or its desktop is not there.

## Waveforms

[`model/waveform.zig`](../../src/model/waveform.zig). One column format for every
waveform that is drawn today: `Column`, four bytes in a file and in memory alike: `peak` (the largest
absolute sample) and `low`, `mid`, `high` (the same in [each band](waveform.md#the-bands)), each 0 to 255.
A small picture's column is `Tinted`, two bytes: `peak`, and `value`, [where the sound lies](waveform.md#the-spectral-value).

| Waveform | Columns | Is |
|---|---|---|
| `Overview` | 1,024 | the whole track, whatever its length |
| Detail | 100 rows a second of the track's own audio | a deck's scrolling picture. A row is the file's rate over 100, in frames (`detailRowFrames`): 441 at 44,100 Hz, 480 at 48,000. How many pixels a row takes is a screen's |

[waveform-sizes.md](waveform-sizes.md) has what is to take their place, and how much of it is built: rows at 200 a second, two forms of column, and a small one for the browser's rows.

A screen's own sizes (the strip a deck draws, the jog's ring) are that screen's:
consumers resample.

## The grid

[`model/grid.zig`](../../src/model/grid.zig). A track's beat grid as a union over its
state: `none` carries why (a load's reason, never stored), `tempo` carries one tempo, and
`grid` carries `Anchors`: at most 256, their frames and their beats as two arrays, a tail
tempo, and the sections its bars are counted by
([timing.md](timing.md#a-tracks-bars)): at most 16, and one taken, 4/4 from beat 0, where
a source states none. `Grid.holds(length)` is the one check, so a reader of a
grid that holds checks nothing: anchors rising in frame and in beat inside the track, and
every tempo some tempo, a beat of 1 to 2^24 frames (`constants.grid`) between each two
anchors, in the tail and for a tempo alone, which is what bounds the readers' arithmetic. A
reader given a frame no track has holds its answer at its type's end and never overflows. `Anchors.beatAt`, `frameAt` and `beatFrames` are exact in
128-bit integers, and `beatOn` and `placeAt` are the first two to 2^-32 of a frame.
`Grid.barAt(frame)` is where in its bars a frame is, null where no beat has a place. A grid is about
3.4 KiB and is placed, never put on a small stack.

## Points

[`model/points.zig`](../../src/model/points.zig). A track's defined points as one value: the
cue, eight hot cues, eight loops, and a word of which are defined, 208 bytes with no
optional in it. `set` and `setLoop` refuse what is no point by name; `clear` takes a point out ([below](#a-cleared-point-and-a-loop-of-beats)).
Jumping to a point is the deck's. How a library keeps them, so that each comes back to the deck's frame it was set at, is [points.md](points.md).

### A cleared point, and a loop of beats

The two things of cues and loops both programs do over a track's stored points. What a
press does on a deck (CUE held, a loop playing round, a key refused given the transport
and the platter) is the deck's, in its arena's frames; it converts to and from these, the
file's own frames, through `units.framesAt` at its edge (zlktr-xz's
`docs/components/deck/spec/engine.md`, "Proposed: cues and loops"). The desktop makes the
same edits when it edits what a deck will play.

**A point cleared.** `Points.clear(which)`, `Which = union(enum) { cue, hot_cue: u8, loop: u8 }`.

| Case | Does |
|---|---|
| The point is defined | it is not, from then: its bit is cleared and its value set to 0, so two sets that define the same points are equal as values |
| The point is not defined | nothing: clearing is idempotent |
| A hot cue or a loop past the set's count | `NoSuchPoint` |

`Id` (a point that is one position) stays for `set`; `Which` names a loop as well, since a
loop is cleared whole.

**A loop of beats.** `Grid.loopOf(from, beats, length) LoopError!points.Loop`, in
[`model/grid.zig`](../../src/model/grid.zig), `LoopError = error{ NoBeats, OutOfTrack, EmptyLoop }`.
`beats` is a length in micro-beats (`units.beat` is one), so a part of a beat is a length.

| Case | Gives |
|---|---|
| `grid` | `in` is `from`; `out` is the first frame at which the track's beat is at least `beatAt(from)` and `beats` (`Anchors.frameAt`): the loop begins where it was asked, on a beat or not, and across a change of tempo it is that many of the grid's beats long |
| `tempo` | `in` is `from`; `out` is the first frame that many of the tempo's beats after it: a tempo alone has a beat's length and no beat's place |
| `none` | `NoBeats`: a loop of beats needs a beat's length |
| `beats` is 0 or less | `EmptyLoop` |
| `from` at or past `length`, or `out` past it | `OutOfTrack`: never cut short at the track's end |

A loop is never shorter than a frame.

**The tempo at a frame.** `Grid.beatFramesAt(frame) ?BeatFrames` is a beat's length where
the frame is: the grid's in that stretch, a tempo alone the whole track's, null with `none`.
What a screen says of a deck's tempo in beats a minute is this, through
`units.microBpmFromBeatFrames`.

**What length a loop is.** `Grid.beatsIn(loop) ?Beats` is the beats a stretch of the track
holds, rounded down, null with `none`. `Grid.expOf(loop, length) ?i8` is the power of two
of beats a loop is long, when it is one: the loop of two to that power beats from its start
(`loopOf`) ends within a frame of its end. Within a frame, since a loop made from two
beats' frames (each the first frame that has reached its beat) can end a frame from the one
`loopOf` reckons from the start's own beat. `beatsOf(exp) ?Beats` is two to the power `exp`
beats, for `constants.grid.loop_min_exp` to `loop_max_exp`: a 64th of a beat, the least a
whole count of micro-beats gives, to 65,536 beats. A deck reads a loop's length this way and
keeps none ([deck.md](deck.md#beat-loops)).

**A beat's frame.** `Grid.beatNear(frame, length) ?Frames` is the frame of the grid's beat
nearest a frame, where a point set on the beat is put; `Grid.beatFrom(frame, length) ?Frames`
the frame of the first beat at or after it, the beat a deck there is coming to, a deck on a
beat's frame being on it. Both null with no beat's place (`none`, `tempo`) and when the beat
is past the track's end; a beat before the file's first frame has no frame, and the one
after it is taken.

**A jump of beats.** `Grid.frameOn(frame, beats) JumpError!Frames` is the frame `beats` on
from a frame, or back when `beats` is negative, to the nearest frame. Where the tempo does
not change on the way (one stretch of a grid, or a tempo alone) it is the same count of
frames from every frame and both ways, exactly, so a jump on and a jump back return to the
frame they began on, however many are made. Across a change of tempo it is that many of
the grid's beats, the beat at the frame carried to 2^-16 of a micro-beat
(`Anchors.frameOn`). It is not a loop's end: `loopOf` ends on the first frame at which the
beat is reached, a frame later at the most. `NoBeats` with `none`; `BeforeStart` when it
would land before the file's first frame. The track's end is the caller's to hold it to.

All are integers only, exact in the 128-bit `beatAt` and `frameAt`; `clear` is a constant
amount of work, `loopOf` two searches of at most `max_anchors` anchors, `expOf` a bounded
count of steps and at most one `loopOf`; none allocates. Checked in `model/points.zig` (each
kind cleared, defined and not, past the count, and the value after a set and a clear) and
`model/grid.zig` (one tempo from a beat, from between two and from before the first anchor;
across a change of tempo; a part of a beat; a tempo alone; `none`, no beats, past the end
and ending on it; every power's own loop known for it, one made of two beats' frames, and
none for any other), in the deck's 32-bit build as well.

## Marks

[`model/marks.zig`](../../src/model/marks.zig). A track's points and its grid as one value,
`Marks`, what a deck holds of its track beside the audio; made from Serato's markers and
beat grid (`pointsOf`, `gridOf`), read from a file's tags in one call (`read`) and
converted to another rate's frames (`Marks.at`). Its rules are
[deck.md](deck.md#a-tracks-marks)'s.

**A point kept out of a fill.** `Points.fill(from, keep)` takes each point not defined here
that `from` defines and that is not one of `keep` (a bit a point, `Points.bit`). A deck
uses it to take its file's marks around the points it has set or cleared
([deck.md](deck.md), "The track's marks"); the marks of a file say nothing of a deck.

## A device

[`model/device.zig`](../../src/model/device.zig). `Device`, the record of the tree's `device`
file: [device-state.md](device-state.md#devices-and-libraries).

## Not here yet

| Thing | Where it stands |
|---|---|
| `LibraryState`, `DeckState` | [device-state.md](device-state.md) |

## Gaps

| Gap |
|---|
| A file whose rate is not a multiple of 100 has no whole number of frames a detail row; `detailRowFrames` gives null for it. The deck refuses such rates today |
