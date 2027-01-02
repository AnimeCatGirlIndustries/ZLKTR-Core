# Audit: the interface, its state and the control surface

What exists across the projects for input, interface state, settings, drawing, the
controllers' links and their lights, set against what is wanted: one definition used by
every target, one writer of each state fed by messages, bounded work with no allocation,
frames drawn on the display's event and controllers read, not polled. Each finding names
the step of [the plan](ui-plan.md) that closes it, or the line of work it belongs to. The contracts the remedies build are
[spec/ui.md](spec/ui.md) and [spec/settings-store.md](spec/settings-store.md), and for the
controller ZLKTR-XZ's `docs/components/deck/spec/surface.md`. The remedies are proposed: one
is built only where its row says so.

## What was read

Sources at Core 5acd608, ZLKTR-XZ d0b7fb9, ZLKTR-Desktop 29d4d1d, the kernel project at
e4635dd (its link specification, driver and board tree) and the emulator at e999a34; the
library's spec (`spec/library.md`, proposed) and the deck's transport (`spec/deck-transport.md`, proposed), both Core's;
and ZLKTR-XZ's foundation plan. The controllers' behaviour is stated from the analysis of their firmware, as ZLKTR-XZ's
`links.md` and the kernel project's link specification record it. Every finding was read
at those commits, and its lines are theirs. Nothing was built or run for it, on a host,
the emulator or the unit, but for the pointer's row of the verdict, which names its run:
every figure below is from the sources, a specification or a
recorded measurement named with its date, and each finding that needs a run names it. The
lights' rows (G) were read again at ZLKTR-XZ 3a0b462 and Core b9af917, which send the
erp controller's lights and the twelve lines, and stand as they are there; the rows on a
drive's folder (F), the outputs' name (N2) and the settings' holders (S1, T1) at Core 7f4461d
and the same ZLKTR-XZ; the kernel's rows at the kernel project's 657e29c, where they stand
and G4's lines are that commit's; and the rows U6 to U8, S6, L7, T4, T5 and X6
at ZLKTR-XZ 0d9d0ba and Core 92d47d1, where they name declarations and not lines; the verdict's
row on one writer, U10, L5 and G2 at ZLKTR-XZ 0676819, by declaration too. U17 and K6 are
worded from that commit, and their lines are the first reading's. N1 is
read at the same ZLKTR-XZ, the kernel project's e4635dd, the emulator's e999a34, the
loader project's a3e406a, ZLKTR-Services 0bbb884 and Core's documents as they stand beside
this one. The verdict's rows on one definition and on a keyboard and pointer, I1, I4, I5,
I9, R9, L9 and B7 are read at ZLKTR-XZ 9d6f20b and Core 7b07797, and their lines are those
commits'; U4, and what the verdict says of Core's model, at that ZLKTR-XZ and Core as it
stands beside this one. Two
readings of the unit are used, both of 2026-12-24 on kernel key 5673a1b1 with the deck
program idle: its list of input devices, and one run of raw sequential reads from two
drives.

Paths are `core/`, `xz/`, `desktop/` and `linux/` for the four projects. Size: S under a
day, M days, L a week or more or several projects.

## Verdict

| Wanted | Today |
|---|---|
| One definition of the interface for every target | Core holds drawing, hit-testing and the interface's model of the menu's tab and scroll, the browser's choice, the decks' panels, the pairing box, a question's box, a tool's progress and the selection (`ui`), which ZLKTR-XZ's step calls. The menu's content, what its rows do and every word shown are ZLKTR-XZ's; the desktop has its own state and text commands and uses none of Core's scene, draw or settings table. Its kept file is read with Core's line reader |
| One writer of each state, fed by messages | Sound at the centre: one pure `step` writes the controls' state, but for a tempo range owed to a deck, which two functions beside it write when the thread says what became of an event. Around it the same facts are held again: a mixer setting in four places, "dark" in eight places |
| No heap, no lock, bounded work | Met. No allocator, mutex or condition variable in the deck program; rings and published values throughout. Three effects lists are unchecked, each a safety panic if passed; stacks and io_uring rings are present but not locked |
| A frame on the display's event | Met: each frame is drawn on the page-flip event, and a dark panel's thread waits on its wake counter alone. Beside the event runs a 32.5 ms watch timer; while lit the stop is a flag looked at once a turn, and every refresh repaints an unchanged screen |
| Controllers read, almost never written | Met for the two controllers read by event. Not for the jogs: each is written up to 400 frames a second whatever its deck does. A 10 ms tick runs for ever and polls two link states by system call each time |
| Keyboard and pointer | The deck program's controls thread finds each pointing device by the kernel's word, reads it and gives its motion, buttons and wheel to Core's model, whose selection they move (`ui`). The reading was run on the emulator by ZLKTR-XZ's far area (`tests/machine/far/controls_test.zig`) at 9d6f20b, on the kernel's key 01f713c15a6d and the emulator at e999a34; the unit's keyboard with its pointer is the check left. The kernel makes a keyboard's input nodes; no program reads them, and no text entry exists |
| Settings in the dot folder, applied and saved at once, following the chosen drive | `deck.conf` at the drive's root, written 5 s after a change. Which of two drives wins can depend on mount order, and a drive inserted after any settings change is not applied and is then overwritten |
| The library's database and meta information in the dot folder | A proposed layout ([spec/drive.md](spec/drive.md)); no program makes the folder or writes anything in it |
| Lights and brightness as a subsystem | Begun: one lights module holds each deck's rule, the levels and the stop's dark, and is the one writer of the jogs' lights, each deck's block of the erp controller's state and the twelve LEDs. A light no spec gives a meaning is dark. The backlight is the draw thread's, out or at one default; the levels are constants no setting reaches |
| Accurate names | The decks' and power controller is `erp` in its node, its calls and every identifier, and the erp controller in ZLKTR-XZ's and Core's prose. The kernel project, the emulator, the loader's device-tree document and ZLKTR-Services' capture tool call it the power controller, though it is mostly the decks' keys, pads, sliders and lights |

## Input

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| I1 | `xz/src/deck/threads/Controls.zig:774-779`; `xz/src/os/input.zig:86-99, 107-109`; `xz/src/deck/links/TouchDevice.zig:24-29` | The input devices the deck program's controls thread reads are the touch panel, by exact name, and pointing devices, by their relative X and Y; a keyboard's keys are decoded nowhere. Read on the unit: a keyboard with a pointer made four input nodes (a keyboard; system control; consumer control; a pointer with three buttons, X, Y and a wheel), and the three that are not the pointer have no reader | A reader for keyboards, found by capability as a pointing device is | M | 4 |
| I4 | `xz/src/deck/links/touch.zig:39-60` | `SYN_DROPPED` is unhandled in the touch's decoder: a lift the kernel dropped leaves the touch held. A pointing device's reader reads its buttons' levels afresh after one | The touch's decoder passes over the report a loss cut, and the touch's level is read afresh | S | 4 |
| I5 | `xz/src/deck/threads/Controls.zig:726-736`; `xz/src/deck/links/touch.zig:15-19` | A touch report is stamped by the program's clock when it is read, not by the event's own time. A pointing device's report carries the kernel's stamp | The event's own time, on the monotonic clock | S | 1 |
| I6 | `xz/src/deck/control/step.zig` (`Input.control`) | A deck's controls reach the step as the XDJ-XZ's byte map (`control_map.Change`); the interface's are `ui.Input`'s actions | The map makes a deck's actions too, and stays the only file with bytes | L | 3 |
| I9 | `xz/src/deck/threads/Controls.zig:761-763`; `xz/src/os/input.zig:86-99`; `xz/src/deck/links/TouchDevice.zig:64-69` | The touch panel's device is opened and closed in the controls thread's turn; a pointing device's node is opened and closed by the thread's ring's worker, since the kernel can wait at either | The ring's worker, as for a pointing device | S | 4 |

## Interface state and behaviour

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| U1 | `xz/src/deck/control/menu.zig:10-118`; `xz/src/deck/threads/screen_model.zig:120-358`; `xz/src/deck/control/step.zig` (`pressedRow`, `stepMixer`); `core/src/settings.zig:41-43` | The menu's tabs, rows, labels, value words and cycling are the controller's, written by hand. Core's `Row.label` and `unit` have no user | The menu made from the settings table, in Core | L | 2 |
| U4 | `xz/src/deck/threads/Draw.zig`; `core/src/ui/model.zig` (`focused`) | Core's model has a selection, which the encoder moves and presses, and says where its mark is; the deck program does not draw it | The mark drawn from `ui.focused` | S | 4 |
| U5 | `xz/src/deck/threads/Controls.zig` (`look`); `xz/src/deck/threads/Draw.zig:211, 434-440`; `xz/src/deck/disk/browser.zig:73-90` | The browser's page, about 2.2 KiB by its types, is copied by two threads; the controls thread makes the model's summary of it and needs no more | The disk thread publishes the summary beside the page; rows stay the listing's | M | 3 |
| U6 | `xz/src/deck/threads/Controls.zig` (about 1,000 lines) | One thread's file is the links' reader, the decoder's and step's driver, the machine's owner and the jog displays' sender. The lights' state is a value of its own, `Lights`, which the thread holds and feeds, and what the erp controller's driver and the LEDs last took are values beside it (`lights/Erp.zig`, `lights/Lines.zig`) | Values with one turn each inside the one thread: surface, machine, jog output | M | 3 |
| U7 | `xz/src/deck/threads/Controls.zig` (`Said`, `publish`); `xz/src/deck/threads/Draw.zig` (`readControls`) | The view, the machine's state, link counts and drop counts are one value, published whole after every read and every tick; the draw thread copies the whole of it to read six fields | The model published on change; status apart, on its own beat | S | 3 |
| U8 | `xz/src/deck/threads/Controls.zig` (`takenByMachine`); `xz/src/deck/control/step.zig` (`step`, the `shift` and `standby` controls) | The standby chord is taken by the controls thread before the step: the thread reads the step's hold of SHIFT to judge it | Standby is the step's effect. A deck's own `shift` is its received copy of SHIFT's level, set by the `.shift` command and sent afresh after a loss, and stays | S | 1 |
| U9 | `xz/src/deck/lights/root.zig` (`Lights.dark`); `xz/src/deck/threads/Controls.zig:123, 234, 286`; `xz/src/deck/threads/Draw.zig:91, 222, 224, 307` | "dark" is eight flags across two threads: `Lights.dark`, the controls' published `Said.dark`, each jog's `dark_written`, `screen_seen.dark`; the draw thread's `dark`, `asleep`, its published `Said.dark` and a local | One state of the machine, published | S | 1 |
| U10 | `xz/src/deck/threads/Controls.zig` (`seeDecks`, `viewJogs`) | A deck's report is read twice a tick, each read free to see another turn | One read a wake | S | 1 |
| U12 | `xz/src/deck/control/step.zig` (`Effects.add`); `xz/src/deck/machine/root.zig:202-205`; `xz/src/deck/disk/volume.zig:145-148`; `xz/zbuild/target.zig:18` | Three fixed lists are added to unchecked. One more than a list holds is a safety panic that ends the program: every deck build keeps the safety checks | A bound checked at compile time for each input | S | 1 |
| U13 | `xz/src/deck/threads/Controls.zig:966-974` | A load or an eject refused by a full disk ring is counted and otherwise lost; a browse is told | Each refusal is an input | S | 1 |
| U14 | `desktop/src/app/App.zig:1-4`; `desktop/src/app/State.zig:1-4`; `desktop/platforms/macos/Bridge.zig:111-115`; `desktop/platforms/macos/App/ContentView.swift:66, 151, 162, 208` | The desktop has one owner and published sections, the right shape, but no model in common: selection and menus are the window's, input is text lines, sentences are composed in two languages | The same model and inputs over the bridge | L | 8 |
| U15 | `core/src/scene.zig:25-45`; `core/src/scene/layout.zig:5` on; `core/src/scene/decks.zig:28, 54`, `core/src/scene/menu.zig:23-37`, `core/src/scene/browser.zig:27` | The scene is the XDJ-XZ's screen: two decks, left and right, forty layout numbers, one face. Its models hold slices, so none crosses the desktop's bridge | Stated as the controller's screen; fixed models in `ui` | M | 3 |
| U16 | `xz/src/deck/threads/Draw.zig:218-219, 449` | The menu's rows are formatted again every frame while it is open | On the model's generation | S | 3 |
| U17 | `xz/src/deck/threads/deck.zig:465-471`; `xz/src/deck/engine/report.zig:172-175, 188-189, 242-245`; `xz/src/deck/app/lifecycle.zig:597`; `core/src/deck/model.zig:439-443, 460-461` | A press the deck's state refuses is counted as one number and nothing says why. The status line's "starts" and "stops" count only those made at once, and read as nothing played | The deck counts a refused press by its reason, in its report. The line's names are the deck's to change. Showing it on the deck's panel is proposed in [spec/ui.md](spec/ui.md) (`deck_refused`) and is decision 18 | S | 2; shown in 3 |

## Settings

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| S1 | `core/src/constants.zig` (`drive.settings_file`); `core/src/config_file.zig:19`; `xz/src/deck/disk/preferences.zig:48-49` | The file is `deck.conf` at the drive's root; nothing on the controller uses the dot folder | `.zlktr/settings.conf` | S | 2 |
| S2 | `xz/src/deck/disk/preferences.zig:343-349, 452-453` | With two drives present at one look USB 1's file wins; when they mount at different looks the first mounted with a file wins. The other is never read; no primary is defined | The chosen drive's rule in [settings-store.md](spec/settings-store.md) | M | 2 |
| S3 | `xz/src/deck/control/step.zig` (`step`, a drive's `preferences`); `xz/src/deck/disk/preferences.zig:289-293, 350-368` | A drive's file is applied only if no setting was changed since the start (a menu row, QUANTIZE, TEMPO RANGE, a knob's value); otherwise it is ignored and overwritten at the next look, or 5 s after that change. One such change before a drive goes in destroys that drive's settings | A chosen drive's file always applies; a drive is written only after a change made while it is chosen | M | 2 |
| S4 | `xz/src/deck/disk/preferences.zig:198-208, 303-311`; `xz/src/deck/threads/Disk.zig:898-906`; `xz/src/deck/app/lifecycle.zig:536-539` | The keeper says of each drive whether its save went, failed, met a full drive or a read-only one, and the disk thread publishes it. Its one reader on the way to the screen leaves it out: the screen says nothing, and a failure is logged and tried again at the next change | The store's state in the model, shown in the menu | S | 2 |
| S5 | `xz/src/deck/config.zig:750`; `xz/src/deck/disk/preferences.zig:273, 355` | A change is saved 5,000 ms after the last | 1,000 ms, with a most of 5,000 | S | 2 |
| S6 | `core/src/settings.zig`; `xz/src/deck/disk/preferences.zig`; `xz/src/deck/links/mixer_frame.zig` (`Settings`); `xz/src/deck/threads/screen_model.zig`; `core/src/control/vinyl.zig` (`Times`) | A mixer setting has a row in Core and then, in the controller, a field with its default, its place in the frame and the menu's label: four places. The mapping each way, the row's lookup and the assertions are written once over the fields. A deck's times are 16 bits beside the table's 32 | `Settings.Values` is the one held value; the frame and the model read it | L | 2 |
| S11 | `core/src/settings.zig:35-44` | A row has no tab and nothing says which device it means something to | `tab` and `applies` | S | 2 |
| S12 | `xz/src/deck/disk/preferences.zig:210-469` | The keeper (read at mount, the wait, the write, a pull) is portable and lives in the controller | To Core, over a count of volumes | M | 2 |
| S13 | `core/src/settings.zig:56-87` | No row for a brightness, a pointer or the on-screen keyboard | The rows of [settings-store.md](spec/settings-store.md) | S | 2; acted on in 4, 5, 6 |

## The library in the dot folder

| # | Where | Finding | Remedy | Step |
|---|---|---|---|---|
| F1 | `core/docs/spec/drive.md` | The folder, the database, its journal, the packs and `incoming/` are a proposed layout. No constant of Core's names one, and no code makes or opens one | The library's spec | the library's |
| F2 | `xz/src/deck/disk/browser.zig:421`; `xz/src/deck/disk/Loader.zig:552-554`; `desktop/src/app/net/Serve.zig:311` | No program makes the folder or reads or writes anything in it: the controller browses a drive by folder and the desktop serves a folder it shares | The library's spec | the library's |
| F3 | `core/docs/spec/library.md` ("Which drive it is"); `core/docs/spec/drive.md` | What says what a drive is (its identity, the layout's version, who prepared it) is named by the library's spec, `.zlktr/drive.conf`, and listed among the files written whole; no constant, no code and no file yet | `drive.conf`, the library's spec's, used by [settings-store.md](spec/settings-store.md) | the library's |
| F4 | `xz/src/deck/threads/Disk.zig:433-462`; `xz/src/deck/disk/Loader.zig:552-561`; `core/docs/spec/drive.md` ("The drive's log") | A play of a desktop's file is reported to the desktop, which keeps a log. A play of a stick's file makes nothing: a controller writes no library to a drive, and the log the library's spec names for it is not built | A log on the drive written by the deck, the library's spec | the library's |

## Drawing

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| R1 | `xz/src/deck/threads/Draw.zig:311-357`; `xz/src/deck/display/xdj_xz/Display.zig:195-258`; `xz/src/deck/display/xdj_xz/kms/Card.zig:355-379` | The lit screen is drawn on the display's page-flip event, read from the card. No heap, lock or log on the frame's path. Sound | Kept | | |
| R2 | `xz/src/deck/threads/Draw.zig:299-301, 333-337, 358-362`; `xz/src/deck/config.zig:139`; `linux/arch/arm/boot/dts/nxp/imx/imx6q-xdj-xz.dts:161-169` | A free-running 32.5 ms watch: about 31 wakes a second that find frames shown | Liveness judged at the main beat from the frame count | S | 1 |
| R4 | `xz/src/deck/threads/Draw.zig:313-317, 394-459`; `core/src/draw/pace.zig:36-39` | Every refresh rebuilds the list, every vertex and the stream and paints 800 by 480, changed or not; a frame cannot be skipped because the last frame's flip is the only wake | A vertical-blank event as the idle wake; a frame built only when what is drawn would differ | M | 7 |
| R6 | `xz/src/deck/display/xdj_xz/Display.zig:70-91, 144` | Only the largest times since the open are kept; no usual cost of a frame is known | A largest a beat that resets | S | 1 |
| R7 | `xz/src/deck/lights/Backlight.zig:53-62`; `xz/src/deck/threads/Draw.zig:398, 472-475` | The backlight's file is opened, written and closed inside a frame | Kept open; written after the frame is given | S | 6 |
| R9 | `xz/src/deck/display/xdj_xz/Painter.zig:52`; `core/src/scene/decks.zig:88` | The painter's 4 waveform sources restate the scene's count by hand; its commands and glyphs follow the scene's list | Derived from the scene's count | S | 1 |
| R10 | `xz/src/deck/threads/screen_model.zig:44-86`; `xz/src/deck/control/jog_view.zig:57` | Two derivations of what a display shows of a deck, at two times | One view from Core, the deck's audit's finding | L | the deck's |
| R11 | `core/src/draw/display.zig:32-37`; `xz/src/deck/threads/Draw.zig:284, 297, 330, 370, 396, 548` | The contract checks five names; its one user calls six more | The contract is what the thread uses | S | 7 |
| R12 | `xz/src/deck/machine/root.zig:29, 182-183`; `xz/src/deck/threads/Draw.zig:471-475`; `xz/src/deck/display/xdj_xz/kms/Card.zig:298` | There is no standby with the program running: dark is a step of the stop, never undone, and the CRTC stays on | Stated; a wake is the standby design's | | |

## Links and cadence

Based on the firmware's analysis, no controller has a host timeout: silence neither mutes,
resets nor powers down, and each repeats nothing the host must answer in time. The driver
re-sends the standing frame at every transfer and queues a reply only when it differs from
the last. So a frame is written when its content changes and a reply is read when it
comes; no period of the program's is a requirement of any controller.

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| L1 | `xz/src/deck/threads/Controls.zig:393-398, 498-503`; `xz/src/deck/config.zig:405` | The two controllers the controls thread reads are read on the node's readiness, at most 16 records a wake. Sound | Kept | | |
| L2 | `xz/src/deck/threads/deck.zig:240, 518-549`; `config.zig:277, 497` | Each jog is read by its deck's thread once an audio turn, about 2.9 ms, by the reply's own time. Sound: a wake a reply would be 1,548 to 1,672 a second | Kept | | |
| L3 | `Controls.zig:771, 826-846`; `config.zig:419-423`; `xz/src/deck/links/jog_display.zig:577-636` | Each jog is written up to 400 frames a second, 800 in all, with a deck empty or stopped; the sender has no "nothing changed". The rate's only reason is another program's pace. Based on the firmware's analysis the jog discards a frame whose sequence equals the last, and the driver repeats the standing frame | A frame when the view changed or a fragment is owed; the playing rate chosen by looking at the display on the unit | M | 6 |
| L4 | `Controls.zig:712, 730` (in `look`, called from `onTick` at `:673`); `xz/src/deck/links/Link.zig:151-156, 186-192` | The outputs' state and the mixer's writability are asked by system call every 10 ms | The node's writable event, armed while the machine waits | S | 1 |
| L5 | `xz/src/deck/threads/Controls.zig` (`run`'s timer, `onTick`); `config.control.tick_ms` | A 10 ms tick for as long as the thread runs: 100 wakes a second | None for the period, a limit: the decks' threads run from before the controls thread starts until their fade at the stop, and each tick hands their published values to the step, the machine and the lights (the plan's gap 12). What a tick asks by system call goes with L4, and its looking for a device with L9 | | none |
| L7 | `xz/src/deck/links/Reader.zig` (`expect`, `fresh`, `lost`); `xz/src/deck/threads/deck.zig` (the jog's read); `core/src/jog/tracker.zig` | A reply's sequence is followed twice: by the reader, and for a jog again by Core's tracker | The reader says a gap with the record | S | 1 |
| L9 | `Controls.zig:1065-1066` (every tick, 10 ms); `threads/deck.zig:532, 569, 580` with `config.zig:279` (jog, 1,000 ms) | A link's node that went away is opened again by trying, every 10 ms and 1 s. The controls thread's input devices are found by the kernel's event | The uevent | S | 4 |
| L11 | `lifecycle.zig:170-175`; `xz/src/os/sched.zig:46-51`; `xz/src/deck/app/Thread.zig:119` | Memory is locked once, before any thread: stacks and io_uring rings come after and are present but not locked. The unit has no swap | Each stack locked after its touch | S | 1 |
| L13 | `linux/xz/docs/mculink/status.toml:188-192` (`mculink.gated-pace`, state `todo`); `xz/docs/mculink/spec/README.md:94, 162-204`; `xz/src/board/links.zig:29-30` | The mixer's and jogs' transfers run back to back, 2,231 and 1,548 to 1,672 a second; a period a link is proposed | The kernel project's; the interface needs each control's change within one audio turn and no more | | the kernel's |

## Lights and brightness

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| G1 | `xz/src/deck/lights/root.zig` | One lights module, `Lights`, owned by the controls thread, holds each deck's rule, the levels and the stop's dark, and says a jog's header fields, the mixer's buttons' level, each deck's block of the erp controller's state and the LEDs lit; the last two are written when they change. Outside it: the backlight is the draw thread's, no setting feeds a level, and a jog's lights go out in frames written at the tick's rate | The backlight as its carrier; levels from settings; a jog's written on change | M | 6 |
| G2 | `xz/src/deck/threads/Controls.zig` (`viewJogs`, `showLights`, each run on every tick) | A deck's lights (the jog's four, its block of the erp controller's, QUANTIZE's line) are a function of Core's view and a time. They are fed by the deck's report as the tick reads it and written at the tick, so a change shorter than a tick is never seen, and one is shown a tick late, or two when the read meets the deck's write | None: a limit, the plan's gap 12 | | none |
| G4 | `linux/drivers/misc/mculink/link.zig:131-132, 263`; `linux/drivers/misc/mculink/dev.c:155-160`; task `mculink.light-level` `todo` (`status.toml:202-204`) | The decks' key lights' level, one field for both decks, is fixed in the driver and in no call. The pads and the pad mode keys have a dim flag each, in the state call | A field of the state call, of the two levels the firmware has in effect | S, the kernel's | 6 |
| G5 | `linux/arch/arm/boot/dts/nxp/imx/imx6q-xdj-xz.dts:192-266` (twelve `gpio-leds`, `xz:quantize` to `xz:load2`); `xz/src/deck/lights/root.zig:16-17` | Twelve key lights (QUANTIZE, USB 1 and 2, LOAD 1 and 2, BROWSE, TAG LIST, INFO, MENU and others) are LED-class devices on plain output pins, on or off, written by the lights module: QUANTIZE's, BROWSE's and MENU's show a state, the rotary selector's is lit while the program runs, the other eight are dark for want of a stated meaning | A meaning for each of the eight, in a spec; they cannot dim as wired | S | 6 |
| G6 | `xz/src/deck/lights/Backlight.zig` | The panel's backlight is written 0 at the stop, and the share 89 of 248 of the driver's most at a start that finds 0; no other level is set. The kernel's tree gives the driver the two ends, 3,300 and 0, so every value between is a level | `display.brightness`, in steps over the whole range | S | 6 |
| G7 | `xz/src/deck/lights/root.zig` (`Levels`); `xz/src/deck/config.zig` (`lights.levels`) | A jog's key lights' level, its display's and ring's, and the mixer section's buttons' are fields of the lights module, each defaulted to the value the recorded frames carry; nothing sets them | From settings | S | 6 |
| G9 | `core/src/deck/lights.zig` (`Lights`, `Colour`) | The lights' rule is named lights, each lit or not, with the pad mode keys' and the pads' colours and dim; none has a level a setting gives | The level a setting's | S | 6 |

One brightness reaches five carriers in four forms: the decks' controller's level field,
each jog's three fields, the mixer's two bits, the backlight's level, and twelve LEDs that
are on or off and so cannot follow it. Based on the firmware's analysis a jog's key lights have two levels in effect, its
ring three and its display five.

## Names

| # | Name | Is | Proposed | Step |
|---|---|---|---|---|
| N1 | "the power controller", in the prose of four projects: the kernel project's (its link specification and that file's name `power-controller.md`, which ZLKTR-XZ cites, its other documents, its driver's comments, its board tree and its cases), the emulator's documents, comments and a command's help, the loader's device-tree document, and ZLKTR-Services' capture tool and its document | The node, the tree's label, the calls and every identifier are `erp`, and ZLKTR-XZ's and Core's source and documents say the erp controller. Those four projects' prose names it by the smaller of its jobs: of its reply's 28 meaningful bytes 24 are deck controls, and of its frame's 110 bytes with a meaning 104 are lights | the erp controller, described as the decks' and power controller | 6 |
| N2 | `OutputsState`, `Controls.Outputs { down, up }`, the machine's `.outputs` effect | One bit that asks the mute's release; "down" closes nothing. The driver's calls are named for the mute (`MCULINK_IOC_MUTE`) | mute release | 6 |
| N3 | `xz/src/os/power.zig` | The kernel's reboot and power-off call | `os/reboot.zig` | 6 |
| N4 | `erp_second_key_byte` | The standby key; the control it reads is `.standby` | `standby_key_byte` | 6 |
| N5 | `jog_mode` | The key printed VINYL | `vinyl_key` | 6 |
| N6 | the emulator's `mcu-panel` | The node the kernel calls panel-update | `mcu-panel-update` | 6 |
| N7 | the thread `deck-controls` | The surface's reader and writer and the machine's owner | kept until U6 splits it | 3 |
| N8 | `mixer`, `jog-l`, `jog-r`, `panel-update` | As named | kept |  |

N1 is prose alone: the node's name, the tree's label and compatible, the driver's calls and
the emulator's device are `erp` (the kernel's task `mculink.node-names`, done). What is left
is the prose of the four projects the row names: the kernel's and the emulator's in step 6,
the loader's and ZLKTR-Services' with no step.

Of the kernel's tasks this audit names, `mculink.open-queue` and `mculink.node-names` are
done; `mculink.write-replace` and `mculink.light-level` are recorded and not built.

## One concept, several types

| # | Concept | Definitions | Remedy | Step |
|---|---|---|---|---|
| T1 | Settings values | Core's `Values`; the controller's `Preferences`; a deck's `control.vinyl.Times`; `control.vinyl.Kept` | S6 | 2 |
| T2 | A setting's options | the table's choices; `mixer_frame.Curve`, `Attenuation`, `EqCurve`, `MasterEq`; `jog_display.Mode` | the table's | 2 |
| T3 | A device | `model.device.Device`, `discovery.Peer` in Core; `State.Device`, `App.Known`, the header's struct and the window's on the desktop; `Outgoing` and `Found` on the controller | One fixed view in Core, its C declaration Core's | 8 |
| T4 | The pairing | `ninep.pairs.View`; `scene.pairing.Pairing`; `ui.Pairing`, what the box is up for | One | 8 |
| T5 | Bounded text | `text.Text` is Core's and the desktop's. A device's name is `discovery.Name` in all three. A bare array and length remain in the controller's browser path (`disk.browser.Path`), an interface's name (`os.net.Interface`) and the supervisor's serial and diagnostic text (`supervisor/identity.zig`, `supervisor/services.zig`) | `text.Text` for those | the deck's, for the path; no step for the others |
| T7 | A time | `units.MonoNs`; bare nanoseconds in three scene types; milliseconds in the lights | `MonoNs` for a moment | 3 |
| T8 | A network | the desktop's `State.Network`; the controller's `info.Network`; nothing in Core | One, with T3 | 8 |

## Numbers outside their one place

| # | Where | Finding | Step |
|---|---|---|---|
| K1 | `config.zig:94` (`pairing_said_ms` 3,000), `:115` (`blink_frames` 15), `:416-417` (`overlay_hide_ms` 1,500, `overlay_pop_ms` 150), `:750` (`write_after_ms` 5,000) | The pairing's said time, the blink, the overlay's times and the save's wait are the interface's, not the machine's | 3 |
| K2 | `config.zig:845-850`; `xz/src/deck/threads/Net.zig:80`; `core/src/constants.zig` (`code_life_ns`) | `prove_within_ms` restates Core's `code_life_ns` | 1 |
| K4 | `xz/src/deck/config.zig`, the kernel's tree, the loader's tree | The backlight's default in three places and two forms: the program's share 89 of 248, the loader's tree `<248 0>` with default 89, the kernel's tree `<3300 0>` with default 1184 | 6 |
| K6 | `deck.zig:100` (`ring_entries = 2`); `lifecycle.zig:88, 91, 148` (`in_place_ns` 5 s, `look_ns` 50 ms, `ring_entries = 4`); the controls thread's ring size is in `config.zig`; also `xz/src/deck/threads/Draw.zig:157` | Ring sizes and waits outside `config.zig` | 1 |

## Justified only by another program

The rule is that a design is argued from what the hardware supports, a measurement on the
unit and the firmware's analysis. These are argued from the program the unit shipped with.

| # | Where | Value | Argued instead from | Step |
|---|---|---|---|---|
| X1 | `config.zig:419-423` | four jog frames a tick | L3 | 6 |
| X2 | `config.zig` (`lights.blinks`) | the lights' blink times: Core holds none and takes each from the program; the jog's are the other program's as captured, the rest said to be choices | the jog's said to be choices too, or seen on the unit | 1 |
| X3 | `core/src/settings.zig` (the `jog.display` and `mixer.*` rows) | `jog.display`'s default and the mixer's are the other program's, as its frames were recorded on the unit | the owner's choice; the mixer's own values at its start | 1 |
| X4 | `xz/src/deck/links/mixer_frame.zig` (`as_recorded`), `xz/src/deck/links/jog_display.zig` | the mixer's frame is made from named fields, and those nobody sets are sent as the unit had them when the stock program's frame was recorded, which a test holds it to; the jog's records carry fields "as captured" | each field the firmware reads from a setting or a stated default, the rest zero | 6 |
| X5 | `xz/src/deck/links/control_map.zig` | the map is stated from the controllers' firmware analysis, the stock host's reading in agreement. On the stock host's code alone, or not yet pressed at the unit: the mixer's standby and test-mode rows, REV, USB STOP, TRACK MARK | a press at the unit (ZLKTR-XZ's `links.md`, "What a look at the unit confirms") | 0 |
| X6 | `config.zig` (`deck.jog`) | the jog's constants | the encoder's counts | 1 |
| X7 | `linux/xz/docs/mculink/spec/README.md:61, 91, 139` | the decks' controller polled every 2 ms, as the other program did | the controller's own tick and what a key's delay may be; the kernel's, with L13 | the kernel's |

## Stale against the code

| # | Where | Says | Is | Step |
|---|---|---|---|---|
| D13 | `preferences.zig:8-10, 342-349`; `xz/docs/components/deck/spec/files.md:529` | USB 1 first | so only for drives present at one look, S2 | 2 |

## Counted and never read, or never reached

| # | Where | What | Step |
|---|---|---|---|
| Z6 | `deck.zig:526`; `record.zig:88` | a length check the reader it calls already made | 1 |

## Two ways to one end

Each is one thing done or held twice across the projects, for a decision.

| # | Two ways | | Closed by |
|---|---|---|---|
| B2 | When a setting is saved | the controller, 5 s after; the desktop, at once | S5; the desktop's side in step 8 |
| B3 | Input | the controller's typed inputs to a pure step; the desktop's text lines to an owner with effects inline | U14, step 8 |
| B5 | A view of a deck for a display | the screen's model and the jog's view (R10) | R10, the deck's plan |
| B7 | Finding a device that came back | uevents for drives and for the controls thread's input devices; timed retries for links (L9) | L9, step 4 |
| B8 | Telling a thread to stop | a counter each thread waits on; the draw thread waits on its own while the panel is dark, and while lit looks at a flag once a turn | the idle wake in step 7 |
| B9 | Plans for this surface | ZLKTR-XZ's foundation plan, Core's deck transport and library's spec, and this audit's plan: four documents order work on the controls thread, the step, the lights and a drive's transfers | the plan's decision 12 |
| B10 | A jog's controller emulated | xz-emu's model of the jog (`machine/jog.c`), which the deck's tests run against; ZLKTR-Periphery's, which runs the controller's own input and reply routines on a synthetic Cortex-M7 and compares a demo with them. They agree on a reply's direction, touch, count and period; neither is checked against the other, and the second has not run the display task, so it says nothing yet of the jog's face or its levels | No step of the plan; it is the emulator's work and ZLKTR-Periphery's: a case that feeds both one sequence of inputs and compares the replies; the owner of each to say which the deck's tests take |

## What is sound and kept

- One pure function as the writer of the controls' state, fed by one union of inputs; a range owed to a deck is the one field written beside it.
- Rings and published values as the only sharing on a turn, with one word said once ([realtime.md](spec/realtime.md)); no heap, mutex or condition.
- Each frame on the display's flip event; the kernel waits for the paint, not the program.
- Controllers' replies read on readiness with a stated most a wake; a jog's by its deck at
  the reply's own time.
- A table of settings and a file's form in Core, with a whole-file writer that leaves the
  old file or the new.
- One geometry for what is drawn and what is touched.
