# The interface: order of work

**Proposed; awaiting the owner's decisions below.** The work that takes the projects from
what [the audit](ui-audit.md) found to the contracts in [spec/ui.md](spec/ui.md),
[spec/settings-store.md](spec/settings-store.md) and ZLKTR-XZ's
`docs/components/deck/spec/surface.md`. The base comes first: steps 1 to 3 add no feature
and leave one holder of each state, so that settings, a keyboard and a pointer are built
once, on Core. It replaces ZLKTR-XZ's earlier, unlanded surface proposal, whose three
seams (in, the step, out) it keeps.

## Decisions for the owner

Each has a recommendation the contracts are written to, and the other choice. A different
answer changes the rows named.

| # | Decision | Recommended | The other choice | Changes |
|---|---|---|---|---|
| 1 | The dot folder's name | `.zlktr`, as `constants.drive.directory` has it | another name | the constant |
| 2 | Which drive is primary | USB 1 while it holds a present drive, else USB 2; a drive arriving in USB 1 becomes primary at once | the first drive present, kept until it leaves | [settings-store.md](spec/settings-store.md#the-primary-drive) |
| 3 | Settings with no drive in | in force in memory, lost at a restart; nothing is written to the controller's own storage | a copy on the controller's flash, which every change would write | "With no drive" |
| 4 | "Saved immediately" | applied in the same step; written 1 s after the last change and at most 5 s after the first, without the wait at an eject or a stop; never a prompt | a write a change: twenty writes of three syncs each for one control turned, on the link both drives and a playing deck share | `constants.settings` |
| 5 | The primary pulled | with no other drive in, the settings in force stay. With the other socket's drive in, that drive becomes primary and its file applies: a changeover | the defaults in the first case; nothing applied in the second | the primary's table |
| 6 | A drive that becomes primary with a file | its values replace those in force, whatever was changed before. Today, after any settings change, such a drive is ignored and then overwritten | the settings in force win and are written to it | the primary's table |
| 7 | Brightness and pointer rows | travel on the DJ's drive like every row, as levels each device maps | kept for one controller, which needs a store on it (decision 3) | "The rows added" |
| 8 | A name in a file that the program does not know | passed over, kept and written back with every comment, after the table's rows; the rest applies | the whole file refused, as today | the codec |
| 9 | `deck.conf` at a drive's root | not read; the development drives are moved by hand | read once when the new file is absent, code kept for a file no released program wrote | none |
| 10 | The controller called power. **Decided: `erp`** | renamed `/dev/mcu-erp`, the schematic's and the emulator's name for it, and described everywhere as the decks' and power controller; the outputs call named mute release; in the kernel change that adds the light level | `mcu-decks`, which describes more and hides the supply's role; or no rename | audit, Names |
| 11 | The hotkeys | the table in [spec/ui.md](spec/ui.md#actions), as first values: a subset of keys, the arrows, enter, escape, tab, the letters and figures for text and the few bound to actions. A key outside the table does nothing, whatever a keyboard has | the owner's own table | `ui.keys` |
| 12 | This plan and the deck's transport proposal both rework the controls thread and the step | steps 1 and 2 land first: they shrink those files and move no deck behaviour. The transport's Core-only work goes on beside them; its bindings on the controller build on the split of step 3. If both are started on one file, the second to land rebases | the transport work first, this plan rebased on it | the order below |
| 13 | The two programs' ports, 564 and 5640 | one number in Core at or above 1024, which an unprivileged process can bind | two numbers, with the reason stated | `constants` |
| 14 | A controller writing to a drive nobody prepared | at the first change made while it is primary it makes `.zlktr/` and `settings.conf` there, and nothing else | a controller saves only to a drive a desktop prepared | "The files" |
| 15 | A settings file with a mistake in it | never written over: the settings in force stay, the menu says the line and why, and nothing is saved to that drive until the file is put right | the file replaced at the next change | the primary's table |
| 16 | How far brightness reaches | the panel continuously, by a slider on the settings screen, over the widest range the backlight trial shows the part to accept, each jog display in five, the keys' and pads' lights in two. Twelve key lights are wired on or off and cannot dim | a third lights level if a sitting shows every controller has one | "The rows added" |
| 17 | The table's system class | removed with its file; a venue's pinned setting, deferred, gets a refusal of its own | kept, unused | "What this replaces" |

## Blockers and gaps

| | What | Blocks | Cleared by |
|---|---|---|---|
| 1 | Nothing in the audit was built or run | every finding marked as read and not seen; every measurement below | the checks each step names |
| 2 | The decks' lights' level is fixed in the driver, and what each of its four values lights is not known | `lights.brightness` on the decks' panel | the kernel's task `mculink.light-level` (recorded at the kernel project's `ed23ff3e`, as are the others named here, later than the kernel this tree pins); a new kernel key; a sitting |
| 3 | A deck's light block is described two ways, and no value of a level field has been looked at | the lights' table | one sitting: each byte lit alone, each level set alone |
| 4 | The emulator has a keyboard and a pointer as two devices, shown by the kernel's cases `usb.keyboard` and `usb.pointer`; one device with several interfaces, as the keyboard with a pointer built in is on the unit, is not modelled | a machine test of a node that has keys and none the key table maps | a host test of the opening rule with made capability bits; the unit |
| 5 | A save's place among a drive's reads is the deck's transport proposal's, unlanded | the save's ordering beside a track that fills as it plays | that proposal; until then a save waits for a load, as today |
| 6 | A vertical-blank event without a flip is available by the display driver's source (its CRTC raises the core's vertical blank from the end-of-frame interrupt); not run, and the emulator's display model is not shown to raise that interrupt | step 7's machine test | the emulator, then the unit |
| 7 | The deck's controls' vocabulary is the XDJ-XZ's byte map | a hotkey for a deck's control | the deck's plan |
| 8 | The library's plan is unlanded; `drive.conf`, the one row type and the search are its | the layout version; the browser's move; the first text field | that plan's acceptance |
| 9 | A save beside two playing decks is unmeasured | decision 4's numbers | the unit |
| 10 | Two faults read from the code and not seen: old replies taken as key presses at an open (confirmed in the driver, the kernel's task `mculink.open-queue`); a blocking read on the display's card after an error | nothing; each is a defect to show with a failing test | step 1 |
| 11 | A written frame that replaces one still waiting conflicts with the node's rule that each written frame goes out once in order, which a paced send of artwork relies on | the lights' and the jog's face's "last written stands" | a write that says which it is: the kernel's task `mculink.write-replace`, with the deck's work |
| 12 | Twelve key lights cannot dim as wired | nothing; a limit | none |

The kernel's four changes this plan waits on (the queue emptied at an open, the lights' level, a write that replaces, the name `erp`) are specified, not built, as rows 1, 4, 5 and 6 of the kernel's link specification's "Changes proposed to the driver, and who agrees".

## What this plan takes from the build and the emulator

| | |
|---|---|
| A keyboard and a pointer on the emulator | QEMU's own devices behind the modelled hub, driven over the monitor (xz-emu's `docs/interface.md`); the kernel's cases `usb.keyboard` and `usb.pointer` show them. One device with several interfaces is not modelled |
| Kernel work from a worktree | the umbrella's DEVELOPMENT.md, "Kernel work in a worktree" (umbrella `d3cb956`): this plan's steps and cases need nothing its seven rows change, and rely on its row 6 (a pinned download taken from the build store by its hash first, refused on a wrong hash) and row 5 (a worktree's own Services) |
| Runs that assert a time | the same section's rows 8 to 10 (proposed): a timed run starts only under the load limit and holds the emulator alone. Of this plan's machine cases, timed: step 4's pointer rate (at most 63 motion steps a second) and step 7's display cases (the frame rate with a deck playing, no frame with nothing changed). Not timed: the kernel's `usb.keyboard` and `usb.pointer`, which assert order and content with windows far longer than their sends; the keeper's waits, which are host tests on a made clock |

## Steps

Each lands by itself with every test passing; a defect shown by a failing test lands with
its repair, or, where the repair is another project's, with the test marked as waiting on it. A step names the projects it touches and the
audit's findings it closes. "Checks" are the narrowest that show it.

### 0. Decide and measure

| Work | Closes |
|---|---|
| The decisions above; the dot folder's question given its text | D1, K3, F5 |
| One sitting at the unit, light writes only: a deck's light block a byte at a time; a jog's, the mixer's and the panel's levels; the candidate key rows pressed | G8, X5, blocker 3 |
| The emulator: a keyboard and a pointer on the hub | I9 |

### 1. The base, with no behaviour changed

ZLKTR-XZ's code, and the documents of Core and ZLKTR-XZ, in small landings. Nothing a hand
or an eye can tell. The deck's work reviews each change to a file both use.

| Work | Closes | Checks |
|---|---|---|
| The documents brought to the code; values argued from another program argued from the hardware or said to be choices | D2 to D10, D12, X2, X3, X6 | links |
| Counters that nothing reads published or removed; the second check and the three sequences made one; the lights' rule kept only for a test removed | L6, L7, Z1 to Z6, Z8, Z9 | the links' tests |
| Bounds: the three effects lists checked at compile time; a refused load or eject told; stacks locked; ring sizes into `config.zig` | U12, U13, L11, K2, K6 | the step's tests |
| The draw thread: an eventfd for stop and dark; liveness at the main beat; the card non-blocking; a cost a beat | R2, R3, R5, R6, R8, R9 | the display area |
| The controls thread: one read of a report a wake; SHIFT and dark held once; link states by the node's event | U8, U9, U10, L4 | the links and far areas |
| Lost uevents; the event's own time; the input event's layout in `os` | I3, I5, I8 | the drive area |
| Old replies at an open: a failing case, for the kernel's fix | L8 | a machine case |

### 2. One settings value

Core, then ZLKTR-XZ.

| Work | Closes | Checks |
|---|---|---|
| Core: the line reader apart from the binder; unknown lines passed over and kept; `tab`, `applies`, `Values.changed`; the class removed; the names and waits in `constants`; the rows added | S7, S8, S9, S11, S13 | the codec's vectors |
| Core: the menu's tabs and rows from the table | U1 | Core's tests |
| ZLKTR-XZ: `Values` held once by the step; the frames and the screen read it; `Preferences`, the row enums and the hand-written words removed | S6, T1, T2 | the step's and the screen's tests |
| Core and ZLKTR-XZ, the deck's work: one ring a deck up to the controls, carrying a row the deck took, its lights with their time, its phase and an event refused; the two-tick mirror and the sticky byte removed | U11, G2, L12, B6 | the deck's tests |
| Core: the keeper, with the primary rule, the store's state and the new waits; the file in the dot folder; the store's state in the menu's header as the menu is today | S1 to S5, S12, D13 | the keeper's tests; the drive area |

The rule for a newer layout lands with the library's `drive.conf`; until then every drive
is this layout.

### 3. The model in Core

Core, then ZLKTR-XZ.

| Work | Closes | Checks |
|---|---|---|
| Core: `ui.Model`, `ui.Input`, `ui.step`, `ui.Effect`, with their C declarations; one hit function; one text type; the interface's times in `constants.ui` | U2, U3, U4, U15, I6, I7, T5, T7, K1, K5 | Core's tests, host and 32-bit |
| ZLKTR-XZ: the step's interface half replaced by `ui.step`; the map made the only file with bytes | U2, I6 | the far area |
| The controls thread as values with one turn each; the model published on change, status apart | U6, U7, U16, N7 | the display area |
| The browser's summary to the step, its rows to the display | U5 | the drive area |
| The tick replaced by a timer to the next thing due | L5 | wakes a second on INFO |

### 4. A keyboard and a pointer

ZLKTR-XZ, on step 3.

| Work | Closes | Checks |
|---|---|---|
| Devices found by capability at start and by uevent; levels read afresh after a loss | I1, I2, I4, L9, B7 | a machine case: plugged, pulled, plugged |
| Keys and motion to `ui.Input`; the cursor and the marks drawn; `pointer.speed` | I1 | a key, a motion and a click to a picture |
| Both attached while two decks play | | the unit, the decks' counters and publications a second |

### 5. Text and the on-screen keyboard

Core and ZLKTR-XZ.

| Work | Checks |
|---|---|
| The text field, the keyboard's layer, `keyboard.onscreen` | Core's tests; a picture a mode, on a field made for the test |
| The library's search as the first field | with the library's plan (blocker 8) |

### 6. Lights, levels, the jogs' output and the names

The kernel project, the emulator, Core, ZLKTR-XZ. The kernel's part is one landing with one
key: the light level and the names together.

| Work | Closes | Checks |
|---|---|---|
| The kernel and the emulator: the light level in the state call; the node, the calls and their documents renamed | G4, N1, N2, N6 | the kernel's cases |
| Core: the lights as a table of named lights with a level | G9 | Core's tests |
| ZLKTR-XZ: the lights module, the one writer of every carrier; the LEDs; the backlight's levels; the mixer's frame from fields; the names | G1, G3, G5 to G7, L10, R7, X4, K4, Z7, N3 to N5 | the emulator's lights read by the runner; the unit looked at |
| A jog written when its view changed or a fragment is owed | L3, X1 | frames a second on INFO before and after; the display looked at on the unit |
| `display.brightness`, `jog.brightness`, `lights.brightness` acted on | S13 | a level a picture; the unit |

### 7. A frame only when something changed

ZLKTR-XZ and Core's `draw.pace`.

| Work | Closes | Checks |
|---|---|---|
| A vertical-blank event as the idle wake; a frame built when what is drawn would differ | R4, R11, B8 | the display area: the rate with a deck playing unchanged, no frame painted with nothing changed |

### 8. The desktop on the same model

ZLKTR-Desktop, after step 3.

| Work | Closes | Checks |
|---|---|---|
| The model copied out whole with its generation; inputs as records, stamped by the bridge; a pointer as a place | U14, B3 | one recorded sequence replayed by both programs |
| Its own file through Core's line reader, never written over when it could not be read; a drive's settings edited through the table | S10, B1, B2 | the desktop's tests |
| One device, pairing and network view, its C declaration Core's | T3, T4, T8, B4 | the desktop's tests |
| One call that builds a frame's list into the window's buffer; a view that paints it, for everything a controller also shows. Native controls stay for what is the desktop's alone | | a picture |

## Findings closed elsewhere

| Finding | By |
|---|---|
| R10, B5: one view of a deck for a display | the deck's plan |
| T6: one row for a list | the library's plan |
| U5, I3, Z1, Z2: in a step above and in the library's plan as well | whichever lands first; the other drops its row |
| L13, X7: the links' pacing | the kernel's task `mculink.gated-pace` |
| D11: the kernel's specification | the kernel project's, with its task `mculink.node-names` |
| R12: a wake from dark | the standby design |
| B9: five proposals over the same files | decision 12, and this plan replacing the earlier surface proposal |
| The library's database and meta information in the dot folder (audit, "The library in the dot folder") | the library's plan |

## What each line of work owns

| Work | Owns | This plan asks of it |
|---|---|---|
| The surface (this plan) | the links' readers and the decoder's mechanism, the input devices, the controls thread's wait and timer, the machine, the jogs' output's sender, `ui.Model` and its step, the lights' value | a review by the deck's work of each change to a file both use |
| The deck | the deck's model and its controls' meaning, the deck's thread, the deck's controls' half of the step and its holds, the map's rows that name a deck's keys, the jog's view, the lights' rule, the deck's messages up | the ring up to the controls; a review of steps 1 and 2 before they land; the controls' vocabulary in Core |
| The library | the listing, its rows, the drive's layout and `drive.conf`, the database | the layout version; the one row; the search's field |
| The kernel | the driver, the board tree, the links' specification and their pacing | the light level; the rename; the queue at an open; a write that replaces |
| The loader and standby | the loader's display, the standby design | the sitting for the lights; a wake's design |
| The desktop | its shell and bridge | step 8 |

## Done when

The audit's verdict table reads "met" in every row, by a test or a recorded measurement
named beside it.
