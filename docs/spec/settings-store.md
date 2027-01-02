# Where settings are kept

Status: Proposed.
Source: none yet.

One store for the settings that a person chooses: a file in the chosen drive's own folder, and one small
file on the player for [its own](#the-players-own-settings). Both are read and written through
[the settings' table](settings.md) and [the file's form](config-file.md). What is built today is in
[the definition](../../../docs/specs/drive/settings.md#keeping-a-players). Each of its rules says
whether it is decided or proposed. What is proposed there, and what [Open](#open) names, is written here as it
is recommended.

## Implements

| Definition | Here |
|---|---|
| spec:drive/settings#in-the-folder "none is in the root" | [the files](#the-files) |
| spec:drive/settings#chosen-drives "the settings are the chosen drive's" | [the chosen drive](#the-chosen-drive) |
| spec:drive/settings#chosen-replaces "a change is never carried from one drive to another" | [what each event does](#what-each-event-does) |
| spec:drive/settings#start-waits "2 s at the most" | `settle_ms`, in [the chosen drive](#the-chosen-drive) |
| spec:drive/settings#mixer-left "leaves the mixer's settings as they are", spec:drive/settings#mixer-by-hand "in force at once", spec:drive/settings#mixer-lock "there can be a lock on the mixer", spec:drive/settings#mixer-saved "whose others stay as its DJ set them" and spec:drive/settings#mixer-not-later "does not come by itself when the music stops" | [the mixer's rows](#the-mixers-rows) |
| spec:drive/settings#waits "wait until that deck does not play" | [the chosen drive](#the-chosen-drive), with what [playing](#when-a-deck-plays) is |
| spec:drive/settings#never-over "is never written over" | [what each event does](#what-each-event-does) |
| spec:drive/settings#says-unsaved "when changes are not saved, and why" | [what the store says](#what-the-store-says) |
| spec:drive/settings#saves-sooner "5 s after the first at the most" | [saving](#saving) |
| spec:drive/layout#own-folder "everything ZLKTR keeps on a drive" | the folder made at a first save |

## Interfaces

| Part | Is |
|---|---|
| The values in force | one `Settings.Values`, with one writer, the program's interface ([ui.md](ui.md)). Every other holder reads them, or is sent a row as a message |
| The chosen drive's values | another, which a save writes. They differ from those in force where a row waits or was left out |
| The keeper | on the thread that does a drive's I/O. It reads the published model's settings, times a save and makes it |
| `Row.owner` | `drive`, the default; `player`; or `both`, for the mixer's seven. `Settings` is taken for a drive or for the player, and its `Values` and file have the rows that are its own or both's. The player's is given the count of drive sockets, as the decks' count is given |
| `Row.applies` | the kinds of machine that a row means something to. A program reads, keeps and writes every row, and acts on those that apply to it |
| `Row.tab` | the menu's tab that a row is under, in the table's order. None for a setting that is turned where it is seen |
| `Values.changed(a, b)` | the rows that differ, so that a holder is sent those alone |
| `constants.drive` | `.zlktr`, `settings.conf` and `drive.conf` |
| `constants.settings` | `system.conf`, and the waits `save_after_ms`, `save_most_ms`, `settle_ms` and `stop_within_ms` |
| `files.whole` | is given the folder that a file is in, and syncs that in place of the root |

### The rows added

Each is one for the machine and goes with the DJ's drive. A level is a level of the machine's own range,
which the machine maps, so that a row means the same on a player with another panel. The defaults are first
values.

| Name | Kind | Default | Applies to | Is |
|---|---|---|---|---|
| `display.brightness` | integer, 1 to 1,000 | from a trial on the unit | a machine with a panel | the panel's light, in parts of a thousand of the machine's own range, mapped by its own curve |
| `jog.brightness` | integer, 1 to 5 | 3 | one with jogs' displays | each jog's display's light, in the five levels that its microcontroller has |
| `lights.brightness` | choice: `dim`, `bright` | `bright` | one with lights | the keys' and the pads' lights. Two levels are what every microcontroller has in common |
| `display.scale` | choice of six, in the order of [the lanes' zoom](ui-rest.md#the-lanes-zoom) | 10 ms a pixel | one that draws lanes | how much of a track a lane shows, for every deck. It is turned where the lanes are, and has no row in the menu |
| `display.waveform` | choice: `waveform`, `spectrogram` | `waveform` | the same | what a lane shows of its track, for every deck ([ui-rest.md](ui-rest.md#what-a-lane-shows)) |
| `pointer.speed` | integer, 1 to 9 | 5 | a player | how far a pointing device rolls to move the selection a place, 9 the least. 5 is `constants.ui.motion_step` counts, and the others' are not set |
| `keyboard.onscreen` | choice: `auto`, `always`, `never` | `auto` | one with a touch panel | when the keyboard on the screen comes up ([ui-rest.md](ui-rest.md#text-and-the-on-screen-keyboard)) |

What a level is on the XDJ-XZ, light by light, is that player's own.

## Behaviour

### The files

| Path | Is | Written by |
|---|---|---|
| `.zlktr/settings.conf`, on the chosen drive | the settings a DJ chose | the program that has the drive, [whole](files.md) |
| `.zlktr/drive.conf` | what a drive is: its identity, its layout's version, and what prepared it. In the same lines, with a small set of names of its own, read by `config_file.Lines` | what prepares a drive as a library ([library.md](library.md)), and never a settings' save |
| `system.conf`, on the player's own storage | the player's own settings. Its folder is the player's to choose | the player |

- A player makes `.zlktr/` at its first save to a drive that has none: the folder, a sync of the root, and
  then the file. It makes nothing else there.
- A folder with no `drive.conf` is settings alone, and no library.
- A drive that is read-only or full gets no folder.

### The player's own settings

A few settings say what the player does before any profile is chosen, or whichever is. No drive can carry
them.

| Row | Kind | Default | Is |
|---|---|---|---|
| `start.socket` | integer, 1 to the player's count of sockets | 1 | the socket looked at first when the machine starts ([profiles.md](profiles.md#which-is-chosen)). On the menu's SYSTEM tab, and on no player with one socket |
| `mixer.lock` | boolean | off | while it is on, a change of profile leaves [the mixer's rows](#the-mixers-rows) as they are. First on the menu's MIXER tab |

- `system.conf` has these and the mixer's seven. The seven are always read there, and used only while the
  lock is on. A drive's file has every row but these two. A line in the wrong file is `unknown_setting`.
- It is read once, at the program's start, before a drive is looked at. With no file, one that cannot be
  read or is too long, or no storage, the defaults are in force. All but the first is a line in the log.
- It is written only when a person changes a value, at once and whole: a second file in the same folder,
  synced, renamed over the first, and the folder synced. So a power cut leaves the old file or the new one.
  The second file is never read.
- A desktop has no such file, and its table none of these rows.
- A worker writes it, and nothing that serves the screen or a deck waits for it. A change while a write is
  under way is one more write after it, of the last value. A stop and a standby wait for it, for at most
  `stop_within_ms`.
- A write that failed is tried again at the next change and at the stop. Until one succeeds the menu shows
  the value, and that it is not kept.
- `start.socket` is in force at the next start, and `mixer.lock` at once.

### The chosen drive

The settings are those of the chosen [profile](profiles.md#which-is-chosen)'s drive. A drive is present when
it is mounted and its root can be read. One that was refused, could not be mounted, is stuck, or was ejected
and is still in, is not. One that is read-only is present: its file is read, and nothing is saved to it.

**At a start** the sockets are looked at in order from `start.socket`. The first with a present drive is
chosen as soon as every socket before it is known to have none. One that is still being looked at is waited
for, all of them together for at most `settle_ms` (2,000, to be set from the longest mount measured). Then the first present drive in that order is
chosen. A profile that a person chooses meanwhile stands. A desktop chooses none: it edits the file of the
drive that a person opened.

**Each choice moves the keeper's generation.** The model's settings carry the generation that they were read
under, and the keeper writes only those of the present one. So a change made before a drive was chosen is
never taken for one made after it.

**The program started again alone is no start.** A file that ends with the power has the chosen profile, the
chosen drive's values and which of them are not saved, the values in force but for the mixer's, the socket
that the chosen drive was last in, and the identity of the drive in every other. The keeper writes it whole
whenever one of them changes, and the next program reads it before it looks at a drive. So a program that
ends in the middle of a set comes back with the same profile, and keeps a change that is not yet saved, a row
that waits, and a drive that was pulled. A copy of the chosen drive in another socket is not taken for its
return. With that file gone it is a start.

The mixer's rows in force are not in it, since the mixer may keep what it was last given. Where the machine
can say what that was, as the XDJ-XZ's driver can from the last frame it holds, those are in force, and none
of the chosen drive's comes over them. Where it cannot:

| `mixer.lock` | The mixer's rows in force |
|---|---|
| on | those in `system.conf` |
| off | the defaults until the chosen drive is read, and then its own |

The master attenuator alone then stays as it stands and is shown as left, until the chosen drive is read with
the lock off, or a hand changes it. The same holds for a frame that leaves it as it stands. While it is shown
as left, a write of `system.conf` leaves its line there as it was. Where the seven in `system.conf` differ
from what the mixer was last given, the mixer's stay in force, and the next write has those.

**What of another drive's comes in force, and when:**

| Row | In force |
|---|---|
| `mixer.*`, the seven together | at once, where no deck [plays](#when-a-deck-plays) and the lock is off. Else none does, and none waits |
| `tempo.range`, `vinyl.*`, and [auto play](lists.md#how-a-list-plays) once it is a setting | deck by deck, when that deck does not play: over a load too, before the new track plays. TEMPO RANGE pressed meanwhile wins, and a press on the waiting row in the menu puts it in force. Until then a save writes the value that waits |
| every other | at once |

A row changed by hand goes to both sets of values at once, but for a mixer's row while the mixer is locked,
which goes to those in force alone. Another drive chosen meanwhile replaces the chosen drive's set. Where the
chosen drive is pulled or ejected meanwhile, its rows that wait still come in force. The menu shows the
chosen drive's values, but of the mixer's rows those in force, which are what is heard.

### When a deck plays

A deck plays while its stream runs and it is set to play or its step is not 0.

| A deck | Plays |
|---|---|
| paused, nothing turning it | no |
| paused, its record turned by a hand or a search running | yes: it is heard |
| starting | yes, from the press |
| running down after a stop | yes, until its step is 0 |
| whose channel's fader is down | yes: the mixer's faders are not asked |

With no deck playing and a microphone, a line input or a computer in the mixer, none does. A profile's
levels then step, and are heard.

### The mixer's rows

Whether a deck plays and whether the mixer is locked are asked in the step that would put the seven in force,
which is when the chosen drive's file has been read, and not when a person pressed. So a deck started between
the two keeps its mixer, and with one that has stopped by then the profile's come in force.

| What happens | The lock off | The lock on |
|---|---|---|
| a person chooses a profile, no deck playing | its seven come in force | none does |
| a person chooses a profile, a deck playing | none does | none does |
| a person chooses a profile whose file is too long or cannot be read | none does | none does |
| a drive put in is taken, because none was chosen | as a person's choice | none does |
| the chosen drive is back after a pull or an eject | none does: nobody asked for a change | none does |
| the machine starts | the chosen drive's seven, or the defaults | the seven in `system.conf` |
| the program starts again alone | as they were | as they were |
| a row is changed by hand | in force, and the chosen drive's | in force, and written to `system.conf`. The drive's file keeps what its DJ set |
| the lock is put on, a deck playing or not | | the seven in force are written to `system.conf` with it, and what is heard does not change. While the attenuator is shown as left there is no value to keep, and the press is refused for that reason |
| the lock is let go | the mixer stays as it is until a profile is chosen with no deck playing. A row changed by hand is the chosen drive's again. The seven stay in `system.conf`, not used | |

- Rows that were left out do not wait. They come in force at the next choice of a profile with no deck
  playing and the lock off. Choosing the profile that is chosen already is such a choice.
- A save writes the chosen drive's set. So where the seven were left out and the mixer is not locked, a row
  changed by hand goes to the drive's file, and the other six stay there as its DJ set them.
- What is shown is what the mixer has now. The model says of each of the seven whether it differs from the
  chosen drive's, and that the mixer is locked.

A level that changes steps, and may be heard as a click. Nothing ramps it.

| Row | Changes a level |
|---|---|
| `mixer.master_attenuator` | always, by 6 or 12 dB, for everything on the master |
| `mixer.booth_attenuator` | always, by 6 or 12 dB, at the booth |
| `mixer.channel_fader_curve`, `mixer.crossfader_curve` | while a fader stands between its ends, and for the second while a channel is assigned to it |
| `mixer.eq_curve` | while a tone control is off its centre |
| `mixer.master_eq` | at the booth, while a master's tone control is off its centre |
| `mixer.peak_limiter` | while the master is loud enough for it to act |

### What each event does

| Event | The chosen drive's values | The drive |
|---|---|---|
| it is chosen, at a start or later, with a file | the file's over the defaults | untouched |
| it is chosen, with no file | the defaults | untouched until the next change, which writes every setting that differs from its default |
| another is chosen | as above | the old one's owed save is begun at once, and the new one's file is read when that has ended or failed |
| it leaves, another in or none | kept | nothing is saved until it is back or another is chosen |
| it is back | the file's over the defaults, and over those each row that was changed by hand since the last save, but for a mixer's row changed while the mixer was locked | such a row is a change like any other, and is saved |
| a change, but of a mixer's row while the mixer is locked | the new value, in the same step | saved ([below](#saving)) |
| its file has wrong lines | every right line's value over the defaults | untouched until the next change. The save keeps each wrong line as a comment where it stood |
| its file is too long | kept | never written while that file stands |
| its file cannot be read | kept | never written |

A deck's row reaches its deck as an event on its ring ([deck.md](deck.md)), sent when it comes in force, once
and in order.

### Saving

No message carries a change to the keeper, so none can be lost or come out of order. It is woken when the
model's count of changed settings moves ([ui-rest.md](ui-rest.md#effects)), and at its own deadlines.

| A save is begun | In its place among the drive's transfers |
|---|---|
| at once, at a stop, a standby or an eject of that drive, which wait for it for at most `stop_within_ms` (3,000) | next after a read that a playing deck waits on |
| `save_most_ms` (5,000) after the first change not saved | the same |
| `save_after_ms` (1,000) after the last change | after the frames that a playing deck is about to reach, and before a preload or a fill |
| never, while the drive is read-only, full, or has a file too long or unreadable; nor after a sync that failed, until the drive is mounted anew | |

### What the store says

The keeper publishes the store's state, and the menu's header shows one thing of it, the first here that
holds.

| State | Until |
|---|---|
| `failed`, with why: `read_only`, `full`, `unreadable`, `too_long`, `sync_failed` | the cause is gone |
| `late`: owed for longer than `save_most_ms` | the save |
| `no_drive`: changes are not kept | a drive is chosen |
| the file's wrong lines: how many, and the first by its number and why | a save has made them comments, or the drive leaves |
| `system.conf` not written | a write succeeds |
| `kept`, `owed` | nothing is shown |

## Limits and budgets

| Bound | |
|---|---|
| A file | at most `constants.drive.settings_max_bytes`, 16 KiB |
| A part of a write | no longer than a track's read, so that a read which a deck waits on waits for one part at most |
| Syncs a save | nine: the copy and the file once each, and the folder seven times |

## How it is checked

Nothing is built. What is to hold it:

| Check | Where |
|---|---|
| every row of the tables above as a case, with two drives that arrive and leave in either order; the rows that wait, through a handover in which one deck or the other always plays; a deck started and one stopped between the choice and the read; the program started again alone, with what the mixer was given and without it, locked and not | the keeper's tests, on a host |
| a change in force in the same step and written once after the wait; twenty changes one write | the same |
| a start with a drive in each socket, in one and in none, at each value of `start.socket`, each mounted before the other and after the wait | the same |
| `system.conf` missing, unreadable, too long, with a wrong line, and on storage that is not there; a power cut at each step of a write; a change and a stop during one; a write that fails | the player's tests, with a folder of files |
| a pull at each step of a save leaves the old file or the new one | the tests of the whole file's writer, then the drive's area on the emulator |
| a save beside two playing decks starves no block | the unit, by the decks' counters |

## Open

| Open | Settled by |
|---|---|
| With no drive in, settings are in force in memory and lost at a restart. The other way is a copy on the player's own storage, which every change would write | the owner |
| The chosen drive's settings replace those there were, whatever was changed before. The other way is that the settings in force win, and are written to it | the owner |
| The chosen drive pulled, the settings in force stay, with another drive in or none. The other way is that the other drive's file applies | the owner |
| The waits, 1 s after the last change and 5 s after the first. No person is ever asked whether to save. Writing at each change would be twenty saves for one turn of a control | the owner |
| Brightness and the pointer's speed go with the DJ's drive, and are not kept for one player | the owner |
| Decided: the display, the jogs' displays and the lights each have a brightness, set in the menu. Open are the display's lowest value that reads, its curve and its default | a trial on the unit, and the owner |
| A player makes `.zlktr/` on a drive that nobody prepared, at the first change made while it is chosen. The other way is that a player saves only to a drive that a desktop prepared | the owner |
| A file too long is never written over, and nothing is saved to that drive until it is put right. The other way is that it is replaced at the next change | the owner |
| The mixer's seven kept on the player while the mixer is locked, and that a profile's come in force while a microphone is open | the owner |
| What a save costs beside two playing decks. Two drives read at once on the XDJ-XZ each ran at 73% of one alone, as both share one link, and no write was made. What a read waits for behind a sync is not measured, and nine may be too many | the unit: saves at these waits while both decks play from the two drives |
| A save's place among a drive's transfers is the shuttle's ([shuttle.md](shuttle.md)), which is not built. Until it is, a save waits while a load reads that drive | the shuttle |
| How loud the click of a mixer's row is. Should the master attenuator's be too loud, the decks' own sound can be drawn down and up round the step, by some 40 to 50 ms, worked out and not measured. A microphone hears it in any case | a recording of the output over a change of each row, with a steady tone |
| The levels of `lights.brightness` and `jog.brightness` are known from the microcontrollers' analysis, and have not been looked at on the unit. The erp microcontroller's is fixed in the driver | a look at the unit, and the driver. An option is added if every microcontroller shows a third level |
| How a slider, a stepped row, and a row that waits look in the menu | the design's [menu](../../../docs/design/screens/menu.md) |
| Decided: `deck.conf` in a drive's root is not read. The development drives have one, and are moved by hand | the change that builds this |
