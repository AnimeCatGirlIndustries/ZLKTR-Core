# Direction, search, resident tracks and the prepare playlists (proposed)

Steps 1 and 2 of [the order of work](#the-order-of-work) are built, and of steps 3
to 5 and 9 what their rows there say, and how a deck is heard
([below](#what-a-deck-says-and-whose-files)); nothing else here is. [The deck's contract](deck.md) stays authoritative
until a step lands and moves its section there. Decided points are marked
decided; the rest is proposed. The behaviour is this project's own. Where a figure is
marked "first value", it starts from what analysis of the stock host
program, version 1.26, shows that program does; that is a place to start,
never a requirement, and each is set by trying it on the unit. What the
microcontrollers' firmware itself does (their frames, keys, lights and
timings) is taken from the firmware analysis and tested on the unit.

Read at Core `a3c7ecc` and XZ `a4a7fd6`.

## The invariants

| | |
|---|---|
| A deck's position has one writer | every move of the play position that is not the block's own walk goes through one operation, [the move](#the-move). The cue, the loop, slip and the platter follow by that operation's rules, never by the caller's |
| A displacement has one form | a hand on the jog with SHIFT, a search key, a beat jump and a touch on the waveform each become [travel](#travel): a signed distance in frames applied at a block's start, or a place |
| A held key has one registry | a preview, a slip hold, a loop key and censor are each [a hold](#holds): what holds, since when, and what its release does |
| A resident track has one owner | the tracks in memory are one table, [the residents](#the-residents). Nothing else keeps which track a deck has, how much of it is in memory or which file it came from. Consumers are told by messages |
| A deck's edits outlive a switch | a cue, a loop and the points set on a deck stay with the resident track while it is resident |

## The keys

Decided. `SHIFT` is the deck's own, as it holds it.

| Key | Does |
|---|---|
| REV | [Reverse](#reverse), latched: a press turns it on, the next off |
| SHIFT + REV | [Censor](#censor): reverse while the keys are held |
| SLIP | Slip, latched, as built ([deck.md](deck.md), "Slip") |
| SHIFT + SLIP | [Instant start](#instant-start), latched |
| SEARCH back, forward | [Search](#search): a tap jumps, a hold scans |
| SHIFT + SEARCH | The large jump |
| SEARCH held, the jog turned | The jog sets the scan's speed and direction |
| TRACK SEARCH back, forward | [The track before or after](#track-search) |
| A touch on the waveform | [Needle search](#needle-search) |
| SHIFT + USB 1, SHIFT + USB 2 | The prepare playlist of the drive in USB 1, of the one in USB 2 shown ([The prepare playlists](#the-prepare-playlists)) |
| LINK | The network drive shown |

On the XZ, REV and SEARCH are charted in the erp controller's reply and
bound; TRACK SEARCH is charted and bound to nothing; USB 1, USB 2 and LINK
are not charted. SEARCH and TRACK SEARCH have no light. The lights of REV and SLIP
are in the erp controller's frame.

## Reverse

A deck has a direction, forward or reverse, its own as SLIP and QUANTIZE
are, turned over by REV. Built in Core's model, with its rules in
[deck.md](deck.md), "Reverse"; zlktr-xz sends the key.

Proposed, not built:

| Case | Rule |
|---|---|
| A loop made in reverse | it ends where the deck is: IN marks its end and OUT its start, and a loop of beats is the beats behind the deck. Built today: the keys make a loop as they do forwards, and OUT at or before IN's frame is refused |
| A loop resized in reverse | its end kept, its start moved. Built today: its start kept |
| Quantize | a jump waits for the next beat in the direction of travel. Built today: a jump on a deck heard travelling backward is at once |

For comparison only, the stock host by analysis: REV latches; with SLIP on
it is held, and ends by itself 8 beats back from where it began, never more
than 8 s.

## Censor

Decided, and built in Core's model: while SHIFT and REV are held the deck
is heard the other way from where it was, and the place underneath runs on
as slip's does. At the release the deck is at the place underneath. It
needs no SLIP: it is a hold of its own, whatever the SLIP level, and no
count of beats or time bounds it. Its rules are in [deck.md](deck.md),
"Censor"; zlktr-xz sends the key.

## Instant start

Built: a level of the deck (`Deck.instant`, shown as `View.instant`), turned
by `slip` while the deck's SHIFT is down; SLIP then stands as it is. While
on, a start takes no time: PLAY on a stopped deck is a cut (`start`) and the
deck is at the tempo's step from its first block, and a turn of direction
starts the other way at once after its brake. The brake time is the
setting's. The start time as last sent is kept, and stands again when the
level is turned off. A preview has no start time with the level on or off.
The level is off in a new deck and kept across a load and an unload.
Turned on while a start is in progress, the deck is at the tempo's step
from its next block, with no cut said, as when a start time of 0 is sent
then.

The SLIP light shows it by a pulse that reads the same with SLIP on or off:
a short dark in a lit light, a short lit in a dark one. The pattern is the
deck's ([deck.md](deck.md), "A deck's lights"); the target has its times and
writes the light.

## Travel

One value says a displacement, whatever made it:

| Field | Is |
|---|---|
| by | a signed distance in 2^-32 frames, applied to the position at a block's start; or |
| to | a place: a frame, or a marker |
| heard | whether the motor's audio goes on between displacements (a scan, a scrub on a playing deck) or the deck is silent |

The jog with SHIFT makes `by` from its counts (a turn is
`scrub_turn_frames`), as today. A scan makes `by` from its level. A beat
jump and a tap make one `by`. Needle search makes a `to`. A displacement is
clamped to the track, goes round a loop the deck is in, and tells the
platter, by [the move](#the-move).

## The move

Every write of the position names why, and one table says what follows.
Built: `move` in `src/deck/model.zig` is the only writer of a deck's place
beside a block's own walk and a load, and the loop's wrap of a place kept
beside the deck is one function, `sinc.position.round`. The rows built, as the model has them:

| Why | The cue | The loop | Slip | A jump that waits | The platter told | Cut |
|---|---|---|---|---|---|---|
| `cue`: CUE on a playing deck, a preview let go | stays | stays | ended | ended | yes | `cue` |
| `cue_set`: CUE on a stopped deck away from its cue point | the place | stays | stays | ended | yes | none |
| `hot_cue`: a pad, at once | the point | left when the point is outside it | ended unless SLIP is on | ended | yes | `hot_cue` |
| `hot_cue_waited`: a pad's jump made on its beat | the point | left when the point is outside it | ended unless a hot cue's pad holds it | ended | yes | `hot_cue` |
| `reloop`: at once or on its beat | stays | the loop set, played | stays | ended | yes | `reloop` |
| `seam`: a deck at or past the end of a loop made or resized; SHIFT and IN | stays | stays | stays | stays | yes | `reloop` |
| `end_moved`: a loop's end moved by the jog before the deck | stays | stays | stays | stays | no: the jog is the loop's | `reloop` |
| `loop_call`: CALL | the loop's start | the loop called, played | ended | ended | yes | `cue` |
| `jump`: a jump of beats; a SEARCH key's tap and the large jump | stays | moves with it | stays: the deck moves, the place underneath does not | ended | yes | `jump` |
| `slip`: slip's return | stays | stays | ended | ended | yes | `slip`, when the place is not where the deck is |
| `scan`: a scan's skip | stays | left, still set | ended where the deck is put, with what held the deck away | ended | yes | `jump` |
| `platter`: a held record at rest, a scrub's counts | stays | stays | stays | stays | no: the place is the platter's | none |

A cut is counted when the deck sounds; the caller knows whether it does.
Tested by the model's table test, "the move is the one writer of a deck's
place", a row or more a reason.

Two rules stand side by side that are to be one: a pad's jump at once ends
slip unless SLIP is on, and the same jump made on its beat ends slip unless
a hot cue's pad holds it. They differ when SLIP was switched between the
press and the beat, and for a pad pressed on a stopped deck that a hand
holds away. Proposed, to be decided before step 3 adds censor's hold: the second rule
for both.

Proposed rows, with their steps:

| Why | The cue | The loop | Slip | The platter told | Cut |
|---|---|---|---|---|---|
| A scrub (a scrub is `platter` today, and leaves nothing; a scan is built: its start leaves the loop and ends slip where the deck is, and each skip is `scan` above) | stays | left | ended where the deck is | yes | `jump` |
| Needle search (step 4) | stays | left | ended | yes | `jump` |
| A switch of track (step 6; a load makes the deck's track anew today) | the track's own | the track's own | ended | yes | `replaced` |

A jump to frames that are not in memory is silence, counted, until
[the shuttle](#the-shuttle) brings them.

## Search

Decided: a hold scans, a tap jumps, SHIFT makes the jump large; a scan ends slip where the deck is.
Built in Core's model: the keys' holds, the tap, the large jump and the scan at its one speed, by
`move`'s `jump` row, with their rules in [deck.md](deck.md), "Search". Not built: the jog picking
the scan's level, the keys moving a loop's end, and the numbers as kept settings.

| | |
|---|---|
| A hold | the key down 330 ms begins a scan, on a playing deck and a paused one. The wait is what tells a tap from a hold; 330 ms is a first value |
| A scan | audible: a chunk at the tempo's step, then a jump, again. First values: 0.133 s heard, then 6.57 s forward or 7.03 s back skipped, about 50 times the record's speed. Audible so that the place can be found by ear |
| The jog turned while a search key is held | its speed picks the level and its direction the scan's: bands at 0.15, 0.5, 1.0, 1.8 and 2.3 of the record's speed give six levels (once to about 135 times), a band taken when seen twice running; a jog that moved and now rests is once. First values |
| A scan's start, and each skip | leaves a loop, ends slip where the deck is and what held the deck away; the start also ends a brake, start or turn in progress. A scan is a new place, and nothing that held the old one stands. A bend goes on |
| The track's ends | the scan stops there; at the end the deck is paused. It does not go on into another track: that is track search's |
| A tap, deck paused | one step of 294 frames at 44,100 Hz, 1/150 s, from where the deck is: a first value, fine enough to set a cue by ear. The loop the deck plays stays |
| A tap, deck playing | a jump of `search.tap_beats` beats, 4 by default (decided: a setting; 16 is the other value to try), by the grid's beats with QUANTIZE on or off; with no grid, 2 s |
| SHIFT + a tap | the large jump: `search.large_ms`, 20 s by default (decided: a setting) |
| While a loop's end is adjusted | the keys move that end instead, left to the jog, as built (proposed) |

## Needle search

A touch on a deck's overview is a `to` at the touched column's frame.
Allowed while the deck is paused or its jog is touched (proposed). Its resolution is
the overview's: 1,024 columns.

## Track search

| | |
|---|---|
| Forward | the entry after the deck's in [its list](#the-prepare-playlists) |
| Back | the track's start when the deck is more than `track_search.restart_s` into it, 2 s (proposed); else the entry before |
| Held | repeats every 500 ms four times, then every 100 ms: first values, slow enough to count the first tracks and fast enough to cross a long list |
| The transport | kept: a playing deck plays the track it arrives on, a paused one stays paused: the key changes the track, not what the deck is doing |
| A list's end | decided: wraps to the other end, by a setting `track_search.wrap`, on by default, that a playlist may set for itself |
| The entry gone from its list | the deck's place is between the entries still there, and the key goes to the next of them ([profiles.md](profiles.md#a-list-that-changes-under-a-deck-or-a-screen)) |
| The list itself gone | the answer is "changed": the deck stays on its track and a key to another track is refused, counted. Back to the track's own start needs no list and always works |
| Its track cannot be opened now, its drive not there or its desktop away | the key is refused, counted, and the deck stays ([profiles.md](profiles.md#a-list-that-changes-under-a-deck-or-a-screen)) |
| The neighbour not yet known | the key waits, counted, and blocks nothing: the switch is made when the neighbour is resident. A held key's repeats past the one that waits are dropped |

The deck does not know a list. It says "the track before" or "the track
after" as an effect; what answers is [the residents](#the-residents), from
the two neighbours they hold and nothing else. A list is never asked on the
key's path: after each switch the residents ask the list for the new
neighbours, which for a library's view is a query on the library's thread
(proposed there at 58 ms cold).

## Holds

One registry of what a held key holds. Built for the holds a deck has today:
`Holds` in `src/deck/model.zig`, with its table in [deck.md](deck.md),
"Holds". A scan is a SEARCH key's hold there: begun by the key down its
time, and at its release the deck plays or rests where it is.

A release with other holds standing leaves the place underneath running
until the last goes, as built for slip and censor. One pad holds a deck
away at a time, the last pressed; censor has its own place beside it.

## The residents

Proposed to be replaced by [the track cache](track-cache.md), where a long track is a
window and no longer whole in memory.

One table, with one writer, of every track in memory:

| Field | Is |
|---|---|
| handle | the one identity of a resident track: what a deck is given, what a block reads by, what every message names |
| source | the volume, the path, the version ([files.md](files.md), `versionOf`), the length and, of a file on a drive, the whole modification time the file was opened with (another device's stat has seconds alone); every later read compares what is held after the path and refuses by name on a change. An open does not give a drive's whole time yet |
| role | for a deck: current, before, after; or none |
| frames, rate | the track's length, in the arena's rate |
| ranges | which frames are in memory |
| marks | the file's points and grid, and the deck's edits to them |
| cue, loop | as the deck left them |
| heard | that it sounded, and for how long: what a play report is made from. How long counts as a play is the library's constant, not this table's |

Decided: a neighbour holds about 5 s from the track's start and from each
cue point and loop start, under a minute in all; the arena is otherwise the
current tracks', so that a track of an hour and more is whole in memory.
After a switch the rest arrives about the play position.

A consumer keeps no copy of the mapping and compares no identities. It is
told:

| Message | Says |
|---|---|
| resident | a handle, its role, frames and marks |
| ranges | frames now in memory for a handle |
| switched | a deck's current track is this handle |
| gone | a handle is no longer resident, and why; with its source and what was `heard` of it, so a track switched away from and let go still has its play reported |
| refused | a request, and why |

and it asks: load this source for this deck, with its marks when the asker
has them (a library's row) and from the file's tags when not; make the
track before or after current; this range is wanted. The deck's model takes `switched` as its
load, with the track's cue, loop and marks in it.

Replaced by this: the lane as a deck, the request number, the lane's epoch
and the handle as three identities of one load; the controls thread turning
a ready track into a deck's event; the copies of marks and points compared
by their load in the deck, draw and controls threads.

## The shuttle

Its order of reads is proposed to be replaced by [the track cache's](track-cache.md#what-is-read-first).

Decided. One shuttle owns every read, of a stick and of the network drive,
and orders them across each link they share, not for each drive: on the XZ
both jacks are one hub on the one high-speed port, so a read for a drive
slows a read for the other, and an urgent range holds back a neighbour's or
a fill's read on either drive. Its order is by need: the frames a
playing deck is about to reach; a place just jumped to; the cue points and
loop starts of the current tracks; a neighbour's 5 s ranges; the rest of a
current track from the play position outward. The decoders and the workers
of the disk and the network run on a core apart from the audio, the
controls and the drawing. They are given ranges to make and say what they
made; none holds which track a deck has.

Measured on the unit, a 240 s track alone on a stick with the deck program
stopped: 2,991 ms for WAV at 44,100 Hz, 20,625 ms at 48,000 Hz, 35,675 ms at
96,000 Hz, 6,374 ms for FLAC, 7,632 ms for MP3; reading is under 0.4 s of
each and the rest is decoding, rate conversion (18.3 and 31.8 s) and
waveforms.

Measured on the unit, raw sequential reads of flash drives at places not
read before, the deck program running with no track playing, one run: one
drive reads 19.5 MiB a second on a jack and 19.3 behind an external hub;
two at once read 14.2 each, 28.3 in all. One 4 KiB read at a new place
takes 20 to 30 ms, which is the least a jump to frames never read can wait.
The kernel caps a request at 120 KiB. No underrun, late turn or starved
block was counted during the reads.

Not measured: a load with the deck program running and both decks playing;
reads through a filesystem; a drive on each jack with no external hub.

Proposed: the shuttle owns every write on those links as well, since a
write waits behind the same reads and "when no load reads the drive" does
not come while a current track fills and neighbours preload. A write is one
request: a settings file's save, later an entry in the drive's log. Its place in the
order is after the frames a playing deck is about to reach and a place just
jumped to, and before the cue points' ranges, a neighbour's ranges and a
current track's fill; once its own longest wait is up (5,000 ms for a
settings save) it goes next after an urgent read. What bounds a write: its
largest size is a named constant, it is made in parts no longer than a
read's, so an urgent read waits one part at the most, and its syncs are
counted apart from its parts. Measured earlier on one drive: a stall of 1 to
6 s at every 25 to 30 small writes; so a sync is the costly step, a save is
one sync, and what an urgent read waits behind a sync on the unit is not
measured. A playing deck's frames are in memory before they are needed, and
a jump to frames never read is the case a sync can hold.

## The prepare playlists

Decided, in outline. Its rows, storage and screen are the library's to
specify.

| | |
|---|---|
| The list a deck follows | by default a deck's next and previous track come from the view its track was loaded from, in the order that view showed: a playlist open, forward goes to the next track there. A place in a list is the list value and an entry's identity, never a row's number, the same pair the interface's focus on a row holds (the interface's spec, proposed on its own branch) |
| A prepare playlist | tracks added to it play before the followed list is returned to. A track, an album, a playlist or a selection is added by "add to prepare playlist"; its order can be rearranged. What is added is a reference to each track's file, made then: a prepare playlist refers to no album or playlist afterwards, and may hold tracks of several volumes. Its capacity is fixed and named with its unit in the constants, the deck's memory for it set aside at the start; an addition past it is refused |
| One a profile | decided: each drive has its own, kept on it when the player is switched off. SHIFT + USB 1 shows the one of the drive in USB 1 and SHIFT + USB 2 the other's. What is added goes to the chosen [profile](profiles.md)'s, and either deck plays from either. LINK shows the network drive |
| A list, to the deck | a value with a kind (a folder, a library's view, a playlist, a prepare playlist), a volume where the kind has one, and for a library's view what made it (the sort and what narrowed it: an artist, an album, a search's text), so that its order is made again, never remembered. A position is the entry's own identity in that list, never an index and never the track's: a folder's is the name; a playlist and a prepare playlist, which may hold a track twice, give each entry a uid that a rearrangement keeps. It answers the entry after and before, for an entry since removed the nearest still there, "end" at either end, "changed" when the list is gone |
| A playlist's wrap | the setting a playlist has for itself is written by the desktop and read by the deck |

Open: what its end does (the followed list resumed, or `track_search.wrap`); whether a deck plays from it as soon
as it holds a track, as written above, or only when it is the list chosen; whether a played entry leaves the list;
and whether playing on, at a track's end, skips an entry whose file is missing, which the list shows as missing. The key does not.

### A prepare playlist as a value

Proposed. What anything that shows a prepare playlist, plays from it or
converts ahead for it is handed; not where it is stored.

| Part | Is |
|---|---|
| `uid` | the list's own, 64 random bits. Two copies of a drive have the same list, each with changes of its own ([profiles.md](profiles.md#a-tied-profile)) |
| `revision` | a count and 64 random bits, another after every change to the list. Compared for "the same or not" |
| `entries` | in play order, at most 500, whose paths together are at most 64 KiB, whichever fills first: about 130 bytes an entry on average, for its path and that of the drive's own copy where it has one. Both a choice, not a measurement, and to be named in the constants. An add that does not fit is refused whole, so half an album is never added |
| An entry | its uid, its place's id, a title and an artist to show, and the drive's own copy where it names one ([an entry](profiles.md#an-entry)); and its source: volume, path, length, version, and for a track that has a row in its library also the row's uid and, where the row has one, its audio key with its count of frames ([audio-key.md](audio-key.md)). For a file a desktop serves, the volume is the device's uid and the library's in its tree, and the path is the one under that library's `audio/`, its root's name first (`<root>/<path>`, [tree.md](tree.md)), as `played` has them ([ctl.md](ctl.md)). The library's uid is kept with it, so moving a folder does not make it another volume |

| Question | Answer |
|---|---|
| What the revision covers | which entries there are, their order and each one's source; not whether a file is there or converted, nor what a deck plays |
| What order means | the first entry plays first. For converting ahead it is the order of work, the chosen profile's list before the other's. Nothing tells a desktop which track a deck plays next |
| What changes it | an add (an album or a playlist: one change for all its tracks), a removal, a rearrangement, a clear, a source replaced |
| The same track twice, in one list or several | an entry each; converted once |
| A file that is missing, its disk away or its root removed | the entry stays and the revision does not move. A converter passes over it and looks again at the next revision; an open finds what is there in any case |
| A file that has changed since it was added | converted as it is now, since that is what an open serves. Whether it is still the track that was meant is [below](#which-file-an-entry-means) |
| What is made ahead | about 5 s from the track's start and from each cue point and loop start, which the desktop reads from the source's tags, or from the library's row once it has one. A point moved does not move the revision. A point set only on a deck is not prepared for |
| A track of another volume | in the list, and left out of what a desktop converts: it converts an entry only when its device and its library are both its own |
| An entry gone from the list | its conversion ahead is stopped unless a deck has the file open or another list holds it; what is made is held or let go by the desktop's usual limit |
| Reading it | one whole copy with its revision, never half of a change |

#### Which file an entry means

A path is not what a file is: a root's name freed may be given to another, and
a play count or a tag written into a file moves its version though the track
is the same.

| An entry | Is found by |
|---|---|
| With a row's uid | the uid. Where the library holds no such row, the audio key with its count of frames, if exactly one track there has them. Else the entry is missing. Never by its path, which is only where the file was last: the library's holder gives the path of now. Another version is no change |
| Without one, served by a desktop | its path, and played only at the version it was added with. Another version is said to be changed |
| Without one, on a drive | its path and length. Another version alone refuses nothing, since two systems may read one file's time differently ([an entry](profiles.md#an-entry)). Another length is said to be changed |
| Added without a row, its library having one later | as it was added. The holder may give it the row's uid only while the file has the entry's version: a source replaced, so the revision moves |

The uid alone is not enough past a sync: where two libraries scanned the same
audio, the receiver's track takes the sender's uid ([library.md](library.md#7-two-libraries-kept-alike)). An MP3
has no audio key until its rule is decided, so after such a sync its entry is
missing, and never another track. Rows need the stored library, which is not
built: until then every entry is one without a row, and one kept past a
restart is changed by any tag written into its file, on a drive by one that moves its length.

#### A deck's list, read by a desktop

The list of a drive tied to that desktop is the desktop's own, and the deck sends it what was changed
([profiles.md](profiles.md#a-tied-profile)). Any other list of a drive in the deck reaches a desktop as a value file
of the deck's tree ([tree.md](tree.md#three-kinds-of-file)), under the drive's `lists/`:

| | |
|---|---|
| Served by | the deck's network thread, from a copy the list's holder publishes: no request reaches the thread that changes the list, or the disk thread |
| One revision | an open keeps the copy it began with to its clunk, however many reads it takes. The memory for that is set aside at the start, one copy a connection: a second list opened before the first is clunked is refused as busy. A copy at the capacity above is about 215 KiB, worked out: 64 of paths, and 310 bytes an entry: its uid and its place's id 16, the device's and the library's uid 16, length, version and the path's length 14, the row's uid, the key and the frames 24, the own copy's length, version and the path's length 14, the title and the artist with their lengths 226. The layout is not fixed |
| That it moved | the file's qid version moves with the revision, so a `stat` says it without a read. Once the tree has `events`, an event says it and nothing is polled |
| A lost connection | mended by reading again: nothing is owed, resent or put in order |
| Changed by the desktop | by asking the deck ([an edit](profiles.md#asking-the-holder)) |

The desktop is let in by [a grant](device-keys.md#what-a-grant-opens), and keeps one connection to the deck
while it prepares for it. A deck serves two at once (XZ's `net.connections`: a
desktop and another deck), so that connection is the desktop's place: with two
desktops preparing for one deck, another deck waits, and the count is raised
before that is supported. A desktop that vanishes without closing must not keep
its place: the deck closes a connection whose far end no longer answers, which
is part of this work.

Not built on either side: the deck serves `device` alone, and the desktop opens
a connection for each request.

## What a deck says, and whose files

Built: what a deck says reaches the controls thread by the deck's published values. The
controls thread reads the deck's report, the levels whole, at each tick, and its track's
points when they change. A deck has no ring up to the controls.

| Whose | In the XZ's controls thread and step |
|---|---|
| The deck's | the deck's controls' half of the step and its holds, the map's rows that name a deck's keys, the jog's view until it is Core's, the lights' rule, a deck's report |
| The interface's | the links' readers and the decoder's mechanism, the touch and input nodes, the thread's wait and timer, the machine, the jogs' output's sender, the interface's model and its step, the lights' value in the thread |

Each reviews the other's change to a file both use before it lands.

## The order of work

| Step | Is | Changes behaviour |
|---|---|---|
| 1 | The move: one operation, the table above; the loop's wrap written once. Built | no |
| 2 | Holds: one registry. Built | no |
| 3 | Reverse and censor; REV bound. Both are built in the model, and zlktr-xz sends REV: its key's bit is from analysis and is still to be seen on a unit | yes |
| 4 | Travel; search, the tap and the large jump; SEARCH bound. The tap, the large jump and the scan at its one speed are built in the model, and zlktr-xz sends the keys; the jog's levels are not built | yes |
| 5 | Instant start; SHIFT + SLIP. Built in the model | yes |
| 6 | A resident track apart from a block's motion in the model; the `switched` event; the effects "track before", "track after", "marks changed", "heard" | a deck's edits outlive a switch |
| 7 | The residents and the shuttle in the target: lanes as a pool, one identity, loads together, ranges by need | yes |
| 8 | Track search and the list's interface; then the prepare playlists, with the library | yes |
| 9 | Load cost: a fixed-ratio converter; a path for the record's own speed on whole frames; a file in the page form, with the conversion's mark, stored as its bytes, which is built ([audio-form.md](audio-form.md)); a waveform that comes with a file taken when it names the audio it was made from, else made once from the samples in hand and kept | no |
| 10 | The lights of SLIP and REV, and the pulse. The rule is built; a target writes the lights | yes |

Each step is measured on the unit where it touches a block's or a load's
cost, before and after.
