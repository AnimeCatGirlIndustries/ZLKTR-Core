# Where settings live: the store on a drive

**Proposed; nothing here is in code.** One store for every setting, a file in the drive's
dot folder, read and written by every program through [the settings table](settings.md) and
[the file's form](config-file.md). What is built today, and where it differs, is in
[the audit](../ui-audit.md#settings); the order of work is in [the plan](../ui-plan.md).

## The contract

| Rule | |
|---|---|
| One store | the settings in force are one `Settings.Values` with one writer, the program's interface ([ui.md](ui.md)). Every other holder reads it or is sent a row as a message |
| On a drive | `.zlktr/settings.conf` on the primary drive. No settings file at a drive's root and none on a controller's own storage |
| Applied at once | a change is in force in the step that takes its input, with no prompt, confirmation or save action |
| Saved without asking | a change is written to the primary drive after `constants.settings.save_after_ms` with no further change, and without that wait at an eject, a stop or a standby |
| The drive's word | a drive that becomes primary with a file replaces the settings in force, whatever was changed before |
| Never unasked | a drive is written only after a change made while it is primary. Becoming primary writes nothing |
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

All under `constants.drive.directory`. The layout as a whole is [drive.md](drive.md)'s and
the library's plan's; these two are the files this contract adds or moves.

| Path | Is | Written by |
|---|---|---|
| `.zlktr/settings.conf` | the settings a DJ chose, in [config-file.md](config-file.md)'s form: a save keeps the lines of the file it replaces where they stand, with their comments, and adds a line for every other setting whose value differs from its default | the program that holds the drive: a controller's disk thread, a desktop. Whole, by [drive.md](drive.md)'s part, staged, rename sequence |
| `.zlktr/drive.conf` | what a drive is: its uid, the layout's version, the name and build of the program that prepared it. Same line form, its own small set of names | the desktop that prepares the drive; a controller never |

`drive.conf` is the library's plan's, its layout version with it. Every program reads and
writes the one layout these documents give: nothing here serves a drive of an earlier or a
later one.

| A controller making the folder | |
|---|---|
| When | at its first save to a drive that has none |
| What it makes | `.zlktr/` and `settings.conf` alone. Never `drive.conf`, the database, a pack or `incoming/` |
| How | the folder made, the drive's root synced, then the file by the write rule |
| What the folder then is | not a library: a folder with no `drive.conf` is settings alone, to a controller and to a desktop, and a desktop that prepares the drive adds to it |
| A drive read-only or full | gets no folder |

## The primary drive

A machine names its drive sockets in order. The XDJ-XZ's are USB 1, then USB 2. A drive is
**present** when its volume is mounted and its root can be read: a drive refused (not
exFAT, encrypted), failed to mount, stuck, or ejected and still in its socket is not. A
drive mounted read-only is present: its file is read and nothing is saved to it.

| Sockets | Primary |
|---|---|
| USB 1 holds a present drive | USB 1 |
| only USB 2 does | USB 2 |
| neither | none |

A socket still being checked or mounted is waited for at a start before the primary is
chosen, for at most `constants.settings.settle_ms` (proposed 2,000, to be set from the
longest mount measured), so that two drives in at a start give the same primary every
time. A socket that is empty, refused or stuck is not waited for. A desktop has no primary:
it edits the file of the drive a person chose.

Each time the primary changes the keeper's primary generation moves. The model's settings
carry the generation they were last read under, and the keeper writes only values of the
present generation, so a change made before a drive became primary is never taken for one
made after.

| Event | The settings in force | The drive |
|---|---|---|
| a start, a primary with a file | the file's values over the defaults | untouched |
| a start, a primary with no file | the defaults | untouched |
| a drive becomes primary, with a file | replaced by the file's values over the defaults | untouched |
| a drive becomes primary, with no file | kept | untouched until the next change, which writes every setting in force that differs from its default |
| a drive arrives in USB 1 while USB 2's is primary | as USB 1's becoming primary | USB 2's owed save is begun at once, as at an eject, and USB 1's file is read when that save has ended or failed |
| the primary leaves, the other socket's drive present | as that drive's becoming primary: its file, if it has one, replaces the settings in force | |
| the primary leaves, none present | kept | nothing is saved until a drive becomes primary and a change is made |
| a change | the row's new value, in the same step | saved by the rule below |
| a file with wrong lines | every right line's value over the defaults, as any file's; the count of wrong lines, and the first of them by number and reason, in the store's state | untouched until the next change. The save then keeps each wrong line as a comment where it stood ([config-file.md](config-file.md)), so what a DJ meant is still there to put right |
| a file too long | kept; `too_long` in the store's state | never written while that file stands: the store is `failed` until the drive leaves or the file is put right |
| a file that cannot be read (a fault of the drive) | kept | never written; `failed`, `unreadable` |

A row of a deck's scope reaches a deck as an event on its ring ([deck.md](deck.md)). How a
deck that plays takes a row that arrives with a drive is that contract's: this one delivers
the row once, in order.

## Saving

The keeper, on the thread that does a drive's I/O, is the one that times and makes a save.
It reads the published model's settings; no message carries a change to it, so none can be
lost or arrive out of order. It is woken when the model's count of settings' changes moves
([ui.md](ui.md)) and at its own deadlines; a cursor's motion does not wake it.

| A save is begun | |
|---|---|
| at a stop, a standby or an eject asked of that drive | at once: next after a read a playing deck waits on, before everything else; the eject and the stop wait for it, for at most `constants.settings.stop_within_ms` (today 3,000) |
| else `constants.settings.save_most_ms` (proposed 5,000) after the first unsaved change | next after a read a playing deck waits on |
| else `constants.settings.save_after_ms` (proposed 1,000) after the last change | in its place among the drive's transfers: after the frames a playing deck is about to reach, before a preload or a fill |
| never | while the drive is read-only, full, or holds a file too long or unreadable |

| Bound | |
|---|---|
| Size | at most `constants.drive.settings_max_bytes`, 16 KiB |
| Parts | no longer than a track read's, so a read a deck waits on waits one part at most |
| Syncs | three a save by the write rule: the part file, then the folder after each of the two renames |
| Thread | the keeper's; never a deck's and never the interface's |

| State of the store | Shown |
|---|---|
| `kept` | nothing |
| `owed` | nothing |
| `late`: owed past `save_most_ms` | the settings menu's header |
| `no_drive` | the settings menu's header: changes are not kept |
| `failed`, with why (`read_only`, `full`, `unreadable`, `too_long`) | the settings menu's header, until the cause is gone |
| wrong lines in the file read, beside any state above: how many, and the first by number and reason (`config_file.Why`) | the settings menu's header, until a save has made them comments or the drive leaves |

The store's state is published by the keeper and handed to the interface, so a failed save
is on the screen and not only in a log.

## The table's changes

| Change | Why |
|---|---|
| `Row.applies`: the device kinds a row means something to | one table for every program; a program reads, keeps and writes every row, and acts on those that apply to it |
| `Row.tab`: the menu tab a row is under, and the table's order its order | the menu is made from the table ([ui.md](ui.md#the-menu)) |
| `Values.changed(a, b)`: the rows that differ | a holder is sent the rows that moved and no others |
| the names `settings.conf` and `drive.conf` in `constants.drive`, the first in place of `settings_file`'s `deck.conf`; the waits in `constants.settings` | each number once |
| `drive.conf` read through `config_file.Lines` | its fields are typed text (a uid, a name), which a table of 32-bit values does not hold; the desktop's own file is read so today |

## The rows added

Device rows are one for the machine and travel with the DJ's drive like every other row: a
level a DJ chose is theirs on the next controller. Each is a level of the device's own
range, mapped by the device, so a row means the same on a controller with another panel.
The defaults are first values.

| Name | Kind | Default | Applies | Is |
|---|---|---|---|---|
| `display.brightness` | integer, 1 to 1,000 | to be set from the trial | a device with a panel | the main panel's backlight, a continuous setting: parts in a thousand of the device's own range, which the device maps onto its output by its own curve, so the file means the same on a device of another resolution. Changed on the settings screen by a slider: a drag, the wheel, `increase` and `decrease`. On the XDJ-XZ the backlight is the processor's own pulse-width output at 50 kHz, and the kernel's tree gives the driver 3,300 levels that rise with the light, its default 1,184; the lowest value that reads, the curve and the default are taken from the backlight trial on the unit, not chosen here |
| `jog.brightness` | integer, 1 to 5 | 3 | a device with jog displays | each jog display's backlight, by its controller's five levels; 3 is what is sent today |
| `lights.brightness` | choice: `dim`, `bright` | `bright` | a device with lights | the keys' and pads' lights, by each controller's own level field or flag. Two levels are what every controller has in common: based on the firmware's analysis a jog's key lights are full or half, and the decks' controller's level field has two levels that differ |
| `pointer.speed` | integer, 1 to 9 | 5 | a controller | fifths of a pixel a count of a pointing device's motion |
| `keyboard.onscreen` | choice: `auto`, `always`, `never` | `auto` | a device with a touch panel | when the on-screen keyboard comes up ([ui.md](ui.md#text-and-the-on-screen-keyboard)) |

What `dim` is on the XDJ-XZ, each from the firmware's analysis (ZLKTR-XZ's `links.md`):

| Lights | At `dim` |
|---|---|
| the sixteen key lights of the decks' controller (RELOOP to TEMPO RESET, a deck each) | that controller's level at its lower value: lit in about half its scans |
| the pads' and the pad mode keys' colour lights | each light's own dim flag, which dims its red and green; whether a pad's blue dims with it is not read |
| a jog's PLAY, CUE, LOOP IN and LOOP OUT | the jog's level for them at half |
| the mixer section's buttons | the mixer's level for them |
| USB 1 and USB 2 STOP, REC | full: the level does not reach them |
| twelve key lights on plain output pins (QUANTIZE, USB 1 and 2, MIDI, rekordbox, BROWSE, TAG LIST, INFO, MENU, the rotary selector's, LOAD 1 and 2) | full: each is on or off |

## How it is checked

| Check | Where |
|---|---|
| the primary's table above, each row a case, with two drives arriving in either order and leaving in either order | the keeper's tests, a host |
| a change is in force in the same step and written once after the wait; twenty changes are one write; a change made before a drive became primary is not written as one made after | the keeper's tests |
| a file too long or unreadable is never written | the keeper's tests |
| a wrong line costs itself alone and is named; a save keeps a person's lines and comments in place | the codec's vectors, landed ([config-file.md](config-file.md)) |
| a file with wrong lines applies its right ones and shows the count and the first; a file too long is never written | the keeper's tests |
| a pull at each step of a write leaves the old file or the new | the whole-file writer's tests, then the drive area on the emulator |
| a save beside two playing decks starves no block, and a jump to frames not yet read waits no longer than one part and one sync | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The dot folder's name is `constants.drive.directory`, `.zlktr`; the open question the specs cite for it has no text in [open.md](../open.md) | the owner confirms the name |
| The cost of a save beside two playing decks is not measured. One run on the unit (2026-12-24, kernel key 5673a1b1, the deck program idle, raw sequential reads of 64 MiB): two drives on the board's hub read at once each ran at 73% of one alone, since both share one high-speed link. No write was made. What a read waits behind a sync is not measured | a sitting: saves at the proposed waits while both decks play from the two drives |
| What orders a drive's transfers is the deck's transport's shuttle ([deck-transport.md](deck-transport.md#the-shuttle)). Its read order is decided and its write order proposed, as the table above has it: a settings save after what a playing deck is about to reach and a place just jumped to, before cue points' ranges, neighbours and fills, and next after an urgent read once it has waited 5,000 ms. None of the shuttle is built: until it is, a save waits while a load reads that drive, as today, and `save_most_ms` is when it stops waiting | the shuttle |
| Three syncs a save may be more than a filling track should wait behind | the measurement above; a lighter write rule would be [drive.md](drive.md)'s to change for every file |
| A slider (`display.brightness`) and a stepped row (`jog.brightness`, `pointer.speed`) are not in the menu's design, which has rows that cycle | the menu's design in the interface's step 3: a slider dragged by touch or pointer; a stepped row touched steps to its next value |
| `display.brightness` has no lowest value, curve or default yet: two levels were seen on the unit (2026-12-05, by eye, 89 and 248 of the 248 the tree then had), the light rising with the level, and nothing else | the backlight trial on the unit: the lowest value that reads, and levels between |
| The levels of `lights.brightness` and `jog.brightness` are fields the controllers' firmware reads, stated from its analysis (ZLKTR-XZ's `links.md`): a jog's key lights full or half, the decks' controller's level of two that differ, a jog display's backlight of five. None has been looked at on the unit, and the decks' controller's level is fixed in the kernel's driver, in no call | the confirmation ZLKTR-XZ's `links.md` lists ("What a look at the unit confirms"); the kernel project's field. An option is added to `lights.brightness` if it shows a third level every controller has |
| A playing deck's taking of an arriving row | [deck.md](deck.md) |
| An existing `deck.conf` at a drive's root is not read | no drive but the development drives holds one; they are moved by hand |
