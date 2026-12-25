# ui: the interface's state, what it is sent and what it shows

**Proposed; nothing here is in code.** One model of everything on a screen that is not a
deck's own state, one function that changes it, and the projections that show it. A
controller and a desktop run the same model with the same inputs; a target supplies its
devices and its display. What exists today and what moves is in
[the audit](../ui-audit.md); the order of work is in [the plan](../ui-plan.md).

## The contract

| Rule | |
|---|---|
| One state | `ui.Model` holds the interface's state and nothing holds a copy that it changes. A deck's state stays the deck's ([deck.md](deck.md)): the model may say which deck a screen shows, never what that deck is |
| One writer | `ui.step` is the only code that changes a `Model`, called by one thread a program: a controller's controls thread, a desktop's owner task |
| Fed by messages | every change begins as a `ui.Input`, taken in the order it happened. Nothing is sampled beside the stream |
| Says, never does | `step` is pure: it reads no clock, device or file. What must be done leaves as `ui.Effect`s, which the caller carries out |
| Shown from the model | a screen, a light and a cursor are functions of the model and of what the decks publish. No display keeps interface state |
| Fixed | a `Model`, an `Input` and an `Effect` are plain values of fixed size with no pointer or slice, so one crosses a thread through `rt.Published` or a ring and a language boundary as bytes |

## The parts

| Part | Is | Where |
|---|---|---|
| A source | a device read by the target and turned into inputs: a controller's link controls, a touch panel, a keyboard, a pointing device, a desktop's window | the target |
| `ui.Input` | one thing that happened, with its time | Core |
| `ui.keys` | which key, with which modifiers, is which action: one table | Core |
| `ui.Model` | the state | Core |
| `ui.step(model, input, effects)` | the model after the input, and what is to be done | Core |
| `ui.Effect` | a row to set, a load, a browse, an eject, a pairing, a deck's control | Core; carried out by the target |
| `ui.menu` | the settings menu's tabs and rows, made from [the settings table](settings.md) | Core |
| `scene` | the frame's draw list from the model and the decks' views ([scene.md](scene.md)) | Core |
| A display | paints a draw list ([draw.md](draw.md)) | the target |

```
sources ──► Input ──► step ──► Model ──► published ──► scene ──► display
 (target)   (ring)   (one writer)  │                  (draw thread, on a frame's event)
                                   └──► Effects ──► decks' rings, the disk, the network
```

## Inputs

An input is a tag and integers, at most 16 bytes, with the time its device gave on the
monotonic clock a link's reply is stamped by.

| Input | Carries | From |
|---|---|---|
| `action` | an `Action` and a value | a controller's control through its board's map; a key through `ui.keys` |
| `key` | a `Key` (below), down or up, whether it is a repeat, the modifiers held | a keyboard |
| `text` | one Unicode scalar | a keyboard's key that makes a character |
| `motion` | `dx`, `dy` in the device's counts, summed over one wake | a pointing device |
| `button` | which (`primary`, `secondary`, `middle`), down or up | a pointing device |
| `wheel` | notches, signed | a pointing device |
| `touch` | a place on the panel and a phase (`press`, `move`, `release`) | a touch panel, after its own settling |
| `device` | a kind (`keyboard`, `pointer`), present or gone | the target's device watch |
| `listing` | a page's generation, count, state and what it offers | the listing's holder |
| `pairing` | the pairing's standing | the network's holder |
| `store` | the settings store's state ([settings-store.md](settings-store.md#saving)) | the store's keeper |
| `settings` | the values a primary drive brought | the store's keeper |
| `row` | a row a deck changed itself, with its deck and value (QUANTIZE, TEMPO RANGE) | that deck's report |
| `tick` | the time | the caller, only while the model says something is due |

| Rule | |
|---|---|
| A controller's control and a hotkey are one input | a key bound to an action enters as the same `action` the controller's own control sends, so nothing downstream knows the source |
| A deck's control is not interface state | an `action` that is a deck's (PLAY, a pad, the slider) leaves `step` as a `deck` effect for that deck's ring, in order with the rest. A key held makes one press: a keyboard's repeats of a deck's action are dropped where the key is decoded, because the deck owns its holds |
| Motion never reaches a deck | a pointing device's motion moves the cursor and nothing else. What a press means for a deck travels as that deck's event |
| A device's own filtering stays with the device | a resistive panel's settling, a link's debounce and a keyboard's scan codes are the target's. An input is what happened, in the model's terms |
| Loss is stated | a source that lost events (a full queue, a dropped report) sends every level it holds afresh, as a link does after a gap |

### Keys

`Key` is Core's own enum of the keys an interface acts on, not a platform's code: the
arrows, `enter`, `escape`, `tab`, `backspace`, `delete`, `home`, `end`, `page_up`,
`page_down`, `space`, `f1` to `f12`. Modifiers are a set: `shift`, `control`, `alt`,
`super`. A target maps its platform's codes to these once (Linux key codes on a
controller, the window system's on a desktop). A character is a `text` input, made by the
target from its layout.

### Actions

One vocabulary for what a control asks, in two groups.

| Group | Actions | Goes to |
|---|---|---|
| Interface | `menu`, `browser`, `back`, `open`, `next`, `previous` (a value: how many), `tab_next`, `tab_previous`, `activate`, `load` (a deck), `eject` (a socket), `pair`, `search`, `standby` | the model |
| A deck's | Core's deck controls ([control.md](control.md)): a deck, a control, its level or value | that deck, as an effect |

The hotkeys, `ui.keys`, one table in Core, the same on every target:

| Key | Action |
|---|---|
| arrows | focus moves that way |
| `enter`, `space` | `activate` the focused target |
| `escape` | `back`: close the keyboard, then the panel on top |
| `tab`, `shift`+`tab` | `tab_next`, `tab_previous` |
| `page_up`, `page_down`, `home`, `end` | the focused list by a page, to its ends |
| `f1` | `menu` |
| `f2` | `browser` |
| `f3` | `search` |
| `f5`, `f6` | `load` into the first, the second deck |
| a character, with a text field focused | into the field |
| `control`+`f` | `search` |

The table is first values for the owner's hands. A deck's actions on keys (PLAY, CUE) are
rows of the same table, added when the deck's vocabulary is in Core.

## The model

| Field | Is |
|---|---|
| `panel` | what is over the decks: none, the menu, the browser, the pairing box |
| `menu` | its tab, scroll and the last tab shown |
| `browser` | the page's generation, the selection, the scroll and what is pending. Never the rows: they stay the listing's, read by the display |
| `focus` | the target a key acts on: a `Target` of the panel on top ([scene.md](scene.md), `targets`) |
| `cursor` | its place on the panel in pixels, whether it is shown, and when it last moved |
| `text` | the text field in use: which, its bytes (at most `constants.ui.text_most`), its length and the caret |
| `keyboard` | whether the on-screen keyboard is up, and its page (letters, figures) |
| `devices` | whether a keyboard is present and whether a pointer is |
| `overlay` | each deck's brake, start and lift panel: shown, and when it last changed |
| `settings` | the settings in force, `Settings.Values`: the one copy |
| `store` | the store's state, for the menu's header |
| `now` | the time of the last input, so nothing reads a clock |

A model is published whole after a wake in which it changed, and not otherwise. Its size
is bounded by `constants.ui.model_most_bytes`, checked at compile time, so its copy is a
stated cost to each reader.

### Targets, focus and the cursor

Every place a screen acts on is a `Target` from one function of `scene.targets`, which
both draws the place and finds it.

| Way in | Becomes |
|---|---|
| a touch's press at a place | `targets.at(place)`, then that target activated |
| a pointing device's primary button, at the cursor | the same |
| `activate` (`enter`), on the focus | that target activated |

So one function says what a target does, however it was reached.

| Rule | |
|---|---|
| The cursor | moves by `motion` scaled by `pointer.speed`, clamped to the panel. Shown from its first motion; hidden `constants.ui.cursor_hide_ms` after its last and at any touch |
| Hover | moves the focus to the target under the cursor and does nothing else. No panel opens by hover |
| A wheel | scrolls the list under the cursor, as `next` and `previous` |
| Focus's order | within a panel, by the targets' places: an arrow goes to the nearest target that way, and stops at an edge. A list's rows scroll to keep the focus in sight |
| Focus shown | a mark on the focused target, drawn only after a key or a pointer was used, never for touch alone |
| A panel opened | takes the focus at its first target, or the one it last held |

### The menu

The settings menu is made from [the settings table](settings.md): a tab for each
`Row.tab`, a row for each setting that applies to this device, its words from the row's
label, unit and its value as the table writes it. A target adds rows that only say
something (its build, its addresses), as data.

| Kind | Activated | `next`, `previous` |
|---|---|---|
| `boolean` | the other value | the same |
| `choice` | the next option, around | forward, back |
| `integer` | nothing | a step up, down, held at its ends |

A change leaves as a `set` effect for the row's owner and is in the model's `settings` in
the same step ([settings-store.md](settings-store.md)).

### Text and the on-screen keyboard

A text field is a target. With it focused, a `text` input goes in at the caret, and
`backspace`, `delete`, the arrows, `home` and `end` edit it. `enter` gives the text to the
field's owner as an effect; `escape` leaves it. The library's search is the first field.

The on-screen keyboard is a panel of targets, each a character or an edit key, that makes
the same `text` and `key` inputs a keyboard does, so a field knows one source.

| `keyboard.onscreen` | The keyboard is up |
|---|---|
| `auto` | while a text field is focused and no keyboard is present. A keyboard arriving takes it down; one leaving puts it up |
| `always` | while a text field is focused |
| `never` | never |

## Effects

A fixed list, `constants.ui.effects_most` an input, checked at compile time against the
most any input makes. An effect that does not fit is counted and never written past.

| Effect | To |
|---|---|
| `deck` | a deck's ring: a control, a load, a row |
| `set` | the settings store's keeper: a row changed |
| `browse`, `load`, `eject`, `search` | the listing's holder |
| `pair` | the network's holder |
| `device` | the target: a brightness to write, a standby asked |
| `tick_at` | the caller: when the model next needs the time (the cursor's hiding, an overlay's end). None, and the caller sets no timer |

## Shown

| Projection | From | Is |
|---|---|---|
| The screen | the model; each deck's view from its report; the listing's rows | `scene`'s draw list: the decks, the panel on top, the keyboard, the focus's mark, the cursor last |
| A jog's face | the deck's view; the model's `settings` | one value a target's frame is made from |
| The lights | each deck's lights ([deck.md](deck.md)); the model, for a light that is the interface's (a socket's, standby's) | a named light off, on or blinking, the time handed in |
| A desktop's window | the model, copied out whole with its generation | native controls or the scene's list, as the shell chooses |

The scene's inputs become fixed values where they cross a boundary; a slice is borrowed
only inside the call that builds a frame.

## Work and storage

| Bound | |
|---|---|
| Storage | a `Model`, an `Effects` and the caller's rings, placed before the threads start. No allocation |
| A step | constant work but for a focus's move, which looks at one panel's targets, at most `constants.ui.targets_most` |
| A wake | a source's events are read to a stated most; motion is summed to one input a wake, so a pointing device's 1,000 reports a second are one step and one publication a wake |
| Publication | once a wake, only when the model changed |
| A frame | built when the display's frame event comes and the model's or a deck's generation moved since the last frame; otherwise nothing is built or painted |
| Overload | an input ring full: the source's levels are sent afresh when there is room, and the loss counted. Never a block |
| Atomics | none of its own: the model crosses in `rt.Published`, whose generation is 32 bits ([realtime.md](realtime.md)) |

## How it is checked

| Check | Where |
|---|---|
| each input's row above as a case of `step`, with the model and effects it leaves | Core's tests, a host and the 32-bit target |
| a touch, a click and `enter` on one target leave the same model and effects | Core's tests |
| the most effects an input makes fits the list; the model fits its bound | compile time |
| the same inputs give the same model on a controller and a desktop | one recorded sequence replayed by both programs' tests |
| the frame for a model is the same list every time | the scene's tests |
| a key, a pointer's motion and a click through the controls thread to a picture | the controller's display area on the emulator, with an emulated keyboard and pointer |
| a keyboard and a pointing device attached, removed and attached again while both decks play | the unit, with the decks' counters |

## Gaps

| Gap | What closes it |
|---|---|
| The deck's controls' vocabulary is the XDJ-XZ's byte map today; a hotkey for a deck's control waits on it in Core | the deck's plan |
| The list's focus and the queue's ([deck-transport.md](deck-transport.md), proposed) and this focus are to be one definition: a position there is an entry's identity, here a target | agreed with the deck's and the library's contracts before the browser moves |
| One keyboard layout: which characters a key makes is the target's, and a controller has only a US layout until a setting names another | a row, when a second layout is wanted |
| The pointer's buttons and whether it has a wheel were not read on the unit: its node gave keys and relative axes | the unit: the device's capability bits |
| The hotkeys are first values | the owner's use |
