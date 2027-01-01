# Audit: the interface, its state and the control surface

What exists across the projects for input, interface state, settings, drawing, the
controllers' links and their lights, set against what is wanted: one definition used by
every target, one writer of each state fed by messages, bounded work with no allocation,
frames drawn on the display's event and controllers read, not polled. Each finding names
the step of [the plan](ui-plan.md) that closes it, or the line of work it belongs to. The contracts the remedies build are
[spec/ui.md](spec/ui.md) and [spec/settings-store.md](spec/settings-store.md), and for the
controller ZLKTR-XZ's `docs/components/deck/spec/surface.md`.

## What was read

Sources at Core a3c7ecc, ZLKTR-XZ a4a7fd6, ZLKTR-Desktop 510e576, the kernel project at
f76beadd (its link specification, driver and board tree), the loader's display notes at
87617249, and three unlanded proposals: the library's plan, the deck's transport
proposal and ZLKTR-XZ's earlier surface proposal, which [the plan](ui-plan.md) replaces. The
controllers' behaviour is stated from the analysis of their firmware as the kernel
project's link specification records it. Nothing was built or run, on a host, the emulator
or the unit: every figure below is from the sources, a specification or a recorded
measurement named with its date, and each finding that needs a run names it. Two readings
of the unit are used, both of 2026-12-24 on kernel key 5673a1b1 with the deck program
idle: its list of input devices, and one run of raw sequential reads from two drives.

Line numbers are those commits'. Since then ZLKTR-XZ's `control/step.zig` and
`links/control_map.zig` have gained the deck's REV, SEARCH and instant-start bindings (to
`e7931ee`), which move later lines of the step and change no finding here; the first step
of the plan reads each finding again at the main it starts from.

Paths are `core/`, `xz/`, `desktop/` and `linux/` for the four projects. Size: S under a
day, M days, L a week or more or several projects.

## Verdict

| Wanted | Today |
|---|---|
| One definition of the interface for every target | Core holds drawing and hit-testing only. The menu, navigation, touch dispatch, overlays and every word shown are ZLKTR-XZ's; the desktop has its own state, text commands and file grammar and uses none of Core's scene, draw or settings |
| One writer of each state, fed by messages | Sound at the centre: one pure `step` is the only writer of the controls' state. Around it the same facts are held again: a setting in up to six places, QUANTIZE and tempo range mirrored by a two-tick guess, SHIFT twice, "dark" in six places, the lights' state fed by 10 ms samples of a deck's report |
| No heap, no lock, bounded work | Met. No allocator, mutex or condition variable in the deck program; rings and published values throughout. Three effects lists are unchecked, each a safety panic if passed; stacks and io_uring rings are present but not locked |
| A frame on the display's event | Met while lit: each frame is drawn on the page-flip event. Beside it run a 32.5 ms watch timer, a 16.24 ms timer while dark and a polled stop flag, and every refresh repaints an unchanged screen |
| Controllers read, almost never written | Met for the two controllers read by event. Not for the jogs: each is written up to 400 frames a second whatever its deck does. A 10 ms tick runs for ever and polls two link states by system call each time |
| Keyboard and pointer | Absent. The kernel makes input nodes for both; no program reads them, and no cursor, focus or text entry exists |
| Settings in the dot folder, applied and saved at once, following the primary drive | `deck.conf` at the drive's root, written 5 s after a change. Which of two drives wins can depend on mount order, and a drive inserted after any settings change is not applied and is then overwritten |
| The library's database and meta information in the dot folder | Named in Core's constants and a proposed layout; no program makes the folder or writes anything in it |
| Lights and brightness as a subsystem | None. Four jog key lights are computed; the decks' panel lights are a fixed block the driver sends; twelve LEDs, wired on or off, have no user; the backlight is on or off; the light level is fixed in the driver |
| Accurate names | The controller called power is mostly the decks' keys, pads, sliders and lights |

## Input

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| I1 | `xz/src/deck/links/TouchDevice.zig`, `xz/src/os/input.zig` | The only input device read is the touch panel, by exact name; keys, relative axes and buttons are decoded nowhere. Read on the unit: a keyboard with a pointer made four input nodes (a keyboard; system control; consumer control; a pointer with three buttons, X, Y and a wheel) with no reader | A device reader for keyboards and pointers, found by capability | M | 4 |
| I2 | `xz/src/os/uevent.zig`, `xz/src/deck/threads/Disk.zig:691` | Hotplug is heard by the disk thread only, filtered to block devices; the touch device is found by a 1 s scan of up to 32 sysfs entries on the controls thread | The controls thread hears input uevents on a socket of its own; one scan at start | M | 4 |
| I3 | `xz/src/os/uevent.zig:72` | A lost uevent (`ENOBUFS`) reads as nothing waiting: a missed removal leaves a drive present | An overflow result; the hearer scans afresh | S | 1 |
| I4 | `xz/src/deck/links/touch.zig:65` | `SYN_DROPPED` is unhandled; for a keyboard that is a stuck key | The shared reader re-reads the device's levels | S | 4 |
| I5 | `xz/src/deck/threads/Controls.zig:495` | A touch report is stamped when read, so a batch shares one time | The event's own time, on the monotonic clock | S | 1 |
| I6 | `xz/src/deck/control/step.zig:137-150` | The step's input is the XDJ-XZ's byte map (`control_map.Change`); a key from another source has no way in | `ui.Input`'s actions; the map stays the only file with bytes | L | 3 |
| I7 | `xz/src/deck/control/step.zig:433-524` | A touch's routing is hand-written priority; a pointer could reuse it for a press only, and hovering over a deck's flank would open its panel | One function from a place to a target; hover never activates | M | 3 |
| I8 | `xz/src/deck/links/touch.zig:12-28` | The input event's layout and codes are private to the touch decoder | Into `xz/src/os/input.zig` | S | 1 |
| I9 | the emulator's interface | A USB drive and a MIDI device can be plugged; no keyboard or pointer | The launcher plugs a keyboard and a pointer on the hub and sends their events | M | 0 |

## Interface state and behaviour

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| U1 | `xz/src/deck/control/menu.zig`, `xz/src/deck/threads/screen_model.zig:156-397`, `step.zig:505-544` | The menu's tabs, rows, labels, value words and cycling are the controller's, written by hand. Core's `Row.label` and `unit` have no user | The menu made from the settings table, in Core | L | 2 |
| U2 | `step.zig:212-253, 433-544` | Navigation, selection, the touch's routing and the overlays' triggers are the controller's; the desktop has none | `ui.step` in Core | L | 3 |
| U3 | `step.State`, `step.zig:38-74` | One struct holds a deck's controls, loads, the interface and settings | `ui.Model` apart from the deck controls' state | M | 3 |
| U4 | `xz/src/deck/control/menu.zig:22`, `:91-107` | The menu has no focus: a row acts by touch and the encoder only scrolls. Its hit test ignores scroll, safe only while every touch tab fits | Focus in the model; the hit from `scene.targets` | M | 3 |
| U5 | `step.State.listing`, `Draw.browser_page` | The browser's page, 2.6 KiB, is copied by two threads; the step needs its summary only | The step is sent the summary; rows stay the listing's | M | 3 |
| U6 | `xz/src/deck/threads/Controls.zig` (1,001 lines) | One thread's file is the links' reader, the decoder's and step's driver, the machine's owner, the jog displays' sender, the lights' state and a development file reader | Values with one turn each inside the one thread: surface, machine, jog output, lights | M | 3 |
| U7 | `Controls.Said`, `Controls.zig:102-136, 480, 613` | The view, the machine's state, link counts and drop counts are one value, published whole after every read and every tick; the draw thread copies it and then five of its fields again | The model published on change; status apart, on its own beat | S | 3 |
| U8 | `Controls.zig:263, 512`; `step.zig:260` | SHIFT is held twice in one thread; the standby chord is taken before the step | Standby is the step's effect. The level is the step's, which sends it; the controls thread's second copy goes. A deck's own `shift` is its received copy of that level, set by the `.shift` command and sent afresh after a loss, and stays | S | 1 |
| U9 | `Controls.zig:260, 849`; `xz/src/deck/threads/Draw.zig:193-195, 265, 483` | "dark" is six flags across two threads | One state of the machine, published | S | 1 |
| U10 | `Controls.zig:550, 649, 713` | A deck's report is read three times a tick, each read free to see another turn | One read a wake | S | 1 |
| U11 | `Controls.zig:255-258, 546-568` | QUANTIZE and tempo range, the deck's own, are mirrored by waiting two ticks after the key | The deck says the row it took on a ring of its own to the controls: transitions with the turn's time, the report staying the levels | M | 2 |
| U12 | `step.zig:176-179`, `xz/src/deck/machine/root.zig:245`, `xz/src/deck/disk/volume.zig:135` | Three fixed lists are added to unchecked. One more than a list holds is a safety panic that ends the program: every deck build keeps the safety checks | A bound checked at compile time for each input | S | 1 |
| U13 | `Controls.zig:944-951` | A load or an eject refused by a full disk ring is counted and otherwise lost; a browse is told | Each refusal is an input | S | 1 |
| U14 | `desktop/src/app/App.zig`, `Command.zig`, `platforms/macos` | The desktop has one owner and published sections, the right shape, but no model in common: selection and menus are the window's, input is text lines, sentences are composed in two languages | The same model and inputs over the bridge | L | 8 |
| U15 | `core/src/scene.zig:43`, `scene/layout.zig` | The scene is the XDJ-XZ's screen: two decks, left and right, forty layout numbers, one face. Its models hold slices, so none crosses the desktop's bridge | Stated as the controller's screen; fixed models in `ui` | M | 3 |
| U16 | `xz/src/deck/threads/Draw.zig:384`, `screen_model.zig:305-331` | The menu's rows are formatted again every frame while it is open | On the model's generation | S | 3 |
| U17 | the deck's count of refused presses, the status line | A press the deck's state refuses is counted and nothing says why, on the screen or in the status: one deck of the unit stood at 495 after about 2 h 40 min of use. The status line's "starts" and "stops" count only those made at once, and read as nothing played | The deck says the refusal and its reason in its message; the controls thread counts by reason and the model marks the deck's panel. The line's names are the deck's to change | S | 2 |

## Settings

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| S1 | `core/src/constants.zig:221`, `xz/src/deck/disk/preferences.zig:44` | The file is `deck.conf` at the drive's root; nothing on the controller uses the dot folder | `.zlktr/settings.conf` | S | 2 |
| S2 | `preferences.zig:274-280` | With two drives present at one look USB 1's file wins; when they mount at different looks the first mounted with a file wins. The other is never read; no primary is defined | The primary rule of [settings-store.md](spec/settings-store.md) | M | 2 |
| S3 | `step.zig:416`, `preferences.zig:281-304` | A drive's file is applied only if no setting was changed since the start (a menu row, QUANTIZE, TEMPO RANGE, a knob's value); otherwise it is ignored and overwritten at the next look, or 5 s after that change. One such change before a drive goes in destroys that drive's settings | A primary's file always applies; a drive is written only after a change made while it is primary | M | 2 |
| S4 | `preferences.zig:356-362` | A failed save (read-only, full) is logged and tried again at the next change; the screen says nothing | The store's state in the model, shown in the menu | S | 2 |
| S5 | `xz/src/deck/config.zig:699` | A change is saved 5,000 ms after the last | 1,000 ms, with a most of 5,000 | S | 2 |
| S6 | `core/src/settings.zig`, `preferences.zig:49-162`, `mixer_frame.Settings`, `control.Vinyl`, `core/src/deck/model.zig:322-326` | A setting has a row in Core and then a field, a default, a mapping each way and assertions in the controller: a mixer setting is declared in six places, and a deck's times are 16 bits beside the table's 32 | `Settings.Values` is the one held value; the frame and the model read it | L | 2 |
| S7 | `core/src/settings.zig:22`, `config_file.zig:44, 95` | The system class and source have no row, no file and no place | Removed | S | 2 |
| S8 | `core/src/config_file.zig:93` | An unknown name refuses the whole file | Kept: every program is of one build, and a name it does not know is a mistake like any other | | |
| S9 | `core/src/config_file.zig:55` | Values are 32 bits, so the codec holds neither a drive's identity nor the desktop's own file | The line reader apart from the table's binder | M | 2 |
| S10 | `desktop/src/app/Store.zig` | A second grammar with the opposite policy: a bad line is ignored, `#` is a comment only at a line's start. A file over 4,096 bytes or unreadable gives defaults: the owner then sees no uid, draws a new one and writes the file, so this computer's identity and settings are replaced without a word | Core's line reader; a file not read is never written over | M | 8 |
| S11 | `core/src/settings.zig:39-49` | A row has no tab and nothing says which device it means something to | `tab` and `applies` | S | 2 |
| S12 | `preferences.zig:182-395` | The keeper (read at mount, the wait, the write, a pull) is portable and lives in the controller | To Core, over a count of volumes | M | 2 |
| S13 | no code | No row for a brightness, a pointer or the on-screen keyboard | The rows of [settings-store.md](spec/settings-store.md) | S | 2; acted on in 4, 5, 6 |

## The library in the dot folder

| # | Where | Finding | Remedy | Step |
|---|---|---|---|---|
| F1 | `core/src/constants.zig:217-224`, `core/docs/spec/drive.md` | The folder, the database and `incoming` have names in Core and a proposed layout: the database, its journal, packs, `incoming/`. Core makes and opens a database and checks its schema's version | Kept | |
| F2 | `xz/src`, `desktop/src` | No program makes the folder or reads or writes anything in it: the controller browses a drive by folder and the desktop serves a folder it shares. `constants.drive.directory` has no user | The library's plan | the library's |
| F3 | no document | What says what a drive is (its identity, the layout's version, who prepared it) has no file; the library's key is in the database, which a controller should not need to open to know a drive | `drive.conf`, proposed with the library's plan and used by [settings-store.md](spec/settings-store.md) | the library's |
| F4 | `core/docs/spec/drive.md` | A controller never writes the database; what it must keep (plays, later marks) has no place | A journal beside the database, the library's plan | the library's |
| F5 | `core/docs/open.md` | The folder's name is cited as an open question with no text | The owner confirms `.zlktr` | 0 |

## Drawing

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| R1 | `xz/src/deck/threads/Draw.zig:268-322` | The lit screen is drawn on the display's page-flip event, read from the card. No heap, lock or log on the frame's path. Sound | Kept | | |
| R2 | `Draw.zig:256-257, 290-294` | A free-running 32.5 ms watch: about 31 wakes a second that find frames shown | Liveness judged at the main beat from the frame count | S | 1 |
| R3 | `Draw.zig:280-284` | Dark, a 16.24 ms timer wakes the thread 61.6 times a second to look at the stop flag | An eventfd, as the other threads have | S | 1 |
| R4 | `Draw.zig:270-274`, `core/src/draw/pace.zig:36-39` | Every refresh rebuilds the list, every vertex and the stream and paints 800 by 480, changed or not; a frame cannot be skipped because the last frame's flip is the only wake | A vertical-blank event as the idle wake; a frame built only when what is drawn would differ | M | 7 |
| R5 | `Draw.zig:300-312`, `xz/src/deck/display/xdj_xz/kms/Card.zig:355` | The completion's result is unread and the card is opened blocking: an error completion leads to a read that blocks with no stop check (inferred from the code, not seen) | Non-blocking; an error is the display lost | S | 1 |
| R6 | `xz/src/deck/display/xdj_xz/Display.zig:78-89` | Only the largest times since the open are kept; no usual cost of a frame is known | A largest a beat that resets | S | 1 |
| R7 | `Draw.zig:407-410` | The backlight's file is opened, written and closed inside a frame | Kept open; written after the frame is given | S | 6 |
| R8 | `Draw.zig:429-472`, `Controls.zig:694-730` | "Generation seen, read, keep" is written out four times | One reader in Core's `rt` | S | 1 |
| R9 | `xz/src/deck/display/xdj_xz/Painter.zig:42-50` | The painter's 448, 1,600 and 4 restate the scene's sums by hand | Derived from the list's type | S | 1 |
| R10 | `screen_model.zig:47-89`, `xz/src/deck/control/jog_view.zig` | Two derivations of what a display shows of a deck, at two times | One view from Core, the deck's audit's finding | L | the deck's |
| R11 | the draw thread's contract, `core/src/draw/display.zig:32-37` | The contract checks five names; its one user calls six more | The contract is what the thread uses | S | 7 |
| R12 | the program's start | There is no standby with the program running: dark is a step of the stop, never undone, and the CRTC stays on | Stated; a wake is the standby design's | | |

## Links and cadence

Based on the firmware's analysis, no controller has a host timeout: silence neither mutes,
resets nor powers down, and each repeats nothing the host must answer in time. The driver
re-sends the standing frame at every transfer and queues a reply only when it differs from
the last. So a frame is written when its content changes and a reply is read when it
comes; no period of the program's is a requirement of any controller.

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| L1 | `Controls.zig:351-356, 456-481` | The two controllers the controls thread reads are read on the node's readiness, at most 16 records a wake. Sound | Kept | | |
| L2 | `xz/src/deck/threads/deck.zig:485-535` | Each jog is read by its deck's thread once an audio turn, about 2.9 ms, by the reply's own time. Sound: a wake a reply would be 1,548 to 1,672 a second | Kept | | |
| L3 | `Controls.zig:721, 776-812`, `xz/src/deck/config.zig:424-428` | Each jog is written up to 400 frames a second, 800 in all, with a deck empty or stopped; the sender has no "nothing changed". The rate's only reason is another program's pace. Based on the firmware's analysis the jog discards a frame whose sequence equals the last, and the driver repeats the standing frame | A frame when the view changed or a fragment is owed; the playing rate chosen by looking at the display on the unit | M | 6 |
| L4 | `Controls.zig:662, 680` | The outputs' state and the mixer's writability are asked by system call every 10 ms | The node's writable event, armed while the machine waits | S | 1 |
| L5 | `Controls.zig:339, 372-375` | A 10 ms tick for ever: 100 wakes a second, most finding nothing | A timer to the nearest thing due, none when nothing is | M | 3 |
| L6 | `xz/src/deck/links/Reader.zig:20-26`, `control_map.zig:308-309` | Replies lost, malformed and unknown are counted and never published: an overrun on either controller is invisible | Published and said at the beat | S | 1 |
| L7 | `Reader.zig:16`, `control_map.zig:306`, the tracker | A reply's sequence is followed three times and its check made twice, the driver's being the authority | The reader says a gap with the record | S | 1 |
| L8 | `Reader.zig:45-48`; the driver's open, `linux/drivers/misc/mculink/link.zig:629` | The first reply after an open is taken as levels, never as presses. The driver does not empty its queue of 64 at an open (read, not run), against its specification's rule that a reader starts with the present reply: changes queued while nobody read are delivered after that first one and taken as presses | The kernel project's task `mculink.open-queue`; an emulator case with keys pressed before the start | S | 1 |
| L9 | `Controls.zig:582-598`, `deck.zig:547-552`, `Controls.zig:607-610` | A node that went away is opened again by trying, every 10 ms, 1 s and 1 s | The uevent | S | 4 |
| L10 | `xz/src/deck/links/mixer_frame.zig:86-98` | The mixer's frame is a recorded string with seven fields written over it; bytes 10 to 91 are a frozen capture | Made from named fields | M | 6 |
| L11 | `xz/src/deck/app/lifecycle.zig:161-164` | Memory is locked once, before any thread: stacks and io_uring rings come after and are present but not locked. The unit has no swap | Each stack locked after its touch | S | 1 |
| L12 | `xz/src/deck/threads/deck_phase.zig:67-88` | A sticky atomic byte between the controls and a deck: a fourth way to share, outside [realtime.md](spec/realtime.md)'s two | Carried by the deck's messages | S | 2 |
| L13 | the kernel's task `mculink.gated-pace` | The mixer's and jogs' transfers run back to back, 2,231 and 1,548 to 1,672 a second; a period a link is proposed | The kernel project's; the interface needs each control's change within one audio turn and no more | | the kernel's |

## Lights and brightness

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| G1 | the program | There is no lights subsystem. One rule of four booleans in Core, its state in the controls thread, its bytes in the jog's frame, brightness constants in two frames, a state type only a probe uses, a backlight file under the display, twelve LEDs nobody drives | One lights module with one owner: light events and settings in; each carrier's bytes out, written on change | L | 6 |
| G2 | `Controls.zig:217-220, 720, 794` | The four lights are a function of Core's view and an event's time; they are fed by 10 ms samples of the deck's report, so a change shorter than a tick is never seen | The deck says its lights with the time they change, on the same ring as U11 | M | 2 |
| G3 | the driver's frame for the decks' controller | Both decks' panel and pad lights are the fixed block the driver sends; the program sets none though the call exists | The program's own lights by that call | with G1 | 6 |
| G4 | the driver, frame byte 105 bits 7 and 6 | The decks' lights' level is fixed in the driver and in no call | A field of the state call, 0 to 3 | S, the kernel's | 6 |
| G5 | the board tree's LEDs | Twelve key lights (QUANTIZE, USB 1 and 2, LOAD 1 and 2, BROWSE, TAG LIST, INFO, MENU and others) are LED-class devices on plain output pins, on or off, with no user | Driven by the lights module; they cannot dim as wired | S | 6 |
| G6 | `xz/src/deck/display/xdj_xz/Backlight.zig` | The panel's backlight is written 0 at the stop, and 89 of 248 at a start that finds 0; no other level is set. The device tree gives the driver the two ends, 248 and 0, so every value between is a level | `display.brightness`, in steps over the whole range | S | 6 |
| G7 | `xz/src/deck/links/jog_display.zig:311-317`, `mixer_frame.zig:83-85` | A jog's key lights' level, its display's and ring's, and the mixer section's buttons' are constants as once recorded | Fields of the lights module, from settings | S | 6 |
| G8 | `xz/src/deck/links/Link.zig:176-177`, the deck's foundation plan | A deck's light block is "48 levels, one a light" in one place and twelve groups of colour and flag in another | One sitting, a byte lit at a time; then one statement in the kernel's specification | S | 0 |
| G9 | `core/src/deck/lights.zig` | The lights' rule is four booleans with no level | A table of named lights, each off, on or blinking, with the level a setting's | M | 6 |

One brightness reaches five carriers in four forms: the decks' controller's level field,
each jog's three fields, the mixer's two bits, the backlight's level, and twelve LEDs that
are on or off and so cannot follow it. Based on the firmware's analysis a jog's key lights have two levels in effect, its
ring three and its display five.

## Names

| # | Name | Is | Proposed | Step |
|---|---|---|---|---|
| N1 | the power controller, `/dev/mcu-power` | The always-on controller: the supply, the resets, the mute, the power switch and standby key, and both decks' keys, pads, sliders and lights. Of its reply's 28 meaningful bytes 24 are deck controls; of its frame's 116, 110 have a meaning and 104 of those are lights | `/dev/mcu-erp`, the schematic's name for it, described as the decks' and power controller; or `/dev/mcu-decks`, which says the larger part and hides the role the power-off path depends on | 6 |
| N2 | `outputs`, the driver's outputs call | One bit that asks the mute's release; "down" closes nothing | mute release | 6 |
| N3 | `xz/src/os/power.zig` | The kernel's reboot and power-off call | `os/reboot.zig` | 6 |
| N4 | `power_second_key_byte` | The standby key | `standby_key_byte` | 6 |
| N5 | `jog_mode` | The key printed VINYL | `vinyl_key` | 6 |
| N6 | the emulator's `mcu-panel` | The node the kernel calls panel-update | `mcu-panel-update` | 6 |
| N7 | the thread `deck-controls` | The surface's reader and writer and the machine's owner | kept until U6 splits it | 3 |
| N8 | `mixer`, `jog-l`, `jog-r`, `panel-update` | As named | kept |  |

N1 changes the node's name, the tree's label and compatible, the driver's calls, the
emulator's device name and about 130 places in ZLKTR-XZ. It is one landing across four
projects with a new kernel key and no alias, since one program reads the node; taken with
the change that adds the light level (G4), in step 6. The kernel's task is
`mculink.node-names`.

The kernel's tasks `mculink.open-queue`, `mculink.write-replace`, `mculink.light-level` and
`mculink.node-names` are recorded in the kernel project at `ed23ff3e`, later than the kernel
this tree pins (`f76beadd`), where only `mculink.gated-pace` is.

## One concept, several types

| # | Concept | Definitions | Remedy | Step |
|---|---|---|---|---|
| T1 | Settings values | Core's `Values`; the controller's `Preferences`; the deck model's `Settings`; `control.vinyl.Kept` | S6 | 2 |
| T2 | A setting's options | the table's choices; `mixer_frame.Curve`, `Attenuation`, `EqCurve`, `MasterEq`; `jog_display.Mode` | the table's | 2 |
| T3 | A device | `model.device.Device`, `discovery.Peer` in Core; `State.Device`, `App.Known`, the header's struct and the window's on the desktop; `Outgoing` and `Found` on the controller | One fixed view in Core, its C declaration Core's | 8 |
| T4 | The pairing | `ninep.pairs.View`; `scene.pairing.Pairing`; the desktop's three | One | 8 |
| T5 | Bounded text | `listing.Name(n)`; a bare array and length in two Core types; the desktop's `Text(n)`; five on the controller | One text type in Core: `text.Text`, proposed with the browser's row | the library's |
| T6 | A browser's row | `listing.Window.Row`; `scene.browser.Row`; the controller's `browser.Row` | One row and one page: `browser.Row` and `browser.Page`, proposed by the library's plan (piece A6) | the library's |
| T7 | A time | `units.MonoNs`; bare nanoseconds in three scene types; milliseconds in the lights; seconds on the desktop | `MonoNs` for a moment | 3 |
| T8 | A network | the desktop's `State.Network`; the controller's `info.Network`; nothing in Core | One, with T3 | 8 |

## Numbers outside their one place

| # | Where | Finding | Step |
|---|---|---|---|
| K1 | `xz/src/deck/config.zig:94, 115, 421-422, 699` | The pairing's said time, the blink, the overlay's times and the save's wait are the interface's, not the machine's | 3 |
| K2 | `config.zig:795` | `prove_within_ms` restates Core's `code_life_ns` | 1 |
| K3 | `config.zig:720`, `desktop/src/app/Store.zig:15` | The two programs' default ports are 564 and 5640; nothing says whether that is meant. A port under 1024 cannot be bound by an unprivileged process on Linux, where the desktop's headless shell runs | 0 |
| K4 | `config.zig:131`, the board tree, the loader's tree | The backlight's 89 in three trees | 6 |
| K5 | `config.zig:112-115` | The blink is counted in frames "at 60 a second"; the panel is 61.58 Hz by its timing and the emulator's 75 | 3 |
| K6 | `deck.zig:95`, `lifecycle.zig:77-80, 137`, `Controls.zig:226` | Ring sizes and waits outside `config.zig` | 1 |

## Justified only by another program

The rule is that a design is argued from what the hardware supports, a measurement on the
unit and the firmware's analysis. These are argued from the program the unit shipped with.

| # | Where | Value | Argued instead from | Step |
|---|---|---|---|---|
| X1 | `config.zig:424-428` | four jog frames a tick | L3 | 6 |
| X2 | `config.zig:430-448`, `core/src/deck/lights.zig:10-12` | the lights' blink times | they are choices; said so | 1 |
| X3 | `core/src/settings.zig:70-84` | `jog.display`'s and the mixer's defaults | the owner's choice; the mixer's own values at its start | 1 |
| X4 | `mixer_frame.zig:86-98`, `jog_display.zig:118-123, 366-412` | frames and records "as captured" | L10; each field the firmware reads, the rest zero | 6 |
| X5 | `control_map.zig:124-131, 234-239` | rows charted from that program's table | a press at the unit; they are marked as candidates | 0 |
| X6 | `config.zig:21`, `:254-275` | the panel's mode; jog constants | the unit's measured timing; the encoder's counts | 1 |
| X7 | the kernel's specification, the polled links | the decks' controller polled every 2 ms, as the other program did | the controller's own tick and what a key's delay may be; the kernel's, with L13 | the kernel's |

## Stale against the code

| # | Where | Says | Is | Step |
|---|---|---|---|---|
| D1 | `core/docs/open.md` | | O9, O10 and others the specs cite have no text | 0 |
| D2 | `core/docs/spec/scene.md:87-102` | the menu's meaning and the screen's model stay the controller's; the move to Core is to come | the scene is in Core; this audit's remedy moves the meaning too | 1 |
| D3 | `core/docs/spec/settings.md:32-33`, `settings.zig:29-31` | `tempo.range` before `quantize`; a drive holds a choice's index | the reverse order; its name | 1 |
| D4 | `core/docs/spec/model.md:41, 282` | a `browse.hide` row; the settings table "the deck's" | no such row; Core's | 1 |
| D5 | `core/docs/spec/device-state.md:3` | nothing in code | `model/device.zig` exists, with another shape | 1 |
| D6 | `core/docs/plan.md` | | "plan step N" in about ten specs names steps that are not there | 1 |
| D7 | `xz/docs/components/deck/spec/controls.md:346-376, 603-607` | the tick's input, the effects, `stop_within_ms`, the held loop keys, SLIP and QUANTIZE in `Said`, the files' lengths | none as the code is | 1 |
| D8 | `xz/docs/components/deck/spec/links.md:164, 388-390, 545, 557` | the kernel cannot set lights; QUANTIZE's LED is written; `Link.Use.read` | the call exists; no such code; no such name | 1 |
| D9 | `xz/docs/architecture.md:76, 96, 261-265, 336` | the controls own the power, panel and mixer links, the panel's reply exchanged every 2 ms; every thread waited 5 s; the watchdog's order | the program opens no panel link, which transfers only for a written frame; the draw thread is waited for without limit; the supervisor kills first | 1 |
| D10 | `xz/docs/components/deck/state-audit.md:105-114` | a surface proposal never built | an unlanded branch, replaced by this audit's plan | 1 |
| D11 | the kernel's specification | nothing in the program writes the backlight; the purpose table omits the decks' controls | the deck writes 0 and 89; N1 | the kernel project's, with `mculink.node-names` |
| D12 | `core/docs/spec/scene.md`, `xz/docs/components/deck/spec/screen.md` | "standby" and "woken" | the stop's dark step, never undone | 1 |
| D13 | `preferences.zig:8-10`, `xz/docs/components/deck/spec/files.md:402-405` | USB 1 first | so only for drives present at one look, S2 | 2 |

## Counted and never read, or never reached

| # | Where | What | Step |
|---|---|---|---|
| Z1 | `Disk.zig:154, 157` | `swept`, `passed_over` | 1 |
| Z2 | `xz/src/deck/disk/volume.zig:150` | `overlooked`, "a defect if not 0", read by tests only | 1 |
| Z3 | `control_map.zig:308-309` | `ok`, `bad_check` | 1 |
| Z4 | `touch.zig:32` | a report's pressure | 1 |
| Z5 | `xz/src/deck/links/record.zig:38-40` | `ready_timeout`, a reason the driver retired | 1 |
| Z6 | `deck.zig:493` | a length check the reader it calls already made | 1 |
| Z7 | `Link.zig:173-214` | the state type and its two calls, a probe's only | 6 |
| Z8 | `jog_view.zig:294-386` | the lights' rule before Core's, kept for a test | 1 |
| Z9 | `Controls.zig:884-893` | the command line read again beside `os/cmdline.zig` | 1 |

## Two ways to one end

Each is one thing done or held twice across the projects, for a decision.

| # | Two ways | | Closed by |
|---|---|---|---|
| B1 | A settings file's grammar | Core's codec, which refuses a bad file; the desktop's, which ignores a bad line | S10, step 8 |
| B2 | When a setting is saved | the controller, 5 s after; the desktop, at once | S5, S10 |
| B3 | Input | the controller's typed inputs to a pure step; the desktop's text lines to an owner with effects inline | U14, step 8 |
| B4 | What the pairing shows | the controller draws Core's view in nanoseconds; the desktop publishes its own in seconds | T4, step 8 |
| B5 | A view of a deck for a display | the screen's model and the jog's view (R10) | R10, the deck's plan |
| B6 | Who sets a setting | the menu through the step; a deck through its own key, mirrored back (U11) | U11, step 2 |
| B7 | Finding a device that came back | uevents for drives; timed retries for links and touch (L9) | L9, step 4 |
| B8 | Telling a thread to stop | an eventfd for three threads; a polled flag for the draw thread (R3) | R3 in step 1; the idle wake in step 7 |
| B9 | Proposals for this surface | ZLKTR-XZ's earlier surface proposal, the deck's state audit and foundation plan, the deck's transport proposal, the library's plan, and this audit: five documents order work on the same files | the plan's decision 12 |
| B10 | A jog's controller emulated | xz-emu's model of the jog (`machine/jog.c`), which the deck's tests run against; ZLKTR-Periphery's, which runs the controller's own input and reply routines on a synthetic Cortex-M7 and compares a demo with them. They agree on a reply's direction, touch, count and period; neither is checked against the other, and the second has not run the display task, so it says nothing yet of the jog's face or its levels | a case that feeds both one sequence of inputs and compares the replies; the owner of each to say which the deck's tests take |

## What is sound and kept

- One pure function as the only writer of the controls' state, fed by one union of inputs.
- Rings and published values as the only sharing on a turn; no heap, mutex or condition.
- Each frame on the display's flip event; the kernel waits for the paint, not the program.
- Controllers' replies read on readiness with a stated most a wake; a jog's by its deck at
  the reply's own time.
- A table of settings and a file's form in Core, with a whole-file writer that leaves the
  old file or the new.
- One geometry for what is drawn and what is touched.
