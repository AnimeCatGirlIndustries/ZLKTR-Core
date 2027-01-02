# ui: the interface's state, what it is sent and what it shows

**Built in part** (`src/ui`): what is over the decks, the menu's tab and scroll, the
browser, the decks' panels, the pairing box, a question's box, a tool's progress and the selection, and a program with no
decks; `ui.step`, `ui.listed`,
`ui.refused`, `ui.unheld`, `ui.adjusted`, `ui.paired`, `ui.questioned`, `ui.unanswered`, `ui.questionTakes`,
`ui.progressed`, `ui.progressTakes`, `ui.browsed` and `ui.focused`; the inputs
`action` and `key`, with the actions and the keys' table named as built
[below](#actions), `touch`, `motion`, `button`, `wheel`, `device` (of a pointer) and `tick`; the effects for a page
asked for, `load`, `eject`, `eject_source`, `source`, `sources`, `cancel`, `part`, `row`, `answered`, `stop` and `read`. ZLKTR-XZ's controls step is its
user, which asks no question yet and has no progress to show.
The rest is **proposed**, in [the plan](../ui-plan.md)'s order, and each section says which
of it is built: the other inputs and actions, a desktop's keys and its cursor, the lanes' zoom, the distance a
pointing device rolls for a step as a setting, the text field and the on-screen keyboard,
the settings and the store in the model, pages that are not files, the menu made from the settings table, the model's
publication, the effects `deck`, `set`, `pair`, `cell`, `details`, `search`, `profile`, `view`, `standby`,
`selected` and `tick_at`, the refusal shown on a deck's panel, and the C declarations. Of the
owner's open decisions, 11 (the rest of the keys) and 18 (a refused press shown) change this document
([the plan](../ui-plan.md#decisions-for-the-owner)).

One model of everything on a screen that is not a
deck's own state, one function that changes it, and the projections that show it. A
controller and a desktop run the same model with the same inputs; a target supplies its
devices and its display. What exists today and what moves is in
[the audit](../ui-audit.md); the order of work is in [the plan](../ui-plan.md).

## The contract

| Rule | |
|---|---|
| One state | `ui.Model` holds the interface's state and nothing holds a copy that it changes. A deck's state stays the deck's ([deck.md](deck.md)): the model may say which deck a screen shows, never what that deck is |
| One writer | `ui.step`, with `ui.listed`, `ui.paired`, `ui.questioned`, `ui.unanswered`, `ui.progressed`, `ui.adjusted`, `ui.refused`, `ui.unheld` and `ui.browsed` for what the caller hands in by name, is the only code that changes a `Model`, called by one thread a program: a controller's controls thread, a desktop's owner task |
| Fed by messages | something that happened reaches the step as a `ui.Input` from a ring or a device, in the order it happened. Something that stands (a page, the pairing, a drive's settings) is read from the value its one holder publishes when that value's generation moved, and handed to the step as an input. Nothing else is looked at |
| Says, never does | `step` is pure: it reads no clock, device or file. What must be done leaves as `ui.Effect`s, which the caller carries out |
| Shown from the model | a screen, a light and the selection's mark are functions of the model and of what the decks publish. No display and no native control keeps interface state |
| Fixed | a `Model`, an `Input` and an `Effect` have a defined layout: `extern` structs of fixed size, each tag and enum an integer of stated width, each optional a value and a present flag, no pointer, slice or `usize`. One crosses a thread through `rt.Published` or a ring and a language boundary as it is. Proposed: Core owns the C declaration of each, made or checked from the Zig type, so no header is kept by hand |

## The parts

| Part | Is | Where |
|---|---|---|
| A source | a device read by the target and turned into inputs: a controller's link controls, a touch panel, a keyboard, a pointing device, a desktop's window | the target |
| `ui.Input` | one thing that happened, with its time | Core |
| `ui.keys` | which key, with which modifiers, is which action: one table, applied by the step | Core |
| `ui.Model` | the state | Core |
| `ui.step(S, model, input, effects)`, `S` the scene at a target's layout | the model after the input, and what is to be done | Core |
| `ui.Effect` | a row set, a load, a browse, an eject, a pairing, a deck's control | Core; carried out by the caller |
| `ui.menu` (proposed) | the settings menu's tabs and rows, made from [the settings table](settings.md) | Core |
| `scene` | the frame's draw list from the model and the decks' views ([scene.md](scene.md)) | Core |
| A display | paints a draw list ([draw.md](draw.md)) | the target |

```
sources ──► Input ──► step ──► Model ──► published ──► scene ──► display
 (target)            (one writer)  │                  (on the display's frame event)
                                   └──► Effects ──► decks' rings, the disk, the network
```

## Inputs

An input has its time on the monotonic clock a link's reply is stamped by: the device's
own where it gives one on that clock, else the time the target's reader or bridge took it.
A window system's event time is never used.

An input that crosses a ring or a language boundary is a tag and integers, `constants.ui.input_bytes`
(24: the time, the tag and twelve bytes), every byte written.

Built: `action`, `key`, `touch`, `motion`, `button`, `wheel`, `device` of a pointer, `tick`, and
`adjusted` as the call `ui.adjusted`. The other rows are proposed.

| Input | Carries | From |
|---|---|---|
| `action` | an `Action` and a value: of an action [with a hold](#holds), 1 as its control goes down and 0 as it comes up | a controller's own control, through its board's map |
| `key` | a `Key` (below), down or up, whether it is a repeat, the modifiers held | a keyboard |
| `text` | one Unicode scalar | a keyboard's key that makes a character, after its `key`. A platform that composes (dead keys, an input method) sends each committed scalar in order; composition is the platform's and never the model's |
| `motion` | `dx`, `dy` in the device's counts, summed since the last, right and down positive | a pointing device |
| `button` | which (`primary`, `secondary`, `middle`), down or up | a pointing device |
| `wheel` | notches, positive towards a list's end | a pointing device |
| `place` | a pointer at a place in the view | a target whose window system owns the cursor; it sends this and never `motion` |
| `touch` | a place on the panel and a phase: `press`, the place a finger settled on, which acts; `move`, any other report of a finger that is down, which keeps up the panel it is on and acts on nothing | a touch panel, after its own settling |
| `device` | a kind, present or gone: gone is said of any that goes, and then present again while another of its kind is there, since the model does not keep which of them held a button. Built: `pointer`, whose going lets go the secondary button if it was held, which is no click, and whose coming changes nothing: the model keeps nothing of whether one is there. Proposed: `keyboard` | the target's device watch |
| `row` | a row a deck changed itself, with its deck and value (QUANTIZE, TEMPO RANGE) | the caller, from that deck's report as it reads it |
| `adjusted` | a deck whose brake, start or lift its own control changed: its panel opens or stays up (`ui.adjusted`) | the caller, from that control |
| `deck_refused` | a press a deck's state refused, with the deck and the deck's reason ([deck.md](deck.md)), which the model shows on that deck's panel for `constants.ui.refusal_ms` (proposed 1,000) | the caller |
| `tick` | the time, which is all it says: it ends neither the selection's mark nor a roll begun | the caller: one with a period of its own sends one each period. Proposed: at or after the time `tick_at` says, and none while it says none |

A built input's bytes, each integer in the machine's byte order, signed where it says so:

| Offset | Size | Is |
|---|---|---|
| 0 | 8 | `at`, its time in nanoseconds |
| 8 | 1 | `what`: 0 `action`, 1 `touch`, 2 `motion`, 3 `button`, 4 `wheel`, 5 `device`, 6 `key`, 7 `tick` |
| 9 | 3 | 0 |
| 12 | 12 | what it carries, below; 0 after it |

| Input | Offset | Size | Is |
|---|---|---|---|
| `action` | 12 | 1 | the action: 0 `menu`, 1 `browser`, 2 `next`, 3 `activate`, 4 `load_first`, 5 `load_second`, 6 `go_up`, 7 `go_down`, 8 `go_left`, 9 `go_right`, 10 `object_next`, 11 `object_previous`, 12 `section_next`, 13 `section_previous`, 14 `view_next`, 15 `view_previous`, 16 `page_next`, 17 `page_previous`, 18 `back`, 19 `home`, 20 `eject_first`, 21 `eject_second`, 22 `source_first`, 23 `source_second` |
| | 13 | 1 | 0 |
| | 14 | 2 | its value, signed |
| `touch` | 12 | 2 | `x`, signed, in pixels of the view from its left |
| | 14 | 2 | `y`, signed, from its top |
| | 16 | 1 | the phase: 0 `press`, 1 `move` |
| | 17 | 1 | 0 |
| `motion` | 12 | 4 | `dx`, signed, right positive |
| | 16 | 4 | `dy`, signed, down positive |
| `button` | 12 | 1 | which: 0 `primary`, 1 `secondary`, 2 `middle` |
| | 13 | 1 | 1 down, 0 up |
| `wheel` | 12 | 4 | notches, signed, positive towards a list's end |
| `device` | 12 | 1 | the kind: 1 `pointer`. 0 is the keyboard's, proposed |
| | 13 | 1 | 1 present, 0 gone |
| `key` | 12 | 1 | the key, by its place in [the list](#keys) from 0 |
| | 13 | 1 | the modifiers, a bit each: 1 `shift`, 2 `control`, 4 `alt`, 8 `super` |
| | 14 | 1 | 1 down, 0 up |
| | 15 | 1 | 1 for a repeat |

Five inputs are too large for a ring, or are a value of which only the last counts, and never cross one. The caller reads each from the
value its holder publishes, when that value's generation moved, and hands it to the step
borrowed for the call. `listing`, `pairing`, `question` and `progress` are built; `store` is proposed:

| Input | Carries | Published by |
|---|---|---|
| `listing` | a page's generation, count, whether it can be chosen from, and what it offers: which rows open or eject, a bit a row, and whether there is a page above, before and after; never its rows. Handed in by `ui.listed` | the listing's holder |
| `pairing` | the pairing's standing: whether a code stands, and when the last one ended (`ui.paired`) | the network's holder |
| `question` | the question that stands ([below](#a-question)), a `ui.Asking`: its number, when it came, whether its act can be done now, and when it ended by itself, if it did; the number 0 when none does. Never its words. Handed in by `ui.questioned` | the asker |
| `progress` | which state a tool is in, a `ui.Progress` ([below](#a-progress)), never its lines. Handed in by `ui.progressed` with the time | the tool's holder |
| `store` | the settings store's state and, when a chosen drive brought a file, its values and its generation ([settings-store.md](settings-store.md)) | the store's keeper |

Built of the rules below: the step binds keys, a control and a key are one action, and motion
never reaches a deck. The others are proposed with text and the decks' controls:

| Rule | |
|---|---|
| The step binds keys | a target sends what was pressed, `key` and `text`, and knows no binding. The step alone applies `ui.keys`, because what a key means depends on the model (with a text field focused the arrows edit; without one they move) |
| A controller's control and a hotkey are one action | the step turns a bound `key` into the `Action` a controller's own control sends as `action`, and handles both in one place |
| A deck's control is not interface state | an action that is a deck's (PLAY, a pad, the slider) leaves the step as a `deck` effect for that deck's ring, in order with the rest. A `key` that is a repeat is dropped by the step when its binding is a deck's action, because the deck owns its holds |
| Motion never reaches a deck | a pointing device's motion moves the selection and nothing else. What a press means for a deck travels as that deck's event |
| A key that makes a character | sends `key` then `text`. With a text field focused and no `control`, `alt` or `super` held, the step takes the `text` and passes over that `key`; otherwise it takes the `key` and passes over the `text` |
| A device's own filtering stays with the device | a resistive panel's settling, a link's debounce and a keyboard's scan codes are the target's. An input is what happened, in the model's terms |
| Loss is stated | a source that lost events (a full queue, a dropped report) sends every level it holds afresh, as a link does after a gap |

### Keys

Built (`src/ui/keys.zig`). `Key` is Core's own enum of keys, not a platform's code, in this
order: the letters `a` to `z`, the figures `0` to `9`, the arrows `up`, `down`, `left`, `right`, `enter`, `escape`, `tab`, `backspace`, `delete`, `home`,
`end`, `page_up`, `page_down`, `space`, `f1` to `f12`. Modifiers are a set: `shift`,
`control`, `alt`, `super` (the key a Mac's keyboard calls Command). A target maps its platform's codes to these once (Linux key
codes on a controller, the window system's on a desktop) and makes a character from its
layout.

### Actions

One vocabulary for what a control asks, in two groups.

| Group | Actions | Goes to |
|---|---|---|
| Interface, built | `menu`, `browser`, `next` (a value: how many, negative towards the start), `activate`, `load_first`, `load_second`, `go_up`, `go_down`, `go_left`, `go_right`, `object_next`, `object_previous`, `section_next`, `section_previous`, `view_next`, `view_previous`, `page_next`, `page_previous`, `back`, `home`, `eject_first`, `eject_second`, `source_first`, `source_second` | the model |
| Interface, proposed | `search`, `profile` (a number), `profile_next`, `source_network`, `details`, `prepare_add`, `prepare_show`, `time_mode`, `waveform`, `increase`, `decrease`, `pair`, `keyboard`, `standby` | the model |
| A deck's, proposed | Core's deck controls ([control.md](control.md)): a deck, a control, its level or value | that deck, as an effect |

| Action | Does |
|---|---|
| `menu`, `browser` | puts up the settings menu or the file browser, or closes it |
| `next` | with the menu or the browser up, moves the selection along the list it is in by the value, held at the list's ends: the menu's rows, the browser's page. With the decks alone it does nothing; proposed, [the lanes' zoom](#the-lanes-zoom-proposed). It never changes the value of a row it is on |
| `activate` | presses the selection: what a touch's press there does, but for the browser's chosen row, which it enters where it can be entered |
| `load_first`, `load_second` | the browser's chosen file into that deck; with the browser closed, puts it up |
| `go_up`, `go_down`, `go_left`, `go_right` | move the selection one place that way, as a pointing device's roll does |
| `object_next`, `object_previous` | move the selection to the next target in reading order, or the one before, and past a section's last into the next section, round. The order is a tab's rows; the browser's buttons from left to right, then its rows, each followed by its right end where that ejects a stick; a deck's block, or its panel's parts while the panel is whole, which keeps the panel up. Back from a section's first is the last of the section before. A tab with no rows is one place, where no mark shows. Nothing under the pairing box but the mark on its CANCEL |
| `section_next`, `section_previous` | move to the next section of the view that is up, or the one before, as the secondary button does |
| `view_next`, `view_previous` | put up the next of the three views, the browser, the decks and the menu, a ring in that order, left to right. Under the pairing box these, `home`, `menu`, `browser`, `source_first` and `source_second` change the view beneath it |
| `page_next`, `page_previous` | in the browser the folder's next page or its last, asked of its holder, and nothing under the pairing box; in the menu the selection moved by as many rows as are in sight; nothing with the decks alone |
| `back` | [kept down](#holds) for `constants.ui.back_hold_ms` after a press that asked for the folder above, the browser's first page, the sources. At the press, one step back, the first of these that applies: a pairing code that stands given up, as its CANCEL does; the panel the selection is on put away; in the browser the folder above, and on its first page the browser closed as its CLOSE does; the menu closed. Nothing while the pairing box says why a code ended, which goes by itself. Before all of these: a question's CANCEL, and the way out of a progress that has ended. Proposed after those two: the on-screen keyboard down, the text field left |
| `home` | the decks, whatever is over them; with the decks alone, nothing. In [a program with no decks](#a-program-with-no-decks) the menu, whatever is over it |
| `search` | the browser with its search field selected. Nothing until the library's search exists |
| `profile` | asks for the profile of that number: in essence a drive, with its own prepare playlist, selected playlist, place in the folders and view. The number is its socket's (proposed). Nothing is built for it |
| `profile_next` | asks for the next profile there is, by number, round: [which that is](profiles.md#the-keys) (proposed) |
| `eject_first`, `eject_second` | [kept down](#holds) for `constants.ui.eject_hold_ms`, the first or the second source's drive is let go, as the browser's EJECT does, whatever is in sight: under a box and a progress too, since it acts on nothing that they cover. A press that is shorter does nothing |
| `increase`, `decrease` | change the selected row's value a step; nothing on a target with no value |
| `details` | asks for the chosen row's own page, where [it has one](#pages-that-are-not-files-proposed) (proposed) |
| `source_first`, `source_second` | the browser put up on the first or the second source, at its first level, or at the sources where that one is not there; with the browser up already, the same. Nothing while a page is awaited, under a question and a progress, and with no decks |
| `source_network`, `prepare_add`, `prepare_show`, `time_mode` | named for the controls that will ask them. What each does is not stated yet |
| `waveform` | with the decks alone, the lanes' waveform or their spectrogram, whichever they do not show: [what a lane shows](#what-a-lane-shows-proposed). Nothing with anything over the decks |
| `keyboard` | puts the on-screen keyboard up or down for the focused text field, whatever its setting |

The keys, one table in Core. Built for a controller's keyboard, but for the
profiles, which are decided and not built, and `search`, `keyboard` and `decrease` and `increase`, which are proposed. A Mac's column is
proposed: it differs where its system or its own menus have a key already.

| Action | A controller's keyboard | A Mac |
|---|---|---|
| `view_next`, `view_previous` | `control`+`tab`, `control`+`shift`+`tab` | the same |
| `section_next`, `section_previous` | `control`+`page_down`, `control`+`page_up` | `alt`+`super`+right, `alt`+`super`+left |
| `object_next`, `object_previous` | `tab`, `shift`+`tab` | the same |
| `go_up` and its like | the arrows. On a row of the menu, which has no place to its left or right: `decrease`, `increase` | the same |
| `activate` | `enter`; `space` with no text field selected | the same |
| `back` | `escape` | the same |
| `home` | `home`; `shift`+`escape` | the same |
| `search` | `super`+`space` | `super`+`f` |
| `profile` | `super`+`1` and on, by the figure | none |
| `profile_next` | `super`+`tab` | none: the system's |
| `page_previous`, `page_next` | `page_up`, `page_down` | the same |
| `menu`, `browser`, `keyboard` | `f1`, `f2`, `f4` | none |
| `load_first`, `load_second` | `f5`, `f6` | none |

A controller's browse encoder sends `next` with its steps, towards the start when negative, its
push `activate`, and its LOAD 1 and LOAD 2 `load_first` and `load_second`. Its BACK
sends `back`, and with SHIFT `home`. Proposed: SHIFT with the encoder's push is `waveform`. Decided, not built: SHIFT with LOAD 1 or LOAD 2 is `profile` 1 or 2.

On a desktop these keys are the model's only while the painted view has the keyboard's
focus, but for `search` and the two of the views. The step says which view was asked for and
does not assume that it is the one that draws it: a desktop's browser and settings are its
own, and its program puts them up.

A row's modifiers are matched exactly. A key acts as it goes down, and its going up only
ends [a hold](#holds). A held key's repeats ask again only where the action
is a move (`next`, a way, an object, a page; `increase` and `decrease`): a held key opens a
panel, presses a target, changes a section or a view or loads a deck once. A repeat is read with
the modifiers held as it comes, as a press is: `control` let go before `tab` leaves `tab`'s
repeats, which move.

The table is a subset, and its rows but for the views, the objects, `back`, `home`, `search` and
the profiles are first values for the owner's hands: a key a keyboard has and
the table does not name does nothing, and no function is assumed of a keyboard beyond the
keys named here. A deck's actions on keys (PLAY, CUE) are
rows of the same table, added when the deck's vocabulary is in Core.

### Holds

Built, for `eject_first`, `eject_second` and `back`, whose press acts too.

| Rule | |
|---|---|
| The step times a hold | a source sends a control's going down and its coming up, and never how long it was. The time is a constant of `constants.ui` |
| The act comes at its time | with the control still down, at the first input at or after it, a `tick` where nothing else happens. It comes once, and the coming up after it does nothing |
| A page awaited | a hold whose act is to ask for a page waits for the one its press asked for, and then acts. It is given up where the control comes up before that page is there, however long it was down, where its browser has gone or is covered by its time, or where that page is the first |
| A key | of a keyboard is told going down and up, and its coming up ends the hold of the action it asks, whatever modifiers are held by then |
| A coming up told late | acts all the same, where its own time is the hold's or more after the going down |
| A level is no press | a control found down at a link's first reply, or the first after a gap, begins no hold. `ui.unheld` ends one that was begun, with no act however long it was, since what the control did in the gap is not known. So it does for each of a source's controls when the source goes silent. Nothing else in the model moves with it |

## The model

Built:

| Field | Is |
|---|---|
| `over` | what is over the decks: none, the menu or the browser, one at a time, so closing one shows the decks, but for a browser put up from the menu (`beneath`). The pairing box lies over either and is a flag of its own |
| `tab` | the menu's tab, by its number: the one shown, and the one it opens on. A press on a tab sets it. Its holder may set it before the first input, to a tab the scene has |
| `scroll` | how far the tab shown is scrolled, in rows: as far as keeps the selection in sight, and 0 when the menu is put up or its tab changes |
| `tab_rows` | how many rows each tab has, which the target says once before the first input, while the menu's content is the target's |
| `beneath` | the browser was put up from the menu (`ui.browsed`): closed by CLOSE, it shows the menu's tab and its rows again as they were, the selection on the first of those shown. While it is up `browser` closes both to the decks and `menu` shows the menu alone, at its top. Put up any other way the browser is alone |
| `browser` | the page's facts (`ui.Listing`), the row chosen, the scroll and whether something asked is pending. Never the rows: they stay the listing's. A page of another generation, one that is not ready and one whose count differs from the last are met at the first row, with the rows at the top. A row is chosen, opened or loaded, and a stick ejected at a row's right end, only on a page that is ready with nothing asked of it |
| `panels` | each deck's brake, start and lift panel: when it last began to grow, and when it was last adjusted. `scene.overlay_times` reads both, so the model and the drawing agree on when it is whole. Opened or kept up by a press or a finger moving on its opener or on the whole panel, by the selection pressed or moved on it, and by the deck's own control (`ui.adjusted`); put away by `back` with the selection on it. Its parts are pressed only while it is whole; until then a place on it is what is beneath. A part's press is an effect: what it changes, and whether the panel is locked, is the deck's |
| `pairing` | whether a code stands, and when the last one ended (`ui.paired`). The box is up while one does and `pairing_said_ns` after, and takes every press on it. An end later than the time it is read at counts as just come: the two times may be two threads'. CANCEL is an effect only while a code stands |
| `question` | the question as the asker last said it: its number, when it came or its answer was given back, whether its act can be done, and whether it stands, was answered and how, or ended by itself and when; which of its two buttons the selection is on, and that mark |
| `progress` | a tool's progress as its holder last said it ([below](#a-progress)), when that last changed, and whether its button's mark shows |
| `ejecting` | each source's [hold](#holds) for its eject: when its control went down, and 0 while none is running |
| `leaving` | the [hold](#holds) of `back`: when it went down and asked for the folder above, and 0 while none is running |
| `no_decks` | the program has [no decks](#a-program-with-no-decks), which it says once, before the first input |
| `focus` | the selection: the target an input last put it on, whether an input showed its mark, the counts of a pointing device's motion that have not yet made a step, and the secondary button held. Where the selection stands now is found from it and from what is over the decks. `ui.focused` gives the target the mark is on at a time, or none; a controller gives it the time it publishes at |

Its size is at most `constants.ui.model_most_bytes` (1,024), checked at compile time, so its
copy is a stated cost to each reader.

Proposed:

| Field | Is |
|---|---|
| `focus` | whether a row's number is being changed |
| `scale_said` | when the lanes' size was last asked to change, for the time its words show ([below](#the-lanes-zoom-proposed)). The size itself is in `settings` |
| `text` | the text field in use: which, its bytes (at most `constants.ui.text_most`, proposed 64), its length and the caret |
| `keyboard` | whether the on-screen keyboard is up, and its page (letters, figures) |
| `devices` | whether a keyboard is present |
| `settings` | the settings in force, `Settings.Values`, and the generation of the chosen drive they were last read from. Proposed: the chosen drive's values beside them, which a save writes, as [a row may wait or be left out](settings-store.md#the-chosen-drive), where what the menu shows of each is said too; and the values of [the player's own rows](settings-store.md#the-players-own-settings) |
| `store` | the store's state, for the menu's header |
| `now` | the time of the last input, so nothing reads a clock |

Proposed: a model is published whole after a wake in which it changed, and not otherwise.

### Targets and the selection

Every place a screen acts on is a `Target`: a kind, a deck
and which of its kind, by numbers alone. `scene.targets.at` finds the one at a place from
what is over the decks (`Showing`, with `Target` in `src/ui/target.zig`), by the boxes the scene draws. What is drawn last is
found first: a progress, a deck's panel, a question's box, the pairing box, then the browser or the menu. `boxOf` gives a
target's box.

One target is the **selection**, whichever device moved it: a controller's encoder, a
keyboard's keys and a pointing device act on it, and the scene draws one mark on
it. A controller draws no pointer: a pointing device moves the selection and nothing else.

| Way in | Becomes |
|---|---|
| a touch's press at a place | `targets.at(place)`, then that target pressed |
| `activate`; a pointing device's primary button going down | the selection pressed |

So one function says what a target does, however it was reached. All of the rules below are
built but for the last.

| Rule | |
|---|---|
| Where it stands | in the view that is up, at its first place until an input puts it elsewhere. The menu: a row of its tab, each of them, also one that only says something; nowhere on a tab with no rows. The browser: its chosen row, that row's right end where it ejects a stick, or a button; nowhere on a page with no row to choose (one asked for, being read, not read, or empty), and a move there puts it on the first button, `object_previous` on the last. A page met at its first row has it on that row, whatever part of the last page's row it was on. The decks: a deck's block, and a part of its panel while the panel is whole, the block again when the panel goes. While a pairing code stands, the box's CANCEL, and nowhere while the box says why one ended; the place in the view beneath is kept, and is where it stands when the box has gone. Under [a question](#a-question) the same, on one of its two buttons, and under [a progress](#a-progress) on the button it has, or nowhere |
| A way | one place, by where things are. A row above or below; from the browser's first row up to its buttons, along them, and down to the chosen row; a row's right end and back; from a deck's block to the other deck; on a panel the cell that way, so down a column stays in it, up or down into a row whose cell of that column takes no touch to that row's other cell (up from IMMEDIATE is LOCK), sideways towards a cell that takes none nowhere, and past the edge towards the other deck that deck. A deck's first place is its block, or the first part of its panel while the panel is whole. Nothing where there is no place that way. A move on a panel keeps it up |
| `next` and a wheel | along the list the selection is in, by the value or the notches, held at its ends; from a button of the browser, along its page, staying on the button where the page has no row to choose. With the decks alone nothing of the selection's, a deck's panel up or not: no mark is shown, nothing is moved and no panel is kept up |
| A motion | `constants.ui.motion_step` counts along an axis (24, provisional) are one place that way, and clear what the other axis had, so a roll that drifts does not wander. At most `constants.ui.motion_steps_most` places an input (8), and what a longer motion has beyond them is dropped. Every input that is not a motion clears both axes, so a roll goes on from wherever a key, a turn or a touch put the selection |
| The secondary button | moves between the sections of the view that is up, round from the last to the first: clicked, to the next; held, a sideways roll of `motion_step` counts moves to the one on that side, once a hold, and letting go is then no click. The menu's sections are its tabs, the decks' are the decks, a panel counting as its deck; the browser has one, its devices, so nothing moves there, and its playlists before them are proposed. Under a box or a progress nothing moves, and a press that began there is spent: it moves nothing after that has gone. The middle button does nothing |
| The mark shows | where a turn in the menu or the browser, a push, a key that moves, a roll or a click put the selection, until a finger touches the panel. Where something else has moved it (a knob brings a deck's panel out or the panel goes, a pairing code comes or ends, a page is met afresh with the selection on a row of it) no mark shows. An input or a deck's knob that finds the selection elsewhere ends the mark, and it does not come back with the place. With neither, a mark on a deck's block shows again when that deck's panel has gone. A button of the browser keeps its mark as the page changes, so NEXT can be pressed again. A control that puts a view up or closes one keeps a mark that showed, on that view's first place. The first turn in the menu or the browser, push, moving key, roll or click with no mark showing shows it where the selection stands and does nothing else: nothing is moved from or pressed that nobody saw marked. What acts at once: a move to another of the menu's tabs, by the secondary button or `section_next` and `section_previous`, since the open tab is always seen, which puts the mark on the new tab's first row; the browser's chosen row, since its own bar always shows; a control or a key that names what it does (`menu`, `browser`, `load_first`, `load_second`, `back`, `home`, the two of the views, and in the browser the two of a page); and, where the selection stands nowhere, a move to the browser's buttons. No time hides the mark |
| A touch | acts on the target touched and takes the mark away. A press puts the selection there where the view that is up has that target: on a row of the menu that is there, on a deck's block or a part with the decks alone, and on the chosen row for a press anywhere on the browser. Any other press leaves the selection where it was |
| A row of the browser | a touch chooses it; `activate` and OPEN enter the one chosen. It is the one target where `activate` differs from a touch |
| A desktop (proposed) | its window system's cursor is shown, and the scene's mark with it. Moving it sends `place`, which puts the selection on the target under it. A click is a press at its place, and over empty ground it is nothing. When any other input moves the selection the step leaves a `selected` effect with the target, and the program puts the cursor on the middle of that target's box, so that a hand on the mouse goes on from there. The program does so only while it is active, the painted view has the keyboard's focus, no button is down and the cursor is not in that box already |

### The lanes' zoom (proposed)

With the decks alone a controller's encoder and a pointing device's wheel change how much of
a track is in sight in the lanes. Built of it: there they do nothing to the selection, and so
nothing at all.

| | |
|---|---|
| Asked by | `next`, by its value, and a wheel, by its notches, with neither the menu nor the browser up and no pairing box. To the right is closer, towards the list's end, and so is a notch away from the hand, which a wheel counts as negative |
| Changes | the setting [`display.scale`](settings-store.md#the-rows-added), one for every deck's lane, one place in its list a detent, held at both ends. In the step that takes the turn |
| Kept | as every setting is, so with the chosen profile |
| The sizes | six, widest first: 80, 40, 20, 10, 5 and 2.5 ms of the track for each pixel. 10 at first. [How each is drawn](waveform-sizes.md#which-one-each-place-draws) from the one size of rows that is kept |
| Said | the seconds of the track in sight, on each lane, for `constants.ui.scale_said_ms` (1,500, a first value) after the last detent. A detent past an end says it again and changes nothing |
| Is not | a move of the playhead, which stays on its line, nor of the overview strip, which always shows the whole track |
| Needs | a track's rows kept whole: a deck's window about the playhead holds too few for the wider sizes |

### What a lane shows (proposed)

Each deck's lane on the playback screen shows its track's waveform or its
[spectrogram](spectrogram.md), by the setting
[`display.waveform`](settings-store.md#the-rows-added), one for every deck.

| | |
|---|---|
| Asked by | the row `WAVEFORM` of the menu's DECK tab, as any choice's, and the action `waveform` |
| The same for both | the playhead, the grid, the points, the loop and the [zoom](#the-lanes-zoom-proposed) |
| A track with no spectrogram | the lane says so. One that is being made fills [as it is made](spectrogram.md#when-it-is-read-and-when-it-is-made); one that gets none on this player stays so |
| Is not | of any other drawing of a track or a sample: the strip, a browser's row, the edit screen at every size and a jog show the waveform whatever is chosen |

### The menu

Built: the menu's content is the target's. It says how many rows each tab has (`tab_rows`),
and a press on a row leaves as a `row` effect. Proposed:

The settings menu is made from [the settings table](settings.md): a tab for each
`Row.tab`, a row for each setting that applies to this device, its words from the row's
label, unit and its value as the table writes it. A setting whose value is turned where it is
seen has no tab and no row here: `display.scale` is the one. A target adds rows that only say
something (its build, its addresses), as data.

| Kind | `activate` | `increase`, `decrease` |
|---|---|---|
| `boolean` | the other value | on, off |
| `choice` | the next option, around | forward, back, held at its ends |
| `integer` | begins or ends changing it | a step up, down, held at its ends |

A change is in the model's `settings` in the same step and leaves as a `set` effect when
the row is a deck's or a device's to act on ([settings-store.md](settings-store.md)).

### A question

A box with two buttons, CANCEL and the act, put up before something that cannot be undone.
Its look and who asks are the design's (`docs/design/screens/question.md` of the
umbrella project), its words the asker's; what an input does to it is here. Built, but for
`standby`, which waits for its action. A program has one **asker**, which holds
the question for everything in it that asks: it publishes one at a time, the next when the
last was answered or has said why it ended, and gives no number twice while the program runs, nor 0.
The box's targets are one kind, `question`: 0 CANCEL, 1 the act, 2 the rest of the box, which
takes a press and does nothing.

| Rule | |
|---|---|
| It stands | from a number that is not the last one's until it is answered, until the asker says that it ended, or until the asker says none. No time answers it. The time it came is taken with its number, and a later word of the same number changes only whether its act can be done and whether it ended. A new number while one stands takes its place, and the one before has no answer |
| A touch while it is up | on the box, as its targets say; on a deck's block or its panel, as ever. Anywhere else it does nothing: what is beneath is half covered |
| What else is taken while it stands | `activate`, `back`, `standby`, and a move between its two buttons: `go_left`, `go_right`, a sideways roll, `next` and a wheel, held at the two, and `object_next` and `object_previous`, round. `go_up`, `go_down` and a roll up or down show the mark and move nothing. A source's eject [acts under any box](#actions). Every other action of the interface's does nothing and leaves nothing, and a press of the secondary button is spent. A deck's own controls are no action of the interface's |
| CANCEL | takes a press whenever it can be touched or has the mark. `back` is CANCEL. `standby` is CANCEL, and then standby, whether or not the target then refuses it |
| The act | takes a press, a finger's and the selection's alike, when the asker says it can be done, no deck's panel is in sight, and the box has been in sight with no panel over it for `constants.ui.question_guard_ms` (400, a first value). So with a panel out the time runs from when it has gone. That is worked out at a time from when the question came and from the panels' own times (`ui.questionTakes`), and nothing of it is kept. The step asks it at a press, and the caller gives the scene what it says at a frame's time, so the act looks as it takes |
| The answer | an `answered` effect with the question's number, 32 bits, and yes or no, one a question: the box goes in that step |
| An answer not carried | given back by the caller through `ui.unanswered`, with its number and the time. The question stands again as if it came at that time, where it is the last one the asker said and has not ended; otherwise nothing |
| Whose yes it is | the asker acts on a yes only while the number is its own present question's, and checks again what the question was about |
| It ended by itself | the box says why for `constants.ui.question_said_ms` (3,000, a first value): one that stood, one that had ended by the time it was first said, and one answered yes, whose act then did not happen. One answered no says nothing more. While it says why, a touch is as while it stands, its two buttons gone; `standby` is standby; a source's eject acts; every other action does nothing, and the selection stands nowhere, so a push meant for a button that has gone reaches nothing beneath |
| The selection | the box has its own, on CANCEL when it comes, with no mark: the first move or push shows it there. The place of the view's is left as it is but by a press on a deck's block or panel, which puts it there as ever, so it is where it was when the box has gone. Its mark is gone as with [the pairing box](#targets-and-the-selection) |
| Over what | the menu, the browser and the pairing box, which is not drawn under it, has no target while it is up and whose times run on. A deck's panel lies over it |
| Its words | carry the question's number, and the scene is given the box only while that is the model's |

### A progress

A tool at work, in the menu's place: what it shows is the design's
(`docs/design/screens/progress.md` of the umbrella project), every word but its button's
the caller's. The model knows no tool, only which button there is, and the caller says that by
`ui.progressed`, with the time, whenever it moves. The player has none: the maintenance
program of ZLKTR-XZ is what it is for.

| `ui.Progress` | Button |
|---|---|
| `none` | it is not up |
| `runs` | none |
| `stoppable` | STOP, which leaves the effect `stop` |
| `stopping` | none: its word in the button's place takes nothing |
| `ended` | BACK TO THE MENU, which leaves the effect `read`, as `back` does |

| Rule | |
|---|---|
| It covers all else | nothing else in sight is pressed, moved or found while it is up: no deck's block or panel, no box, no row. A source's eject, which is none of these, acts. `back` does nothing until it has ended, so a habit stops no tool |
| It changes by its holder alone | a press leaves the effect and the progress stands until `ui.progressed` says otherwise, as with the pairing box's CANCEL. One may follow another with nothing between |
| The mark | none when it comes and none after each change. The first move, turn or push shows it on the button there is, and presses nothing, so that a push meant for a button that has gone is not the next one's. A finger takes it away |
| The guard | for `constants.ui.question_guard_ms` after each change its button takes no press, a finger's, a push's or `back`, so that one meant for another button or for what was beneath is not its own. A push in that time still shows the mark. `ui.progressTakes` says it at a time, and the caller gives the scene what it says at a frame's, so the button looks as it takes |
| A question | that is up when a progress comes goes at once: no answer, and no word of why it ended. One that comes under a progress is asked when that has gone, its guard from then |
| When it has gone | what was beneath is as it was, with no mark: the menu at its tab and its row |

### A program with no decks

`ui.Model.alone` is its first model, and it gives `scene.screen.build` no decks. The menu is then
what is always up: `back` on it, `menu` and `home` leave it as it is, `browser`, the two loads and
the two keys of the views do nothing, and no place is a deck's. A browser that a row put up
(`ui.browsed`) goes back to the menu by `back`, `menu`, `home` and its CLOSE.

### Pages that are not files (proposed)

A browser's page may be a list of something else: a drive's state and what can be done with
it, the applications on the network, the digits two people compare. What the page says for
the model, beside what it says today:

| Fact | Is |
|---|---|
| Whether its rows are files | on a page whose rows are not, `load_first` and `load_second` do nothing |
| The row it is met at | the first, unless it says another. `ui.listed` then takes the scene, for the rows it has in sight |
| The generation its rows came afresh at | its own, where no earlier page's rows are in it. Where the model's page is of that generation or a later one, this is the same page **read again**: the row chosen stays chosen, by its number, and the scroll and the mark stay. Else it is met afresh. So its holder keeps each row's place while the page is up: a new row goes at the end, and one that went stays, says so and takes nothing. A page that cannot keep them, and one whose rows a press must not carry over to, as from a row that says it waits to the digits two people compare, says its own generation. One that is not ready, or has fewer rows than the last, is met afresh whatever it says |
| Which rows have a page of their own | a bit a row, for `details` |
| Which cells each row has at its right | at most three, each a bit a row, in place of the one EJECT: USE, MORE and EJECT. Each is a kind of target of its own, as `browser_row_end` is, so that its number stays the row's from the top. A word there that takes no press is no cell |

A page read again ends the wait for what was asked, as any page does, and its holder does an
asking that names any generation from the one its rows came afresh at: a press that crossed
it is not lost. An asking of a row that names a generation from before the page that answered
that row's last asking is the same asking, made again by a hand that had not seen the answer:
the holder does it once. A row whose press puts up
a question, or does something, is answered with its page read again, so that the row is the
selection when the question has gone.

A turn of a control moves by rows alone. A way sideways goes along a row's cells and back, and
`object_next` goes through them after their row. A way up or down from a cell goes to the next
row: to the same cell where that row has it, else to the row.

### Text and the on-screen keyboard (proposed)

A text field is a target. With it focused, a `text` input goes in at the caret, and
`backspace`, `delete`, left, right, `home` and `end` edit it. `enter` gives the text to the
field's owner as an effect; `back` leaves it. The library's search is the first field.

The on-screen keyboard is a layer of targets over the panel on top, each a character or an
edit key, that makes the same `text` and `key` inputs a keyboard does, so a field knows one
source. It is not a panel and never holds the focus.

| `keyboard.onscreen` | When a text field takes the focus |
|---|---|
| `auto` | the keyboard comes up if no keyboard device is present. While the field is focused, a keyboard device arriving takes it down and the last one leaving puts it up: one that goes while another is there is said gone and the other present at the same time, and the keyboard is put up by what stands after both |
| `always` | the keyboard comes up |
| `never` | it does not |

In every mode `back` takes it down with the field still focused, the `keyboard` action and
a mark at the field's end put it up or down, and the field losing the focus takes it down.

## Effects

A fixed list, `constants.ui.effects_most` an input (16). No input makes more: one that
did stops at the list's assertion, in a build with safety checks, which the controller's
is.

Built: a page asked for, `load`, `eject`, `eject_source`, `source`, `sources`, `cancel`, `part`, `row`, `answered`, `stop` and `read`. The others are
proposed.

| Effect | To |
|---|---|
| `part` | the caller, for a deck: a part of its brake, start and lift panel pressed, by the deck and the part's number. What it changes, and whether the panel is locked, is the deck's |
| `deck` | a deck's ring: a control, a load, a row, and `part` in place of the caller's carrying |
| `set` | the target: a device row to act on (a brightness, the pointer's speed) |
| `row` | the caller: a row of the menu pressed, by its tab and its number in the tab, while the menu's content is the target's. What the row does is its holder's |
| a page asked for (`up`, `previous`, `next`, `refresh`, `enter`; `source`, the first level of the source whose number is in `row`, or the first page where it is not there; `sources`, the first page), `load`, `eject`, `search` | the listing's holder. Each names the page's generation and the row, so a page gone since names no other file. After a page is asked for nothing more is asked or chosen until a page of another generation comes, or `ui.refused` says that the asking could not be taken. The holder answers every page asked for with a new generation, also where it finds nothing to do, but for one that names an older generation than its own, or, proposed, than the one its page's [rows came afresh at](#pages-that-are-not-files-proposed): that is already answered, and it does nothing with it. `ui.refused` is the caller's, for a ring that was full. The browser put up again starts at the page's first row, or, proposed, at the one the page is met at, and may ask, whatever was left unanswered. `search` carries the field's text at `enter`; a query as it is typed is not sent |
| `eject_source` | the listing's holder: a source's drive let go, by the source's number, 0 the first. It names no page, as no row asked it. Nothing with no drive there to let go |
| `pair`, `cancel` (the code that stands) | the network's holder |
| `answered` | the asker: the question's number, and yes or no |
| `stop`, `read` | the progress's holder: the tool is to be stopped; how it ended has been read |
| `cell`, `details` | the listing's holder: a cell of a row pressed, by its number, and a row's own page asked for. Each names the page's generation and the row, and waits for its answer as a page asked for does, by `ui.refused` too. With `cell` the EJECT at a row's right leaves it, and `eject` goes (proposed) |
| `standby` | the target |
| `view` | a desktop's program: a view its own controls show, asked for by a key |
| `selected` | a desktop's program: the target the selection was moved to by an input that is not the cursor's own |
| `profile` | the settings' keeper: a profile's number, or the next, which [the keeper works out](profiles.md#the-keys). It answers also where nothing changed, so that the screen can say so; that answer, an input, is not written yet (proposed). Reserved with its action |
| `tick_at` | the caller: when the model next needs the time (a deck's panel becoming whole or beginning to go, the pairing box's end, the end of what a question says when it ended). Said by every step beside its effects, in place of the last one said. The frames between, while a panel grows or goes, are the drawing's. None, and the caller needs no timer |

Proposed: the settings store's keeper is sent no value: it reads the published model's `settings`
and writes them by its own rule. The model counts its settings' changes apart from its own
generation (`settings_generation`: a move of the selection moves the one and not the other), and
when a step moves that count the caller wakes the keeper's thread. The wake carries nothing
and may be lost or doubled without harm: the keeper compares the count with the one it last
saved, and looks again at its own next deadline.

The caller is the thread that runs the step: a controller's controls thread, a desktop's
owner task. Proposed: on a desktop every effect but `set` and `standby` is carried out
inside the library; no effect crosses the bridge to be routed back. An effect that cannot be carried
out (a ring full) comes back through `ui.refused` when it is a page asked for, and through `ui.unanswered` when it is an answer. A load, an eject, a cancel or a deck's that met a full ring is counted by the caller and the press is lost: nothing in the model shows it as done, so the model never shows what was not
done. A code whose cancel was lost stands, its box up, and CANCEL can be pressed again.

## Shown

Built: a controller's screen, drawn from the model as its controls thread says it and from
the decks' views ([scene.md](scene.md)), and the selection's mark on the target
`ui.focused` gives, which `scene.screen.build` draws. The rest is proposed.

| Projection | From | Is |
|---|---|---|
| The screen | the model; each deck's view from its report; the listing's rows | `scene`'s draw list: the decks, the panel on top, the keyboard, the selection's mark |
| A jog's face | the deck's view; the model's `settings` | one value a target's frame is made from |
| The lights | each deck's lights ([deck-lights.md](deck-lights.md)); the model, for a light that is the interface's (a socket's, standby's) | a named light off, on or blinking, the time handed in |
| A desktop's window | the model, copied out whole with its generation | the scene's list for everything a controller also shows (the decks, the menu, the browser, the keyboard); native controls only for what is the desktop's alone and not in the model (this computer's name, its shared folder, where it announces, its devices) |

| Across a boundary | |
|---|---|
| A frame | one call builds the draw list from the published model and the decks' views into the caller's buffer, at most `constants.ui.frame_most_bytes` (proposed: the draw list's bound today, [draw.md](draw.md)), and returns without waiting; the list has a stated byte form. A slice is borrowed only inside that call |
| A list's rows | copied out as a window: the first row, a count, rows of a fixed size, the page's generation. On a controller the display reads them in place |
| A native control | holds no interface state: what it shows is the model's, and what a hand does to it is an input |

A desktop's own settings (the rows that apply to a desktop, and its identity) are kept in
its own file through the same line reader, never on a drive; a drive's file it edits is
another `Values`, not the settings in force.

## Work and storage

The row for publication is proposed with it. A pointing device's row is
the rule its caller keeps, by Core's constant: ZLKTR-XZ's controls thread keeps it (its
`docs/components/deck/spec/controls.md`, "A pointing device's reports").

| Bound | |
|---|---|
| Storage | a `Model` and the caller's rings, placed before the threads start; an `Effects` for each input, in the caller's frame. No allocation |
| A step | constant work: a move looks at one panel's nine parts at the most, and a motion is at most `constants.ui.motion_steps_most` moves |
| A pointing device | its node is read whenever it has events, so the kernel's queue does not fill. Motion is summed by the caller and sent as one `motion` no more often than once in `constants.ui.motion_ms` (16, provisional: a panel refresh), and a caller sends no motion whose sum is nothing; a button or the wheel is sent at once, after the motion summed before it. So a device's 1,000 reports a second of motion alone are at most 63 `motion` steps a second; a button's change or a notch is a step more, and sends the sum before it as a `motion` however soon after the last |
| Other sources | read to a stated most of events a wake |
| Publication | once a wake, only when the model changed |
| A frame | built when the display's frame event comes and what would be drawn differs from the last frame: the model's generation moved, how far a deck's panel has grown or whether the pairing box is up differs at the frame's time, the code that stands or the whole seconds or tries it has left differ, whether a question is up, or whether its act or a progress's button takes a press, differs at the frame's time, a deck's view differs or the deck is moving, a waveform changed, or a blink's edge is due. Otherwise nothing is built or painted |
| Overload | an input ring full: the source's levels are sent afresh when there is room, and the loss counted. Never a block |
| Atomics | none of its own: the model crosses in `rt.Published`, whose generation is 32 bits ([realtime.md](realtime.md)) |

## Which clock

The step reads no clock. Every time in the model is one a caller gave: an input's `at`,
`ui.adjusted`'s and the pairing's `ended_at`, all the caller's
monotonic clock (`units.MonoNs`). So each of the model's times (a deck's panel growing and
going, the pairing box's end, a hold's, a caller's `motion_ms`, provisional; as
proposed a refusal's mark) is measured on that one clock, and a test gives the times it likes: no check
of this module waits.

## How it is checked

| Check | Where |
|---|---|
| each built input as a case of `step`, with the model and effects it leaves | Core's tests (`src/ui/model.zig`), a host and the 32-bit target |
| the selection pressed leaves what a touch's press on that target leaves, the same model but for the selection and the same effects, but for the browser's chosen row | Core's tests |
| the first turn in the menu or the browser, push, roll or click after a touch, or after something else moved the selection, shows the mark and does nothing else, but to another of the menu's tabs, which moves and shows it; a roll down a panel stays in its column from wherever the selection was put; what a roll had begun is gone after any other input but a tick | Core's tests |
| each input is the bytes its table states, and each action and each key its number | Core's tests (`src/ui/input.zig`) |
| each key of the table leaves the model and the effects its action leaves, and a key outside it, or with another modifier, nothing; a repeat moves and does nothing else | Core's tests |
| two pushes one after the other on a question that has just come are a CANCEL; a press on the act inside the guard, or with a deck's panel in sight, is nothing, by a finger and by the selection; a question that ended is never answered; one is answered once; every action that is neither its own nor a source's eject leaves the model and the effects as they were, and so does a touch beside the box; a push after it ended by itself reaches nothing beneath; an answer given back puts up its own question alone, its guard anew; the row beneath is the selection again after it | Core's tests |
| under each state of a progress every input but a press of its button and a source's eject leaves the model and the effects as they were, over the decks, the menu, the browser and a code; its button is marked first and pressed second; a question that is up when it comes is never answered, and one that comes under it waits; what was beneath is as it was | Core's tests |
| with no decks nothing closes the menu, and no place is a deck's | Core's tests |
| a source's eject kept down leaves its effect once, at its time and not before, whatever is in sight; let go sooner it leaves none, and told late it still acts; `back` kept down asks for the first page once, after the folder above has come; a tick leaves the mark and a roll begun as they were | Core's tests |
| a walk by objects, on and back, goes through every place of each view once and round, both decks' panels whole among them | Core's tests |
| the mark is four fills over its target, or three on a target with the chosen bar along its foot; it is drawn only on a target the frame shows, under the pairing box or a deck's panel that covers it; and the frame at its largest holds it | the scene's tests |
| the model and an input fit their bounds, the model's size and each field's offset are the numbers written out, and no struct of the three has a byte of padding | compile time |
| an input that leaves more effects than the list holds | the list's assertion, in a build with safety checks |
| the controller's controls through `ui.step` to what its screen is told | ZLKTR-XZ's tests of `src/deck/control/step.zig` and its machine areas |
| a pointing device's reports a millisecond apart, by their own times, are a `motion` each `motion_ms`; a button goes at once after the motion summed before it; a motion, a click and the device's going reach what the step is given | ZLKTR-XZ's tests of its controls thread, a host, and its far area on the emulator with the emulator's pointing device |

Proposed:

| Check | Where |
|---|---|
| each proposed input's row above as a case of `step` | Core's tests, a host and the 32-bit target |
| each C declaration matches its type | compile time |
| a page read again keeps its row and its mark, also where one between was not seen, and ends the wait for what was asked; one met afresh loses the mark; no cell of one row is pressed by a mark put on another's | Core's tests |
| the same inputs give the same model on a controller and a desktop | one recorded sequence replayed by both programs' tests |
| the frame for a model is the same list every time | the scene's tests |
| a key, a pointing device's motion and a click through the controls thread to a picture | the controller's display area on the emulator, with an emulated keyboard and pointer |
| motions given the step a second with the pointer moving, and no button or wheel used, are at most 63 | the controller's count of them, the unit |
| a keyboard and a pointing device attached, removed and attached again while both decks play | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The deck's controls' vocabulary is the XDJ-XZ's byte map today; a hotkey for a deck's control waits on it in Core | the deck's plan |
| A position in a list is the list value and an entry's identity, in the selection on a list's row and in the list a deck follows alike, so a list sorted or read again keeps both. The list value is the library's contract's, and the list a deck follows ([prepare-playlists.md](prepare-playlists.md), proposed) uses the same pair | built with the browser's move to Core |
| No text field exists yet; the first is the library's search | the prepared drive in the library's order of work ([library.md](library.md#9-order-of-work)). Until then the field and the keyboard are checked by Core's tests and a picture of a field made for the test |
| One keyboard layout: which characters a key makes is the target's, and a controller has only a US layout until a setting names another | a row, when a second layout is wanted |
| A pointing device's numbers are unmeasured: the counts that move the selection a place and the least time between two motions sent for motion alone are provisional constants. The first is a constant until the settings row `pointer.speed` has a place ([the plan](../ui-plan.md#decisions-for-the-owner), decision 7) | the owner's hand on the unit and, for the time between motions, its counters with the ball rolling; that decision |
| A profile's keys and action are reserved and not built: [which is chosen](profiles.md#which-is-chosen) and [what comes in force](settings-store.md#the-chosen-drive) are written, the input that says how the asking ended is not | that input, written with the action |
| The contract has no checked entry for a number from outside the library: an `Input` whose tag or enum is out of range, or a `Listing` of more than `constants.browser.rows_most` rows, is a caller's fault | a checked entry from bytes, with the first caller that is not Zig |
| The keys not settled are first values | the owner's use |
