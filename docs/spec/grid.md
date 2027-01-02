# A track's beat grid

Status: Built.
Source: `src/model/grid.zig`.

Where a track's beats are in its own sound, as a value with no pointer: what a loop of beats, a jump of beats, quantize and
the marks on a lane are worked out from. Whole numbers only.

## Implements

| Definition | Here |
|---|---|
| spec:conventions#frames-a-beat, spec:conventions#integers | a tempo is frames a beat, and every answer is exact in 128-bit integers |
| spec:conventions#beat, spec:conventions#bar, spec:conventions#four-four | the anchors count beats, and the sections they carry say the bars ([timing.md](timing.md#a-tracks-bars)). None stated is 4/4 from beat 0 |
| spec:deck/loop#beats-make "that many beats of the grid long", spec:deck/loop#beats-tempo-alone, spec:deck/loop#beats-no-grid, spec:deck/loop#beats-past-end | `loopOf` |
| spec:deck/loop#of-beats-by-length | `expOf` |
| spec:deck/beat-jump#far, spec:deck/beat-jump#there-and-back, spec:deck/beat-jump#no-grid | `frameOn` |
| spec:audio/text-and-marks#grid-whole | `Anchors.of`, which refuses more than it holds, and `holds`, by which [`gridOf`](marks.md) refuses one that is out of order or outside the track. `gridOf` itself refuses one of too many markers, or whose last tempo is out of the tempo's range |

## Interfaces

| A `Grid` is | Holds |
|---|---|
| `none` | why: no source, too many anchors, a source that does not hold together, or a tempo out of range. Why is a load's answer, and is never stored |
| `tempo` | one tempo: a beat has a length and no place |
| `grid` | `Anchors`: each says that beat number so and so is at a frame. Between two of them the tempo is exactly their frames over their beats, and after the last it is stated. Before the first, the first stretch's tempo is carried back, which with one anchor is the stated one |

| Question | Answer |
|---|---|
| `holds(length)` | whether it is a grid of a track so long. A reader of one that holds checks nothing |
| `barAt(frame)` | where in its bars a frame is |
| `beatFramesAt(frame)` | a beat's length there, which is what a screen's tempo is worked out from |
| `loopOf(from, beats, length)` | the loop that many beats long from a frame |
| `beatsIn(loop)` | how many beats a stretch of the track holds, rounded down |
| `expOf(loop, length)` | which power of two of beats a loop is long, if it is one |
| `beatNear(frame, length)` | the frame of the nearest beat: where a point that is put on the beat goes |
| `beatFrom(frame, length)` | the frame of the first beat at or after a frame: the beat a deck is coming to. A deck on a beat's frame is on it |
| `firstHalf(frame)` | whether a frame is in the first half of its beat |
| `frameOn(frame, beats)` | the frame so many beats on, or back |
| `beatsOf(exp)` | two to that power of beats |
| `Anchors.beatAt`, `frameAt`, `beatFrames` | a frame's beat, a beat's frame, and the tempo there. `beatOn` and `placeAt` are the first two to 2^-32 of a frame |

Every question but `holds` has no answer with `none`. Those that need a beat's place (`barAt`, `beatNear`, `beatFrom`,
`firstHalf`) have none with `tempo` either, and `beatNear` and `beatFrom` none for a beat past the track's end.

## Behaviour

### What holds

At least one anchor and at most 256, rising in frame and in beat, all inside the track; a tempo of 1 to 2^24 frames a beat
between each two of them, after the last and for a tempo alone; and bars that hold. That bounds the arithmetic, so a reader that is given
a frame no track has gives its type's last value or none, and never overflows.

### A loop of beats

| The grid is | The loop from a frame |
|---|---|
| `grid` | ends at the first frame at which the track's beat is that many on. It begins where it was asked, on a beat or not, and across a change of tempo it is that many of the grid's beats |
| `tempo` | ends at the first frame that many of the tempo's beats after it |
| `none` | `NoBeats` |

A length may be a part of a beat. One of no beats is `EmptyLoop`, and a loop that starts or ends past the track is
`OutOfTrack`, never cut short. None is shorter than a frame.

`expOf` takes a loop for one of beats when `loopOf`'s ends within a frame of it: a loop made from two beats' frames may
end a frame from the one that is worked out from its start. So nothing has to keep a loop's length in beats.

### A jump of beats

It lands on the nearest frame. Where the tempo does not change on the way it is the same count of frames from every
frame and both ways, so jumps on and back end where they began. Across a change of tempo it is that many of the grid's
beats, the beat carried to 2^-16 of a millionth of one, for a track of under 2^56 frames. That is not a loop's end, which is the first frame that has reached its beat and may be a frame later. Before the file's
first frame is `BeforeStart`; the track's end is the caller's to hold it to.

### A beat before the file

One less than a frame before the file's first is at frame 0. Any earlier has no frame, and `beatNear` then gives the
beat after it.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| anchors | 256 (`grid.max_anchors`) | a format fact |
| sections of bars | 16 (`grid.max_sections`) | a first value |
| a loop of beats | a 64th of a beat to 65,536 beats (`grid.loop_min_exp`, `loop_max_exp`) | a format fact |
| a beat | 1 to 2^24 frames (`grid.beat_frames_min`, `beat_frames_max`) | a format fact |
| a grid | about 3.4 KiB. It is placed in memory set aside for it, and not put on a small stack | measured |

Each question is at most three searches of the anchors, and `expOf` four and a bounded count of steps. `holds` looks at every anchor.
Nothing is allocated.

## How it is checked

- The tests in `src/model/grid.zig`: one tempo and a change of it, from a beat, between two and before the first; parts of a
  beat; a tempo alone; every power's own loop known for it; jumps on and back from every frame; a full grid; and every
  question given what no track has.
- The same in a player's 32-bit build, as [Core's README](../../README.md#building-and-testing) has it.

## Open

None.
