# A track's marks

Status: Built.
Source: `src/model/marks.zig`, `src/model/points.zig`, `src/deck/model.zig` (`TrackMarks`), `src/deck/shared.zig`, `src/tags.zig` (`Where`).

What a deck knows of its track beside the sound and the length: its stored points and its beat grid, as one value.
It is made from a file's tags, turned once into the deck's own frames, and then changed by the deck alone: by
its own presses, and by what presses on another deck with the same track made of the points.

## Implements

| Definition | Here |
|---|---|
| spec:deck/load#points-of-the-file "A point set or cleared meanwhile stays as it was left" | `TrackMarks.fill` |
| spec:deck/loop#stored-from-file "keeps its place" | the same, by `touched` |
| spec:deck/hot-cue#of-its-track, spec:deck/loop#stored-lost | the marks emptied by `load` and `unload` |
| spec:deck/kept-points#one-set, for hot cues and stored loops; spec:deck/kept-points#passed-on | [one track on two decks](#one-track-on-two-decks) |
| spec:deck/kept-points#own-cue-point | the cue point and the loop that plays are in no `Change` |
| spec:deck/kept-points#plays-as-it-was | the event `points` changes the marks and nothing else |
| spec:deck/kept-points#not-in-the-file | nothing here writes a file |
| spec:conventions#engine-frames "A stored place is mapped into the deck's frames at the load" | `Marks.at` |
| spec:audio/text-and-marks#hot-cues, spec:audio/text-and-marks#loops, spec:audio/text-and-marks#grid, spec:audio/text-and-marks#grid-or-tempo | `pointsOf` and `gridOf` |

## Interfaces

| Type or call | Is |
|---|---|
| `Marks` | `points` and `grid` ([grid.md](grid.md)), in one rate's frames, with no pointer |
| `Points` | the cue point, eight hot cues and eight loops, each in frames, and a word that says which are set. A value of 208 bytes |
| `Points.set`, `setLoop` | a point, or a loop of a start and an end, put in a track of a length. `NoSuchPoint` for an index that there is not, `OutOfTrack`, `EmptyLoop` |
| `Points.clear(which)` | the cue point, a hot cue or a whole loop no longer set. Its value goes to 0, so two sets with the same points are equal. One that was not set stays so. `NoSuchPoint` as above |
| `Points.fill(from, keep)` | each point that is not set here, is set in `from`, and is not one of `keep`, a bit a point (`Points.bit`) |
| `Points.cuePoint`, `hotCue`, `loopAt` | a point, or null |
| `read(source, place, rate, length, room, out)` | the marks of a file whose tags are at `place`. A read that fails for bytes not yet held is `error.ReadFailed` and is made again. Tags that do not hold together give nothing and are said, `Read.unread` |
| `pointsOf(entries, rate, length, out)` | Serato's markers as points. Gives how many it left out |
| `gridOf(object, tempo, rate, length, scratch, out)` | Serato's beat grid, or else the tag's tempo alone, or else none and why |
| `Marks.at(from, to, length, out)` | the same marks in another rate's frames, for a track that is `length` frames long there. Gives how many points it left out |
| `tags.Where`, `tags.Place` | where a file's tags are, found as the file is read ([tags.md](tags.md)) |
| `TrackMarks` | a deck's: the `Marks`; `touched`, a bit for each point that the deck has set, cleared or taken from the shared ones since the load; `filled`; the frames there are of a track that can no longer be read; `by`, which deck's they are, kept through a load; and `own`, when that deck last changed each hot cue and stored loop itself |
| `shared.Edit` | what a press changed: a hot cue put on a frame or cleared, a loop stored, a stored loop cleared. A loop is named by its slot and its two ends. `next` gives it as `Next.edit` |
| `shared.Stamp` | a time and who: the track's file, the screen, the right deck, the left deck or the program. One number of 64 bits, and of two the greater stands |
| `shared.Set` | the hot cues and stored loops of one track, the program's. `fill` takes the file's, `act` a press, with the time at which the program does it. `change` is what some slots hold now, and `standing` the slots a deck that loads the track is sent |
| `shared.Came` | what `act` gives: the slots to send each deck that has the track, and whose loop found no slot, if one did: a person's, or the file's own |
| `shared.Change` | some slots, what each holds and its `Stamp`. A deck is sent it as the event `points` |

## Behaviour

### From a file

- A cue's milliseconds are its nearest frame, and its index the hot cue's. A loop's are a stored loop. An entry whose
  index the model has no place for, whose place is past the track, or whose loop has no frame is left out and counted.
- Serato stores no cue point of the track's own, so `Points.cue` stays as not set.
- Each marker of a beat grid is an anchor, its seconds the nearest frame. Beats count from the first marker, which is
  beat 0 and states no bar. The last marker's tempo is that of the rest.
- A grid is `none` with its reason where there is no source, more markers than it holds, a tempo out of range, or
  markers that do not hold together.
- The only floats are Serato's own. Each is read once, into whole frames and millionths of a beat a minute.

### To the deck's rate

A place is its nearest frame there. Two points that land on one frame stay two. A point past the last frame is on the
last frame, since a track may be a frame shorter at a lower rate. A loop with no frame left is left out. A grid whose
anchors no longer rise, or leave the track, is `none`. Whoever converted the sound gives the length, which is never
worked out here.

### A deck's own

A program finds the tags with its own reads, reads the marks at the file's rate, turns them to its deck's, and gives
them with the event `marks`. They may come after the track plays, since a WAV's and an AIFF's tags lie behind the
sound. From then on `next` alone changes them, so every program that runs a deck has the same marks after the same
events.

| Event | The marks |
|---|---|
| a pad that sets or clears a hot cue; a loop stored or deleted | changed before `next` returns, so the next event finds it. The point is the deck's own until the next load |
| `load`, `unload` | emptied |
| `marks` | taken once a load: each point that the deck has neither set nor cleared, and the grid where there is none. Sent again, or to a deck with no track, they change nothing |
| `points` | each slot that the `Change` names is taken, but for one whose `own` stands over it. A slot taken is the deck's own from then, as one it changed itself |

### One track on two decks

A deck changes its own marks at the press, and says what it changed. The program has one `Set` a track, gives it
each press as it comes in, and sends every deck that has the track, the one that pressed too, the slots that came
of it. A deck that loads the track later is sent every point that there is, the file's too, since its file may be gone
before its marks are read, and every slot that was cleared. So the decks end with one set, in
whatever order presses and changes reach either side.

| A press | Comes to |
|---|---|
| a hot cue set or cleared | the later press stands, by its `Stamp`: at one time the left deck's over the right's, and either over the screen's. One that does not stand changes nothing, and what does is sent again: at one time by the clock, the deck may have heard of it before its own press |
| a loop stored | the slot that it names, where that is free. Where another was stored there meanwhile, the later press has the slot and the other goes to the first that is free. With none free the earlier is lost, and `Came.lost` says whose it was. A loop of the file's is the earlier of any two |
| a loop stored that the set has, by its two ends | the one there. Nothing is added |
| a stored loop cleared | the loop with those two ends: the one in the named slot first, else the one in another, else none. A clear goes by the loop and not by its time: of a clear on one deck and the same loop stored again on the other, the one that reaches the program last stands |

A loop's slot is seen by nobody, so an act on one means the loop. Its slots are stamped with the time at which the
program did it, and the slot that was named is always among those sent: a press that came to another slot, or to
nothing, leaves no deck with a set of its own.

Where the set is, which loads are of one track, and how a change travels are the program's.

## Limits and budgets

| Limit | Is |
|---|---|
| `Marks` | under 4 KiB, most of it the grid. It is kept in memory set aside for it, beside the deck, and written through a pointer |
| `Room` | the caller's working memory for a read, about 11 KiB. Nothing of it is read afterwards |
| Points | one cue point, eight hot cues, eight loops |

## How it is checked

| Tests in | Hold |
|---|---|
| `src/model/points.zig` | each kind set, cleared when set and when not, past the count, and the value after; a fill |
| `src/model/marks.zig` | each rule of [From a file](#from-a-file) and [To the deck's rate](#to-the-decks-rate), on bytes that the tests make: markers, a grid, an MP3's tag with sound behind it, the tag's tempo with no grid, a read that fails |
| `src/deck/shared.zig` | [One track on two decks](#one-track-on-two-decks): two decks and the program, with each press and each change heard of in any order. Each rule by name, and 2,000 runs of presses from a seed: one set at the end, and no loop lost or there twice |
| `src/tags.zig` | a WAV's tag found with the file's start let go; an MP3 with none |
| `src/deck/model.zig`: "the track's marks are the deck's", "the file's marks, read late", "marks filled from a file's", "the file's marks do not replace what the holder set or cleared" | [A deck's own](#a-decks-own) |

## Open

| Open | Decides it |
|---|---|
| Where a point set on a deck is kept: until then it is lost when the program lets the track's set go | [points.md](points.md) |
| A point's name and colour. `serato.markers` reads a cue's, and not a loop's ([serato.md](serato.md#open)) | the same |
| A grid for a file that states none | [scan.md](scan.md) |
