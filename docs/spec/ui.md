# ui: the interface's state, what it is sent and what it shows

**Built in part** (`src/ui`), with the controller's controls step as its user: what is
over the decks, the menu's tab and scroll, the browser, the decks' panels, the pairing
box and a pointing device's cursor; `ui.step`, `ui.listed`, `ui.refused`, `ui.adjusted`,
`ui.paired`, `ui.browsed`, `ui.due` and `ui.cursor`; the inputs `action` (of `menu`,
`browser`, `next`, `activate`, `load_first` and `load_second`), `touch`, `motion`,
`button`, `wheel`, `device` (of a pointer) and `tick`; the effects for a page asked for,
`load`, `eject`, `cancel`, `part` and `row`.
The rest is **proposed**, in [the plan](../ui-plan.md)'s order, and each section says which
of it is built: the other inputs and actions, the hotkeys, the focus, the mark under the
pointer, a window system's cursor, the pointer's speed as a setting, the text field and
the on-screen keyboard, the settings and the store in the
model, the menu made from the settings table, the model's publication, the effects `deck`,
`set`, `pair`, `search`, `standby` and `tick_at`, the refusal shown on a deck's panel, and
the C declarations. Of the owner's open decisions, 11 (the hotkeys) and 18 (a refused press
shown) change this document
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
| One writer | `ui.step`, with `ui.listed`, `ui.paired`, `ui.adjusted`, `ui.refused` and `ui.browsed` for what the caller hands in by name, is the only code that changes a `Model`, called by one thread a program: a controller's controls thread, a desktop's owner task |
| Fed by messages | something that happened reaches the step as a `ui.Input` from a ring or a device, in the order it happened. Something that stands (a page, the pairing, a drive's settings) is read from the value its one holder publishes when that value's generation moved, and handed to the step as an input. Nothing else is looked at |
| Says, never does | `step` is pure: it reads no clock, device or file. What must be done leaves as `ui.Effect`s, which the caller carries out |
| Shown from the model | a screen, a light and a cursor are functions of the model and of what the decks publish. No display and no native control keeps interface state |
| Fixed | a `Model`, an `Input` and an `Effect` have a defined layout: `extern` structs of fixed size, each tag and enum an integer of stated width, each optional a value and a present flag, no pointer, slice or `usize`. One crosses a thread through `rt.Published` or a ring and a language boundary as it is. Proposed: Core owns the C declaration of each, made or checked from the Zig type, so no header is kept by hand |

## The parts

| Part | Is | Where |
|---|---|---|
| A source | a device read by the target and turned into inputs: a controller's link controls, a touch panel, a keyboard, a pointing device, a desktop's window | the target |
| `ui.Input` | one thing that happened, with its time | Core |
| `ui.keys` (proposed) | which key, with which modifiers, is which action: one table, applied by the step | Core |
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

Built: `action`, `touch`, `motion`, `button`, `wheel`, `device` of a pointer, `tick`, and
`adjusted` as the call `ui.adjusted`. The other rows are proposed.

| Input | Carries | From |
|---|---|---|
| `action` | an `Action` and a value | a controller's own control, through its board's map |
| `key` | a `Key` (below), down or up, whether it is a repeat, the modifiers held | a keyboard |
| `text` | one Unicode scalar | a keyboard's key that makes a character, after its `key`. A platform that composes (dead keys, an input method) sends each committed scalar in order; composition is the platform's and never the model's |
| `motion` | `dx`, `dy` in the device's counts, summed since the last, right and down positive | a pointing device |
| `button` | which (`primary`, `secondary`, `middle`), down or up | a pointing device |
| `wheel` | notches, positive towards a list's end | a pointing device |
| `place` | a pointer at a place in the view | a target whose window system owns the cursor; it sends this and never `motion` |
| `touch` | a place on the panel and a phase: `press`, the place a finger settled on, which acts; `move`, any other report of a finger that is down, which keeps up the panel it is on and acts on nothing | a touch panel, after its own settling |
| `device` | a kind, present or gone: gone is said when the last of its kind goes. Built: `pointer`, whose going hides the cursor and whose coming changes nothing: the model keeps nothing of whether one is there. Proposed: `keyboard` | the target's device watch |
| `row` | a row a deck changed itself, with its deck and value (QUANTIZE, TEMPO RANGE) | the caller, from that deck's report as it reads it |
| `adjusted` | a deck whose brake, start or lift its own control changed: its panel opens or stays up (`ui.adjusted`) | the caller, from that control |
| `deck_refused` | a press a deck's state refused, with the deck and the deck's reason ([deck.md](deck.md)), which the model shows on that deck's panel for `constants.ui.refusal_ms` (proposed 1,000) | the caller |
| `tick` | the time | the caller, at or after the time `ui.due` says, and none while it says nothing is due |

A built input's bytes, each integer in the machine's byte order, signed where it says so:

| Offset | Size | Is |
|---|---|---|
| 0 | 8 | `at`, its time in nanoseconds |
| 8 | 1 | `what`: 0 `action`, 1 `touch`, 2 `motion`, 3 `button`, 4 `wheel`, 5 `device`, 6 `tick` |
| 9 | 3 | 0 |
| 12 | 12 | what it carries, below; 0 after it |

| Input | Offset | Size | Is |
|---|---|---|---|
| `action` | 12 | 1 | the action: 0 `menu`, 1 `browser`, 2 `next`, 3 `activate`, 4 `load_first`, 5 `load_second` |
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
| `tick` | | 0 | nothing: its time alone |

Three inputs are too large for a ring and never cross one. The caller reads each from the
value its holder publishes, when that value's generation moved, and hands it to the step
borrowed for the call. `listing` and `pairing` are built; `store` is proposed:

| Input | Carries | Published by |
|---|---|---|
| `listing` | a page's generation, count, whether it can be chosen from, and what it offers: which rows open or eject, a bit a row, and whether there is a page above, before and after; never its rows. Handed in by `ui.listed` | the listing's holder |
| `pairing` | the pairing's standing: whether a code stands, and when the last one ended (`ui.paired`) | the network's holder |
| `store` | the settings store's state and, when a chosen drive brought a file, its values and its generation ([settings-store.md](settings-store.md)) | the store's keeper |

Built of the rules below: motion never reaches a deck. The others are proposed with the
keys and the decks' controls:

| Rule | |
|---|---|
| The step binds keys | a target sends what was pressed, `key` and `text`, and knows no binding. The step alone applies `ui.keys`, because what a key means depends on the model (with a text field focused the arrows edit; without one they move) |
| A controller's control and a hotkey are one action | the step turns a bound `key` into the `Action` a controller's own control sends as `action`, and handles both in one place |
| A deck's control is not interface state | an action that is a deck's (PLAY, a pad, the slider) leaves the step as a `deck` effect for that deck's ring, in order with the rest. A `key` that is a repeat is dropped by the step when its binding is a deck's action, because the deck owns its holds |
| Motion never reaches a deck | a pointing device's motion moves the cursor and nothing else. What a press means for a deck travels as that deck's event |
| A key that makes a character | sends `key` then `text`. With a text field focused and no `control`, `alt` or `super` held, the step takes the `text` and passes over that `key`; otherwise it takes the `key` and passes over the `text` |
| A device's own filtering stays with the device | a resistive panel's settling, a link's debounce and a keyboard's scan codes are the target's. An input is what happened, in the model's terms |
| Loss is stated | a source that lost events (a full queue, a dropped report) sends every level it holds afresh, as a link does after a gap |

### Keys (proposed)

`Key` is Core's own enum of keys, not a platform's code: the letters `a` to `z`, the
figures `0` to `9`, the arrows, `enter`, `escape`, `tab`, `backspace`, `delete`, `home`,
`end`, `page_up`, `page_down`, `space`, `f1` to `f12`. Modifiers are a set: `shift`,
`control`, `alt`, `super`. A target maps its platform's codes to these once (Linux key
codes on a controller, the window system's on a desktop) and makes a character from its
layout.

### Actions

One vocabulary for what a control asks, in two groups.

| Group | Actions | Goes to |
|---|---|---|
| Interface, built | `menu`, `browser`, `next` (a value: how many, negative towards the start), `activate`, `load_first`, `load_second` | the model |
| Interface, proposed | `back`, `open`, `increase`, `decrease`, `page_next`, `page_previous`, `first`, `last`, `tab_next`, `tab_previous`, `eject` (a socket), `pair`, `search`, `keyboard`, `standby` | the model |
| A deck's, proposed | Core's deck controls ([control.md](control.md)): a deck, a control, its level or value | that deck, as an effect |

| Action | Does |
|---|---|
| `menu`, `browser` | puts up the settings menu or the file browser, or closes it |
| `next` | built: moves the browser's choice along its page, or scrolls the menu's rows, by the value. Proposed: moves the focus along a list or a panel's targets; it never changes a value |
| `activate` | built: enters the browser's chosen row, where it can be entered. Proposed: what a press on the focused target does |
| `load_first`, `load_second` | the browser's chosen file into that deck; with the browser closed, puts it up |
| `increase`, `decrease` | change the focused row's value a step; nothing on a target with no value |
| `back` | the first of these that applies: the on-screen keyboard down; the text field left; the panel on top closed |
| `keyboard` | puts the on-screen keyboard up or down for the focused text field, whatever its setting |

The hotkeys, `ui.keys`, one table in Core, the same on every target (proposed):

| Key | Action |
|---|---|
| up, down | `next` by -1, by 1 |
| left, right | `decrease`, `increase` on a row with a value; else the focus moves that way |
| `enter`; `space` with no text field focused | `activate` |
| `escape` | `back` |
| `tab`, `shift`+`tab` | `tab_next`, `tab_previous` |
| `page_up`, `page_down`, `home`, `end` | `page_previous`, `page_next`, `first`, `last`: the focused list by a page, to its ends. In the browser a page is the folder's next or last page, asked of its holder; `first` and `last` do nothing there until the holder can give a folder's ends |
| `f1` | `menu` |
| `f2` | `browser` |
| `f3`; `control`+`f` | `search` |
| `f4` | `keyboard` |
| `f5`, `f6` | `load_first`, `load_second` |

A controller's browse encoder sends `next` with its steps, towards the start when negative,
and its push `activate`. Proposed: on a row with a number, `activate` begins and ends
changing it, and while it is being changed `next` is `increase` or `decrease` by its sign:
so one encoder reaches every row.

A row's modifiers are matched exactly. A held key's repeats ask again only where the action
is a move (`next`, `increase`, `decrease`, a page): a held key opens a panel, presses a
target or loads a deck once.

The table is first values for the owner's hands, and a subset: a key a keyboard has and
the table does not name does nothing, and no function is assumed of a keyboard beyond the
keys named here. A deck's actions on keys (PLAY, CUE) are
rows of the same table, added when the deck's vocabulary is in Core.

## The model

Built:

| Field | Is |
|---|---|
| `over` | what is over the decks: none, the menu or the browser, one at a time, so closing one shows the decks, but for a browser put up from the menu (`beneath`). The pairing box lies over either and is a flag of its own |
| `tab` | the menu's tab, by its number: the one shown, and the one it opens on. A press on a tab sets it. Its holder may set it before the first input, to a tab the scene has |
| `scroll` | how far the tab shown is scrolled, in rows: `next` moves it while the menu is over, held to the tab's rows less those shown, and it is 0 when the menu is put up or its tab changes |
| `tab_rows` | how many rows each tab has, which the target says once before the first input, while the menu's content is the target's |
| `beneath` | the browser was put up from the menu (`ui.browsed`): closed by CLOSE, it shows the menu again as it was. While it is up `browser` closes both to the decks and `menu` shows the menu alone, at its top. Put up any other way the browser is alone |
| `browser` | the page's facts (`ui.Listing`), the selection, the scroll and whether something asked is pending. Never the rows: they stay the listing's. A page of another generation, one that is not ready and one whose count differs from the last are met at the first row, with the rows at the top. A row is chosen, opened or loaded, a stick ejected at a row's right end, and the rows scrolled by a wheel, only on a page that is ready with nothing asked of it |
| `panels` | each deck's brake, start and lift panel: when it last began to grow, and when it was last adjusted. `scene.overlay_times` reads both, so the model and the drawing agree on when it is whole. Opened or kept up by a press, a click or a finger moving on its opener or on the whole panel, and by the deck's own control (`ui.adjusted`). Its parts are pressed only while it is whole; until then a place on it is what is beneath. A part's press is an effect: what it changes, and whether the panel is locked, is the deck's |
| `pairing` | whether a code stands, and when the last one ended (`ui.paired`). The box is up while one does and `pairing_said_ns` after, and takes every press on it. An end later than the time it is read at counts as just come: the two times may be two threads'. CANCEL is an effect only while a code stands |
| `cursor` | a pointing device's cursor: its place on the panel in fifths of a pixel (`constants.ui.cursor_parts`, 5), so that motion slower than a pixel a count adds up; whether it is shown; and when it was last used, by a motion, a button pressed or a wheel turned while it was shown. `ui.cursor` gives the pixel it is on while it is shown, and `ui.due` when it is to be hidden |

Its size is at most `constants.ui.model_most_bytes` (1,024), checked at compile time, so its
copy is a stated cost to each reader.

Proposed:

| Field | Is |
|---|---|
| `tab`, `beneath` | `tab_next` and `tab_previous` stop at the last and the first tab; `back` closes the browser as CLOSE does |
| `focus` | the target a key acts on: a `Target` of the panel on top ([scene.md](scene.md), `targets`), and whether a row's number is being changed |
| `hot` | the target under the pointer while one is in use, or none: found again after every input, so a panel opened under a pointer at rest is marked |
| `cursor` | where a window system owns the cursor, its place alone, from `place` |
| `text` | the text field in use: which, its bytes (at most `constants.ui.text_most`, proposed 64), its length and the caret |
| `keyboard` | whether the on-screen keyboard is up, and its page (letters, figures) |
| `devices` | whether a keyboard is present. Of a pointing device the model holds its cursor alone |
| `settings` | the settings in force, `Settings.Values`, and the generation of the chosen drive they were last read from. Proposed: the chosen drive's values beside them, which the menu shows and a save writes, as [a row may wait](settings-store.md#the-chosen-drive) |
| `store` | the store's state, for the menu's header |
| `now` | the time of the last input, so nothing reads a clock |

Proposed: a model is published whole after a wake in which it changed, and not otherwise.

### Targets, focus and the cursor

Every place a screen acts on is a `Target`: a kind, a deck
and which of its kind, by numbers alone. `scene.targets.at` finds the one at a place from
what is over the decks (`Showing`, with `Target` in `src/ui/target.zig`), by the boxes the scene draws. What is drawn last is
found first: a deck's panel, the pairing box, then the browser or the menu.

| Way in | Becomes |
|---|---|
| a touch's press at a place (built) | `targets.at(place)`, then that target activated |
| a pointing device's primary button going down, at the cursor while it is shown (built) | the same |
| `activate`, on the focus (proposed) | that target activated |

So one function says what a target does, however it was reached.

Built of the rules below: the cursor, a click with the cursor hidden, a row of the
browser, a press or a click's activating, and a wheel. The others are proposed, and a built
row says what of it is.

| Rule | |
|---|---|
| The cursor | moves by `motion` and by nothing else: `constants.ui.pointer_speed` fifths of a pixel a count (5, a pixel a count; provisional), clamped to the panel's pixels. A motion shows it, and presses and opens nothing; a motion of nothing, its `dx` and `dy` both 0, changes nothing: it neither shows the cursor nor renews its hiding. Hidden `constants.ui.cursor_hide_ms` (3,000, provisional) after its last motion or press, by the first `tick` at or after that time, which `ui.due` says; at any touch; and when the last pointing device goes. A pointing device that comes changes nothing. Proposed: the speed is the setting `pointer.speed`; and it is drawn only on a target with no cursor of its own: where `place` is the input the model holds the place and the scene draws none |
| Hover | sets `hot` and nothing else: the focus stays where it is, no panel opens, no value changes |
| A click with the cursor hidden | shows the cursor where it is and presses nothing: nobody saw what it was on. So does any button going down; only the primary one presses, with the cursor shown, and a button going up does nothing. Proposed: a target whose window system owns the cursor sends the `place` before each `button`, so there a click always acts |
| A row of the browser | a touch or a click chooses it; `activate` and OPEN open the one chosen. It is the one target where `activate` differs from the other two |
| A press or a click | activates the target: the click does what a touch's press at the cursor's place does, the same target and effects, a deck's panel opened or kept up alike. Proposed: it gives the target the focus, but for an on-screen key, which never takes the focus from its text field |
| A wheel | scrolls the list on top, the browser's page or the menu's rows, wherever the cursor is: `constants.ui.wheel_rows` (3, provisional) a notch, held at its ends. With neither over the decks it does nothing. The browser's chosen row stays, in sight or not, and the next move brings the page back to it. So does the first press of `activate`, OPEN, `load_first` or `load_second` on a row out of sight, and does no more: nobody saw what it was on. Nothing of the browser scrolls while a page is asked for or not ready. It keeps a cursor that is shown and does not bring back a hidden one; a wheel of no notches does nothing. Proposed: the focus stays as the chosen row does |
| Focus's order | within a panel, by the targets' places: `next` goes along a list, an arrow to the nearest target that way, each stopping at an edge. A list scrolls to keep the focus in sight |
| Focus shown | a mark on the focused target, drawn only after a key or a controller's control moved it, never for touch alone. `hot` is a fainter mark, drawn while the cursor is shown |
| A panel opened | takes the focus at its first target, or the one it last held |

### The menu

Built: the menu's content is the target's. It says how many rows each tab has (`tab_rows`),
and a press on a row leaves as a `row` effect. Proposed:

The settings menu is made from [the settings table](settings.md): a tab for each
`Row.tab`, a row for each setting that applies to this device, its words from the row's
label, unit and its value as the table writes it. A target adds rows that only say
something (its build, its addresses), as data.

| Kind | `activate` | `increase`, `decrease` |
|---|---|---|
| `boolean` | the other value | on, off |
| `choice` | the next option, around | forward, back, held at its ends |
| `integer` | begins or ends changing it | a step up, down, held at its ends |

A change is in the model's `settings` in the same step and leaves as a `set` effect when
the row is a deck's or a device's to act on ([settings-store.md](settings-store.md)).

### Text and the on-screen keyboard (proposed)

A text field is a target. With it focused, a `text` input goes in at the caret, and
`backspace`, `delete`, left, right, `home` and `end` edit it. `enter` gives the text to the
field's owner as an effect; `back` leaves it. The library's search is the first field.

The on-screen keyboard is a layer of targets over the panel on top, each a character or an
edit key, that makes the same `text` and `key` inputs a keyboard does, so a field knows one
source. It is not a panel and never holds the focus.

| `keyboard.onscreen` | When a text field takes the focus |
|---|---|
| `auto` | the keyboard comes up if no keyboard device is present. While the field is focused, a keyboard device arriving takes it down and the last one leaving puts it up |
| `always` | the keyboard comes up |
| `never` | it does not |

In every mode `back` takes it down with the field still focused, the `keyboard` action and
a mark at the field's end put it up or down, and the field losing the focus takes it down.

## Effects

A fixed list, `constants.ui.effects_most` an input (16). No input makes more: one that
did stops at the list's assertion, in a build with safety checks, which the controller's
is.

Built: a page asked for, `load`, `eject`, `cancel`, `part` and `row`. The others are
proposed. Until `tick_at` is built the caller asks `ui.due` after a step, which says when
the cursor is to be hidden, or that nothing is due.

| Effect | To |
|---|---|
| `part` | the caller, for a deck: a part of its brake, start and lift panel pressed, by the deck and the part's number. What it changes, and whether the panel is locked, is the deck's |
| `deck` | a deck's ring: a control, a load, a row, and `part` in place of the caller's carrying |
| `set` | the target: a device row to act on (a brightness, the pointer's speed) |
| `row` | the caller: a row of the menu pressed, by its tab and its number in the tab, while the menu's content is the target's. What the row does is its holder's |
| a page asked for (`up`, `previous`, `next`, `refresh`, `enter`), `load`, `eject`, `search` | the listing's holder. Each names the page's generation and the row, so a page gone since names no other file. After a page is asked for nothing more is asked or chosen until a page of another generation comes, or `ui.refused` says that the asking could not be taken. The holder answers every page asked for with a new generation, also where it finds nothing to do, but for one that names an older generation than its own: that is already answered, and it does nothing with it. `ui.refused` is the caller's, for a ring that was full. The browser put up again starts at the page's first row and may ask, whatever was left unanswered. `search` carries the field's text at `enter`; a query as it is typed is not sent |
| `pair`, `cancel` (the code that stands) | the network's holder |
| `standby` | the target |
| `tick_at` | the caller: when the model next needs the time (the cursor's hiding, a deck's panel becoming whole or beginning to go, the pairing box's end). Said by every step beside its effects, in place of the last one said. The frames between, while a panel grows or goes, are the drawing's. None, and the caller needs no timer |

Proposed: the settings store's keeper is sent no value: it reads the published model's `settings`
and writes them by its own rule. The model counts its settings' changes apart from its own
generation (`settings_generation`: a cursor's motion moves the one and not the other), and
when a step moves that count the caller wakes the keeper's thread. The wake carries nothing
and may be lost or doubled without harm: the keeper compares the count with the one it last
saved, and looks again at its own next deadline.

The caller is the thread that runs the step: a controller's controls thread, a desktop's
owner task. Proposed: on a desktop every effect but `set` and `standby` is carried out
inside the library; no effect crosses the bridge to be routed back. An effect that cannot be carried
out (a ring full) comes back through `ui.refused` when it is a page asked for. A load, an eject, a cancel or a deck's that met a full ring is counted by the caller and the press is lost: nothing in the model shows it as done, so the model never shows what was not
done. A code whose cancel was lost stands, its box up, and CANCEL can be pressed again.

## Shown

Built: a controller's screen, drawn from the model as its controls thread says it and from
the decks' views ([scene.md](scene.md)), and the cursor: an arrow with its tip at the place
`ui.cursor` gives, which `scene.screen.build` draws last. The rest is proposed.

| Projection | From | Is |
|---|---|---|
| The screen | the model; each deck's view from its report; the listing's rows | `scene`'s draw list: the decks, the panel on top, the keyboard, the marks, the cursor last |
| A jog's face | the deck's view; the model's `settings` | one value a target's frame is made from |
| The lights | each deck's lights ([deck.md](deck.md)); the model, for a light that is the interface's (a socket's, standby's) | a named light off, on or blinking, the time handed in |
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

The rows for the focus and publication are proposed with them. A pointing device's row is
the rule its caller keeps, by Core's constant: ZLKTR-XZ's controls thread keeps it (its
`docs/components/deck/spec/controls.md`, "A pointing device's reports").

| Bound | |
|---|---|
| Storage | a `Model` and the caller's rings, placed before the threads start; an `Effects` for each input, in the caller's frame. No allocation |
| A step | constant work but for a focus's move, which looks at one panel's targets, at most `constants.ui.targets_most` (proposed 64) |
| A pointing device | its node is read whenever it has events, so the kernel's queue does not fill. Motion is summed by the caller and sent as one `motion` no more often than once in `constants.ui.motion_ms` (16, provisional: a panel refresh), and a caller sends no motion whose sum is nothing; a button or the wheel is sent at once, after the motion summed before it. So a device's 1,000 reports a second of motion alone are at most 63 `motion` steps a second; a button's change or a notch is a step more, and sends the sum before it as a `motion` however soon after the last |
| Other sources | read to a stated most of events a wake |
| Publication | once a wake, only when the model changed |
| A frame | built when the display's frame event comes and what would be drawn differs from the last frame: the model's generation moved, how far a deck's panel has grown or whether the pairing box is up differs at the frame's time, the code that stands or the whole seconds or tries it has left differ, a deck's view differs or the deck is moving, a waveform changed, or a blink's edge is due. Otherwise nothing is built or painted |
| Overload | an input ring full: the source's levels are sent afresh when there is room, and the loss counted. Never a block |
| Atomics | none of its own: the model crosses in `rt.Published`, whose generation is 32 bits ([realtime.md](realtime.md)) |

## Which clock

The step reads no clock. Every time in the model is one a caller gave: an input's `at`,
a `tick`'s among them, `ui.adjusted`'s and the pairing's `ended_at`, all the caller's
monotonic clock (`units.MonoNs`). So each of the model's times (a deck's panel growing and
going, the pairing box's end, the cursor's hiding, a caller's `motion_ms`, provisional; as
proposed a refusal's mark) is measured on that one clock, and a test gives the times it likes: no check
of this module waits.

## How it is checked

| Check | Where |
|---|---|
| each built input as a case of `step`, with the model and effects it leaves | Core's tests (`src/ui/model.zig`), a host and the 32-bit target |
| a touch and a click on one target leave the same model and effects | Core's tests |
| each input is the bytes its table states, and each action its number | Core's tests (`src/ui/input.zig`) |
| the cursor is drawn last, and the frame at its largest holds it | the scene's tests |
| the model and an input fit their bounds, the model's size and each field's offset are the numbers written out, and no struct of the three has a byte of padding | compile time |
| an input that leaves more effects than the list holds | the list's assertion, in a build with safety checks |
| the controller's controls through `ui.step` to what its screen is told | ZLKTR-XZ's tests of `src/deck/control/step.zig` and its machine areas |
| a pointing device's reports a millisecond apart, by their own times, are a `motion` each `motion_ms`; a button goes at once after the motion summed before it; a motion, a click and the device's going reach what the screen is told | ZLKTR-XZ's tests of its controls thread, a host, and its far area on the emulator with the emulator's pointing device |

Proposed:

| Check | Where |
|---|---|
| each proposed input's row above as a case of `step` | Core's tests, a host and the 32-bit target |
| `activate` on the focus leaves what a touch and a click on that target leave, but for a browser's row | Core's tests |
| each C declaration matches its type | compile time |
| the same inputs give the same model on a controller and a desktop | one recorded sequence replayed by both programs' tests |
| the frame for a model is the same list every time | the scene's tests |
| a key, a pointer's motion and a click through the controls thread to a picture | the controller's display area on the emulator, with an emulated keyboard and pointer |
| motions given the step a second with the pointer moving, and no button or wheel used, are at most 63 | the controller's count of them, the unit |
| a keyboard and a pointing device attached, removed and attached again while both decks play | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The deck's controls' vocabulary is the XDJ-XZ's byte map today; a hotkey for a deck's control waits on it in Core | the deck's plan |
| A position in a list is the list value and an entry's identity, in the focus on a list's row and in the list a deck follows alike, so a list sorted or read again keeps both. The list value is the library's contract's, and the deck's transport ([deck-transport.md](deck-transport.md), proposed) uses the same pair | built with the browser's move to Core |
| No text field exists yet; the first is the library's search | the prepared drive in the library's order of work ([library.md](library.md#9-order-of-work)). Until then the field and the keyboard are checked by Core's tests and a picture of a field made for the test |
| One keyboard layout: which characters a key makes is the target's, and a controller has only a US layout until a setting names another | a row, when a second layout is wanted |
| The pointer's numbers are unmeasured: the least time between two motions sent for motion alone, the cursor's speed and hiding and a wheel's rows are provisional constants. The speed is a constant until the settings row `pointer.speed` has a place ([the plan](../ui-plan.md#decisions-for-the-owner), decision 7) | the owner's hand on the unit and, for the time between motions, its counters with the pointer moving; that decision |
| The contract has no checked entry for a number from outside the library: an `Input` whose tag or enum is out of range, or a `Listing` of more than `constants.browser.rows_most` rows, is a caller's fault | a checked entry from bytes, with the first caller that is not Zig |
| The hotkeys are first values | the owner's use |
