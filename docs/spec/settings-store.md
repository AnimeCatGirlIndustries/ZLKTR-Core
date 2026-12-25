# Where settings live: the store on a drive

**Proposed; nothing here is in code.** One store for every setting, a file in the drive's
dot folder, read and written by every program through [the settings table](settings.md) and
[the file's form](config-file.md). It replaces `deck.conf` at the drive's root and the
unused split between a drive's file and a system's. What is built today, and where it
differs, is in [the audit](../ui-audit.md#settings); the order of work is in
[the plan](../ui-plan.md).

## The contract

| Rule | |
|---|---|
| One store | the settings in force are one `Settings.Values` with one writer, the program's UI owner ([ui.md](ui.md)). Every other holder reads it or is sent a row as a message |
| On a drive | `.zlktr/settings.conf` on the primary drive. No settings file at a drive's root and none on a controller's own storage |
| Applied at once | a change is in force when its input is taken, with no prompt, confirmation or save action |
| Saved without asking | a change is written to the primary drive after `constants.settings.save_after_ms` with no further change, and at once at an eject, a stop or a standby |
| The drive's word | a primary drive that arrives with a file replaces the settings in force, whatever was changed before it arrived |
| Never unasked | a drive is written only after a change made while it is primary. An arrival writes nothing |
| With no drive | the settings in force are kept in memory and changes apply; a start with no drive is the defaults |

## The files

All under `constants.drive.directory`. The layout as a whole is
[drive.md](drive.md)'s; these two are the files this contract adds or moves.

| Path | Is | Written by |
|---|---|---|
| `.zlktr/settings.conf` | every setting whose value differs from its default, a line each, in the table's order ([config-file.md](config-file.md)) | the program that holds the drive: a deck's disk thread, a desktop. Whole, by [drive.md](drive.md)'s part, staged, rename sequence |
| `.zlktr/drive.conf` | what a drive is: its uid, the layout's version, the name and build of the program that prepared it. Same line form, its own small set of names | the desktop that prepares the drive; a deck never |

`drive.conf` is the library plan's. This contract needs one thing of it: a layout version a
program compares before it writes.

| Layout version | A program |
|---|---|
| its own or older | reads and writes `settings.conf` |
| newer | reads `settings.conf`, applies the rows it knows, writes nothing to the drive, and says so on its screen |
| no `drive.conf` | treats the drive as its own layout, and makes `.zlktr/` when it first writes |

## The primary drive

A machine names its drive sockets in order. The XDJ-XZ's are USB 1, then USB 2.

| Sockets | Primary |
|---|---|
| USB 1 holds a present drive | USB 1 |
| only USB 2 does | USB 2 |
| neither | none |

A socket still being checked or mounted is waited for at a start before the primary is
chosen, for at most `constants.settings.settle_ms`, so that two drives in at a start give
the same primary every time. A desktop has no primary: it edits the file of the drive a
person chose.

| Event | The settings in force | The drive |
|---|---|---|
| a start, a primary with a file | the file's values over the defaults | untouched |
| a start, a primary with no file | the defaults | untouched |
| a primary arrives with a file | replaced by the file's values over the defaults | untouched |
| a primary arrives with no file | kept | untouched until the next change |
| a drive arrives in USB 1 while USB 2's is primary | as a primary's arrival: USB 1's is primary from then | USB 2's owed save is written first |
| the primary leaves, another drive present | as that drive's arrival as primary | |
| the primary leaves, none present | kept | nothing is saved until a primary arrives and a change is made |
| a change | the row's new value, at once | saved after the wait |
| a file refused (a wrong line, too long) | kept; the refusal's line and reason shown | never overwritten until a change is made after it was shown |

A row of a deck's scope reaches a deck as an event on its ring
([deck.md](deck.md)). How a deck that plays takes a row that arrives with a drive is that
contract's: this one delivers the row once, in order.

## Saving

| Step | Bound |
|---|---|
| the wait | `constants.settings.save_after_ms` (proposed 1,000) after the last change; each change restarts it |
| the most a save is put off | `constants.settings.save_most_ms` (proposed 5,000) after the first unsaved change, so a control turned for a minute is still saved |
| held back | while a track load reads that drive; while the drive is read-only, full or of a newer layout |
| at once | an eject asked of that drive, the program's stop, a standby |
| the write | whole, at most `constants.drive.settings_max_bytes`, by the disk thread; never on a deck's or the UI owner's thread |

| State of the store | Shown |
|---|---|
| `kept` | nothing |
| `owed` | nothing |
| `no_drive` | the settings menu's header: changes are not kept |
| `failed`, with why (`read_only`, `full`, `newer_layout`, `unreadable`, a refused file's line and reason) | the settings menu's header, until the cause is gone |

The store's state is published with the UI model, so a failed save is on the screen and
not only in a log.

## The table's changes

| Change | Why |
|---|---|
| `Row.applies`: the device kinds a row means something to | one table for every program; a program reads, keeps and writes every row, and acts on those that apply to it |
| `Row.tab`: the menu tab a row is under, and the table's order its order | the menu is made from the table ([ui.md](ui.md#the-menu)) |
| `Class` and `Source` removed | one store; no row is a system's and no program reads a system file |
| an unknown name is passed over and counted, the file still applied | a drive visits programs of other builds; one newer row must not cost a DJ every setting |
| the line reader apart from the table's binder | `drive.conf` and a desktop's own file take the same lines with typed fields of their own (a uid, a name), which a table of 32-bit values cannot hold |
| `Values.changed(a, b)`: the rows that differ | a holder is sent the rows that moved and no others |
| the names `settings.conf` and `drive.conf` in `constants.drive`; the waits in `constants.settings` | each number once |

An unknown name is lost when the file is next written, since the writer holds only the
table's rows. The layout version is what keeps an older program from writing a newer
drive.

## The rows added

Device rows are one for the machine and travel with the DJ's drive like every other row: a
level a DJ chose is theirs on the next controller. Each is a level of the device's own
range, mapped by the device, so a row means the same on a controller with another panel.

| Name | Kind | Default | Applies | Is |
|---|---|---|---|---|
| `display.brightness` | integer, 1 to 6 | 4 | a device with a panel | the main panel's backlight. On the XDJ-XZ the six levels are the backlight's 10, 20, 42, 89, 159, 248 of 248 |
| `jog.brightness` | integer, 1 to 5 | 3 | a device with jog displays | each jog display's backlight, by its controller's five levels |
| `lights.brightness` | choice: `dim`, `bright` | `bright` | a device with lights | the keys' and pads' lights, by each controller's own level field. Two levels are what every controller's field has in common: based on the firmware's analysis a jog's key lights are full or half |
| `pointer.speed` | integer, 1 to 9 | 5 | every device | how far the cursor moves for a pointing device's motion |
| `keyboard.onscreen` | choice: `auto`, `always`, `never` | `auto` | a device with a touch panel | when the on-screen keyboard is shown ([ui.md](ui.md#text-and-the-on-screen-keyboard)) |

## How it is checked

| Check | Where |
|---|---|
| the primary's table above, each row a case, with two drives arriving in either order | the keeper's tests, a host |
| a change is in force in the same step and written once after the wait; twenty changes are one write | the keeper's tests |
| a refused file is never overwritten before a later change | the keeper's tests |
| an unknown name is passed over; a newer layout is read and not written | the codec's vectors |
| a pull at each step of a write leaves the old file or the new | the whole-file writer's tests, then the drive area on the emulator |
| a write beside two playing decks starves no block | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The dot folder's name is `constants.drive.directory`, `.zlktr`; the open question the specs cite for it has no text in [open.md](../open.md) | the owner confirms the name |
| The cost of a save beside two playing decks is not measured: both drives share one high-speed link, and a read of 64 MiB from each at once ran at 73% of one alone | a sitting: saves at the proposed wait while both decks play from the two drives |
| The levels of `lights.brightness` and `jog.brightness` are fields the controllers' firmware reads; what each value looks like is not charted, and the decks' controller's level field is not yet in the kernel driver's call | a sitting: each field set alone and looked at; the kernel project's field. An option is added to `lights.brightness` if the sitting shows a third level every controller has |
| A playing deck's taking of an arriving row | [deck.md](deck.md) |
| A DJ's comments in a file are not kept when it is written back | the owner |
| An existing `deck.conf` at a drive's root is not read | no drive but the development drives holds one; they are moved by hand |
