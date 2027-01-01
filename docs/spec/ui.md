# ui: the interface's state, what it is sent and what it shows

**Proposed; of this the keys and their table (`src/ui/keys.zig`), the inputs that carry no deck's value (`src/ui/input.zig`), the targets (`src/ui/target.zig`), of the model the cursor, `hot`, the panel, the menu's tab, the browser (`src/ui/browser.zig`), the decks' panels, the pairing box and the devices, with their part of the step (`src/ui/model.zig`), and the effects to the listing's, a deck's and the network's holders (`src/ui/effect.zig`) are in code. Nothing uses them yet.** One model of everything on a screen that is not a
deck's own state, one function that changes it, and the projections that show it. A
controller and a desktop run the same model with the same inputs; a target supplies its
devices and its display. What exists today and what moves is in
[the audit](../ui-audit.md); the order of work is in [the plan](../ui-plan.md).

## The contract

| Rule | |
|---|---|
| One state | `ui.Model` holds the interface's state and nothing holds a copy that it changes. A deck's state stays the deck's ([deck.md](deck.md)): the model may say which deck a screen shows, never what that deck is |
| One writer | `ui.step`, with `ui.listed`, `ui.paired`, `ui.adjusted` and `ui.refused` for what the caller hands in by name, is the only code that changes a `Model`, called by one thread a program: a controller's controls thread, a desktop's owner task |
| Fed by messages | something that happened reaches the step as a `ui.Input` from a ring or a device, in the order it happened. Something that stands (a page, the pairing, a drive's settings) is read from the value its one holder publishes when that value's generation moved, and handed to the step as an input. Nothing else is looked at |
| Says, never does | `step` is pure: it reads no clock, device or file. What must be done leaves as `ui.Effect`s, which the caller carries out |
| Shown from the model | a screen, a light and a cursor are functions of the model and of what the decks publish. No display and no native control keeps interface state |
| Fixed | a `Model`, an `Input` and an `Effect` have a defined layout: `extern` structs of fixed size, each tag and enum an integer of stated width, each optional a value and a present flag, no pointer, slice or `usize`. One crosses a thread through `rt.Published` or a ring and a language boundary as it is. Core owns the C declaration of each, made or checked from the Zig type, so no header is kept by hand |

## The parts

| Part | Is | Where |
|---|---|---|
| A source | a device read by the target and turned into inputs: a controller's link controls, a touch panel, a keyboard, a pointing device, a desktop's window | the target |
| `ui.Input` | one thing that happened, with its time | Core |
| `ui.keys` | which key, with which modifiers, is which action: one table, applied by the step | Core |
| `ui.Model` | the state | Core |
| `ui.step(model, input, effects)`, at a target's scene | the model after the input, and what is to be done | Core |
| `ui.Effect` | a row set, a load, a browse, an eject, a pairing, a deck's control | Core; carried out by the caller |
| `ui.menu` | the settings menu's tabs and rows, made from [the settings table](settings.md) | Core |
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

| Input | Carries | From |
|---|---|---|
| `action` | an `Action` and a value | a controller's own control, through its board's map |
| `key` | a `Key` (below), down or up, whether it is a repeat, the modifiers held | a keyboard |
| `text` | one Unicode scalar | a keyboard's key that makes a character, after its `key`. A platform that composes (dead keys, an input method) sends each committed scalar in order; composition is the platform's and never the model's |
| `motion` | `dx`, `dy` in the device's counts, summed since the last | a pointing device |
| `button` | which (`primary`, `secondary`, `middle`), down or up | a pointing device |
| `wheel` | notches, positive towards a list's end | a pointing device |
| `place` | a pointer at a place in the view | a target whose window system owns the cursor; it sends this and never `motion` |
| `touch` | a place on the panel and a phase (`press`, `move`, `release`) | a touch panel, after its own settling |
| `device` | a kind (`keyboard`, `pointer`), present or gone | the target's device watch |
| `row` | a row a deck changed itself, with its deck and value (QUANTIZE, TEMPO RANGE) | that deck's messages to its controls |
| `adjusted` | a deck whose brake, start or lift its own control changed: its panel opens or stays up (`ui.adjusted`) | the caller, from that control |
| `refused` | a press a deck's state refused, with the deck and the deck's reason ([deck.md](deck.md)), which the model shows on that deck's panel for `constants.ui.refusal_ms` (proposed 1,000) | the caller |
| `tick` | the time | the caller, only while the model says something is due |

Three inputs are too large for a ring and never cross one. The caller reads each from the
value its holder publishes, when that value's generation moved, and hands it to the step
borrowed for the call:

| Input | Carries | Published by |
|---|---|---|
| `listing` | a page's generation, count, whether it can be chosen from, and what it offers: which rows open or eject, a bit a row, and whether there is a page above, before and after; never its rows. Handed in by `ui.listed`, whose answer is whether the model changed | the listing's holder |
| `pairing` | the pairing's standing: whether a code stands, and when the last one ended (`ui.paired`) | the network's holder |
| `store` | the settings store's state and, when a primary drive brought a file, its values and the primary's generation ([settings-store.md](settings-store.md)) | the store's keeper |

| Rule | |
|---|---|
| The step binds keys | a target sends what was pressed, `key` and `text`, and knows no binding. The step alone applies `ui.keys`, because what a key means depends on the model (with a text field focused the arrows edit; without one they move) |
| A controller's control and a hotkey are one action | the step turns a bound `key` into the `Action` a controller's own control sends as `action`, and handles both in one place |
| A deck's control is not interface state | an action that is a deck's (PLAY, a pad, the slider) leaves the step as a `deck` effect for that deck's ring, in order with the rest. A `key` that is a repeat is dropped by the step when its binding is a deck's action, because the deck owns its holds |
| Motion never reaches a deck | a pointing device's motion moves the cursor and nothing else. What a press means for a deck travels as that deck's event |
| A key that makes a character | sends `key` then `text`. With a text field focused and no `control`, `alt` or `super` held, the step takes the `text` and passes over that `key`; otherwise it takes the `key` and passes over the `text` |
| A device's own filtering stays with the device | a resistive panel's settling, a link's debounce and a keyboard's scan codes are the target's. An input is what happened, in the model's terms |
| Loss is stated | a source that lost events (a full queue, a dropped report) sends every level it holds afresh, as a link does after a gap |

### Keys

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
| Interface | `menu`, `browser`, `back`, `open`, `next`, `previous` (a value: how many), `increase`, `decrease`, `page_next`, `page_previous`, `first`, `last`, `tab_next`, `tab_previous`, `activate`, `load` (a deck), `eject` (a socket), `pair`, `search`, `keyboard`, `standby` | the model |
| A deck's | Core's deck controls ([control.md](control.md)): a deck, a control, its level or value | that deck, as an effect |

| Action | Does |
|---|---|
| `next`, `previous` | move the focus along a list or a panel's targets, by the value; never change a value |
| `increase`, `decrease` | change the focused row's value a step; nothing on a target with no value |
| `activate` | what a press on the focused target does |
| `back` | the first of these that applies: the on-screen keyboard down; the text field left; the panel on top closed |
| `keyboard` | puts the on-screen keyboard up or down for the focused text field, whatever its setting |

The hotkeys, `ui.keys`, one table in Core, the same on every target:

| Key | Action |
|---|---|
| up, down | `previous`, `next` |
| left, right | `decrease`, `increase` on a row with a value; else the focus moves that way |
| `enter`; `space` with no text field focused | `activate` |
| `escape` | `back` |
| `tab`, `shift`+`tab` | `tab_next`, `tab_previous` |
| `page_up`, `page_down`, `home`, `end` | `page_previous`, `page_next`, `first`, `last`: the focused list by a page, to its ends. In the browser a page is the folder's next or last page, asked of its holder; `first` and `last` do nothing there until the holder can give a folder's ends |
| `f1` | `menu` |
| `f2` | `browser` |
| `f3`; `control`+`f` | `search` |
| `f4` | `keyboard` |
| `f5`, `f6` | `load` into the first, the second deck |

A controller's browse encoder sends `next` and `previous` and its push `activate`. On a row
with a number, `activate` begins and ends changing it, and while it is being changed
`next` and `previous` are `increase` and `decrease`: so one encoder reaches every row.

A row's modifiers are matched exactly. A held key's repeats ask again only where the action
is a move (`next`, `previous`, `increase`, `decrease`, a page): a held key opens a panel,
presses a target or loads a deck once.

The table is first values for the owner's hands, and a subset: a key a keyboard has and
the table does not name does nothing, and no function is assumed of a keyboard beyond the
keys named here. A deck's actions on keys (PLAY, CUE) are
rows of the same table, added when the deck's vocabulary is in Core.

## The model

| Field | Is |
|---|---|
| `over` | what is over the decks: none, the menu or the browser, one at a time, so closing one shows the decks. The pairing box lies over either and is a flag of its own |
| `tab` | the menu's tab, by its number: the one shown, and the one it opens on. `tab_next` and `tab_previous` stop at the last and the first |
| `menu` | how far the tab shown is scrolled |
| `browser` | the page's facts (`ui.Listing`), the selection, the scroll and whether something asked is pending. Never the rows: they stay the listing's |
| `focus` | the target a key acts on: a `Target` of the panel on top ([scene.md](scene.md), `targets`), and whether a row's number is being changed |
| `hot` | the target under the pointer while one is in use, or none: found again after every input, so a panel opened under a pointer at rest is marked |
| `cursor` | its place in the view in fifths of a pixel (`constants.ui.cursor_parts`), so that slow motion adds up; whether it is shown; and when it last moved |
| `text` | the text field in use: which, its bytes (at most `constants.ui.text_most`, proposed 64), its length and the caret |
| `keyboard` | whether the on-screen keyboard is up, and its page (letters, figures) |
| `devices` | whether a keyboard is present and whether a pointer is |
| `panels` | each deck's brake, start and lift panel: when it last began to grow, and when it was last adjusted. `scene.overlay_times` reads both, so the model and the drawing agree on when it is whole. Opened or kept up by a press or a finger moving on its opener or on the whole panel, by a click there, and by the deck's own control (`ui.adjusted`). Its parts are pressed only while it is whole; until then a place on it is what is beneath. A part's press is an effect: what it changes, and whether the panel is locked, is the deck's |
| `pairing` | whether a code stands, and when the last one ended. The box is up while one does and `pairing_said_ns` after, and takes every press on it. CANCEL is an effect only while a code stands |
| `settings` | the settings in force, `Settings.Values`: the one copy, and the generation of the primary drive they were last read from |
| `store` | the store's state, for the menu's header |
| `now` | the time of the last input, so nothing reads a clock |

A model is published whole after a wake in which it changed, and not otherwise. Its size
is at most `constants.ui.model_most_bytes` (proposed 1,024), checked at compile time, so
its copy is a stated cost to each reader.

### Targets, focus and the cursor

Every place a screen acts on is a `Target` (`src/ui/target.zig`, in code): a kind, a deck
and which of its kind, by numbers alone. `scene.targets.at` finds the one at a place from
what is over the decks (`ui.Showing`), and `boxOf` gives its place back, from the boxes the
scene draws. What is drawn last is found first: a deck's panel, the pairing box, then the
browser or the menu.

| Way in | Becomes |
|---|---|
| a touch's press at a place | `targets.at(place)`, then that target activated |
| a pointing device's primary button, at the cursor | the same |
| `activate`, on the focus | that target activated |

So one function says what a target does, however it was reached.

| Rule | |
|---|---|
| The cursor | moves by `motion`: `speed` fifths of a pixel a count, where `speed` is `pointer.speed`, so 5 is a pixel a count; clamped to the panel. Shown from its first motion; hidden `constants.ui.cursor_hide_ms` (3,000, a guess) after its last motion or press, at any touch, and when the last pointing device goes. Drawn only on a target with no cursor of its own: where `place` is the input the model holds the place and the scene draws none |
| Hover | sets `hot` and nothing else: the focus stays where it is, no panel opens, no value changes |
| A click with the cursor hidden | shows the cursor where it is and presses nothing: nobody saw what it was on. A target whose window system owns the cursor sends the `place` before each `button`, so there a click always acts |
| A row of the browser | a touch or a click chooses it; `activate` and OPEN open the one chosen. It is the one target where `activate` differs from the other two |
| A press or a click | activates the target and gives it the focus, but for an on-screen key, which never takes the focus from its text field |
| A wheel | scrolls the list on top, the one list a screen shows, wherever the cursor is: `constants.ui.wheel_rows` (3, a guess) a notch, held at its ends. The row chosen and the focus stay, in sight or not, and the next move brings the list back to them. So does the first press of `activate`, OPEN or `load` on a row out of sight, and does no more: nobody saw what it was on. Nothing scrolls while a page is asked for or not ready. It keeps a cursor that is shown and does not bring back a hidden one |
| Focus's order | within a panel, by the targets' places: `next` and `previous` go along a list, an arrow to the nearest target that way, each stopping at an edge. A list scrolls to keep the focus in sight |
| Focus shown | a mark on the focused target, drawn only after a key or a controller's control moved it, never for touch alone. `hot` is a fainter mark, drawn while the cursor is shown |
| A panel opened | takes the focus at its first target, or the one it last held |

### The menu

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

### Text and the on-screen keyboard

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

A fixed list, `constants.ui.effects_most` an input (16; the most any input makes today is
one). An effect that does not fit is counted and never written
past.

| Effect | To |
|---|---|
| `deck` | a deck's ring: a control, a load, a row, a part of its panel (`part`) |
| `set` | the target: a device row to act on (a brightness, the pointer's speed) |
| a page asked for (`up`, `previous`, `next`, `refresh`, `enter`), `load`, `eject`, `search` | the listing's holder. Each names the page's generation and the row, so a page gone since names no other file. After a page is asked for nothing more is asked or chosen until a page of another generation comes, or `ui.refused` says that the asking could not be taken. The holder answers every page asked for with a new generation, also where it finds nothing to do, but for one that names an older generation than its own: that is already answered, and it does nothing with it. `ui.refused` is the caller's, for a ring that was full. The browser put up again starts at the page's first row and may ask, whatever was left unanswered. `search` carries the field's text at `enter`; a query as it is typed is not sent |
| `pair`, `cancel` (the code that stands) | the network's holder |
| `standby` | the target |
| `tick_at` | the caller: when the model next needs the time (the cursor's hiding, a deck's panel becoming whole or beginning to go, the pairing box's end). Said by every step beside its effects, in place of the last one said. The frames between, while a panel grows or goes, are the drawing's. None, and the caller needs no timer |

The settings store's keeper is sent no value: it reads the published model's `settings`
and writes them by its own rule. The model counts its settings' changes apart from its own
generation (`settings_generation`: a cursor's motion moves the one and not the other), and
when a step moves that count the caller wakes the keeper's thread. The wake carries nothing
and may be lost or doubled without harm: the keeper compares the count with the one it last
saved, and looks again at its own next deadline.

The caller is the thread that runs the step: a controller's controls thread, a desktop's
owner task. On a desktop every effect but `set` and `standby` is carried out inside the
library; no effect crosses the bridge to be routed back. An effect that cannot be carried
out (a ring full) comes back through `ui.refused` when it is a page asked for. A load, an eject, a cancel or a deck's that met a full ring is counted by the caller and the press is lost: nothing in the model shows it as done, so the model never shows what was not
done. A code whose cancel was lost stands, its box up, and CANCEL can be pressed again.

## Shown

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

| Bound | |
|---|---|
| Storage | a `Model`, an `Effects` and the caller's rings, placed before the threads start. No allocation |
| A step | constant work but for a focus's move, which looks at one panel's targets, at most `constants.ui.targets_most` (proposed 64) |
| A pointing device | its node is read whenever it has events, so the kernel's queue does not fill. Motion is summed by the caller and sent as one `motion` no more often than once in `constants.ui.motion_ms` (proposed 16, a panel refresh); a button or the wheel is sent at once, after the motion summed before it. So a device's 1,000 reports a second are at most 63 motion steps and publications a second |
| Other sources | read to a stated most of events a wake |
| Publication | once a wake, only when the model changed |
| A frame | built when the display's frame event comes and what would be drawn differs from the last frame: the model's generation moved, how far a deck's panel has grown or whether the pairing box is up differs at the frame's time, the code that stands or the whole seconds or tries it has left differ, a deck's view differs or the deck is moving, a waveform changed, or a blink's edge is due. Otherwise nothing is built or painted |
| Overload | an input ring full: the source's levels are sent afresh when there is room, and the loss counted. Never a block |
| Atomics | none of its own: the model crosses in `rt.Published`, whose generation is 32 bits ([realtime.md](realtime.md)) |

## Which clock

The step reads no clock. Every time in the model is one a caller gave: an input's `at` and
a `tick`'s, both the caller's monotonic clock (`units.MonoNs`). So each of the model's times
(a hold, an overlay's end, the cursor's hiding, a refusal's mark, `motion_ms`) is measured
on that one clock, and a test gives the times it likes: no check of this module waits.

## How it is checked

| Check | Where |
|---|---|
| each input's row above as a case of `step`, with the model and effects it leaves | Core's tests, a host and the 32-bit target |
| a touch, a click and, but for a browser's row, `activate` on one target leave the same model and effects | Core's tests |
| the most effects an input makes fits the list; the model and an input fit their bounds; each C declaration matches its type | compile time |
| the same inputs give the same model on a controller and a desktop | one recorded sequence replayed by both programs' tests |
| the frame for a model is the same list every time | the scene's tests |
| a key, a pointer's motion and a click through the controls thread to a picture | the controller's display area on the emulator, with an emulated keyboard and pointer |
| publications a second with the pointer moving are at most 63 | the controller's counters, the emulator and the unit |
| a keyboard and a pointing device attached, removed and attached again while both decks play | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The deck's controls' vocabulary is the XDJ-XZ's byte map today; a hotkey for a deck's control waits on it in Core | the deck's plan |
| A position in a list is the list value and an entry's identity, in the focus on a list's row and in the list a deck follows alike, so a list sorted or read again keeps both. The list value is the library's contract's, and the deck's transport ([deck-transport.md](deck-transport.md), proposed) uses the same pair | built with the browser's move to Core |
| No text field exists yet; the first is the library's search | the library's plan. Until then the field and the keyboard are checked by Core's tests and a picture of a field made for the test |
| One keyboard layout: which characters a key makes is the target's, and a controller has only a US layout until a setting names another | a row, when a second layout is wanted |
| The bounds above are proposed and unmeasured: the model's size, the pointer's interval, the cursor's speed and hiding | the model as built; the owner's hand on the unit |
| A number from outside the library is not checked: an `Input` whose tag or enum is out of range, or a `Listing` of more than `ui.rows_most` rows, is a caller's fault | a checked entry from bytes, with the first caller that is not Zig |
| `open`, `eject`, `pair` and `standby` are not in `keys.Action` | each with the part of the model it acts on |
| The hotkeys are first values | the owner's use |
