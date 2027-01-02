# A track's points, as the library keeps them

Status: Proposed.
Source: none yet.

What is kept of a track's hot cues, stored loops, stored cue points, cue point, start and end: in which places, whose they are, how two decks have one
set, and how a change is written. Today a load puts the points of the file's tags on the deck, and what a pad sets lasts while a deck has the track.
Of what follows, one set of hot cues and stored loops for two decks is built in Core, with the rules for two that cross ([marks.md](marks.md#one-track-on-two-decks)):
without the stored cue points, the edit screen's moves and the places as they are kept. The screen that edits them is the design's [edit screen](../../../docs/design/screens/edit.md). What is decided of it is said in
[the definition](../../../docs/specs/deck/kept-points.md) and, of the edit screen, in the design. All else here is proposed.

A single sample is here a frame of a deck, at 44,100 a second, at a desktop too. The sounds of a sampler are files of their own and no points of a track.

## Implements

| Definition | Here |
|---|---|
| spec:deck/kept-points#one-set, spec:deck/kept-points#own-cue-point, spec:deck/kept-points#passed-on, spec:deck/kept-points#plays-as-it-was, spec:deck/kept-points#kept-after, spec:deck/kept-points#hot-cues-called | [on the decks](#on-the-decks) |
| spec:deck/kept-points#persons-first, spec:deck/kept-points#undone | [two rows](#two-rows), [when it is written](#when-it-is-written) |
| spec:deck/kept-points#not-in-the-file | nothing writes a tag |
| spec:deck/kept-points#stores-cue, spec:deck/kept-points#store-cue-refused, spec:deck/kept-points#goes-to-cue, spec:deck/kept-points#goes-refused, spec:deck/kept-points#clears-cue, spec:deck/kept-points#clears-refused | [stored cue points](#stored-cue-points) |

## Interfaces

| Word | Means |
|---|---|
| Slot | a point's number among those of its kind, from 0. The cue point, the start and the end have one each |
| The file's | a point as the tags of the track's file say it |
| A person's | one that a person set, moved, swapped, coloured, named or cleared, on a player or at a desktop |

### A place

| | |
|---|---|
| Unit | a frame at the rate of the track's audio, and a part of one in 2^-32, the two parts of [`sinc.position`](../../src/sinc/position.zig) as one signed number of 64 bits. For a converted copy the rate is its source's |
| Counted from | the first frame behind the encoder's delay, under [the track's `skip`](library.md#1-when-two-files-hold-the-same-audio). So it may be below 0. The deck's frame 0 is the same one of the file that it has open |
| From a deck's frame | the nearest place, a half going up |
| To a deck's frame | the nearest frame, a half going up, and only then held inside the track, in the deck's frames. Held in the file's first, a point on a track's last frames would not come back. Of a whole frame this is `units.framesAt` |
| A file's mark | its millisecond's nearest whole frame, part 0 |

A place set at a frame of the deck comes back to that frame at every rate that a deck takes (`constants.audio.file_rates_hz`) and up to an hour, the longest
track: computed at each of them for the first 2 s, the last second and 200,000 places between. Whole frames alone do so from 44,100 Hz up. Below it several frames of the deck
share one of the file: at 32,000 Hz 27 of 100 come back beside where they were set, at 22,050 Hz half.

One pair of functions in Core goes both ways, and a load, an edit and the file's marks use no other.

**A place is made from a deck's frame only when a person sets the point there.** A swap, an order, a colour, a name and a clearing carry each place as it was
kept. Otherwise a point of the file's between two frames of the deck would move a little each time it is touched.

### The row

| Column | |
|---|---|
| `track`, `kind`, `slot`, `origin` | the key. `kind`: the cue, a hot cue, a loop as they are, a start and an end, proposed as 3 and 4, and a stored cue point, proposed as 5. Each number is the owner's to approve, with the tables |
| `at`, `out` | places. `out` for a loop alone |
| `swatch`, `colour` | the colour of a hot cue or a stored loop: one of the two, or neither. `swatch` is one of the palette's 16, as a person chose it here. `colour` is the exact one that another program gave it in the file's tags, and is kept as it is. A choice here is in the person's row, which then has no `colour`; the file's row keeps its own, and is as it was when the file's is taken back. That no row has both is for the table to check. With neither, the point is shown on a screen in the ink of its kind, `hot` or `loop`, and nothing is written. Neither is changed for the screen: how a colour is drawn is the design's |
| `name` | as [now](schema.sql) |
| `over_at`, `over_out` | a person's alone: the file's places then. Null where it had none |
| `cleared` | a person's alone: hides the file's. Such a row is in use and crosses as any other |
| `deleted`, `rev` | `deleted` is for a row that is no more: a person's that was taken back, the file's that its tags no longer have, and a cue point, a stored cue point, a start or an end that was cleared. It is kept, so that the point does not come back from another library |

[The table](schema.sql) as it stands has the first three kinds and none of `origin`, `over_at`, `over_out` and `cleared`, and a place there is a frame.

## Behaviour

### Two rows

A slot has two rows at most: the file's, and a person's. The grid [is kept the same way](tables.md#to-settle-before-the-tables-are-fixed).

| | |
|---|---|
| The point in use | a person's row where there is one. If that says cleared, none. Else the file's |
| Which tracks have the file's | a file's [own track](scan.md#a-files-own-track) alone is given them. One that a person made has none: what it copied is theirs. One that came [from a file that is gone](scan.md#a-file-that-is-gone) keeps those it had, and no tag changes them again |
| The file is read again, and says otherwise | by [the scan's rules](scan.md#a-files-own-track) the own track's rows from the file are replaced, and those that went are gone. A person's are not touched |
| A person sets a point where it already is, by the deck's frame that its place comes to | nothing is written, and it is no person's for that. So to look at a point on the edit screen changes nothing |
| A person colours or names one of the file's | it is theirs from then, its place with it |
| A person clears one | their row says cleared, whether or not the file has one there, and nothing that the tags say later brings it back. The cue point, a stored cue point, a start and an end, which no tag states, lose their row instead |
| A person takes the file's back | their row goes, and the file's is in use again. It is offered where the file has a point and a person's row hides it |

So nothing is ever decided by how near two places are. A tag holds the millisecond, and a person's place beside it may be 48 frames off or a whole bar: theirs is used. We
write no point into a tag, so a file that says otherwise of its points was changed by another program, and never by our rounding.

**Changed since.** A person's row keeps what the file said of the slot when it was made or last changed by them (`over`). The file's point was changed since when its row is no longer what `over` says: at another
place, new, or gone. The two are compared exactly, as one millisecond gives one place under one `skip`. Where the file's own `skip` has changed, as when a program writes the encoder's frame of an MP3 anew,
its marks lie elsewhere in the sound, and are said to be changed once its tags are read anew. So a point that a person moved by a bar is not said to be changed in the file. A screen may
show it, and nothing is chosen by it.

### The order of hot cues

A hot cue's number is its slot, so the order is the slots'.

| | |
|---|---|
| Two are swapped | in one change: each slot then has a person's row with the other's place, colours and name |
| One is moved to a slot that is not set | the same: the first is then cleared |
| They are put in the order of their places | a person's act, never by itself. One change of all eight: the set ones from the first slot on, two at one place in the order they had. A slot that keeps its point gets no row |
| Any of these | is whole or not made. A pull leaves the order as before or as after |
| Loops and stored cue points | have no order but by their places, and are not swapped: nothing on a player goes to one by a number |

### Stored cue points

A track stores cue points as it does loops. What each action does on a deck, and when it is refused, is in [the definition](../../../docs/specs/deck/kept-points.md#stored-cue-points); here is what is kept.

| | |
|---|---|
| A kind of their own | eight slots, a first value, as loops have. They are a person's alone: no tag that is read states one |
| The slot | is where it is kept, and is never shown, as a loop's is not. `store-cue` takes the first that is free, and with none free it is refused. An index in the order of their places would change the number of each later one whenever one is stored, and the rows and the flags go by the slot |
| The order that `cue-next` and `cue-previous` go in | is by place, worked out as it is asked: the nearest stored cue point or stored loop's start that is strictly after, or strictly before, where the deck is. Where one of each is at one frame of the deck it is one stop, and the loop is taken. Of two loops that begin at one frame it is the one in the lower slot, as built |
| One at a frame that has one | a frame of the deck has one stored cue point at most. So a store there is refused, and so is a move onto it, where the one who asks sees it. Two can still come to one frame, where a file is shorter than the one they were set on: they are one stop then, and `delete-cue` clears both |
| What it has | a place. No colour and no name, until a screen is to show one |
| The edit screen | moves and clears them. How one is chosen there, and a loop, as neither's slot is shown, is [the design's](../../../docs/design/screens/edit.md) |

### A start and an end

Two kinds more, one slot each. They are a person's alone: no tag that is read states one. The end is after the start by a frame of the deck at least, and a change that would break
that is refused. One may be set without the other. Until it is answered [what they do](#open), nothing uses them.

### On the decks

| | |
|---|---|
| One set a track | with a track on both decks, a hot cue, a stored loop or a stored cue point set on one or on the edit screen is on both at once. Each deck keeps a cue point of its own. A start and an end are of the set too once they do something, two slots more |
| Who has it | the player's program, for each track that a deck has, and after that until all of it is written, where it can be. Where it cannot, until the last deck lets the track go. It has the places as they are kept. A deck has them in its own frames. It sends what a pad did, and the program makes the place, tells the other deck and writes it |
| A deck that loads the track | is given the set the program has, with what is not on the drive yet and the flags of what was changed. Only where the program has none does it come from the library |
| Two flags a slot | changed since the load, which is a deck's (`TrackMarks.touched`) and the same on both decks: it keeps the file's marks that come late out. And changed and not on the drive yet, which is the program's, as both decks may have let the track go before it is written |
| What is heard | never changes by it: a loop that plays, a jump that waits for its beat and a pad held down go by the point as it was. What the next press does changes |
| The act | goes to each deck as the change alone, and never the whole set to be read again: one event with that deck's own load of the track, a flag for each slot that was changed, and for each of those its time and what it then holds: a place in that deck's frames, a loop's two ends, or nothing. A swap is two such slots. Colours and names, which a deck does not use, go from the program to what shows them. The library's copy names the track. For a load that the deck no longer has it does nothing |
| Two that cross | slot by slot the later stands, by the time of the press. At one time the left deck's stands over the right deck's, and either over the screen's. Of loops and stored cue points [nothing is lost by it](#two-that-cross). The program compares those that reach it, and sends a deck only what stands. It cannot see a press of that deck's own that is still on its way, so a deck keeps the time of its own last press for each of the 24 slots: eight hot cues, eight loops and eight stored cue points, and leaves out of an event those where its own stands. All are in one player and share its clock. This time goes to no other machine |
| A deck's own | its cue point while the track is loaded, the loop that plays, an end that the jog moves, a loop not stored |
| The file's marks that come late | are only for a track that [no library knows](track-open.md#what-is-the-tracks): with a library its rows alone say what is set and what was cleared. They take no slot that was changed since the load, on either deck |

**The cue point** that is kept is the last one that the cue point's own action set; of two decks, the later. A jump to a hot cue, and a stored loop or a stored cue point that is called, move the cue point too, and what they set is not
kept: it would be wherever the last of them was. The deck says which it was. It is written when the track leaves the deck or its drive is let go, and not at each press. It is not said to be unsaved meanwhile, and a drive pulled out
loses it. It is a person's, but does not count where a rule asks [whether a track has anything of a person's](scan.md#what-is-a-persons): else each track that was once cued would have. Where two tracks become one by such a rule it goes to
the one that stays, if that has none.

#### Two that cross

A loop and a stored cue point are kept in a slot that nobody sees. So an act on one means the point, and not the slot, and two acts in the few milliseconds before each side hears of the other lose none. The program settles it, as it has the set:

| | |
|---|---|
| A point put in a slot where the one who put it saw none, by `store-cue`, on the edit screen or by an undo | has the slot if it is still free. If another was put there meanwhile, the later press has the slot, and the other the next free one. With none free the earlier is not kept, and that is said where it was pressed |
| A clear and a move | name the point by its slot and its place: the deck's frame that it comes to, and for a loop both its ends. They are done to the point there, the one in the named slot first and else the one in another, and to nothing where it is gone. Where two stored cue points have come to one frame, a clear is done to both |
| A stored cue point that comes to a frame which has one, and a loop that comes to the two ends of a stored one | is that one: a store adds nothing, and one that was moved there goes |
| A slot in an event | has the time at which the program did it, and not that of the press, and at one time the program's stands. The deck that pressed is always answered with what the slot that it named now holds, also where its press did nothing. So a press that came to nothing, or to another slot, leaves no deck with a set of its own |
| On the drive | all slots that one act comes to are one change, so a pull between two of them loses none |

A hot cue is different: a person presses its number, so an act on one means the slot, and the later stands.

### When it is written

| | |
|---|---|
| Each act | is one change, to the library that [the track's points were taken from](track-open.md#what-is-the-tracks), as soon as [the rule for writing a drive while it plays](tables.md#what-the-deck-writes-while-a-set-plays) lets it |
| As | rows, or an entry of [the drive's log](drive.md#the-drives-log-proposed) once that is approved. An entry holds a person's rows of the slots that were changed, whole as they then are, or that there is none, and never the act. The commit that folds entries in notes in the log's row how far it came, and none before that is folded again: else a log that stays would undo what a person did at the desktop since. A deck reads them after a mount as it does plays, and takes only those behind what was folded. A full log is as a drive that cannot be written |
| Until it is on the drive | the track says so ("Not saved"), and an eject waits for it. The power going before that loses it |
| A drive pulled out before | what is not on it yet is kept until it is back, and is then written. At most 64 tracks that no deck has, a first value: past that the one let go longest ago is lost, and that is said. So is all of it when the player is switched off |
| A drive that cannot be written | keeps nothing. The points work until the track leaves the last deck that has it, and it says "Not saved" for as long |
| A drive with no library | the same ([tracks.md](tracks.md#a-drive-with-no-library)) |
| A track that a desktop serves | its library is the desktop's. The same change goes there, as the rows of the slots that were changed, and harms nothing when it comes twice in a row. A loop and a stored cue point go by the point, as [two that cross](#two-that-cross) do, so that none is written over one that the desktop put there. The request that carries it is not defined; it comes with the library's other edits over a link. Until then as a drive that cannot be written |
| Undo | is the screen's own. It puts the rows of the slots back as they were before the act, as one change: where there was none of a person's, the file's is in use again. What a pad did to the same slot since goes with it. That is for hot cues, a start and an end. For a loop and a stored cue point it is the opposite act, by [the rules for two that cross](#two-that-cross): what was moved is moved back, what was made is cleared, and what was cleared is put back, in its own slot or the next free one. With none free it is refused, and that is said. It comes back as it was kept, and as the file's where it was the file's and its slot is free. A colour, a name and the file's taken back are undone on that point |
| A track whose file is gone | can be edited, as its rate and its `skip` are the track's. It is heard only where [another file of its audio](track-open.md#behaviour) is found |
| Points in a file's tags | are never written. So a point set here is not seen by another program |

### Two libraries

A point is known by its track's `uid`, its kind, its slot and whose it is, and crosses by [the count of its last change](tables.md#changes-and-their-writers). Three cases are open with the row "Anything else" of
[library.md](library.md#7-two-libraries-kept-alike), which is not agreed yet:

- one slot changed by a person on both sides. Where that is one slot of a swap the other still crosses, so that a swap may end as half of one: a point lost, or there twice
- a loop or a stored cue point put on each side into a slot that was free. No press's time crosses, so proposed: all such points of the track, from both sides, are taken together in the order of their places, of two loops that begin at one the shorter first, and the same one on both sides once. Each has its own slot if that is still free, else the first that is free on both sides. With none free, those last in the order are not kept, and that is said. So it comes out the same on both. A change that waited for its drive, where a computer wrote meanwhile, goes by the same: a point that was put by this order, a clear and a move by place
- a start set on one side and an end on the other that meet the wrong way round. Neither is used then, until a person sets one

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| rows a track | 43: eight hot cues and eight loops from the file and as many by a person, eight stored cue points, the cue point, a start and an end | follows |
| stored cue points | 8 | a first value |
| tracks with no deck whose changes wait for their drive | 64 | a first value |

## How it is checked

By tests, written first:

1. for each rate a deck takes: each deck's frame of the first seconds, of the last before an hour, and the last frames of tracks of many lengths, to a place and back; with a `skip` taken off and put on; a whole frame as `units.framesAt` has it; a place below 0
2. a mark of the file's between two frames of the deck: swapped there and back, coloured, cleared and taken back, it is the same place. One with an exact colour, given a swatch here: the person's row has no `colour`, the file's has its own, and taken back it is that colour. One with neither, shown: no row
3. a file read again with a mark moved by 1 ms, by a bar, gone and new, under each of: no row of a person's, one set, one moved by a bar, one cleared, one cleared where the file had none. Which point is in use, and whether it is said to be changed since: with a title alone changed it never is, and with the file's `skip` changed it is
4. a point set where it is: no row
5. each swap with a slot of the file's, a person's, a cleared one and none; the order by place with gaps, with two at one place, and where nothing moves; each of them cut short leaves the one order or the other; each undone, and then a file read again
6. a start at, before and after the end
7. two decks and the screen: a set against a set and a set against a swap, crossing each way and at one time; an event for a load that is gone; the file's marks last, and a point that was cleared before the load; a second deck that loads the track before a change is written, and one that does after both let it go
8. a log folded in, a slot then changed at the desktop, and the same log folded again; an entry of a slot that has no row of a person's
9. the cue point: set by its own action and then moved by a hot cue, by a stored loop and by a stored cue point, and left by a loop's start; on two decks; the drive pulled; a track with no more than it, where a rule asks for something of a person's
10. stored cue points: `cue-next` and `cue-previous` over cue points and loops in every order of their slots, from a place of one, between two, at the first and past the last, and with one of each at a frame; one stored where one is, and one moved there: refused; a ninth: refused; two that come to one frame in a shorter file
11. loops and stored cue points that cross: two stores, a store and one made on the screen, a clear and a move against each of these, in every order of their presses and of their reaching the program, with a slot free and with none: no point is lost or there twice, and both decks end with the same set. A pull while it is written. A clear against a move: the deck whose press did nothing is told. The same loop stored by both decks. A clear of a file's loop at 48,000 Hz, whose place is no deck's frame exactly. An undo of a move, one after the slot was filled, and one after the same point was stored again. A store, a clear and a move that waited for their drive, with their slot changed there meanwhile. Several put on each of two sides, put together from either
12. a drive pulled before a change is written: put back, and with the player switched off meanwhile; the 65th such track; a drive that cannot be written

## Open

| Open | Decides it |
|---|---|
| Whether a load puts the stored hot cues on the pads by itself, as written here, or they wait to be called | the owner |
| What a start and an end do: whether a load stands at the start, and whether a deck stops at the end | the owner |
| What a load does with a kept cue point. AUTO CUE is decided and not built: with it on, a track that is loaded stands where its sound begins. Proposed: then the kept one is not used; with AUTO CUE off the load stands at the kept one, and with none at the track's start. One that arrives after the load is taken only if the deck was not played, moved or cued since | the owner |
