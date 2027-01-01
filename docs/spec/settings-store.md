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
| [drive.md](drive.md) | `deck.conf`, at the drive's root; its gap that the file lies outside `.zlktr/` |
| [config-file.md](config-file.md) | "A wrong line refuses the whole file" for an unknown name and a choice's unknown word (kept for every other wrong line); "Who may set what" and the `system_setting` refusal; the gap on comments |
| [settings.md](settings.md) | the class of a row; "A deck writes `deck.conf` a few seconds after a change" |
| [config-file.md](config-file.md), its gap on `venue_locked` | a setting a venue has pinned ([lock.md](lock.md), deferred) was to be refused as a system row is. With the class gone it needs a refusal of its own when that work is taken up, and "the drive's word" above then excepts a pinned row |

## The files

All under `constants.drive.directory`. The layout as a whole is [drive.md](drive.md)'s and
the library's plan's; these two are the files this contract adds or moves.

| Path | Is | Written by |
|---|---|---|
| `.zlktr/settings.conf` | every setting whose value differs from its default, a line each, in the table's order ([config-file.md](config-file.md)), then every line the last reader did not take as a row | the program that holds the drive: a controller's disk thread, a desktop. Whole, by [drive.md](drive.md)'s part, staged, rename sequence |
| `.zlktr/drive.conf` | what a drive is: its uid, the layout's version, the name and build of the program that prepared it. Same line form, its own small set of names | the desktop that prepares the drive; a controller never |

`drive.conf` is the library's plan's. Its layout version moves when the folder's files
change, never when a settings row is added.

| Layout version | A program |
|---|---|
| its own or older | reads and writes `settings.conf` |
| newer | reads `settings.conf`, applies the rows it knows, writes nothing to the drive, and says so on its screen |
| no `drive.conf` | treats the drive as its own layout |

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
| a file refused (a number out of its range, a line that is no line, too long) | kept; the refusal's line and reason in the store's state | never written while that file stands: the store is `failed` until the drive leaves or the file is put right. A DJ's mistyped file is not replaced |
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
| never | while the drive is read-only, full, of a newer layout, or holds a refused or unreadable file |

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
| `failed`, with why (`read_only`, `full`, `newer_layout`, `unreadable`, a refused file's line and reason) | the settings menu's header, until the cause is gone |

The store's state is published by the keeper and handed to the interface, so a failed save
is on the screen and not only in a log.

## The table's changes

| Change | Why |
|---|---|
| `Row.applies`: the device kinds a row means something to | one table for every program; a program reads, keeps and writes every row, and acts on those that apply to it |
| `Row.tab`: the menu tab a row is under, and the table's order its order | the menu is made from the table ([ui.md](ui.md#the-menu)) |
| `Class` and `Source` removed | one store; no row is a system's and no program reads a system file |
| an unknown name is passed over and counted, the file still applied | a drive visits programs of other builds; one newer row must not cost a DJ every setting |
| a choice's word the table does not have is passed over and counted as an unknown name is: the setting keeps its base value and the file is still applied; the line is kept until that setting is next written | options are added and taken away between builds: `tempo.range = 8` is in files written before its ranges were 6, 10, 16 and 50, and would refuse every setting beside it |
| a line the reader did not take as a row (an unknown name, a comment, a blank) is kept as its bytes and written back, in the order read, after the table's rows | an older program's save loses nothing a newer one wrote, and a DJ's comments are kept, though after the first save they follow the rows and no longer sit beside the line they were written for. Bounded by `constants.drive.settings_max_bytes`, which the read already holds; a file whose kept lines and rows together would pass it is written without its oldest kept lines, and that is counted |
| the line reader apart from the table's binder | `drive.conf` and a desktop's own file take the same lines with typed fields of their own (a uid, a name), which a table of 32-bit values cannot hold |
| `Values.changed(a, b)`: the rows that differ | a holder is sent the rows that moved and no others |
| the names `settings.conf` and `drive.conf` in `constants.drive`; the waits in `constants.settings` | each number once |

## The rows added

Device rows are one for the machine and travel with the DJ's drive like every other row: a
level a DJ chose is theirs on the next controller. Each is a level of the device's own
range, mapped by the device, so a row means the same on a controller with another panel.
The defaults are first values.

| Name | Kind | Default | Applies | Is |
|---|---|---|---|---|
| `display.brightness` | integer, 1 to 1,000 | to be set from the trial | a device with a panel | the main panel's backlight, a continuous setting: parts in a thousand of the device's own range, which the device maps onto its output by its own curve, so the file means the same on a device of another resolution. Changed on the settings screen by a slider: a drag, the wheel, `increase` and `decrease`. On the XDJ-XZ the backlight is the processor's own pulse-width output, about 1,318 counts a period at its 50 kHz, of which the device tree gives the driver 249 today; the range, the lowest value that reads, the curve and the default are taken from the backlight trial on the unit, not chosen here |
| `jog.brightness` | integer, 1 to 5 | 3 | a device with jog displays | each jog display's backlight, by its controller's five levels; 3 is what is sent today |
| `lights.brightness` | choice: `dim`, `bright` | `bright` | a device with lights | the keys' and pads' lights, by each controller's own level field. Two levels are what every controller's field has in common: based on the firmware's analysis a jog's key lights are full or half |
| `pointer.speed` | integer, 1 to 9 | 5 | a controller | fifths of a pixel a count of a pointing device's motion |
| `keyboard.onscreen` | choice: `auto`, `always`, `never` | `auto` | a device with a touch panel | when the on-screen keyboard comes up ([ui.md](ui.md#text-and-the-on-screen-keyboard)) |

`lights.brightness` does not reach every light. On the XDJ-XZ twelve key lights (QUANTIZE,
USB 1 and 2, LOAD 1 and 2, BROWSE, TAG LIST, INFO, MENU and three more) are wired to plain
output pins: each is on or off, and stays full at `dim`.

## How it is checked

| Check | Where |
|---|---|
| the primary's table above, each row a case, with two drives arriving in either order and leaving in either order | the keeper's tests, a host |
| a change is in force in the same step and written once after the wait; twenty changes are one write; a change made before a drive became primary is not written as one made after | the keeper's tests |
| a refused or unreadable file is never written | the keeper's tests |
| an unknown name, and a choice's unknown word, are passed over and written back with every comment; a newer layout is read and not written | the codec's vectors |
| a pull at each step of a write leaves the old file or the new | the whole-file writer's tests, then the drive area on the emulator |
| a save beside two playing decks starves no block, and a jump to frames not yet read waits no longer than one part and one sync | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The dot folder's name is `constants.drive.directory`, `.zlktr`; the open question the specs cite for it has no text in [open.md](../open.md) | the owner confirms the name |
| The cost of a save beside two playing decks is not measured. One run on the unit (2026-12-24, kernel key 5673a1b1, the deck program idle, raw sequential reads of 64 MiB): two drives on the board's hub read at once each ran at 73% of one alone, since both share one high-speed link. No write was made. What a read waits behind a sync is not measured | a sitting: saves at the proposed waits while both decks play from the two drives |
| What orders a drive's transfers is the deck's transport proposal, unlanded. Until it is built a save waits while a load reads that drive, as today, and `save_most_ms` is when it stops waiting | that proposal |
| Three syncs a save may be more than a filling track should wait behind | the measurement above; a lighter write rule would be [drive.md](drive.md)'s to change for every file |
| A slider (`display.brightness`) and a stepped row (`jog.brightness`, `pointer.speed`) are not in the menu's design, which has rows that cycle | the menu's design in the interface's step 3: a slider dragged by touch or pointer; a stepped row touched steps to its next value |
| `display.brightness` has no lowest value, curve or default yet: 89 and 248 of the tree's 248 were seen on the unit (2026-12-05, by eye) and nothing else | the backlight trial on the unit: the widest resolution the part accepts and the lowest value that reads |
| The levels of `lights.brightness` and `jog.brightness` are fields the controllers' firmware reads; what each value looks like is not charted, and the decks' controller's level field is not yet in the kernel driver's call | a sitting: each field set alone and looked at; the kernel project's field. An option is added to `lights.brightness` if the sitting shows a third level every controller has |
| A playing deck's taking of an arriving row | [deck.md](deck.md) |
| An existing `deck.conf` at a drive's root is not read | no drive but the development drives holds one; they are moved by hand |
