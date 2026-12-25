# The interface: order of work

**Proposed; awaiting the owner's decisions below.** The work that takes the projects from
what [the audit](ui-audit.md) found to the contracts in [spec/ui.md](spec/ui.md),
[spec/settings-store.md](spec/settings-store.md) and ZLKTR-XZ's
`docs/components/deck/spec/surface.md`. The base comes first: steps 1 to 3 add no feature
and leave one holder of each state, so that settings, a keyboard and a pointer are built
once, on Core. It replaces ZLKTR-XZ's `wip/surface-api-plan`, whose three seams (in, the
step, out) it keeps.

## Decisions for the owner

Each has a recommendation the contracts are written to. A different answer changes the
rows named.

| # | Decision | Recommended | Changes |
|---|---|---|---|
| 1 | The dot folder's name | `.zlktr`, as `constants.drive.directory` has it | the constant |
| 2 | Which drive is primary | USB 1 while it holds a drive, else USB 2; a drive arriving in USB 1 becomes primary at once. The other choice is the first drive present, kept until it leaves | [settings-store.md](spec/settings-store.md#the-primary-drive) |
| 3 | Settings with no drive in | In force in memory, lost at a restart. Nothing is written to the controller's own storage | "With no drive" |
| 4 | "Saved immediately" | Applied in the same step; written 1 s after the last change and at most 5 s after the first, at once at an eject or a stop; never a prompt. A write a change would be 20 writes for one control turned, on the link both drives and a playing deck share | `constants.settings` |
| 5 | The primary pulled while playing | The settings in force stay. The other choice is the defaults | the primary's table |
| 6 | A drive that arrives with a file | Its values replace those in force, whatever was changed before. Today such a drive is ignored and overwritten | the primary's table |
| 7 | Brightness and pointer rows | Travel on the DJ's drive like every row, as levels each device maps. The other choice keys them to one controller | "The rows added" |
| 8 | A name in a file that the program does not know | Passed over; the rest applies. Today the whole file is refused | the codec |
| 9 | `deck.conf` at a drive's root | Not read; the development drives are moved by hand | none |
| 10 | The controller called power | Renamed the decks' controller (`/dev/mcu-decks`), with the outputs call named mute release, in the kernel change that adds the light level. The other name is the schematic's, `erp` | audit, Names |
| 11 | The hotkeys | The table in [spec/ui.md](spec/ui.md#actions), as first values | `ui.keys` |
| 12 | This plan and the deck's transport proposal both rework the controls thread and the step | Steps 1 and 2 land first: they shrink those files and move no deck behaviour. The transport work then builds on the split of step 3 | the order below |
| 13 | The two programs' ports, 564 and 5640 | One number in Core, or a stated reason for two | `constants` |

## Blockers and gaps

| | What | Blocks | Cleared by |
|---|---|---|---|
| 1 | Nothing in the audit was run. The unit was held for a flash sitting and local emulator runs and heavy builds were on hold | every "inferred" finding; every measurement below | the sitting's end |
| 2 | The decks' lights' level is fixed in the driver | `lights.brightness` on the decks' panel | a field in the kernel's state call; a new kernel key |
| 3 | A deck's light block is described two ways, and no value of the level field has been looked at | the lights' table | one sitting: each byte lit alone, each level set alone |
| 4 | The emulator plugs no keyboard or pointer | every machine test of step 4 | the emulator's launcher |
| 5 | The pointer's buttons, whether it has a wheel, and the second device on the owner's hub (bound, with no input node) were not read | the button map; whether that device matters | the unit: each node's capability bits |
| 6 | A vertical-blank event without a flip is not shown to arrive from this display's driver | step 7 | the emulator, then the unit |
| 7 | The deck's controls' vocabulary is the XDJ-XZ's byte map | a hotkey for a deck's control | the deck's plan |
| 8 | The library's plan is unlanded; `drive.conf` and the one row type are its | the layout version; the browser's move | that plan's acceptance |
| 9 | A save beside two playing decks is unmeasured | decision 4's numbers | the unit |
| 10 | Two inferred faults: old replies taken as key presses at an open; a blocking read on the display's card after an error | nothing; each is a possible defect | step 1's reading and cases |

## Steps

Each lands by itself with every test passing. A step names the projects it touches and the
audit's findings it closes. "Checks" are the narrowest that show it.

### 0. Decide and measure

| Work | Closes |
|---|---|
| The decisions above | |
| One sitting at the unit, reads and light writes only: the input nodes' capability bits; a deck's light block a byte at a time; a jog's and the mixer's level fields | G8, blockers 3 and 5 |
| The emulator: a keyboard and a pointer on the hub | I9 |

### 1. The base, with no behaviour changed

ZLKTR-XZ, in small landings. Nothing a hand or an eye can tell.

| Work | Closes | Checks |
|---|---|---|
| The documents brought to the code | D2 to D13 | links |
| Counters that nothing reads published or removed; the second check and the three sequences made one | L6, L7, Z1 to Z6, Z9 | the links' tests |
| Bounds: the effects list checked; a refused load or eject told; stacks locked; ring sizes into `config.zig` | U12, U13, L11, K2, K6 | the step's tests |
| The draw thread: an eventfd for stop and dark; liveness at the main beat; the card non-blocking; a cost a beat | R2, R3, R5, R6, R8, R9 | the display area |
| The controls thread: one read of a report a wake; SHIFT and dark held once; link states by the node's event | U8, U9, U10, L4 | the links and far areas |
| A jog written when its view changed | L3, X1 | frames a second on INFO before and after; the display looked at on the unit |
| Lost uevents; the event's own time; the input event's layout in `os` | I3, I5, I8 | the drive area |
| Old replies at an open: the driver read, a case written | L8 | a machine case |

### 2. One settings value

Core, then ZLKTR-XZ.

| Work | Closes | Checks |
|---|---|---|
| Core: the line reader apart from the binder; unknown names passed over; `tab`, `applies`, `Values.changed`; the class removed; the names and waits in `constants` | S7, S8, S9, S11 | the codec's vectors |
| Core: the menu's tabs and rows from the table | U1 | Core's tests |
| ZLKTR-XZ: `Values` held once by the step; the frames and the screen read it; `Preferences`, the row enums and the hand-written words removed | S6, T1, T2 | the step's and the screen's tests |
| A deck says the row it took; the two-tick mirror removed | U11, B6 | the deck's tests |
| Core: the keeper, with the primary rule, the store's state and the new waits; the file in the dot folder | S1 to S5, S12, D13 | the keeper's tests; the drive area |

### 3. The model in Core

Core, then ZLKTR-XZ. The split of the controls thread is agreed in writing with the deck's
work before either edits those files.

| Work | Closes | Checks |
|---|---|---|
| Core: `ui.Model`, `ui.Input`, `ui.step`, `ui.Effect`; one hit function; one text type; the interface's times in `constants.ui` | U2, U3, U4, I6, I7, T5, T7, K1, K5 | Core's tests, host and 32-bit |
| ZLKTR-XZ: the step's interface half replaced by `ui.step`; the map made the only file with bytes | U2, I6 | the far area |
| The controls thread as values with one turn each; the model published on change, status apart | U6, U7, U16 | the display area |
| The browser's summary to the step, its rows to the display | U5 | the drive area |
| The tick replaced by a timer to the next thing due | L5 | wakes a second on INFO |

### 4. A keyboard and a pointer

ZLKTR-XZ, on step 3.

| Work | Closes | Checks |
|---|---|---|
| Devices found by capability at start and by uevent; levels read afresh after a loss | I1, I2, I4, L9 | a machine case: plugged, pulled, plugged |
| Keys to `ui.Input` through the platform's map and `ui.keys`; the cursor and the focus's mark drawn | I1, U4 | a key, a motion and a click to a picture |
| `pointer.speed` | S13 | Core's tests |
| Both attached while two decks play | | the unit, the decks' counters |

### 5. Text and the on-screen keyboard

Core and ZLKTR-XZ, with the library's search as its first field.

| Work | Checks |
|---|---|
| The text field, the keyboard's panel, `keyboard.onscreen` | Core's tests; a picture a mode |

### 6. Lights and brightness

The kernel project, Core, ZLKTR-XZ.

| Work | Closes | Checks |
|---|---|---|
| The kernel: the light level in the state call; the rename of decision 10 with it | G4, N1, N2 | the kernel's cases |
| Core: the lights as a table of named lights with a level | G9 | Core's tests |
| ZLKTR-XZ: the lights module, the one writer of every carrier; the deck's transitions as messages; the LEDs; the backlight's levels; the mixer's frame from fields | G1 to G7, L10, R7, X4, K4 | the emulator's lights read by the runner; the unit looked at |
| `display.brightness`, `jog.brightness`, `lights.brightness` | S13 | a level a picture; the unit |

### 7. A frame only when something changed

ZLKTR-XZ and Core's `draw.pace`.

| Work | Closes | Checks |
|---|---|---|
| A vertical-blank event as the idle wake; a frame built when a generation moved | R4, R11 | the display area: the rate with a deck playing unchanged, no frame painted with nothing changed |

### 8. The names

The kernel project, the emulator, ZLKTR-XZ, in one landing with step 6's kernel key.

| Work | Closes |
|---|---|
| The node, the calls, the modules and the documents | N1 to N6 |

### 9. The desktop on the same model

ZLKTR-Desktop, after step 3.

| Work | Closes | Checks |
|---|---|---|
| The model copied out whole with its generation; inputs as records | U14, B3 | one recorded sequence replayed by both programs |
| Its own file through Core's line reader; a drive's settings edited through the table | S10, B1, B2 | the desktop's tests |
| One device, pairing and network view | T3, T4, T8, B4 | the desktop's tests |
| A view that paints a draw list, for a deck's screen | | a picture |

## What each line of work owns

| Work | Owns | This plan asks of it |
|---|---|---|
| The deck | the deck's model and its controls' meaning, the deck's thread, the step's deck half | a message for a row it took and for its lights' transitions; the split of the controls thread; the controls' vocabulary in Core |
| The library | the listing, its rows, the drive's layout and `drive.conf`, the database | the layout version; the one row; the search's field |
| The kernel | the driver, the board tree, the links' specification and their pacing | the light level; the rename; the queue at an open |
| The loader and standby | the loader's display, the standby design | the sitting for the lights; a wake's design |
| The desktop | its shell and bridge | step 9 |

## Done when

The audit's verdict table reads "met" in every row, by a test or a recorded measurement
named beside it.
