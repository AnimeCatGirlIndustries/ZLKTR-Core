# Where settings live: the store on a drive

**Proposed; nothing here is in code.** One store for every setting, a file in the drive's
dot folder, read and written by every program through [the settings table](settings.md) and
[the file's form](config-file.md). What is built today, and where it differs, is in
[the audit](../ui-audit.md#settings); the order of work is in [the plan](../ui-plan.md).
The owner's open decisions 3 to 7, 14, 15 and 16 change it
([the plan](../ui-plan.md#decisions-for-the-owner)); each rule below is written to the
recommended answer.

## The contract

| Rule | |
|---|---|
| One store | the settings in force are one `Settings.Values`, and the chosen drive's another where a row waits ([below](#the-chosen-drive)), both with one writer, the program's interface ([ui.md](ui.md)). Every other holder reads it or is sent a row as a message |
| On a drive | `.zlktr/settings.conf` on the [chosen drive](#the-chosen-drive). No settings file at a drive's root and none on a controller's own storage |
| Applied at once | a change is in force in the step that takes its input, with no prompt, confirmation or save action |
| Saved without asking | a change is written to the chosen drive after `constants.settings.save_after_ms` with no further change, and without that wait at an eject, a stop or a standby |
| The drive's word | the chosen drive's file, or the defaults where it has none, replaces the settings, whatever was changed before. The one exception is that drive's own return, after a pull or an eject, [below](#the-chosen-drive) |
| Never unasked | a drive is written only after a change made while it is chosen. Being chosen writes nothing |
| With no drive | the settings in force are kept in memory and changes apply; a start with no drive is the defaults |

## What this replaces

Landed text this contract supersedes, removed with the code that builds it:

| Where | Sentence |
|---|---|
| [drive.md](drive.md) | `deck.conf`, at the drive's root, and that it is to move into `.zlktr/`; the cases of two files of that name and of the earlier sequence's `deck.conf.new` and `deck.conf.part` |
| [settings.md](settings.md) | "A deck writes `deck.conf` a few seconds after a change" |
| `constants.drive.settings_file` | `deck.conf` |

The file's form, what a wrong line costs and what a save keeps of a person's lines are
[config-file.md](config-file.md)'s as landed, and nothing here changes them. A line for a
setting a venue has pinned is to be wrong by `venue_locked` (its gap); "the drive's word"
above then does not reach a pinned row.

## The files

All under `.zlktr/`, [drive.md](drive.md)'s one directory of ours. The layout as a whole is [drive.md](drive.md)'s and
the library's spec's ([library.md](library.md)); these two are the files this contract adds or moves.

| Path | Is | Written by |
|---|---|---|
| `.zlktr/settings.conf` | the settings a DJ chose, in [config-file.md](config-file.md)'s form: a save keeps the lines of the file it replaces where they stand, with their comments, and adds a line for every other setting whose value differs from its default | the program that holds the drive: a controller's disk thread, a desktop. Whole, by [drive.md](drive.md)'s rule for a file written whole (`files.whole`) |
| `.zlktr/drive.conf` | what a drive is: its uid, the layout's version, the name and build of the program that prepared it. Same line form, its own small set of names | the program that prepares the drive as a library ([library.md](library.md)); never by a settings save |

`drive.conf` is the library's spec's, its layout version with it. Every program reads and
writes the one layout these documents give: nothing here serves a drive of an earlier or a
later one.

| A controller making the folder | |
|---|---|
| When | at its first save to a drive that has none |
| What it makes | `.zlktr/` and `settings.conf` alone. A settings save never makes `drive.conf`, the database, a pack or `incoming/`: those are made by what prepares the drive as a library ([library.md](library.md)) |
| How | the folder made, the drive's root synced, then the file by the write rule, which syncs the file's own folder: today `files.whole` takes a name at the root alone ([drive.md](drive.md), its limits) |
| What the folder then is | not a library: a folder with no `drive.conf` is settings alone, to a controller and to a desktop, and what prepares the drive as a library adds to it |
| A drive read-only or full | gets no folder |

## The chosen drive

The settings are those of one drive, the chosen [profile](profiles.md#which-is-chosen)'s, which has the rule for which
that is at a start, a pull, an eject and an arrival. A drive is **present** when its volume is mounted and its root
can be read: a drive refused (not exFAT, encrypted), failed to mount, stuck, or ejected and still in its socket is
not. A drive mounted read-only is present: its file is read and nothing is saved to it.

A socket still being checked or mounted is waited for at a start before one is
chosen, for at most `constants.settings.settle_ms` (proposed 2,000, to be set from the
longest mount measured), so that two drives in at a start give the same choice every
time. A socket that is empty, refused or stuck is not waited for. A desktop chooses none:
it edits the file of the drive a person opened.

Each time the choice changes the keeper's generation moves. The model's settings
carry the generation they were last read under, and the keeper writes only values of the
present generation, so a change made before a drive was chosen is never taken for one
made after.

**The program started again alone is not a start.** The chosen profile, the values in force and those that wait are kept in a file that ends with the
power, under `/run` on the player. The keeper writes it whole when the choice or a value in force changes, and the next program
reads it before it looks at a drive. So a program that ends in the middle of a set comes back with the same profile, and keeps a change that is not yet
on its drive, a row that waits and a drive that was pulled. With that file gone or unreadable it is a start. Where the file lies is the consumer's.

There are two sets of values: the chosen drive's, which the menu shows and a save writes, and those in force. They
differ only while a row waits.

| A row, when another drive is chosen | Comes in force |
|---|---|
| `mixer.*` | when no deck plays, or when a person presses the waiting row in the menu, whose first press puts it in force and steps nothing. They change what the room hears: from -12 dB to 0 is a jump of 12 |
| `tempo.range`, `vinyl.*`, and [auto play](tracks.md#how-a-list-plays) once it is a setting | deck by deck, when that deck does not play: over a load too, before the new track plays. TEMPO RANGE pressed meanwhile wins, and a press on the waiting row in the menu puts it in force too. Until then what a save writes is the value that waits |
| every other | at once |

A deck plays while its stream runs and its transport is playing or its `step` is not 0: a hand that turns a paused deck
is heard. A row changed by hand goes to both sets at once. Another drive chosen meanwhile replaces the first set.
The chosen drive pulled or ejected meanwhile, its values still come in force. The mixer's rows do not wait for an input
that is no deck: a microphone hears them change.

| Event | The chosen drive's values | The drive |
|---|---|---|
| a start, a chosen drive with a file | the file's over the defaults | untouched |
| a drive is chosen, with a file | the file's over the defaults | untouched |
| a drive is chosen, with no file | the defaults | untouched until the next change, which writes every setting that differs from its default |
| another is chosen | as above | the old one's owed save is begun at once, as at an eject, and the new one's file is read when that save has ended or failed |
| the chosen drive leaves, another in or none | kept | nothing is saved until it is back or another is chosen |
| it is back, after a pull or an eject | the file's over the defaults, and over those each row that was changed by hand since the last save | such a row is a change like any other and is saved |
| a change | the row's new value, in the same step | saved by the rule below |
| a file with wrong lines | every right line's value over the defaults, as any file's; the count of wrong lines, and the first of them by number and reason, in the store's state | untouched until the next change. The save then keeps each wrong line as a comment where it stood ([config-file.md](config-file.md)), so what a DJ meant is still there to put right |
| a file too long | kept; `too_long` in the store's state | never written while that file stands: the store is `failed` until the drive leaves or the file is put right |
| a file that cannot be read (a fault of the drive) | kept | never written; `failed`, `unreadable` |

A row of a deck's scope reaches a deck as an event on its ring ([deck.md](deck.md)). It is sent
when it comes in force, by the table above, once and in order.

## Saving

The keeper, on the thread that does a drive's I/O, is the one that times and makes a save.
It reads the published model's settings; no message carries a change to it, so none can be
lost or arrive out of order. It is woken when the model's count of settings' changes moves
([ui.md](ui.md)) and at its own deadlines; a move of the selection does not wake it.

| A save is begun | |
|---|---|
| at a stop, a standby or an eject asked of that drive | at once: next after a read a playing deck waits on, before everything else; the eject and the stop wait for it, for at most `constants.settings.stop_within_ms` (today 3,000) |
| else `constants.settings.save_most_ms` (proposed 5,000) after the first unsaved change | next after a read a playing deck waits on |
| else `constants.settings.save_after_ms` (proposed 1,000) after the last change | in its place among the drive's transfers: after the frames a playing deck is about to reach, before a preload or a fill |
| never | while the drive is read-only, full, or holds a file too long or unreadable; and after a sync that failed, until the drive is mounted anew ([drive.md](drive.md), its limits) |

| Bound | |
|---|---|
| Size | at most `constants.drive.settings_max_bytes`, 16 KiB |
| Parts | no longer than a track read's, so a read a deck waits on waits one part at most |
| Syncs | nine a save by the write rule: the copy and the file once each, and the folder seven times |
| Thread | the keeper's; never a deck's and never the interface's |

| State of the store | Shown |
|---|---|
| `kept` | nothing |
| `owed` | nothing |
| `late`: owed past `save_most_ms` | the settings menu's header |
| `no_drive` | the settings menu's header: changes are not kept |
| `failed`, with why (`read_only`, `full`, `unreadable`, `too_long`, `sync_failed`) | the settings menu's header, until the cause is gone |
| wrong lines in the file read, beside any state above: how many, and the first by number and reason (`config_file.Why`) | the settings menu's header, until a save has made them comments or the drive leaves |

The store's state is published by the keeper and handed to the interface, so a failed save
is on the screen and not only in a log.

## The table's changes

| Change | Why |
|---|---|
| `Row.applies`: the device kinds a row means something to | one table for every program; a program reads, keeps and writes every row, and acts on those that apply to it |
| `Row.tab`: the menu tab a row is under, none for a setting turned where it is seen, and the table's order its order | the menu is made from the table ([ui.md](ui.md#the-menu)) |
| `Values.changed(a, b)`: the rows that differ | a holder is sent the rows that moved and no others |
| the names `.zlktr`, `settings.conf` and `drive.conf` in `constants.drive`, the second in place of `settings_file`'s `deck.conf`; the waits in `constants.settings` | each number once |
| `files.whole` given the folder a file is in, which it syncs in place of the root | a file in `.zlktr/` is written whole as one at the root is |
| `drive.conf` read through `config_file.Lines` | its fields are typed text (a uid, a name), which a table of 32-bit values does not hold; the desktop's own file is read so today |

## The rows added

Device rows are one for the machine and travel with the DJ's drive like every other row: a
level a DJ chose is theirs on the next controller. Each is a level of the device's own
range, mapped by the device, so a row means the same on a controller with another panel.
The defaults are first values.

| Name | Kind | Default | Applies | Is |
|---|---|---|---|---|
| `display.brightness` | integer, 1 to 1,000 | to be set from the trial | a device with a panel | the main panel's backlight, a continuous setting: parts in a thousand of the device's own range, which the device maps onto its output by its own curve, so the file means the same on a device of another resolution. Changed on the settings screen by a slider: a drag, the wheel, `increase` and `decrease`. What the XDJ-XZ's range is, is ZLKTR-XZ's `surface.md` ("Lights and levels"); the lowest value that reads, the curve and the default are taken from the backlight trial on the unit, not chosen here |
| `jog.brightness` | integer, 1 to 5 | 3 | a device with jog displays | each jog display's backlight, by its controller's five levels; 3 is what is sent today |
| `lights.brightness` | choice: `dim`, `bright` | `bright` | a device with lights | the keys' and pads' lights, by each controller's own level field or flag. Two levels are what every controller has in common: based on the firmware's analysis a jog's key lights are full or half, and the decks' controller's level field has two levels that differ |
| `display.scale` | choice of six, in the order of [the lanes' zoom](ui.md#the-lanes-zoom-proposed) | 1 row a pixel, as drawn today | a device that draws lanes | how much of a track a lane shows, one for every deck ([ui.md](ui.md#the-lanes-zoom-proposed)). Turned at the deck screen, so it has no menu row |
| `pointer.speed` | integer, 1 to 9 | 5 | a controller | how far a pointing device rolls to move the selection a place, 9 the least. 5 is `constants.ui.motion_step` counts; the other values' counts are to be set with the owner's hand on the ball |
| `keyboard.onscreen` | choice: `auto`, `always`, `never` | `auto` | a device with a touch panel | when the on-screen keyboard comes up ([ui.md](ui.md#text-and-the-on-screen-keyboard-proposed)) |

What `dim` is on the XDJ-XZ, light by light, is ZLKTR-XZ's `surface.md` ("Lights and levels")
and `links.md`.

## How it is checked

| Check | Where |
|---|---|
| the events' table above and the profile's rule for the choice, each row a case, with two drives arriving in either order and leaving in either order; each row that waits, through a handover in which one deck or the other always plays | the keeper's tests, a host |
| a change is in force in the same step and written once after the wait; twenty changes are one write; a change made before a drive was chosen is not written as one made after | the keeper's tests |
| a file too long or unreadable is never written, nor a drive after a sync that failed | the keeper's tests |
| a wrong line costs itself alone and is named; a save keeps a person's lines and comments in place | the codec's vectors, landed ([config-file.md](config-file.md)) |
| a file with wrong lines applies its right ones and shows the count and the first; a file too long is never written | the keeper's tests |
| a pull at each step of a write leaves the old file or the new | the whole-file writer's tests, then the drive area on the emulator |
| a save beside two playing decks starves no block, and a jump to frames not yet read waits no longer than one part and one sync | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The cost of a save beside two playing decks is not measured. One run on the unit (2026-12-24, kernel key 5673a1b1, the deck program idle, raw sequential reads of 64 MiB): two drives on the board's hub read at once each ran at 73% of one alone, since both share one high-speed link. No write was made. What a read waits behind a sync is not measured | a sitting: saves at the proposed waits while both decks play from the two drives |
| What orders a drive's transfers is the deck's transport's shuttle ([deck-transport.md](deck-transport.md#the-shuttle)). Its read order is decided and its write order proposed, as the table above has it: a settings save after what a playing deck is about to reach and a place just jumped to, before cue points' ranges, neighbours and fills, and next after an urgent read once it has waited 5,000 ms. None of the shuttle is built: until it is, a save waits while a load reads that drive, as today, and `save_most_ms` is when it stops waiting | the shuttle |
| Nine syncs a save may be more than a filling track should wait behind | the measurement above; a lighter write rule would be [drive.md](drive.md)'s to change for every file |
| A slider (`display.brightness`) and a stepped row (`jog.brightness`, `pointer.speed`) are not in the menu's design, which has rows that cycle | the menu's design in the interface's step 3: a slider dragged by touch or pointer; a stepped row touched steps to its next value |
| `display.brightness` has no lowest value, curve or default yet: two levels were seen on the unit (2026-12-05, by eye, 89 and 248 of the 248 the tree then had), the light rising with the level, and nothing else | the backlight trial on the unit: the lowest value that reads, and levels between |
| The levels of `lights.brightness` and `jog.brightness` are fields the controllers' firmware reads, stated from its analysis (ZLKTR-XZ's `links.md`): a jog's key lights full or half, the decks' controller's level of two that differ, a jog display's backlight of five. None has been looked at on the unit, and the decks' controller's level is fixed in the kernel's driver, in no call | the confirmation ZLKTR-XZ's `links.md` lists ("What a look at the unit confirms"); the kernel project's field. An option is added to `lights.brightness` if it shows a third level every controller has |
| An existing `deck.conf` at a drive's root is not read | no drive but the development drives holds one; they are moved by hand |
