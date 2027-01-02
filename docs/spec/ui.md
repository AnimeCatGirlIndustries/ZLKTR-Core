# The interface's state

Status: Built.
Source: `src/ui.zig`, `src/ui/`.

One model of everything on a screen that is not a deck's own state, one function that changes it, and what it leaves to be done. It is made for every
program alike, each of which supplies its devices and its display. ZLKTR-XZ's is the one that runs it today. What a person can do with it is in
[views and the selection](../../../docs/specs/library/views-and-selection.md).

| Page | Has |
|---|---|
| This one | what it is sent, its actions and keys, what it keeps and what it leaves |
| [selection.md](selection.md) | the places a press acts on, and the one that is selected |
| [question.md](question.md) | a question before what cannot be undone |
| [progress.md](progress.md) | a tool at work |
| [ui-rest.md](ui-rest.md) | what is designed and not built |

## Implements

| Definition | Here |
|---|---|
| spec:library/views-and-selection#three-views, spec:library/views-and-selection#beneath, spec:library/views-and-selection#behind-a-box | `Model.over`, `beneath`, and the pairing box as a flag of its own |
| spec:library/views-and-selection#ring-of-views, spec:library/views-and-selection#page-moves, spec:library/views-and-selection#back-one, spec:library/views-and-selection#back-on-decks | [the actions](#actions) |
| spec:library/views-and-selection#repeats | [the keys](#keys) |
| spec:library/views-and-selection#menu-is-home | [a program with no decks](#a-program-with-no-decks) |
| spec:conventions#down-at-first-is-no-press "A control found already down when it is first read is not a press" | [holds](#holds) |

## Interfaces

```
sources ──► Input ──► step ──► Model ──► published ──► scene ──► display
 (target)            (one writer)  │                  (on the display's frame event)
                                   └──► Effects ──► decks' rings, the disk, the network
```

| Part | Is |
|---|---|
| A source | a device that the program reads and turns into inputs: a link's controls, a touch panel, a keyboard, a pointing device, a window |
| `ui.Input` | one thing that happened, with its time |
| `ui.Model` | the state, of at most `ui.model_most_bytes`. `ui.Model.alone` is the first one of [a program with no decks](#a-program-with-no-decks) |
| `ui.step(S, model, input, effects)` | the model after the input, and what is to be done. `S` is the [scene](scene.md) at the program's layout, for where things are |
| `ui.Effect`, `Effects` | what is to be done, for the caller to carry out |
| `ui.said(model, deck, at)` | what that deck's band says at that time of [a press that did nothing](#a-press-that-did-nothing) |

What the caller hands in by name, since it is too large for a ring, or is a value of which only the last counts:

| Call | Tells the model |
|---|---|
| `listed` | a page of the browser: its generation, its count, whether it can be chosen from, whether it is inside a source, which rows open or eject, a bit a row, and whether there is a page above, before and after. Never its rows |
| `refused` | that a page which was asked for could not be asked |
| `browsed` | that a row of the menu put up the browser |
| `paired` | whether a pairing code stands, and when the last one ended |
| `adjusted` | that a deck's own control changed its brake, start or lift: its panel opens or stays up |
| `unheld` | that what a control did is not known: [its hold](#holds) ends |
| `stands` | how a source's drive [stands](browser.md): one present whose eject was asked is `leaving`. The source is one of the two, or it is the caller's fault |
| `questioned`, `unanswered` | [a question](question.md) |
| `progressed` | [a tool's progress](progress.md) |

### Inputs

An input's time is on the monotonic clock that a link's reply is stamped by: the device's own where it gives one on that clock, else when the
program's reader took it. A window system's time of an event is never used.

| Input | Carries |
|---|---|
| `action` | an action and a value: of an action with [a hold](#holds), 1 as its control goes down and 0 as it comes up |
| `key` | a key, down or up, whether it is a repeat, and the modifiers held |
| `touch` | a place on the panel and a phase: `press`, the place a finger settled on, which acts; `move`, any other report of a finger that is down, which keeps up the panel it is on and acts on nothing |
| `motion` | a pointing device's counts since the last, right and down positive |
| `button` | `primary`, `secondary` or `middle`, down or up |
| `wheel` | notches, positive towards a list's end |
| `device` | a kind, present or gone. Gone is said of any that goes, and then present again while another of its kind is there, since the model does not keep which of them held a button. A pointer that goes lets go the secondary button if it was held, which is no click; one that comes changes nothing |
| `deck_refused` | a press that a deck's state refused: the deck's number, and [why](deck.md). It is no hand's input here, as its press went to the deck: only what [that deck's band says](#a-press-that-did-nothing) follows from it |
| `tick` | the time, and no more: it ends neither the selection's mark nor a roll begun. A caller with a period of its own sends one each period |

An input is `ui.input_bytes` long, every byte of it written, so that it crosses a ring or a language boundary as it is. Each integer is in the machine's byte order, signed where it says so:

| Offset | Size | Is |
|---|---|---|
| 0 | 8 | `at`, its time in nanoseconds |
| 8 | 1 | `what`: 0 `action`, 1 `touch`, 2 `motion`, 3 `button`, 4 `wheel`, 5 `device`, 6 `key`, 7 `tick`, 8 `deck_refused` |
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
| `device` | 12 | 1 | the kind: 1 `pointer`. 0 is kept for a keyboard |
| | 13 | 1 | 1 present, 0 gone |
| `key` | 12 | 1 | the key, by its place in [the list](#keys) from 0 |
| | 13 | 1 | the modifiers, a bit each: 1 `shift`, 2 `control`, 4 `alt`, 8 `super` |
| | 14 | 1 | 1 down, 0 up |
| | 15 | 1 | 1 for a repeat |
| `deck_refused` | 12 | 1 | the deck's number |
| | 13 | 1 | why, by its place in `deck.model.Refused` from 0 |

### The model

| Field | Is |
|---|---|
| `over` | what is over the decks: none, the menu or the browser, one at a time, so closing one shows the decks, but for a browser put up from the menu (`beneath`). The pairing box lies over either and is a flag of its own |
| `tab` | the menu's tab, by its number: the one shown, and the one it opens on. A press on a tab sets it. Its holder may set it before the first input, to a tab the scene has |
| `scroll` | how far the tab shown is scrolled, in rows: as far as keeps the selection in sight, and 0 when the menu is put up or its tab changes |
| `tab_rows` | how many rows each tab has, which the program says once before the first input, while the menu's content is the program's |
| `beneath` | the browser was put up from the menu (`ui.browsed`): closed by CLOSE, it shows the menu's tab and its rows again as they were, the selection on the first of those shown. While it is up `browser` closes both to the decks and `menu` shows the menu alone, at its top. Put up any other way the browser is alone |
| `browser` | the page's facts (`ui.Listing`), the row chosen, the scroll and whether something asked is pending. Never the rows: they stay the listing's. A page of another generation, one that is not ready and one whose count differs from the last are met at the first row, with the rows at the top. A row is chosen, opened or loaded, and a stick ejected at a row's right end, only on a page that is ready with nothing asked of it |
| `panels` | each deck's brake, start and lift panel: when it last began to grow, and when it was last adjusted. `scene.overlay_times` reads both, so the model and the drawing agree on when it is whole. Opened or kept up by a press or a finger moving on its opener or on the whole panel, by the selection pressed or moved on it, and by the deck's own control (`ui.adjusted`); put away by `back` with the selection on it. Its parts are pressed only while it is whole; until then a place on it is what is beneath. A part's press is an effect: what it changes, and whether the panel is locked, is the deck's |
| `pairing` | whether a code stands, and when the last one ended (`ui.paired`). The box is up while one does and `pairing_said_ns` after, and takes every press on it. An end later than the time it is read at counts as just come: the two times may be two threads'. CANCEL is an effect only while a code stands |
| `ejecting` | each source's [hold](#holds) for its eject: when its control went down, and 0 while none is running |
| `drives` | how each source's drive stands (`ui.stands`) |
| `notices` | for each deck, what its band says of [a press that did nothing](#a-press-that-did-nothing), and since when |
| `leaving` | the [hold](#holds) of `back`: when it went down and asked for the folder above, and 0 while none is running |
| `no_decks` | the program has [no decks](#a-program-with-no-decks), which it says once, before the first input |
| `question` | [question.md](question.md) |
| `progress`, `progress_at`, `progress_marked` | [progress.md](progress.md#interfaces) |
| `focus` | [the selection](selection.md#interfaces) |

### Effects

At most `ui.effects_most` an input. No input makes more: one that did stops at the list's assertion, in a build with safety checks.

| Effect | To |
|---|---|
| `part` | the caller, for a deck: a part of its brake, start and lift panel pressed, by the deck and the part's number. What it changes, and whether the panel is locked, is the deck's |
| `row` | the caller: a row of the menu pressed, by its tab and its number in the tab, while the menu's content is the program's. What the row does is its holder's |
| a page asked for (`up`, `previous`, `next`, `refresh`, `enter`; `source`, the first level of the source whose number is in `row`, or the first page where it is not there; `sources`, the first page), `load`, `eject` | the listing's holder. Each names the page's generation and the row, so a page gone since names no other file |
| `eject_source` | the listing's holder: a source's drive let go, by the source's number, 0 the first. It names no page, as no row asked it. Nothing with no drive there to let go |
| `cancel` | the network's holder: the code that stands is given up |
| `answered` | [a question's asker](question.md#interfaces) |
| `stop`, `read` | [a progress's holder](progress.md#interfaces) |

## Behaviour

### One state, one writer

| Rule | |
|---|---|
| One state | the model holds the interface's state, and nothing holds a copy that it changes. A deck's state stays [the deck's](deck.md): the model may say which deck a screen shows, never what that deck is |
| One writer | the step and the calls above are the only code that changes a model, called by one thread a program |
| Fed by messages | something that happened reaches the step as an input, in the order it happened. Something that stands is read from the value its one holder publishes, when that value's generation moved, and handed in by its call. Nothing else is looked at |
| Says, never does | the step reads no clock, device or file. What must be done leaves as effects |
| Shown from the model | a screen, a light and the selection's mark are functions of the model and of what the decks publish. No display keeps interface state |
| Fixed | a model, an input and an effect are `extern` structs of fixed size, each tag an integer of stated width, with no pointer and no padding, and an optional value is the value and a flag beside it. One crosses a thread through [a published value](realtime.md) or a ring as it is |
| One clock | every time in the model is one that a caller gave, all on the caller's monotonic clock. So a test gives the times it likes, and none waits |
| A control and a key are one action | the step turns a bound key into the action that a control sends, and handles both in one place. A program sends which key it was, and knows no binding |
| Motion never reaches a deck | it moves the selection and nothing else. What a press means for a deck leaves as that deck's effect |
| A device's own filtering stays with the device | a panel's settling, a link's debounce and a keyboard's codes are the program's. An input is what happened |

### Actions

| Action | Does |
|---|---|
| `menu`, `browser` | puts up the settings menu or the file browser, or closes it |
| `next` | with the menu or the browser up, moves the selection along the list it is in by the value, held at the list's ends: the menu's rows, the browser's page. With the decks alone it does nothing. It never changes the value of a row it is on |
| `activate` | presses the selection: what a touch's press there does, but for the browser's chosen row, which it enters where it can be entered |
| `load_first`, `load_second` | the browser's chosen file into that deck; with the browser closed, puts it up |
| `go_up`, `go_down`, `go_left`, `go_right` | move the selection one place that way, as a pointing device's roll does |
| `object_next`, `object_previous` | move the selection to the next target in reading order, or the one before, and past a section's last into the next section, round. The order is in [the selection](selection.md#how-it-moves) |
| `section_next`, `section_previous` | move to the next section of the view that is up, or the one before, as the secondary button does |
| `view_next`, `view_previous` | put up the next of the three views, the browser, the decks and the menu, a ring in that order, left to right. Under the pairing box these, `home`, `menu`, `browser`, `source_first` and `source_second` change the view beneath it |
| `page_next`, `page_previous` | in the browser the folder's next page or its last, asked of its holder, and nothing under the pairing box; in the menu the selection moved by as many rows as are in sight; nothing with the decks alone |
| `back` | [kept up](#holds) for `constants.ui.back_hold_ms` after a press that asked for the folder above, the browser's first page, the sources. At the press, one step back, the first of these that applies: a pairing code that stands given up, as its CANCEL does; the panel the selection is on put away; in the browser the folder above, and on its first page the browser closed as its CLOSE does; the menu closed. Nothing while the pairing box says why a code ended, which goes by itself. Before all of these: a question's CANCEL, and the way out of a progress that has ended |
| `home` | the decks, whatever is over them; with the decks alone, nothing. In [a program with no decks](#a-program-with-no-decks) the menu, whatever is over it |
| `eject_first`, `eject_second` | [kept up](#holds) for `constants.ui.eject_hold_ms`, the first or the second source's drive is let go, as the browser's EJECT does, whatever is in sight: under a box and a progress too, since it acts on nothing that they cover. A press that is shorter does nothing, and where that drive would be let go or is stuck [says so](#a-press-that-did-nothing) |
| `source_first`, `source_second` | the browser put up on the first or the second source, at its first level, or at the sources where that one is not there; with the browser up already, the same. Nothing while a browser that is up awaits a page, under a question and a progress, and with no decks |

### Keys

`Key` is this library's own list of keys and no platform's codes: the letters, the figures 0 to 9, `up`, `down`, `left`, `right`, `enter`, `escape`, `tab`, `backspace`, `delete`, `home`,
`end`, `page_up`, `page_down`, `space`, and `f1` to `f12`, in this order. The modifiers are `shift`, `control`, `alt` and `super`, which a Mac calls Command. A program maps
its platform's codes to these once. What each asks, in one table (`src/ui/keys.zig`):

| Action | Keys |
|---|---|
| `view_next`, `view_previous` | `control`+`tab`, `control`+`shift`+`tab` |
| `section_next`, `section_previous` | `control`+`page_down`, `control`+`page_up` |
| `object_next`, `object_previous` | `tab`, `shift`+`tab` |
| `go_up` and its like | the arrows |
| `activate` | `enter`, `space` |
| `back` | `escape` |
| `home` | `home`; `shift`+`escape` |
| `page_previous`, `page_next` | `page_up`, `page_down` |
| `menu`, `browser` | `f1`, `f2` |
| `load_first`, `load_second` | `f5`, `f6` |

- A row's modifiers are matched exactly. A key acts as it goes down, and its going up only ends [a hold](#holds).
- A held key's repeats ask again only where the action is a move: a way, an object, a page. So a held key opens, presses, loads or changes a view once. A
  repeat is read with the modifiers held as it comes: `control` let go before `tab` leaves `tab`'s repeats, which move.
- A key that the table does not name does nothing.

### Holds

Of `eject_first`, `eject_second` and `back`, whose press acts too.

| Rule | |
|---|---|
| The step times a hold | a source sends a control's going down and its coming up, and never how long it was. The time is a constant of `constants.ui` |
| The act comes at its time | with the control still down, at the first input at or after it, a `tick` where nothing else happens. It comes once, and the coming up after it does nothing |
| A page awaited | a hold whose act is to ask for a page waits for the one that its press asked for, and then acts. It is given up where the control comes up before that page is there, however long it was down, where its browser has gone or is covered by its time, or where that page is the first |
| A coming up told late | acts all the same, where its own time is the hold's or more after the going down |
| A keyboard's key | is told going down and up, and its coming up ends the hold of the action that it asks, whatever modifiers are held by then |
| A level is no press | a control found down at a link's first reply, or the first after a gap, begins no hold. `ui.unheld` ends one that was begun, with no act however long it was, since what the control did in the gap is not known. The caller says so for each of a source's controls when the source goes silent. Nothing else in the model moves with it |

### A press that did nothing

A deck's band says for `constants.ui.refusal_ms` what such a press wants, or why it did nothing: one of `ui.Said`, whose place is [the scene's](scene.md) and whose words are
in `src/scene/decks.zig`. The last one stands for its whole time, and takes the place of one before it. A time before the press counts as the press's own.

| Said | When | On |
|---|---|---|
| `keep_stop` | `eject_first` or `eject_second` came up before its time, with that source's drive `present` (`ui.stands`): one that it would let go. Not where `ui.unheld` ended the hold | both decks, as it is about neither |
| `stuck` | the same came up before its time with that source's drive `stuck`, or its time came. The eject is asked all the same, and its holder does nothing with it | both decks |
| `refused` | `deck_refused`, with its reason | the deck that refused |

### A page of the browser

- After a page is asked for nothing more is asked or chosen until a page of another generation comes, or `refused` says that the asking could not be
  taken, as when a ring was full.
- The listing's holder answers every page asked for with a new generation, also where it finds nothing to do, but for one that names an
  older generation than its own: that is already answered, and it does nothing with it.
- The browser put up again starts at the page's first row, and may ask, whatever was left unanswered.

### A program with no decks

`ui.Model.alone` is its first model, and it gives `scene.screen.build` no decks. The menu is then
what is always up: `back` on it, `menu` and `home` leave it as it is, `browser`, the two loads, the two
sources and the two keys of the views do nothing, and no place is a deck's. A browser that a row put up
(`ui.browsed`) goes back to the menu by `back`, `menu`, `home` and its CLOSE.

### What the caller keeps to

| | |
|---|---|
| A pointing device | its node is read whenever it has events. Motion is summed, and sent as one `motion` no more often than once in `ui.motion_ms`, and never with nothing in the sum. A button or the wheel goes at once, after the motion summed before it. So a device's 1,000 reports a second of motion alone are at most 63 steps a second |
| A source that lost events | sends every level that it holds afresh, as a link does after a gap |
| A full input ring | the source's levels are sent afresh when there is room, and the loss counted. Never a wait |
| An effect that cannot be carried | a page asked for comes back by `refused`, and an answer by `unanswered`. A load, an eject or a cancel that met a full ring is counted, and the press is lost. The model never shows as done what was not: a code whose cancel was lost stands, and CANCEL can be pressed again |
| The menu's content | is the program's: it says how many rows each tab has before the first input, and a press on one leaves `row` |

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| an input | 24 bytes (`ui.input_bytes`) | a format fact |
| a model | 1,024 bytes at the most (`ui.model_most_bytes`), checked when it is compiled | a choice |
| a menu's tabs | 8 (`ui.menu_tabs_most`) | a choice |
| effects an input | 16 (`ui.effects_most`) | a choice |
| between two motions sent for motion alone | 16 ms (`ui.motion_ms`), a panel's refresh | a first value |
| a source's eject is kept up | 2 s (`ui.eject_hold_ms`) | the manual's |
| `back` is kept up for the first page | 1 s (`ui.back_hold_ms`) | a first value |
| a deck's band says what a press wants | 1 s (`ui.refusal_ms`) | a first value |
| a step | constant work, no memory taken | |

## How it is checked

Core's tests, on a host and for a 32-bit target:

- each input as a case of the step, with the model and the effects that it leaves (`src/ui/model.zig`)
- each input is the bytes its table states, and each action and key its number (`src/ui/input.zig`)
- each key of the table leaves what its action leaves, and a key outside it, or with another modifier, nothing; a repeat moves and does nothing else
- with no decks nothing closes the menu, and no place is a deck's
- a source's eject kept up leaves its effect once, at its time and not before, whatever is in sight; let go sooner it leaves none, and told late it still acts
- let go sooner with its drive in use, both decks say what it wants, for the time and no longer; with its drive not in use, or its hold ended with no act, none does
- `back` kept up asks for the first page once, after the folder above has come
- a tick leaves the mark and a roll begun as they were
- when it is compiled: the sizes, each field's offset, and no byte of padding

On a player, zlktr-xz's tests of its controls thread and its areas in the emulator: the controls through the step to what its screen is told, and a pointing device's
reports a millisecond apart through to what the step is given.

## Open

| Open | Decides it |
|---|---|
| The rows of the keys but for those of the views, the objects, `back` and `home` are first values, and so are a Mac's ([ui-rest.md](ui-rest.md#keys)) | the owner ([what is open of them](ui-rest.md#open)) |
| A source that goes silent ends a hold with no act, where a deck's control is taken as [kept up until it is read again](../../../docs/specs/conventions.md) (spec:conventions#let-go-missed). The definitions do not say the first yet | that rule, with the controls that have such a hold |
| A number from outside the library has no checked way in: an input whose tag is out of range, or a page of more than `browser.rows_most` rows, is a caller's fault | a checked entry from bytes, with the first caller that is not Zig |
