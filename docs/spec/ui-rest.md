# What the interface is still to do

Status: Proposed.
Source: none yet.

What is designed for [the interface's state](ui.md) and not built. Each part joins the page of its function when it is. The order of work is in [the plan](../plan.md#the-interface).

## Implements

| Definition | Here |
|---|---|
| spec:library/views-and-selection#desktop-follows, spec:library/views-and-selection#turn-on-decks | [a desktop's selection](#a-desktops-selection), [the lanes' zoom](#the-lanes-zoom) |

## Interfaces

### Inputs

| Input | Carries | From |
|---|---|---|
| `text` | one Unicode scalar | a keyboard's key that makes a character, after its `key`. A platform that composes (dead keys, an input method) sends each committed scalar in order; composing is the platform's and never the model's |
| `place` | a pointer at a place in the view | a program whose window system owns the cursor. It sends this and never `motion` |
| `device`, a keyboard | present or gone | the program's watch of its devices |
| `row` | a row that a deck changed itself, with its deck and value (QUANTIZE, TEMPO RANGE) | the caller, from that deck's report as it reads it |
| `deck_refused` | a press that a deck's state refused, with the deck and [its reason](deck.md), which is shown as a short word on that deck, drawn as [the design](../../../docs/design/elements.md#a-banner) has it, for `ui.refusal_ms` (1,000, a first value) | the caller |
| `tick` at a time | at or after the time that `tick_at` says, and none while it says none | the caller |
| `store`, handed in by name | the settings store's state and, when a chosen drive brought a file, its values and its generation ([settings-store.md](settings-store.md)) | the store's keeper |

### Actions

| Action | Does |
|---|---|
| `search` | the browser with its search field selected. Nothing until the library's search exists |
| `profile` | asks for the profile of that number: in essence a drive, with its own prepare playlist, selected playlist, place in the folders and view. The number is its socket's |
| `profile_next` | asks for the next profile there is, by number, round: [which that is](profiles.md#the-keys) |
| `increase`, `decrease` | change the selected row's value a step; nothing on a place with no value. A held key's repeats ask them again, as they do a move |
| `details` | asks for the chosen row's own page, where [it has one](#pages-that-are-not-files) |
| `waveform` | with the decks alone, the lanes' waveform or their spectrogram, whichever they do not show: [what a lane shows](#what-a-lane-shows). Nothing with anything over the decks |
| `keyboard` | puts the on-screen keyboard up or down for the focused text field, whatever its setting |
| `standby` | what [standby](../../../docs/specs/system/standby.md) is asked by |
| `source_network`, `prepare_add`, `prepare_show`, `time_mode` | named for the controls that will ask them. What each does is the design's [table of controls](../../../docs/design/interaction.md) |
| `pair` | a code asked for, as the menu's PAIR does. What will ask it is not stated |
| a deck's controls ([control.md](control.md)): a deck, a control, its level or value | leave the step as a `deck` effect for that deck's ring, in order with the rest. A key that is a repeat is dropped where it asks a deck's action, as the deck owns its holds |

### Keys

| Action | A player's keyboard | A Mac |
|---|---|---|
| `view_next`, `view_previous`, the objects, the ways, `activate`, `back`, `home`, the pages | as [built](ui.md#keys) | the same |
| `section_next`, `section_previous` | as built | `alt`+`super`+right, `alt`+`super`+left |
| `menu`, `browser`, `load_first`, `load_second` | as built | none |
| `decrease`, `increase` | left and right on a row of the menu, which has no place to its sides | the same |
| `search` | `super`+`space` (decided) | `super`+`f` |
| `profile` (decided) | `super`+`1` and on, by the figure; SHIFT with LOAD 1 or LOAD 2 is 1 or 2 | none |
| `profile_next` (decided) | `super`+`tab` | none: the system's |
| `keyboard` | `f4` | none |

`space` is `activate` only with no text field selected. On a player, SHIFT with the push of its selector is `waveform`. A Mac's differ where its
system or its own menus have a key already. There they are the model's only while the painted view has the keyboard's focus, but for `search` and the two of the
views. The step says which view was asked for and does not assume that it is the one that draws it: a desktop's browser and settings are its own, and its program puts them up.

### The model

| Field | Is |
|---|---|
| `focus` | whether a row's number is being changed |
| `scale_said` | when the lanes' size was last asked to change, for the time that its words show. The size itself is in `settings` |
| `text` | the text field in use: which, its bytes (at most `ui.text_most`, 64), its length and the caret |
| `keyboard` | whether the on-screen keyboard is up, and its page (letters, figures) |
| `devices` | whether a keyboard is present |
| `settings` | the settings in force, `Settings.Values`, and the generation of the chosen drive that they were last read from. Beside them the chosen drive's values, which a save writes, as [a row may wait or be left out](settings-store.md#the-chosen-drive), where what the menu shows of each is said too; and the values of [the player's own rows](settings-store.md#the-players-own-settings) |
| `store` | the store's state, for the menu's header |
| `now` | the time of the last input, so nothing reads a clock |

A model is published whole after a wake in which it changed, and not otherwise. This library then owns the C declaration of a model, an input and an effect, made or checked from the Zig
type, so that no header is kept by hand.

### Effects

| Effect | To |
|---|---|
| `deck` | a deck's ring: a control, a load, a row, and `part` in place of the caller's carrying |
| `set` | the program: a device's row to act on (a brightness, the pointer's speed) |
| `search` | the listing's holder: the field's text, at `enter`. A query as it is typed is not sent |
| `pair` | the network's holder |
| `cell`, `details` | the listing's holder: a cell of a row pressed, by its number, and a row's own page asked for. Each names the page's generation and the row, and waits for its answer as a page asked for does, by `refused` too. With `cell` the EJECT at a row's right leaves it, and `eject` goes |
| `standby` | the program |
| `view` | a desktop's program: a view that its own controls show, asked for by a key |
| `selected` | a desktop's program: the target that the selection was moved to by an input that is not the cursor's own |
| `profile` | the settings' keeper: a profile's number, or the next, which [the keeper works out](profiles.md#the-keys). It answers also where nothing changed, so that the screen can say so; that answer, an input, is not written yet |
| `tick_at` | the caller: when the model next needs the time (a deck's panel becoming whole or beginning to go, a box's end). Said by every step beside its effects, in place of the last one said. The frames between, while a panel grows or goes, are the drawing's. With none the caller needs no timer |

The settings store's keeper is sent no value: it reads the published model's `settings` and writes them by its own rule. The model counts its settings' changes
apart from its own generation (`settings_generation`: a move of the selection moves the one and not the other), and when a step moves that count the caller wakes the
keeper's thread. The wake carries nothing and may be lost or doubled without harm: the keeper compares the count with the one it last saved, and looks again
at its own next deadline.

On a desktop every effect but `set` and `standby` is carried out inside the library; none crosses the bridge to be routed back.

### Shown

A player's screen is drawn from the model today. To come:

| | From | Is |
|---|---|---|
| A jog's face | the deck's view; the model's `settings` | one value that a program's frame is made from |
| The lights | each deck's [lights](deck-lights.md); the model, for a light that is the interface's (a socket's, standby's) | a named light off, on or blinking, the time handed in |
| A desktop's window | the model, copied out whole with its generation | the scene's list for everything that a player also shows (the decks, the menu, the browser, the keyboard); the system's controls only for what is the desktop's alone and not in the model (this computer's name, its shared folder, where it announces, its devices) |

| Across a boundary | |
|---|---|
| A frame | one call builds the draw list from the published model and the decks' views into the caller's buffer, at most `ui.frame_most_bytes`, which is the draw list's bound, and returns without waiting. The list has a stated byte form. A slice is borrowed only inside that call. How a desktop asks for less is [open](draw-reference.md#open) |
| A list's rows | copied out as a window: the first row, a count, rows of a fixed size, the page's generation. On a player the display reads them in place |
| A system's control | holds no interface state: what it shows is the model's, and what a hand does to it is an input |

A desktop's own settings are kept in its own file through the same line reader, never on a drive. A drive's file that it edits is another `Values`, and not the settings in force.

A frame is built when the display's frame event comes and what would be drawn differs from the last one: the model's generation moved, a deck's view differs or the deck is moving, a waveform changed, a
blink's edge is due, or what the time alone changes differs (how far a deck's panel has grown, whether a box is up or its button takes a press, the seconds and the tries that a code has left).

## Behaviour

| Rule | |
|---|---|
| A key that makes a character | sends `key` and then `text`. With a text field focused and no `control`, `alt` or `super` held, the step takes the `text` and passes over that `key`; otherwise it takes the `key` and passes over the `text` |
| `back` | after a question and a progress, and before the rest: the on-screen keyboard down, then the text field left |

### A desktop's selection

Its window system's cursor is shown, and the scene's mark with it. Moving it sends `place`, which puts the selection on the target under it. A click is a press at its place, and over
empty ground it is nothing. When any other input moves the selection the step leaves `selected`, and the program puts the cursor on the middle of that target's box, so that a hand on
the mouse goes on from there. It does so only while the program is active, the painted view has the keyboard's focus, no button is down and the cursor is not in that box already.

### The lanes' zoom

With the decks alone a player's selector and a pointing device's wheel change how much of
a track is in sight in the lanes. Today they do
nothing there.

| | |
|---|---|
| Asked by | `next`, by its value, and a wheel, by its notches, with neither the menu nor the browser up and no pairing box. To the right is closer, towards the list's end, and so is a notch away from the hand, which a wheel counts as negative |
| Changes | the setting [`display.scale`](settings-store.md#the-rows-added), one for every deck's lane, one place in its list a detent, held at both ends. In the step that takes the turn |
| Kept | as every setting is, so with the chosen profile |
| The sizes | six, widest first: 80, 40, 20, 10, 5 and 2.5 ms of the track for each pixel. 10 at first. [How each is drawn](waveform-sizes.md#which-one-each-place-draws) from the one size of rows that is kept |
| Said | the seconds of the track in sight, on each lane, for `constants.ui.scale_said_ms` (1,500, a first value) after the last detent. A detent past an end says it again and changes nothing |
| Is not | a move of the playhead, which stays on its line, nor of the overview strip, which always shows the whole track |
| Needs | a track's rows kept whole: a deck's window about the playhead holds too few for the wider sizes |

### What a lane shows

Each deck's lane on the playback screen shows its track's waveform or its
[spectrogram](spectrogram.md), by the setting
[`display.waveform`](settings-store.md#the-rows-added), one for every deck.

| | |
|---|---|
| Asked by | the row `WAVEFORM` of the menu's DECK tab, as any choice's, and the action `waveform` |
| The same for both | the playhead, the grid, the points, the loop and the [zoom](#the-lanes-zoom) |
| A track with no spectrogram | the lane says so. One that is being made fills [as it is made](spectrogram.md#when-it-is-read-and-when-it-is-made); one that gets none on this player stays so |
| Is not | of any other drawing of a track or a sample: the strip, a browser's row, the edit screen at every size and a jog show the waveform whatever is chosen |

### The menu, made from the settings

A tab for each `Row.tab` of [the settings table](settings.md), and a row for each setting that applies to this device, its words from the row's label, its unit and its value as the table writes it. A
setting whose value is turned where it is seen has no tab and no row here: `display.scale` is the one. A program adds rows that only say something (its build, its addresses), as data.

| Kind | `activate` | `increase`, `decrease` |
|---|---|---|
| `boolean` | the other value | on, off |
| `choice` | the next option, around | forward, back, held at its ends |
| `integer` | begins or ends changing it | a step up, down, held at its ends |

A change is in the model's `settings` in the same step, and leaves as a `set` effect when the row is a deck's or a device's to act on ([settings-store.md](settings-store.md)).

### Pages that are not files

A browser's page may be a list of something else: a drive's state and what can be done with
it, the applications on the network, the digits two people compare. What the page says for
the model, beside what it says today:

| Fact | Is |
|---|---|
| Whether its rows are files | on a page whose rows are not, `load_first` and `load_second` do nothing |
| The row it is met at | the first, unless it says another. `ui.listed` then takes the scene, for the rows it has in sight. The browser put up again starts at that row too |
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

### Text and the on-screen keyboard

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

## Limits and budgets

None beside those above.

## How it is checked

By tests, written first:

| Check | Where |
|---|---|
| each input's row above as a case of the step | Core's tests, on a host and for the 32-bit target |
| each C declaration matches its type | when it is compiled |
| a page read again keeps its row and its mark, also where one between was not seen, and ends the wait for what was asked; one met afresh loses the mark; no cell of one row is pressed by a mark put on another's | Core's tests |
| the same inputs give the same model on a player and a desktop | one recorded sequence, replayed by both programs' tests |
| the frame for a model is the same list every time | the scene's tests |
| a key, a pointing device's motion and a click through the controls thread to a picture | a player's display area in the emulator, with an emulated keyboard and pointer |
| motions given the step a second with the pointer moving, and no button or wheel used, are at most 63 | the player's count of them, the unit |
| a keyboard and a pointing device attached, removed and attached again while both decks play | the unit, with the decks' counters |

## Open

| Open | Decides it |
|---|---|
| The keys of [the table above](#keys) and of [the one built](ui.md#keys), but for those of the views, the objects, `back`, `home`, a player's `search`, `profile` and `profile_next`, which are decided: they are first values, and a key outside the tables does nothing, whatever a keyboard has. The other way is the owner's own rows | the owner |
| The word for each reason that a press is refused for, its place on the deck, and `ui.refusal_ms`. Proposed in [the design](../../../docs/design/elements.md#a-banner) | the design, with the interface |
| The names of a deck's controls are a player's map of its bytes today. A key for one waits for them in this library | the deck's plan |
| No text field exists yet. The first is the library's search. Until then the field and the keyboard are checked by Core's tests and by a picture of a field made for the test | the prepared drive, in the library's order of work ([library.md](library.md#9-order-of-work)) |
| One keyboard layout: which characters a key makes is the program's, and a player has only a US layout until a setting names another | a row, when a second layout is wanted |
| [Which profile is chosen](profiles.md#which-is-chosen) and [what comes in force](settings-store.md#the-chosen-drive) are written. The input that says how the asking ended is not | that input, written with the action |
