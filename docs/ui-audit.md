# Audit: the interface, its state and the control surface

What exists across the projects for input, interface state, settings, drawing, the
controllers' links and their lights, set against what is wanted: one definition used by
every target, one writer of each state fed by messages, bounded work with no allocation,
frames drawn on the display's event and controllers read, not polled. Each finding names
the step of [the plan](ui-plan.md) that closes it, or the line of work it belongs to. The contracts the remedies build are
[spec/ui.md](spec/ui.md) and [spec/settings-store.md](spec/settings-store.md), and for the
controller ZLKTR-XZ's `docs/components/deck/spec/surface.md`.

## What was read

Sources at Core 5acd608, ZLKTR-XZ d0b7fb9, ZLKTR-Desktop 29d4d1d, the kernel project at
e4635dd (its link specification, driver and board tree) and the emulator at e999a34; the
library's plan and the deck's transport (`spec/deck-transport.md`, proposed), both Core's;
and ZLKTR-XZ's foundation plan. The controllers' behaviour is stated from the analysis of their firmware, as ZLKTR-XZ's
`links.md` and the kernel project's link specification record it. Every finding was read
at those commits, and its lines are theirs. Nothing was built or run for it, on a host,
the emulator or the unit: every figure below is from the sources, a specification or a
recorded measurement named with its date, and each finding that needs a run names it. Two
readings of the unit are used, both of 2026-12-24 on kernel key 5673a1b1 with the deck
program idle: its list of input devices, and one run of raw sequential reads from two
drives.

Paths are `core/`, `xz/`, `desktop/` and `linux/` for the four projects. Size: S under a
day, M days, L a week or more or several projects.

## Verdict

| Wanted | Today |
|---|---|
| One definition of the interface for every target | Core holds drawing and hit-testing only. The menu, navigation, touch dispatch, overlays and every word shown are ZLKTR-XZ's; the desktop has its own state and text commands and uses none of Core's scene, draw or settings table. Its kept file is read with Core's line reader |
| One writer of each state, fed by messages | Sound at the centre: one pure `step` is the only writer of the controls' state. Around it the same facts are held again: a setting in up to six places, QUANTIZE and tempo range mirrored by a two-tick guess, SHIFT twice, "dark" in eight places, the lights' state fed by 10 ms samples of a deck's report |
| No heap, no lock, bounded work | Met. No allocator, mutex or condition variable in the deck program; rings and published values throughout. Three effects lists are unchecked, each a safety panic if passed; stacks and io_uring rings are present but not locked |
| A frame on the display's event | Met: each frame is drawn on the page-flip event, and a dark panel's thread waits on its wake counter alone. Beside the event runs a 32.5 ms watch timer; while lit the stop is a flag looked at once a turn, and every refresh repaints an unchanged screen |
| Controllers read, almost never written | Met for the two controllers read by event. Not for the jogs: each is written up to 400 frames a second whatever its deck does. A 10 ms tick runs for ever and polls two link states by system call each time |
| Keyboard and pointer | Absent. The kernel makes input nodes for both; no program reads them, and no cursor, focus or text entry exists |
| Settings in the dot folder, applied and saved at once, following the primary drive | `deck.conf` at the drive's root, written 5 s after a change. Which of two drives wins can depend on mount order, and a drive inserted after any settings change is not applied and is then overwritten |
| The library's database and meta information in the dot folder | Named in Core's constants and a proposed layout; no program makes the folder or writes anything in it |
| Lights and brightness as a subsystem | Begun: one lights module holds each deck's rule, the levels and the stop's dark. Only the four jog key lights are computed; the decks' panel lights are stated field by field from the firmware's analysis and set by nothing; twelve LEDs, wired on or off, have no user; the backlight is out or at one default; the levels are constants no setting reaches |
| Accurate names | The decks' and power controller is `erp` in its node, its calls and every identifier. Prose calls it the power controller, though it is mostly the decks' keys, pads, sliders and lights |

## Input

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| I1 | `xz/src/deck/links/TouchDevice.zig:24-29`, `xz/src/os/input.zig:15-28`, `xz/src/deck/links/touch.zig:55-77` | The only input device read is the touch panel, by exact name; keys, relative axes and buttons are decoded nowhere. Read on the unit: a keyboard with a pointer made four input nodes (a keyboard; system control; consumer control; a pointer with three buttons, X, Y and a wheel) with no reader | A device reader for keyboards and pointers, found by capability | M | 4 |
| I2 | `xz/src/deck/threads/Disk.zig:242, 726-738`; `xz/src/deck/threads/Controls.zig:667-672`; `xz/src/deck/config.zig:389`; `xz/src/os/input.zig:8, 16` | Hotplug is heard by the disk thread only, filtered to block devices; the touch device is found by a 1 s scan of up to 32 sysfs entries on the controls thread | The controls thread hears input uevents on a socket of its own; one scan at start | M | 4 |
| I4 | `xz/src/deck/links/touch.zig:20-28, 65-75` | `SYN_DROPPED` is unhandled; for a keyboard that is a stuck key | The shared reader re-reads the device's levels | S | 4 |
| I5 | `xz/src/deck/threads/Controls.zig:531-538`; `xz/src/deck/links/touch.zig:12-14, 31-34` | A touch report is stamped when read, so a batch shares one time | The event's own time, on the monotonic clock | S | 1 |
| I6 | `xz/src/deck/control/step.zig:135-138, 194-378` | The step's input is the XDJ-XZ's byte map (`control_map.Change`); a key from another source has no way in | `ui.Input`'s actions; the map stays the only file with bytes | L | 3 |
| I7 | `xz/src/deck/control/step.zig:443-534` | A touch's routing is hand-written priority; a pointer could reuse it for a press only, and hovering over a deck's flank would open its panel | One function from a place to a target; hover never activates | M | 3 |
| I8 | `xz/src/deck/links/touch.zig:10-28`; `xz/src/os/input.zig:1-29` | The input event's layout and codes are private to the touch decoder | Into `xz/src/os/input.zig` | S | 1 |

## Interface state and behaviour

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| U1 | `xz/src/deck/control/menu.zig:10-118`; `xz/src/deck/threads/screen_model.zig:120-358`; `xz/src/deck/control/step.zig:511-547`; `core/src/settings.zig:41-43` | The menu's tabs, rows, labels, value words and cycling are the controller's, written by hand. Core's `Row.label` and `unit` have no user | The menu made from the settings table, in Core | L | 2 |
| U2 | `xz/src/deck/control/step.zig:213-261, 443-534` | Navigation, selection, the touch's routing and the overlays' triggers are the controller's; the desktop has none | `ui.step` in Core | L | 3 |
| U3 | `xz/src/deck/control/step.zig:36-73` | One struct holds a deck's controls, loads, the interface and settings | `ui.Model` apart from the deck controls' state | M | 3 |
| U4 | `xz/src/deck/control/menu.zig:27, 81-84, 104-118`; `xz/src/deck/control/step.zig:258-260` | The menu has no focus: a row acts by touch and the encoder only scrolls. Its hit test ignores scroll, safe only while every touch tab fits | Focus in the model; the hit from `scene.targets` | M | 3 |
| U5 | `xz/src/deck/control/step.zig:63, 410-411`; `xz/src/deck/threads/Controls.zig:683-688`; `xz/src/deck/threads/Draw.zig:211, 434-440`; `xz/src/deck/disk/browser.zig:73-90` | The browser's page, about 2.2 KiB by its types, is copied by two threads; the step needs its summary only | The step is sent the summary; rows stay the listing's | M | 3 |
| U6 | `xz/src/deck/threads/Controls.zig` (1,030 lines) | One thread's file is the links' reader, the decoder's and step's driver, the machine's owner and the jog displays' sender. The lights' state is a value of its own, `Lights`, which the thread holds and feeds | Values with one turn each inside the one thread: surface, machine, jog output | M | 3 |
| U7 | `xz/src/deck/threads/Controls.zig:103-140, 523, 547, 674, 1003-1030`; `xz/src/deck/threads/Draw.zig:463-470` | The view, the machine's state, link counts and drop counts are one value, published whole after every read and every tick; the draw thread copies it and then five of its fields again | The model published on change; status apart, on its own beat | S | 3 |
| U8 | `xz/src/deck/threads/Controls.zig:305-307, 553-566`; `xz/src/deck/control/step.zig:243, 264-270` | SHIFT is held twice in one thread; the standby chord is taken before the step | Standby is the step's effect. The level is the step's, which sends it; the controls thread's second copy goes. A deck's own `shift` is its received copy of that level, set by the `.shift` command and sent afresh after a loss, and stays | S | 1 |
| U9 | `xz/src/deck/lights/root.zig:57`; `xz/src/deck/threads/Controls.zig:123, 234, 286`; `xz/src/deck/threads/Draw.zig:91, 222, 224, 307` | "dark" is eight flags across two threads: `Lights.dark`, the controls' published `Said.dark`, each jog's `dark_written`, `screen_seen.dark`; the draw thread's `dark`, `asleep`, its published `Said.dark` and a local | One state of the machine, published | S | 1 |
| U10 | `xz/src/deck/threads/Controls.zig:590, 612, 763` | A deck's report is read three times a tick, each read free to see another turn | One read a wake | S | 1 |
| U11 | `xz/src/deck/threads/Controls.zig:264-267, 294-300, 608-630, 866` | QUANTIZE and tempo range, the deck's own, are mirrored by waiting two ticks after the key | The deck says the row it took on a ring of its own to the controls: transitions with the turn's time, the report staying the levels | M | 2 |
| U12 | `xz/src/deck/control/step.zig:184-187`; `xz/src/deck/machine/root.zig:202-205`; `xz/src/deck/disk/volume.zig:145-148`; `xz/zbuild/target.zig:18` | Three fixed lists are added to unchecked. One more than a list holds is a safety panic that ends the program: every deck build keeps the safety checks | A bound checked at compile time for each input | S | 1 |
| U13 | `xz/src/deck/threads/Controls.zig:966-974` | A load or an eject refused by a full disk ring is counted and otherwise lost; a browse is told | Each refusal is an input | S | 1 |
| U14 | `desktop/src/app/App.zig:1-4`; `desktop/src/app/State.zig:1-4`; `desktop/platforms/macos/Bridge.zig:111-115`; `desktop/platforms/macos/App/ContentView.swift:66, 151, 162, 208` | The desktop has one owner and published sections, the right shape, but no model in common: selection and menus are the window's, input is text lines, sentences are composed in two languages | The same model and inputs over the bridge | L | 8 |
| U15 | `core/src/scene.zig:25-45`; `core/src/scene/layout.zig:5` on; `core/src/scene/decks.zig:28, 54`, `core/src/scene/menu.zig:23-37`, `core/src/scene/browser.zig:27` | The scene is the XDJ-XZ's screen: two decks, left and right, forty layout numbers, one face. Its models hold slices, so none crosses the desktop's bridge | Stated as the controller's screen; fixed models in `ui` | M | 3 |
| U16 | `xz/src/deck/threads/Draw.zig:218-219, 449` | The menu's rows are formatted again every frame while it is open | On the model's generation | S | 3 |
| U17 | `xz/src/deck/threads/deck.zig:465-471`; `xz/src/deck/engine/report.zig:172-175, 188-189, 242-245`; `xz/src/deck/app/lifecycle.zig:597`; `core/src/deck/model.zig:439-443, 460-461` | A press the deck's state refuses is counted and nothing says why, on the screen or in the status: one deck of the unit stood at 495 after about 2 h 40 min of use. The status line's "starts" and "stops" count only those made at once, and read as nothing played | The deck says the refusal and its reason in its message; the controls thread counts by reason and the model marks the deck's panel. The line's names are the deck's to change | S | 2 |

## Settings

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| S1 | `core/src/constants.zig:257, 260`; `core/src/config_file.zig:19`; `xz/src/deck/disk/preferences.zig:48-49` | The file is `deck.conf` at the drive's root; nothing on the controller uses the dot folder | `.zlktr/settings.conf` | S | 2 |
| S2 | `xz/src/deck/disk/preferences.zig:343-349, 452-453` | With two drives present at one look USB 1's file wins; when they mount at different looks the first mounted with a file wins. The other is never read; no primary is defined | The primary rule of [settings-store.md](spec/settings-store.md) | M | 2 |
| S3 | `xz/src/deck/control/step.zig:421-426`; `xz/src/deck/disk/preferences.zig:289-293, 350-368` | A drive's file is applied only if no setting was changed since the start (a menu row, QUANTIZE, TEMPO RANGE, a knob's value); otherwise it is ignored and overwritten at the next look, or 5 s after that change. One such change before a drive goes in destroys that drive's settings | A primary's file always applies; a drive is written only after a change made while it is primary | M | 2 |
| S4 | `xz/src/deck/disk/preferences.zig:198-208, 303-311`; `xz/src/deck/threads/Disk.zig:898-906`; `xz/src/deck/app/lifecycle.zig:536-539` | The keeper says of each drive whether its save went, failed, met a full drive or a read-only one, and the disk thread publishes it. Its one reader on the way to the screen leaves it out: the screen says nothing, and a failure is logged and tried again at the next change | The store's state in the model, shown in the menu | S | 2 |
| S5 | `xz/src/deck/config.zig:750`; `xz/src/deck/disk/preferences.zig:273, 355` | A change is saved 5,000 ms after the last | 1,000 ms, with a most of 5,000 | S | 2 |
| S6 | `core/src/settings.zig:56-87`; `xz/src/deck/disk/preferences.zig:54-64, 67-113, 117-128, 133-167`; `xz/src/deck/links/mixer_frame.zig` (`Settings`); `core/src/deck/model.zig:431-433` | A setting has a row in Core and then a field, a default, a mapping each way and assertions in the controller: a mixer setting is declared in six places, and a deck's times are 16 bits beside the table's 32 | `Settings.Values` is the one held value; the frame and the model read it | L | 2 |
| S11 | `core/src/settings.zig:35-44` | A row has no tab and nothing says which device it means something to | `tab` and `applies` | S | 2 |
| S12 | `xz/src/deck/disk/preferences.zig:210-469` | The keeper (read at mount, the wait, the write, a pull) is portable and lives in the controller | To Core, over a count of volumes | M | 2 |
| S13 | `core/src/settings.zig:56-87` | No row for a brightness, a pointer or the on-screen keyboard | The rows of [settings-store.md](spec/settings-store.md) | S | 2; acted on in 4, 5, 6 |

## The library in the dot folder

| # | Where | Finding | Remedy | Step |
|---|---|---|---|---|
| F1 | `core/src/constants.zig:256-259`; `core/docs/spec/drive.md:8-15`; `core/src/library/connection.zig:100-124, 195-199` | The folder, the database and `incoming` have names in Core and a proposed layout: the database, its journal, packs, `incoming/`. Core makes and opens a database and checks its schema's version | Kept | |
| F2 | `xz/src/deck/disk/browser.zig:421`; `xz/src/deck/disk/Loader.zig:552-554`; `desktop/src/app/net/Serve.zig:311` | No program makes the folder or reads or writes anything in it: the controller browses a drive by folder and the desktop serves a folder it shares. `constants.drive.directory` has no user | The library's plan | the library's |
| F3 | `core/docs/library-development.md:46`; `core/docs/spec/drive.md:78-79` | What says what a drive is (its identity, the layout's version, who prepared it) is named by the library's plan, `.zlktr/drive.conf`, and listed among the files written whole; no constant, no code and no file yet | `drive.conf`, the library's plan's, used by [settings-store.md](spec/settings-store.md) | the library's |
| F4 | `xz/src/deck/threads/Disk.zig:433-462`; `xz/src/deck/disk/Loader.zig:552-561`; `core/docs/library-development.md:43` | A play of a desktop's file is reported to the desktop, which keeps a log. A play of a stick's file makes nothing: a controller writes no library to a drive, and the log the library's plan names for it is not built | A log on the drive written by the deck, the library's plan | the library's |

## Drawing

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| R1 | `xz/src/deck/threads/Draw.zig:311-357`; `xz/src/deck/display/xdj_xz/Display.zig:195-258`; `xz/src/deck/display/xdj_xz/kms/Card.zig:355-379` | The lit screen is drawn on the display's page-flip event, read from the card. No heap, lock or log on the frame's path. Sound | Kept | | |
| R2 | `xz/src/deck/threads/Draw.zig:299-301, 333-337, 358-362`; `xz/src/deck/config.zig:139`; `linux/arch/arm/boot/dts/nxp/imx/imx6q-xdj-xz.dts:161-169` | A free-running 32.5 ms watch: about 31 wakes a second that find frames shown | Liveness judged at the main beat from the frame count | S | 1 |
| R4 | `xz/src/deck/threads/Draw.zig:313-317, 394-459`; `core/src/draw/pace.zig:36-39` | Every refresh rebuilds the list, every vertex and the stream and paints 800 by 480, changed or not; a frame cannot be skipped because the last frame's flip is the only wake | A vertical-blank event as the idle wake; a frame built only when what is drawn would differ | M | 7 |
| R6 | `xz/src/deck/display/xdj_xz/Display.zig:70-91, 144` | Only the largest times since the open are kept; no usual cost of a frame is known | A largest a beat that resets | S | 1 |
| R7 | `xz/src/deck/lights/Backlight.zig:53-62`; `xz/src/deck/threads/Draw.zig:398, 472-475` | The backlight's file is opened, written and closed inside a frame | Kept open; written after the frame is given | S | 6 |
| R8 | `xz/src/deck/threads/Draw.zig:405-411, 434-440, 499-505, 515-521, 530-536`; `xz/src/deck/threads/Controls.zig:683-688, 746-751, 754-760, 773-779, 789-791`; `core/src/rt.zig:7-10` | "Generation seen, read, keep" is written out four times | One reader in Core's `rt` | S | 1 |
| R9 | `xz/src/deck/display/xdj_xz/Painter.zig:42-43, 50`; `core/src/scene/screen.zig:18-20`; `xz/src/deck/display/xdj_xz/Display.zig:228-231` | The painter's 448, 1,600 and 4 restate the scene's sums by hand | Derived from the list's type | S | 1 |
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
| L5 | `Controls.zig:381, 414-417`; `config.zig:384` | A 10 ms tick for ever: 100 wakes a second, most finding nothing | A timer to the nearest thing due, none when nothing is | M | 3 |
| L7 | `xz/src/deck/links/Reader.zig:15-16, 64-65`; `xz/src/deck/links/control_map.zig:381, 393, 401-402`; `deck.zig:560` | A reply's sequence is followed three times and its check made twice, the driver's being the authority | The reader says a gap with the record | S | 1 |
| L9 | `Controls.zig:644-645` (every tick, 10 ms), `:669` with `config.zig:389` (touch, 1,000 ms); `deck.zig:580-585` with `config.zig:281` (jog, 1,000 ms) | A node that went away is opened again by trying, every 10 ms, 1 s and 1 s | The uevent | S | 4 |
| L11 | `lifecycle.zig:170-175`; `xz/src/os/sched.zig:46-51`; `xz/src/deck/app/Thread.zig:119` | Memory is locked once, before any thread: stacks and io_uring rings come after and are present but not locked. The unit has no swap | Each stack locked after its touch | S | 1 |
| L12 | `xz/src/deck/threads/deck_phase.zig:67-88` | A sticky atomic byte between the controls and a deck: a fourth way to share, outside [realtime.md](spec/realtime.md)'s two | Carried by the deck's messages | S | 2 |
| L13 | `linux/xz/docs/mculink/status.toml:188-192` (`mculink.gated-pace`, state `todo`); `xz/docs/mculink/spec/README.md:94, 162-204`; `xz/src/board/links.zig:29-30` | The mixer's and jogs' transfers run back to back, 2,231 and 1,548 to 1,672 a second; a period a link is proposed | The kernel project's; the interface needs each control's change within one audio turn and no more | | the kernel's |

## Lights and brightness

| # | Where | Finding | Remedy | Size | Step |
|---|---|---|---|---|---|
| G1 | `xz/src/deck/lights/root.zig` | One lights module, `Lights`, owned by the controls thread, holds each deck's rule, the levels and the stop's dark, and says a jog's header fields and the mixer's buttons' level. Outside it: the erp controller's lights are set by nothing, twelve LEDs nobody drives, the backlight is the draw thread's, no setting feeds a level, and a jog's lights go out in frames written at the tick's rate | The rest into the module: the erp controller's block, the LEDs and the backlight as its carriers; levels from settings; each written on change | L | 6 |
| G2 | `Controls.zig:762-770` (in `viewJogs`, run at the start and on each tick) | The four lights are a function of Core's view and an event's time; they are fed by 10 ms samples of the deck's report, so a change shorter than a tick is never seen | The deck says its lights with the time they change, on the same ring as U11 | M | 2 |
| G3 | `xz/src/deck/lights/root.zig:10-12`; `xz/src/deck/lights/deck_block.zig:16`; `Link.zig:194-203` | Both decks' panel and pad lights are the fixed block the driver sends; the program sets none though the call exists | The program's own lights by that call | with G1 | 6 |
| G4 | `linux/drivers/misc/mculink/link.zig:127-128, 259`; `linux/drivers/misc/mculink/dev.c:155-160`; task `mculink.light-level` `todo` (`status.toml:202-204`) | The decks' lights' level is fixed in the driver and in no call | A field of the state call, of the two levels the firmware has in effect | S, the kernel's | 6 |
| G5 | `linux/arch/arm/boot/dts/nxp/imx/imx6q-xdj-xz.dts:192-266` (twelve `gpio-leds`, `xz:quantize` to `xz:load2`); `xz/src/deck/lights/root.zig:16-17` | Twelve key lights (QUANTIZE, USB 1 and 2, LOAD 1 and 2, BROWSE, TAG LIST, INFO, MENU and others) are LED-class devices on plain output pins, on or off, with no user | Driven by the lights module; they cannot dim as wired | S | 6 |
| G6 | `xz/src/deck/lights/Backlight.zig` | The panel's backlight is written 0 at the stop, and the share 89 of 248 of the driver's most at a start that finds 0; no other level is set. The kernel's tree gives the driver the two ends, 3,300 and 0, so every value between is a level | `display.brightness`, in steps over the whole range | S | 6 |
| G7 | `xz/src/deck/lights/root.zig` (`Levels`); `xz/src/deck/config.zig` (`lights.levels`) | A jog's key lights' level, its display's and ring's, and the mixer section's buttons' are fields of the lights module, each defaulted to the value the recorded frames carry; nothing sets them | From settings | S | 6 |
| G8 | `linux/drivers/misc/mculink/link.zig:106, 136-137`; `xz/docs/components/deck/foundation-plan.md:285` | The program and the kernel's specification state a deck's light block as twelve colour lights of four bytes, from the firmware's analysis. "48 levels" stands in the driver's own comment, and the deck's foundation plan still records the disagreement | The comment and the plan's sentence put right; the unit's look confirms the block (ZLKTR-XZ's `links.md`, "What a look at the unit confirms") | S | 0 |
| G9 | `core/src/deck/lights.zig:34-40, 102-110` | The lights' rule is four booleans with no level | A table of named lights, each off, on or blinking, with the level a setting's | M | 6 |

One brightness reaches five carriers in four forms: the decks' controller's level field,
each jog's three fields, the mixer's two bits, the backlight's level, and twelve LEDs that
are on or off and so cannot follow it. Based on the firmware's analysis a jog's key lights have two levels in effect, its
ring three and its display five.

## Names

| # | Name | Is | Proposed | Step |
|---|---|---|---|---|
| N1 | "the power controller", in prose | The node, the tree's label, the calls and every identifier are `erp`. Comments in 15 files of `xz/src` and the kernel's link specification, with its file `power-controller.md`, still name it by the smaller of its jobs: of its reply's 28 meaningful bytes 24 are deck controls, and of its frame's 110 bytes with a meaning 104 are lights | the erp controller, described as the decks' and power controller | 6 |
| N2 | `Link.outputs`, `OutputsState`, `Controls.Outputs { down, up }`, the machine's `.outputs` effect | One bit that asks the mute's release; "down" closes nothing. The driver's calls are named for the mute (`MCULINK_IOC_MUTE`) | mute release | 6 |
| N3 | `xz/src/os/power.zig` | The kernel's reboot and power-off call | `os/reboot.zig` | 6 |
| N4 | `erp_second_key_byte` | The standby key; the control it reads is `.standby` | `standby_key_byte` | 6 |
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
| T4 | The pairing | `ninep.pairs.View`; `scene.pairing.Pairing` | One | 8 |
| T5 | Bounded text | `text.Text` is Core's and the desktop's. A bare array and length remain in two Core types and in several of the controller's (a peer's name, three paths) | `text.Text` for those | the library's |
| T6 | A browser's row | `browser.Row` and `browser.Page` are Core's, the scene's and the controller's; `listing.Window.Row` remains as the listing's own | One row | the library's |
| T7 | A time | `units.MonoNs`; bare nanoseconds in three scene types; milliseconds in the lights | `MonoNs` for a moment | 3 |
| T8 | A network | the desktop's `State.Network`; the controller's `info.Network`; nothing in Core | One, with T3 | 8 |

## Numbers outside their one place

| # | Where | Finding | Step |
|---|---|---|---|
| K1 | `config.zig:94` (`pairing_said_ms` 3,000), `:115` (`blink_frames` 15), `:416-417` (`overlay_hide_ms` 1,500, `overlay_pop_ms` 150), `:750` (`write_after_ms` 5,000) | The pairing's said time, the blink, the overlay's times and the save's wait are the interface's, not the machine's | 3 |
| K2 | `config.zig:845-850`; `xz/src/deck/threads/Net.zig:80`; `core/src/constants.zig:305` | `prove_within_ms` restates Core's `code_life_ns` | 1 |
| K4 | `xz/src/deck/config.zig`, the kernel's tree, the loader's tree | The backlight's default in three places and two forms: the program's share 89 of 248, the loader's tree `<248 0>` with default 89, the kernel's tree `<3300 0>` with default 1184 | 6 |
| K5 | `xz/src/deck/config.zig` | The blink is counted in frames "at 60 a second"; the panel is 61.58 Hz by its timing | 3 |
| K6 | `deck.zig:100` (`ring_entries = 2`); `lifecycle.zig:88, 91, 148` (`in_place_ns` 5 s, `look_ns` 50 ms, `ring_entries = 4`); `Controls.zig:267` (`kept_ticks = 2`); the controls thread's ring size is in `config.zig`; also `xz/src/deck/threads/Draw.zig:157` | Ring sizes and waits outside `config.zig` | 1 |

## Justified only by another program

The rule is that a design is argued from what the hardware supports, a measurement on the
unit and the firmware's analysis. These are argued from the program the unit shipped with.

| # | Where | Value | Argued instead from | Step |
|---|---|---|---|---|
| X1 | `config.zig:419-423` | four jog frames a tick | L3 | 6 |
| X2 | `config.zig:440-458`; `core/src/deck/lights.zig:10-12` | the lights' blink times | they are choices; said so | 1 |
| X3 | `core/src/settings.zig:65-71` | `jog.display`'s and the mixer's defaults | the owner's choice; the mixer's own values at its start | 1 |
| X4 | `xz/src/deck/links/mixer_frame.zig` (`as_recorded`), `xz/src/deck/links/jog_display.zig` | the mixer's frame is made from named fields, and those nobody sets are sent as the unit had them when the stock program's frame was recorded, which a test holds it to; the jog's records carry fields "as captured" | each field the firmware reads from a setting or a stated default, the rest zero | 6 |
| X5 | `xz/src/deck/links/control_map.zig` | the map is stated from the controllers' firmware analysis, the stock host's reading in agreement. On the stock host's code alone, or not yet pressed at the unit: the mixer's standby and test-mode rows, REV, USB STOP, TRACK MARK | a press at the unit (ZLKTR-XZ's `links.md`, "What a look at the unit confirms") | 0 |
| X6 | `config.zig:21`; `config.zig:248-269` | the panel's mode; jog constants | the unit's measured timing; the encoder's counts | 1 |
| X7 | `linux/xz/docs/mculink/spec/README.md:61, 91, 139` | the decks' controller polled every 2 ms, as the other program did | the controller's own tick and what a key's delay may be; the kernel's, with L13 | the kernel's |

## Stale against the code

| # | Where | Says | Is | Step |
|---|---|---|---|---|
| D2 | `core/docs/spec/scene.md:87-103` against `core/src/scene/` | the menu's meaning and the screen's model stay the controller's; the move to Core is to come | the scene is in Core; this audit's remedy moves the meaning too | 1 |
| D4 | `core/docs/spec/model.md:41, 314` | a `browse.hide` row; the settings table "the deck's" | no such row; Core's | 1 |
| D5 | `core/docs/spec/device-state.md:3`; `core/src/model/device.zig:17-30` | nothing in code | `model/device.zig` exists, with another shape | 1 |
| D7 | `xz/docs/components/deck/spec/controls.md:346-350, 356, 360, 377, 595, 599` | the tick's input, the effects, `stop_within_ms`, the held loop keys, SLIP and QUANTIZE in `Said`, the files' lengths | none as the code is | 1 |
| D10 | `xz/docs/components/deck/state-audit.md:110` | a surface proposal never built | an unlanded branch, replaced by this audit's plan | 1 |
| D12 | `core/docs/spec/scene.md:12`, `xz/docs/components/deck/spec/screen.md:593` | "standby" | the stop's dark step, never undone | 1 |
| D13 | `preferences.zig:8-10, 342-349`; `xz/docs/components/deck/spec/files.md:529` | USB 1 first | so only for drives present at one look, S2 | 2 |

## Counted and never read, or never reached

| # | Where | What | Step |
|---|---|---|---|
| Z3 | `control_map.zig:382-385, 394, 397`; read only at `:486-556` (tests) | `ok`, `bad_check` | 1 |
| Z4 | `xz/src/deck/links/touch.zig:32, 69`; `Controls.zig:534-537` | a report's pressure | 1 |
| Z5 | `xz/src/deck/links/record.zig:38-40, 47`; `linux/drivers/misc/mculink/link.zig:337, 348` | `ready_timeout`, a reason the driver retired | 1 |
| Z6 | `deck.zig:526`; `record.zig:88` | a length check the reader it calls already made | 1 |
| Z7 | `xz/src/deck/links/Link.zig` (`ErpState`, `erpSet`) | the state type and its one call, a probe's only: the lights module names the block's layout from the type and sets nothing with it | 6 |

## Two ways to one end

Each is one thing done or held twice across the projects, for a decision.

| # | Two ways | | Closed by |
|---|---|---|---|
| B2 | When a setting is saved | the controller, 5 s after; the desktop, at once | S5 |
| B3 | Input | the controller's typed inputs to a pure step; the desktop's text lines to an owner with effects inline | U14, step 8 |
| B5 | A view of a deck for a display | the screen's model and the jog's view (R10) | R10, the deck's plan |
| B6 | Who sets a setting | the menu through the step; a deck through its own key, mirrored back (U11) | U11, step 2 |
| B7 | Finding a device that came back | uevents for drives; timed retries for links and touch (L9) | L9, step 4 |
| B8 | Telling a thread to stop | a counter each thread waits on; the draw thread waits on its own while the panel is dark, and while lit looks at a flag once a turn | the idle wake in step 7 |
| B9 | Plans for this surface | ZLKTR-XZ's foundation plan (its stages 2 and 4), Core's deck transport and library's plan, and this audit's plan: four documents order work on the controls thread, the step, the lights and a drive's transfers | the plan's decision 12 |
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
