# The interface: order of work

**Proposed.** Built of it: in step 3, Core's `ui` for the menu, the browser, the decks'
panels, the pairing box, a question's box and a tool's progress, with ZLKTR-XZ's controls step as its caller; in step 4, the pointer:
ZLKTR-XZ's reader of pointing devices and Core's selection, which they move; in step 6,
ZLKTR-XZ's lights module as the writer of the erp controller's lights and the LEDs. The work that takes the projects from
what [the audit](ui-audit.md) found to the contracts in [spec/ui.md](spec/ui.md),
[spec/settings-store.md](spec/settings-store.md) and ZLKTR-XZ's
`docs/components/deck/spec/surface.md` (proposed). The base comes first: steps 1 to 3 add
no feature and leave one holder of each state, so that settings, a keyboard and a pointer
are built once, on Core. Its three seams are in, the step and out.

Steps 1 and 3 and the lights' part of step 6 wait on no decision, but for step 3's row on a
refused press (18). Step 2's keeper and the
rows it adds wait on decisions 2 to 7, 14 and 15, its brightness rows also on 16; step 6's levels on 16.

## Decisions for the owner

Open. Each has a recommendation the contracts are written to, and the other choice. A
different answer changes the rows named.

| # | Decision | Recommended | The other choice | Changes |
|---|---|---|---|---|
| 3 | Settings with no drive in | in force in memory, lost at a restart; nothing of a DJ's is written to the controller's own storage, which holds [the player's own settings](spec/settings-store.md#the-players-own-settings) alone. Proposed beside them: the mixer's seven as they were when a person locked the mixer | a copy on the controller's flash, which every change would write | "With no drive" |
| 4 | "Saved immediately" | applied in the same step; written 1 s after the last change and at most 5 s after the first, without the wait at an eject or a stop; never a prompt | a write a change: twenty writes of nine syncs each for one control turned, on the link both drives and a playing deck share | `constants.settings` |
| 5 | The chosen drive pulled | the settings in force stay, with another drive in or none | the other drive's file applies | the events' table |
| 6 | A chosen drive with a file | its values replace those there were, whatever was changed before; those that change what is heard have [a rule of their own](spec/settings-store.md#the-chosen-drive). Today, after any settings change, such a drive is ignored and then overwritten | the settings in force win and are written to it | the events' table |
| 7 | Brightness and pointer rows | travel on the DJ's drive, as levels each device maps | kept for one controller, as rows of [the player's own](spec/settings-store.md#the-players-own-settings) | "The rows added" |
| 11 | The rest of the keys | the rows of the tables in [spec/ui.md](spec/ui.md#keys) and [spec/ui-rest.md](spec/ui-rest.md#keys) that 19 does not settle, as first values. A key outside the table does nothing, whatever a keyboard has | the owner's own rows | `ui.keys`: built as recommended, so an answer changes rows of one table |
| 14 | A controller writing to a drive nobody prepared | at the first change made while it is chosen it makes `.zlktr/` and `settings.conf` there, and nothing else | a controller saves only to a drive a desktop prepared | "The files" |
| 15 | A settings file with a mistake in it. **Landed for a wrong line**, which costs itself alone and is kept as a comment by the next save. Proposed with it: the menu says how many and the first | a file too long is never written over: the settings in force stay and nothing is saved to that drive until the file is put right | a file too long replaced at the next change | the events' table |
| 16 | How far brightness reaches | the panel continuously, by a slider on the settings screen, over the widest range the backlight trial shows the part to accept, each jog display in five, the keys' and pads' lights in two. Twelve key lights are wired on or off and cannot dim | a third lights level if a sitting shows every controller has one | "The rows added" |
| 18 | A press a deck's state refuses | shown on that deck's panel for `constants.ui.refusal_ms`, with the deck's reason, as [spec/ui-rest.md](spec/ui-rest.md#inputs) proposes (`deck_refused`) | counted by reason and not shown | U17; step 3's row |

Settled, kept for the rows that cite them by number:

| # | Decision | As settled | The other choice | Changes |
|---|---|---|---|---|
| 2 | Which drive's settings are in force | the chosen [profile](spec/profiles.md#which-is-chosen)'s: a person chooses it by number, the settings and the look follow that choice, and swapping a drive changes nothing until then. The mixer's are left out [while a deck plays or the mixer is locked](spec/settings-store.md#the-mixers-rows); that a deck's own which change its sound [wait](spec/settings-store.md#the-chosen-drive) is proposed. At the machine's start the drive in the socket looked at first, a setting of the player's own, or else the next socket's; one that arrives is taken only where none has been chosen since | a drive arriving in USB 1 takes over at once | [settings-store.md](spec/settings-store.md#the-chosen-drive) |
| 1 | The dot folder's name. **`.zlktr`**, as [drive.md](spec/drive.md) has it | the one directory of ours on a drive; no constant names it until a program makes it | | none |
| 8 | A name in a file that the program does not know. **Landed** | the line is wrong, sets nothing and is named; every other line applies, and a save keeps it where it stood as a comment ([config-file.md](spec/config-file.md)) | | none |
| 9 | `deck.conf` at a drive's root. **Decided: not read**, as no form is kept for an earlier file | not read; the development drives are moved by hand | read once when the new file is absent, code kept for a file no released program wrote | none |
| 10 | The controller called power. **Decided: `erp`** | `/dev/mcu-erp`, the schematic's name for it, in the kernel, the emulator and the controller's program (the kernel's task `mculink.node-names`, done). Still to do: described everywhere as the decks' and power controller (the kernel's and the emulator's prose in step 6), and in step 6 the outputs' names as the mute's release | `mcu-decks`, which describes more and hides the supply's role; or no rename | audit, Names |
| 12 | This plan and the deck's foundation plan (ZLKTR-XZ's `docs/components/deck/foundation-plan.md`) both rework the controls thread and the step. **Settled by the split the foundation plan states** | split by what a thing is. A deck's controls, its key rules and its lights' rule are the foundation plan's, which takes the per-deck half of the step to Core and leaves it the menu, the browser, the touch screen, the mixer and pairing. That interface half is this plan's, with the keyboard and the pointer. The lights module is the one place both route through: a deck's light state in from Core's `deck.lights`, the levels and their settings from this plan's step 6. Steps 1 and 2 here move no deck behaviour; on a file both change, the second to land rebases | one plan that orders both | steps 3 and 6 |
| 13 | The two programs' ports. **Landed: one, 5640** | `constants.ninep.port`, which an unprivileged process can bind and both programs' defaults read | | none |
| 19 | The keys that move about. **Settled** | `control`+`tab` between the views, `tab` between the objects, `escape` back, `shift`+`escape` and `home` to the decks, `super`+`space` the search on a controller, `super` and a figure a profile, `super`+`tab` the next one ([spec/ui.md](spec/ui.md#keys), and [spec/ui-rest.md](spec/ui-rest.md#keys) for those not built) | | none |
| 17 | The table's system class. **Landed: removed** | a venue's pinned setting, deferred, is a wrong line by a reason of its own ([config-file.md](spec/config-file.md), its gap) | | none |

## Blockers and gaps

| | What | Blocks | Cleared by |
|---|---|---|---|
| 1 | Nothing in the audit was built or run, but for the pointer's row of its verdict | every finding marked as read and not seen; every measurement below | the checks each step names |
| 2 | The decks' key lights' level is fixed in the driver. From the firmware's analysis it has two levels that differ; neither has been looked at | `lights.brightness` on the decks' panel | the kernel's task `mculink.light-level`; a new kernel key; the unit's confirmation |
| 3 | A deck's light block is stated from the firmware's analysis, field by field, and has not been looked at on the unit; nor has any value of a level field | the lights' table | one sitting: the confirmation ZLKTR-XZ's `links.md` lists |
| 4 | The emulator has a keyboard and a pointer as two devices, shown by the kernel's cases `usb.keyboard` and `usb.pointer`; one device with several interfaces, as the keyboard with a pointer built in is on the unit, is not modelled | a machine test of a node that has keys and none the key table maps | a host test of the opening rule with made capability bits; the unit |
| 5 | A save's place among a drive's reads is the shuttle's of the deck's transport ([shuttle.md](spec/shuttle.md)): its write order is proposed and none of it is built | the save's ordering beside a track that fills as it plays | the shuttle; until then a save waits for a load, as today |
| 6 | A vertical-blank event without a flip is available by the display driver's source (its CRTC raises the core's vertical blank from the end-of-frame interrupt); not run, and the emulator's display model is not shown to raise that interrupt | step 7's machine test | the emulator, then the unit |
| 7 | The deck's controls' vocabulary is the XDJ-XZ's byte map | a hotkey for a deck's control | the deck's plan |
| 8 | The library's spec ([spec/library.md](spec/library.md)) proposes `drive.conf` and a prepared drive, and a deck's search by [the beginning of any word](spec/track-list.md#what-is-typed), with it: the fourth of its order of work. Neither is built | the layout version; the search as the first text field | that step |
| 9 | A save beside two playing decks is unmeasured | decision 4's numbers | the unit |
| 10 | A written frame that replaces one still waiting conflicts with the node's rule that each written frame goes out once in order, which a paced send of artwork relies on | the lights' and the jog's face's "last written stands" | a write that says which it is: the kernel's task `mculink.write-replace`, with the deck's work |
| 11 | Twelve key lights cannot dim as wired | nothing; a limit | none |
| 12 | A deck's lights on the controls (G2) follow its report as the controls thread reads it at its tick, every 10 ms, and are written then: a change shorter than a tick is not shown, and one is shown a tick late, or two when the read meets the deck's write. So the tick stays for as long as the thread runs (L5) | nothing; a limit | none planned: a deck that woke the controls thread at a change would |

The kernel's two changes this plan waits on (the lights' level, a write that replaces) are specified, not built, in the kernel's link specification's "Changes proposed to the driver, and who agrees".

## What this plan takes from the build and the emulator

| | |
|---|---|
| A keyboard and a pointer on the emulator | QEMU's own devices behind the modelled hub, driven over the monitor (xz-emu's `docs/interface.md`); the kernel's cases `usb.keyboard` and `usb.pointer` show them. One device with several interfaces is not modelled |
| Time in a machine case | no case of this plan asserts a time on the host's clock (the controller's surface spec, "Which clock"): step 4's pointer rate is the motions given the step, counted by the program, step 7's display cases are frames counted against frame events, and the kernel's `usb.keyboard` and `usb.pointer` assert order and content. |

## Steps

Each lands by itself with every test passing; a defect shown by a failing test lands with
its repair, or, where the repair is another project's, with the test marked as waiting on it. A step names the projects it touches and the
audit's findings it closes. "Checks" are the narrowest that show it.

### 0. Decide and measure

| Work | Closes |
|---|---|
| The decisions above | |
| One sitting at the unit, light writes only: the confirmation ZLKTR-XZ's `links.md` lists ("What a look at the unit confirms"), each step a stated light or level; the keys not yet pressed there | X5, blocker 3 |

### 1. The base, with no behaviour changed

ZLKTR-XZ's code, and the documents of Core and ZLKTR-XZ, in small landings. Nothing a hand
or an eye can tell. The deck's work reviews each change to a file both use.

| Work | Closes | Checks |
|---|---|---|
| Values argued from another program argued from the hardware or said to be choices | X2, X3, X6 | links |
| A jog's second length check removed; a reply's sequence followed once | L7, Z6 | the links' tests |
| Bounds: the three effects lists checked at compile time; a refused load or eject told; stacks locked; ring sizes into `config.zig` | U12, U13, L11, K2, K6 | the step's tests |
| The draw thread: liveness at the main beat; a cost a beat | R2, R6, R9 | the display area |
| The controls thread: one read of a report a wake; standby the step's effect; dark held once; link states by the node's event | U8, U9, U10, L4 | the links and far areas |
| A touch's report at the event's own time | I5 | the far area |

### 2. One settings value

Core, then ZLKTR-XZ.

| Work | Closes | Checks |
|---|---|---|
| Core: `tab`, `applies`, `Values.changed`; the names and waits in `constants`; the rows added | S11, S13 | the table's tests |
| Core: the menu's tabs and rows from the table | U1 | Core's tests |
| ZLKTR-XZ: `Values` held once by the step; the frames and the screen read it; `Preferences`, the row enums and the hand-written words removed | S6, T1, T2 | the step's and the screen's tests |
| ZLKTR-XZ, the deck's work: a refused press counted by its reason in the deck's report | U17 | the deck's tests |
| Core: the keeper, with the chosen drive's rule, the store's state and the new waits; the file in the dot folder; the store's state in the menu's header as the menu is today | S1 to S5, S12, D13 | the keeper's tests; the drive area |

### 3. The model in Core

Core, then ZLKTR-XZ. Built: `ui.Model`, `ui.Input`, `ui.Effect` and `ui.step` for the
menu, the browser, the decks' panels, the pairing box, a question's box and a tool's progress, one function from a place to a
target (`scene.targets.at`), and ZLKTR-XZ's step giving its controls' actions and its
touches to them ([spec/ui.md](spec/ui.md)). Left:

| Work | Closes | Checks |
|---|---|---|
| Core: the C declarations of `ui.Model`, `ui.Input` and `ui.Effect`; the scene's moments as `MonoNs`; the pairing's said time, the blink and the overlay's times in `constants.ui` | U15, T7, K1 | Core's tests, host and 32-bit |
| ZLKTR-XZ: a deck's controls' actions made by the map, which is then the only file with bytes | I6 | the far area |
| The controls thread as values with one turn each; the model published on change, status apart | U6, U7, U16, N7 | the display area |
| [A question](spec/question.md)'s first asker, in ZLKTR-XZ | | its tests; the display area |
| Core: a page's facts for [pages that are not files](spec/ui-rest.md#pages-that-are-not-files), and a row's three cells, with the first such page | | Core's tests; the drive area |
| The browser's page read by the display alone, and its summary by the controls thread | U5 | the drive area |
| Core and ZLKTR-XZ, if 18 is answered as recommended: `deck_refused`, the refusal and its reason on the deck's panel, from the deck's count by reason | U17's showing | Core's tests; the display area |

### 4. A pointer, and a keyboard

Core, then ZLKTR-XZ, on step 3, in two halves.

**The pointer.** Built in Core: the inputs `motion`, `button`, `wheel` and `device`, and the
selection they and a controller's encoder move, with its mark, which
`scene.screen.build` draws ([spec/ui.md](spec/ui.md)).
Built in ZLKTR-XZ: the controls thread finds the touch panel's device and each pointing
device by one look at its start and by the kernel's event after; a pointing device's node is
opened and closed by the thread's ring's worker and read with the kernel's stamps, its
buttons' levels afresh after a loss; the step is given the motion summed, for motion alone no
more often than once in `motion_ms`, a button and the wheel at once (its
`docs/components/deck/spec/controls.md` and `links.md`).
The counts a step takes are a constant until decision 7 says where the row `pointer.speed`
is kept. Left:

| Work | Closes | Checks |
|---|---|---|
| A link's node that went away opened again at its uevent | L9 and B7 | the links area: a node unbound and bound again |
| A loss handled in the touch's decoder; the touch panel's device opened and closed by the ring's worker, as a pointing device's is | I4, I9 | the far area |
| ZLKTR-XZ: the selection's mark drawn from `ui.focused` | U4 | the step's tests; the display area |
| A motion through the controls thread and the draw thread to a picture | | the display area on the emulator |
| The unit's keyboard with its ball: found, the selection moved, both buttons, pulled and plugged again | | the unit |
| Attached while two decks play | | the unit, the decks' counters and the motions given the step a second |

**The keys.** Built in Core: the input `key`, the table of a controller's keys, and the
actions that have something to act on ([spec/ui.md](spec/ui.md#keys)). Left:

| Work | Closes | Checks |
|---|---|---|
| ZLKTR-XZ: a keyboard found as the pointer is, its codes made `ui.Key` | I1 for a keyboard | the far area; a key to a picture |
| Both attached while two decks play | | the unit, the decks' counters and the controller's counts of what the step is given |

### 5. Text and the on-screen keyboard

Core and ZLKTR-XZ.

| Work | Checks |
|---|---|
| The text field, the keyboard's layer, `keyboard.onscreen` | Core's tests; a picture a mode, on a field made for the test |
| The library's search as the first field | with the library's work (blocker 8) |

### 6. Lights, levels, the jogs' output and the names

The kernel project, the emulator, Core, ZLKTR-XZ. The kernel's part is one landing with one
key: the light level, with the prose and the specification's file named for the erp controller.

| Work | Closes | Checks |
|---|---|---|
| The kernel and the emulator: the light level in the state call; the prose and the specification's file named for the erp controller; the panel's node one name in both | G4, N1, N6 | the kernel's cases |
| Core: a level for each light, a setting's | G9 | Core's tests |
| ZLKTR-XZ: the backlight's levels a carrier of the lights module, as the erp controller's block and the LEDs are; the mixer's unset fields from settings or stated defaults; the names | G1, G5 to G7, R7, X4, K4, N2 to N5 | the emulator's lights read by the runner; the unit looked at |
| A jog written when its view changed or a fragment is owed | L3, X1 | frames a second on INFO before and after; the display looked at on the unit |
| `display.brightness`, `jog.brightness`, `lights.brightness` acted on | S13 | a level a picture; the unit |

### 7. A frame only when something changed

ZLKTR-XZ and Core's `draw.pace`.

| Work | Closes | Checks |
|---|---|---|
| A vertical-blank event as the idle wake; a frame built when what is drawn would differ | R4, R11, B8 | the display area: the rate with a deck playing unchanged, no frame painted with nothing changed |
| [The lanes' zoom](spec/ui-rest.md#the-lanes-zoom), after step 2's keeper and a track's rows of detail kept whole: the setting turned in the step, the scene's lanes by it, the seconds in sight said | | Core's tests of the step and of a lane at each size; the display area: a turn to a picture |

### 8. The desktop on the same model

ZLKTR-Desktop, after step 3.

| Work | Closes | Checks |
|---|---|---|
| The model copied out whole with its generation; inputs as records, stamped by the bridge; a pointer as a place | U14, B3 | one recorded sequence replayed by both programs |
| A drive's settings edited through the table | B2 | the desktop's tests |
| One device, pairing and network view, its C declaration Core's | T3, T4, T8 | the desktop's tests |
| One call that builds a frame's list into the window's buffer; a view that paints it, for everything a controller also shows. Native controls stay for what is the desktop's alone | | a picture |

## Findings closed elsewhere

| Finding | By |
|---|---|
| R10, B5: one view of a deck for a display | the deck's plan |
| T5: one text type, in the controller's browser path | the deck's plan |
| L13, X7: the links' pacing | the kernel's task `mculink.gated-pace` |
| R12: a wake from dark | the standby design |
| B9: four plans over the same files | decision 12 |
| The library's database and meta information in the dot folder (audit, "The library in the dot folder") | the library's spec |

## What each line of work owns

| Work | Owns | This plan asks of it |
|---|---|---|
| The surface (this plan) | the links' readers and the decoder's mechanism, the input devices, the controls thread's wait and timer, the machine, the jogs' output's sender, `ui.Model` and its step, the lights' value | a review by the deck's work of each change to a file both use |
| The deck | the deck's model and its controls' meaning, the deck's thread, the deck's controls' half of the step and its holds, the map's rows that name a deck's keys, the jog's view, the lights' rule, the deck's report | a refused press counted by its reason; a review of steps 1 and 2 before they land; the controls' vocabulary in Core |
| The library | the listing, its rows, the drive's layout and `drive.conf`, the database | the layout version; Core's names as `text.Text`; the search |
| The kernel | the driver, the board tree, the links' specification and their pacing | the light level; a write that replaces |
| The loader and standby | the loader's display, the standby design | the sitting for the lights; a wake's design |
| The desktop | its shell and bridge | step 8 |

## Done when

The audit's verdict table reads "met" in every row, by a test or a recorded measurement
named beside it, the limits in the gaps above apart (11, 12).
