# Plan

What comes next, in what order, and what is not decided that more than one page waits for. What is open in one part alone is in that part's
[page](README.md), under Open, and is not repeated here. How a change is made is in [development.md](development.md).

## The parts

| Part | Is there | Next |
|---|---|---|
| A deck | [the model](spec/deck.md): hot cues, loops, quantize, beat jumps, slip | The deck's turn, its report, its controls and the master tempo come here from the deck program, by its [foundation plan](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ/blob/main/docs/components/deck/foundation-plan.md); [key lock](spec/deck-rest.md#key-lock). How it feels to a hand is tried apart from the model's tests |
| What a load costs | changing its rate is most of it: 18 s and 32 s for four minutes at 48,000 and 96,000 Hz ([the readings](spec/shuttle.md#limits-and-budgets)). A file in the [converted form](spec/audio-form.md) has none | A converter for a fixed ratio; a path for the record's own speed on whole frames; the waveform that comes with a converted file taken, or made once from the samples in hand and kept |
| Several tracks | the model has one | [In this order](#the-tracks-in-memory) |
| What threads share | [published values and rings](spec/realtime.md) | A reader that interrupts the writer on one core, tried at real-time priority on the player. Tests on a computer say nothing of how threads are scheduled there |
| The library's database | nothing. The proposal is [schema.md](spec/schema.md) and [tables.md](spec/tables.md) | What [tracks](spec/tracks.md) and [the scan](spec/scan.md) ask of the tables, agreed, and the schema written again |
| The track store | [its form, its first columns](spec/store.md), its writer and its reader, used by no program | The database that names it, and its other columns with the tables. What opening it and reading a page cost on the player |
| A file's facts | [`import.read`](spec/import.md), the sort keys and Serato's markers, which Desktop's scan uses | [The scan](spec/scan.md)'s rule, pure: what is unchanged, what moved, what is let go |
| A track's identity | [audio keys](spec/audio-key.md), called by no program | [The track cache](spec/track-cache.md), which is built on them. The number of their rule is stored with the first key |
| Between machines | [pairing, sealed links, the client and the server](spec/ninep.md) | The keys handed out with a session, which the deck program does not wipe yet ([opening.md](spec/opening.md)). A call given up, a loss and a reconnection, tried between the two programs, and their timing apart on the player |
| Files, tracks, songs and lists | [a reference to a track](spec/track-reference.md), as a value | [The rest](spec/tracks.md), with the database's tables |
| Lists and profiles | [a list as a value](spec/list.md), [its edits](spec/list-edit.md) and two machines' changes [put together](spec/list-tie.md), used by no program | [The first step](#profiles) |
| The interface and settings | [the scene](spec/scene.md), [the draw list](spec/draw.md), [the settings' table](spec/settings.md) and [its file](spec/config-file.md), and [the model](spec/ui.md) of the menu, the browser, the decks' panels, the pairing box, a question, a tool's progress, the selection and a keyboard's keys | [Its steps](#the-interface) |
| Plays | [when a load counts, its report, and the holder's log](spec/plays.md). A play of a desktop's file is reported, and kept there | A play from a drive is kept nowhere: [the drive's log](spec/drive.md#the-drives-log-proposed) waits for the owner's approval |
| In a web page | Core compiles for it | [The library in a page](spec/web-module.md), in [its own steps](#the-library-in-a-web-page) |

## Not decided

Each row holds up more than one page.

| Open | Decides it | What waits |
|---|---|---|
| The kinds of deck: which of them every machine has, and whether the count of stems, 8, is a fact of the format or of one player's lanes | the owner, as a stored number is fixed only with that approval | the stored kinds of a track ([tables.md](spec/tables.md)) and what a machine says of a deck ([device-state.md](spec/device-state.md)) |
| A musical key's values and their order | the same | [units.md](spec/units.md), and key numbers that another program can read |
| Tags, which side's change stands, and a session with no date | the library's definitions | the last form of the tables, and [two libraries kept alike](spec/library.md#7-two-libraries-kept-alike) |
| The widths that nobody has settled: the gain's unit, a colour's width in a table, a deck's tempo in its state | the tables | the same |
| Whether the player's kernel lists and opens an exFAT name as the drive has it. What a Mac does is [known](spec/store.md#a-path) | a disk image with such names, mounted by that kernel in the emulator | paths in [the store](spec/store.md) and [the library](spec/library.md) |
| A reader that interrupts a publication, under load | a check of the threads on the player | [realtime.md](spec/realtime.md) |
| Discovery in both programs: a late machine, one that takes another's place, one that is forgotten | [its checks](#discovery) | [discovery-rest.md](spec/discovery-rest.md) |
| Whether a deck can hold another machine's database in memory | its size: 56.8 MiB for 43,669 tracks as [proposed](spec/tables.md#to-settle-before-the-tables-are-fixed), over 4 s to copy at the wired port's 12.5 MB/s, worked out, and begun again at each commit. A [store](spec/store.md) read by ranges needs no copy | browsing a desktop's library |
| Where the track list, the packs and SQLite part | [the tables](spec/tables.md#to-settle-before-the-tables-are-fixed), agreed after [tracks](spec/tracks.md) and [the scan](spec/scan.md) | the database |
| [Profiles](spec/profiles.md) and [a drive's access key](spec/device-keys.md#a-drives-access-key): agreed by the desktop, the deck and the interface. How long an Enable lasts, and that the typed code goes, are working choices | a review of the handshake by itself, and the owner for the two choices | [the steps](#profiles) |
| Which bytes of an MP3 and a FLAC make their [audio key](spec/audio-key.md): built, with vectors. Whether a Lyrics3 tag behind an MP3, which counts as audio, is left off as the other three are | they are fixed when the first library stores a key | the same |
| Motion in reverse, and where a loop starts | [the deck](spec/deck.md), tried by hand on the player | |
| The [resampler's](spec/sinc.md) shape: what it is built on, and never settled | listening to it beside another | `constants.sinc` |
| The first values of `constants.ui`: how far a pointing device rolls for one place, the least time between two motions, how long a question is in sight before its act takes a press and how long it says why it ended, and how long BACK is kept up for the first page | the owner's hand on the player; for the time between motions, its counters with the ball rolling | those numbers |

## The tracks in memory

What changes for [the track cache](spec/track-cache.md):

| Where | What |
|---|---|
| Core, new, no I/O | `Media`, the drive's identity and `Coverage` ([library.md](spec/library.md)). `src/residents.zig`: who holds what, the needs, the release rules, and the two answers: which page next, and which to give up. Desktop's player will use the same, with its own memory size |
| Core | the `stat` operation's type; the converted file's mark with its source's audio key |
| The player, disk thread | files, decoding, the pages' memory, publishing. `Loader.zig` loses its lanes, shares and the separate way for long tracks |
| The player, arena | pages by entry, not by lane. The reader's check is unchanged |
| The player, deck, draw and controls threads | match by the deck's load number; the screen shows what is missing |
| Desktop | writes the new mark when it converts. The tracks it converts for a deck are held by a cache of its own, which stays |

In this order:

1. Core: `Media` with an MP3's audio, the drive's identity, `Coverage`.
2. Core: the cache's rule and its tests.
3. The player's arena, loader and load number together, and the old way removed in the same change.
   Desktop's new mark with it.
4. [R1 to R4](spec/track-needs.md#when-a-track-is-released) are in the rule and its tests from step 2. Until TRACK SEARCH walks a list ([library.md](spec/library.md#4-the-list-a-track-came-from-outline)) the only list is the folder a track was loaded from: R2 to R4 work by it, and there
   are no neighbours.
5. The track's own state kept apart from a block's motion, and a deck's changes kept with their track: the event `switched` of [deck-rest.md](spec/deck-rest.md#interfaces), in the deck's model.
6. [Another track](spec/deck-rest.md#another-track), and then the prepare playlists.

## Profiles

What is built is [a list as a value](spec/list.md), [its edits](spec/list-edit.md), [two machines' changes put together](spec/list-tie.md), [its file](spec/list-file.md) and [a deck's place in it](spec/list-place.md). [Profiles](spec/profiles.md) come in this order:

| | | Needs |
|---|---|---|
| 1 | A drive alone: its prepare playlist and its place, on the player | |
| 2 | The tie: the key, Enable, the desktop's profiles, the synchronising. With it, what a list's holder changes in an entry by itself: its source, its track's uid, its copy | 1, and the drive's page on the player |
| 3 | The player serving its drives, and edits asked of it | 1, 2, and several libraries under `lib/` |
| 4 | The other playlists, a drive's database by `query`, and a load by the same audio. A playlist's name, making and deleting one, and the selected one come with it | the library's tables, and an audio key on both sides |
| 5 | A drive in a Mac, opened by a player | 3's `lib/` |

## A drive's access key

Who changes what for [it](spec/device-keys.md):

| Where | What |
|---|---|
| Core | the file's name and size in `constants.drive`, its reader and writer; `files.whole` in a directory; C in the challenge; kinds 8 to 11 and the resume's name, with a response's length known by its kind; the digits; an opening that waits for a person; the refusal `not_enabled`, which is no word of [refusal.md](spec/refusal.md) yet; grants in place of `Pairs`, and the resume that names one; `end` in `ctl`; when each side seals; `Peer.proved` with the public key, library, profile and grant; `tie` and the tree as such a session sees it. Then the code's removal |
| Desktop | the requests, Enable, Not now, Block and the limits; the stored list; invalidating; ending a grant; the connection to a player by a grant |
| The player | making a key and writing the file; picking a desktop; the digits and the wait on its screen; a grant's end with the drive; a person's untying |

## Discovery

Both programs are held to [its page](spec/discovery.md). Each of these is a check by itself: what is published; that a consumer that waits is woken; which address is chosen; when a machine is forgotten; an announcement that comes late to an
idle program; a machine that takes another's place at a new address. A pairing that works on one computer shows the connection and nothing of these.

## The interface

What takes the programs from today's interface to [ui.md](spec/ui.md), [ui-rest.md](spec/ui-rest.md), [settings-store.md](spec/settings-store.md) and, on the player, `zlktr-xz`'s `docs/components/deck/spec/surface.md`. What is wanted: one
definition that every target uses, one writer of each state, bounded work with no memory taken, a frame drawn on the display's event, and microcontrollers that are read and not polled.

Steps 1 to 3 add no feature. They leave one holder of each state, so that settings, text and levels are built once. Each step lands by itself with every test passing. A defect is shown by a failing test first. Nothing here asserts a time on a
computer's clock ([the emulator's](../../docs/development/emulator.md)).

Every row was read in the source of the deck program at 536d8fad, the desktop at 4d5075e1 and Core at 6a6e4e6d, and not seen in a run. What the steps wait for of the owner is open in [settings-store.md](spec/settings-store.md#open) (steps 2 and 6) and
[ui-rest.md](spec/ui-rest.md#open) (the keys, a refused press). Steps 1 and 3 wait for none of it but for a refused press.

### Step 0: looked at on the unit

One sitting, which writes lights alone: what `links.md` of `zlktr-xz` lists under "What a look at the unit confirms", each a light or a level that is stated before. A deck's block of lights, and every value of a level, are known from the analysis of the microcontrollers'
firmware and have not been looked at. With it, a press of USB STOP and TRACK MARK, and the mixer's rows for standby and its test mode, which are from the same analysis alone.

### Step 1: the base

`zlktr-xz`, in small landings. Nothing that a hand or an eye can tell changes.

| Today | To be | Checked by |
|---|---|---|
| The jog's frames in a tick, the blinks of PLAY, CUE and LOOP IN, the jog's counts and limits (`config.zig`), and the defaults of `jog.display` and `mixer.*` (Core's `settings.zig`) are argued from another program | argued from the hardware, seen on the unit, or said to be choices | the docs check |
| A reply's sequence is followed by its reader and again by Core's tracker; a record's length is checked twice | the reader says a gap with the record. One check | the links' tests |
| Three lists of effects (the step's, the machine's, a volume's) are added to unchecked: one more than a list holds ends the program | a bound checked when compiled, for each input | the step's tests |
| A load, an eject or a network request refused by a full ring is counted and lost. A browse is told. So will an eject be that is asked for by a key kept up | each refusal is an input | the step's tests |
| Stacks and `io_uring` rings are there and not locked, as memory is locked once before any thread | each stack locked after it is touched | a start's tests |
| The rings' sizes and waits of the decks', the starting and the drawing threads are outside `config.zig`; `prove_within_ms` restates Core's `code_life_ns` | in the one place, and derived | none |
| A watch timer of 32.5 ms finds, some 31 times a second, that frames were shown | judged at the main beat from the count of frames | the display area |
| Of a frame's cost the last 64 have a mean, and the longest since the start never goes back | a longest for each beat | the same |
| The painter's four waveform sources are written by hand | from the scene's count | compiling |
| A deck's report is read twice in a tick | once in a wake | the far area |
| The controls thread takes the chord for standby before the step | standby is the step's effect. A deck's own copy of SHIFT stays | the far area |
| Whether the outputs are up and the mixer takes a frame is asked by system call every 10 ms | the node's own event | the links area |

### Step 2: one settings value

Core, then `zlktr-xz`.

| Today | To be | Checked by |
|---|---|---|
| A row of the table has neither a tab nor the machines it means something to, and no function says which rows differ | [`Row.tab`, `Row.applies`, `Values.changed`](spec/settings-store.md#interfaces), with the names and the waits in `constants` | the table's tests |
| No row for a brightness, the pointer or the keyboard on the screen | [the rows added](spec/settings-store.md#the-rows-added) | the same |
| The menu's tabs, rows, words and turning are written by hand in the deck program. The table's labels and units are read by nobody | the menu made from the table, here ([ui-rest.md](spec/ui-rest.md#the-menu-made-from-the-settings)) | Core's tests |
| A mixer's setting is in four places: the table, `Preferences`, the mixer's frame, the menu's label. The frame and the jog have enums of the choices beside the table's. A deck's times are 16 bits beside its 32 | `Settings.Values` is held once, by the step, and the rest read it | the step's and the screen's tests |
| A press that a deck's state refuses is one number. The status line's "starts" and "stops" count only those made at once, and read as if nothing played | counted by its reason, in the deck's report. The line's names are the deck's | the deck's tests |
| The keeper (reading at a mount, the wait, the write, a pull) is the player's. The file is `deck.conf` at the root. The first drive whose file is read has the say, and the documents say USB 1. A drive put in after a change is not applied, and is then written over. A save is 5 s after the last change, with no most. What the keeper says of a save goes no further | the keeper here, by [settings-store.md](spec/settings-store.md), and its state in the menu's header | the keeper's tests; the drive area |

### Step 3: the model in Core

Built: one model, its inputs, its effects and its step for the menu, the browser, the decks' panels, the pairing box, a question, a tool's progress, the selection and the keys; and one function from a place to what is there. The player's step is its caller.

| Today | To be | Checked by |
|---|---|---|
| The model, its inputs and its effects are `extern struct`s with no C declaration. The scene is the player's screen, two decks at its left and right, and its own models hold slices | C declarations; the scene said to be a player's screen | Core's tests, on a computer and at 32 bits |
| Times are bare nanoseconds in the overlay's, the pairing's and the screen's types | `units.MonoNs` for a moment | the same |
| The pairing's time in sight, the blink, the overlay's two times and the wait for a save are in the player's `config.zig` | `constants.ui` and `constants.settings` | the same |
| A deck's controls reach the step as the unit's own map of bytes | the map makes a deck's actions, and is the only file with bytes | the far area |
| One file reads the links, runs the step, holds the machine and sends the jogs their frames. What it publishes goes out whole after every read and every tick, and the drawing thread reads nine fields of it. The menu's rows are written again for every frame | values with a turn each; the model published when it changes, the status apart, on a beat of its own; the rows by the model's generation. The thread's name then says what it is | the display area |
| No program asks [a question](spec/question.md) | the player's first | its tests; the display area |
| A row is a folder, a file, a drive or a desktop | [pages that are not files](spec/ui-rest.md#pages-that-are-not-files), and a row's three cells, with the first such page | Core's tests; the drive area |
| Two threads copy the browser's page, and one needs its summary alone | the disk thread publishes the summary beside it | the drive area |
| A refused press is not shown | `deck_refused` on that deck's panel, if [decided so](spec/ui-rest.md#open) | Core's tests; the display area |

### Step 4: a pointer and a keyboard

Built: both are found and read, their input moves the selection and presses, and its mark is drawn. Left:

| To do | Checked by |
|---|---|
| A link's node that went away is opened again at the kernel's word. Today the controls thread tries every 10 ms, and a deck's every second | the links area, a node unbound and bound again |
| A motion, and a key, followed through both threads to a picture. Only a finger's is | the display area |
| The unit's keyboard with its ball: found, the selection moved, both buttons, pulled and put back. The emulator has a keyboard and a pointer as two devices and not one of both kinds | the unit |
| Both there while two decks play | the unit: the decks' counters, and how many motions the step is given in a second |

### Step 5: text

| To do | Checked by |
|---|---|
| The text field, the keyboard on the screen and `keyboard.onscreen` ([ui-rest.md](spec/ui-rest.md#text-and-the-on-screen-keyboard)) | Core's tests; a picture of each mode, over a field made for the test |
| The library's search, as its first field | the library's work ([what is typed](spec/track-list.md#what-is-typed)) |

### Step 6: lights, levels and names

The kernel, the emulator, Core and `zlktr-xz`. The kernel's part is one landing with one key.

| Today | To be | Checked by |
|---|---|---|
| The decks' key lights' level is fixed in the driver | a field of the state call, of the two levels that the firmware has (the kernel's task `mculink.light-level`) | the kernel's cases |
| A light is on, off, a colour or dim | a level for each, which a setting gives | Core's tests |
| Every level is a constant, and the backlight is the drawing thread's: its file is opened, written and closed in a frame while the light comes up at a start. Nothing sets another level. Its share is written as 89 of 248, where the trees have 1184 of 3,300 | the backlight a carrier of the lights module, as the rest are, kept open and written after the frame is given; the levels from `display.brightness`, `jog.brightness` and `lights.brightness` | the lights as the emulator has them; the unit looked at |
| MIDI, REKORDBOX, TAG LIST and INFO are dark, as no definition gives them a meaning | their meanings. The twelve key lights cannot dim as they are wired | |
| The mixer's and the jog's frames have fields sent as they were recorded | each field that the firmware reads from a setting or a stated default, the rest zero | the links' tests |
| Each jog is sent four frames a tick, 400 a second, whatever its deck does. By the firmware's analysis no microcontroller has a limit of time on its host, a jog drops a frame whose sequence is the last one's, and the driver repeats the frame that stands | a frame when its view changed or a part is owed. The rate while playing by a look at the display | frames a second before and after; the unit |
| The power microcontroller, which reads the decks' controls too, is `erp` in every identifier. The prose of the kernel, the emulator and the loader calls it the power controller, and so does the name of the kernel's `power-controller.md` | the power microcontroller, [the glossary's](../../docs/specs/glossary.md) word, described once as the decks' and the power's | the docs check |
| `OutputsState`, `os/power.zig`, `erp_second_key_byte`, `jog_mode`; the emulator's `mcu-panel` | the mute's release, `os/reboot.zig`, `standby_key_byte`, `vinyl_key`; `mcu-panel-update`, as the kernel has it | compiling |

### Step 7: a frame when something changed

`zlktr-xz`, and Core's `draw.pace`.

| Today | To be | Checked by |
|---|---|---|
| Every refresh builds and paints the whole screen, changed or not, as the last frame's flip is the only thing that wakes the thread. A dark panel has no wake of its own | a vertical-blank event wakes it when idle, and a frame is built when what is drawn would differ. The driver has that event by its source. It is not run, and the emulator's display is not shown to raise it | the display area: the rate with a deck playing is unchanged, and nothing is painted when nothing changed |
| The contract of a display checks five names, and the thread calls six more | it has what the thread uses | compiling |
| The lanes have one scale | [the lanes' zoom](spec/ui-rest.md#the-lanes-zoom), after step 2's keeper and [a track's fine rows](spec/waveform-sizes.md) | Core's tests of a lane at each size; a turn to a picture |

### Step 8: the desktop on the same model

`zlktr-desktop`, after step 3. Today it has one owner and published sections, the right shape, and nothing in common with this model: its selection and menus are its window's, and its input is lines of text.

| To do | Checked by |
|---|---|
| The model copied out whole with its generation; inputs as records, stamped by the bridge; a pointer as a place | one sequence recorded and run by both programs |
| A drive's settings changed through the table, and saved as the player saves them. Today the desktop writes its own at once | the desktop's tests |
| One view of a machine, of a pairing and of a network, with Core's C declaration. There are eight types for a machine today, three for a pairing and four for a network | the same |
| One call that builds a frame into the window's memory, and a view that paints it, for all that a player also shows. What is the desktop's alone stays the system's own controls | a picture |

### Left to other work

| What | Whose |
|---|---|
| The player's screen and the jog's display each make their own view of a deck, at two times: one view | the deck's |
| A path in the browser, an interface's name and the supervisor's texts are bare arrays and lengths, where `text.Text` is the type | the deck's, for the path; nobody's for the rest |
| The mixer's and the jogs' transfers run without a pause, 2,231 and 1,548 to 1,672 a second, and the power microcontroller is polled every 2 ms as another program did | the kernel's task `mculink.gated-pace`: the microcontrollers' own ticks, and what a key's delay may be |
| A frame that replaces one still waiting, where the node sends every frame in order | the kernel's task `mculink.write-replace`, with the deck's work |
| A wake from a dark screen | the standby design |
| The two seconds of a USB STOP key run on when the power microcontroller stops, or is reset, with the key down and its bus still at work: a failed reply is only counted, and the program is told nothing. So a drive can be let go by a key that nobody holds | the kernel's next key: after 25 failed replies running its driver says `not_answering`, which ends the two seconds as the deck program stands. Then a case of the far area, and `links.md` of `zlktr-xz`, "One read: a record" |
| `.zlktr`, its database, its `incoming/`, `drive.conf` and the drive's log: [a proposed layout](spec/drive.md), which no program makes, and only the store's, the packs' and a list's forms in code | the library's |
| A save's place among a drive's transfers | [the shuttle](spec/shuttle.md) |
| The emulator's jog and the harness that runs the microcontroller's own routines, in `xz-emu`, agree on a reply. Sensing and the display are not compared, and which of the two the deck's tests take is not said | the emulator's |

### Limits that stay

The player's controls thread wakes every 10 ms for as long as it runs: a deck's report is read and its lights written at that tick, so a change shorter than a tick is not shown, and one is shown a tick late, or two. Only a deck that woke the thread would change that.

### Whose each part is

| Line of work | Has |
|---|---|
| The interface | the links' readers, the input devices, the controls thread's waits, the machine, the jogs' sender, `ui.Model` and its step, the lights' value |
| The deck | the deck's model and what its controls mean, its thread and its report, the deck's half of the step, the rows of the map that name its keys, the jog's view, the lights' rule |
| The library | the listing and its rows, the drive's layout, the database |
| The kernel | the driver, the board's tree, the links' specification and their pacing |
| The loader and standby | the loader's display, and a wake |
| The desktop | its shell, its bridge, and step 8 |

A change to a file of the player that the interface and the deck both change is read by the other before it lands. The [foundation plan](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ/blob/main/docs/components/deck/foundation-plan.md) says the same split.

## The library in a web page

[web-module.md](spec/web-module.md). The server's half is `zlktr-server`'s.

| | | Needs | Shows that it works |
|---|---|---|---|
| W0 | The target: `zig build web` with SQLite as it was measured; the page's root in `src/web/`, its file layer and its fixed heap, made for pages that are sealed one by one; the table of what it exports, checked as it compiles; the TypeScript made from that; a check of what the artifact imports and exports; the same root tested as an ordinary program | nothing. It can begin before the schema is settled | one script with no dependencies opens a library in the real artifact under Node |
| W1 | The artifact with a version, published | W0. Put off while the server is a development build | the server's script fetches one |
| W2 | Reading: a library opened, its lists, a list's tracks, by statements whose plans are tested | the library's module, its schema, the records for its rows | a made library of 43,669 tracks browsed in both builds |
| W3 | Writing: the edits, the one that waits, its batch, a batch put in | the records that a change carries, and the sort key | a batch made in the artifact goes into a desktop's library, and the other way |
| W4 | A snapshot's pages read by ranges, as they are needed | W2 | measured: a list's first page over HTTP at that size |
