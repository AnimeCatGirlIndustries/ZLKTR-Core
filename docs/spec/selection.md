# The selection, and the places a press acts on

Status: Built.
Source: `src/ui/target.zig`, `src/ui/model.zig`, `src/ui/browser.zig`, `src/scene/targets.zig`.

One thing on the screen is selected, and a press acts on it, whichever device moved it there. What a hand can do with it is in
[the definition](../../../docs/specs/library/views-and-selection.md); here is how [the model](ui.md) finds it and moves it.

## Implements

| Definition | Here |
|---|---|
| spec:library/views-and-selection#one-selection | `Model.focus` |
| spec:library/views-and-selection#where-first, spec:library/views-and-selection#nowhere, spec:library/views-and-selection#in-a-box, spec:library/views-and-selection#panel-gone | [where it stands](#where-it-stands) |
| spec:library/views-and-selection#way-by-place, spec:library/views-and-selection#reading-order, spec:library/views-and-selection#turn-in-list, spec:library/views-and-selection#sections, spec:library/views-and-selection#ring-of-sections | [how it moves](#how-it-moves) |
| spec:library/views-and-selection#press-as-touch "A press of the selection does what a touch of that place does" | one function says what a target does, however it was reached |
| spec:library/views-and-selection#seen-first, spec:library/views-and-selection#seen-already, spec:library/views-and-selection#touch-ends-mark, spec:library/views-and-selection#moved-by-else, spec:library/views-and-selection#no-timer | [the mark](#the-mark) |

## Interfaces

| Type or call | Is |
|---|---|
| `Target` | a place a screen acts on: a kind, a deck, and which of its kind, by numbers alone |
| `Showing` | what is over the decks: the menu or the browser, a box, a progress, and the panels that are whole |
| `scene.targets.at` | the target at a place, from a `Showing`, by the boxes the scene draws. What is drawn last is found first: a progress, a deck's panel, a question's box, the pairing box, then the browser or the menu |
| `scene.targets.boxOf` | a target's box |
| `Model.focus` | the target an input last put the selection on, whether an input showed its mark, the counts of a pointing device's motion that have not yet made a step, and the secondary button held |
| `ui.focused(S, model, at)` | the target that the mark is on at a time, or none. A player gives it the time it publishes at |

| Way in | Becomes |
|---|---|
| a touch's press at a place | the target at that place pressed |
| `activate`; a pointing device's primary button going down | the selection pressed |

## Behaviour

### Where it stands

It is found from `focus` and from what is over the decks, each time it is asked for. So what goes by time alone, a panel or a box that said why it ended, moves it with no input.

| With | It is on |
|---|---|
| the menu | a row of its tab, any of them, also one that only says something; nowhere on a tab with no rows |
| the browser | its chosen row, that row's right end where it ejects a stick, or a button. Nowhere on a page with no row to choose: one asked for, being read, not read, or empty. A page that is met at its first row has it on that row, whatever part of the last page's row it was on |
| the decks alone | a deck's block, or a part of its panel while the panel is whole. The block again when the panel goes. A deck that is moved to is met at its block, or at the first part of its panel while that is whole |
| a pairing code that stands | the box's CANCEL. Nowhere while the box says why a code ended |
| [a question](question.md) | one of its two buttons, and nowhere while it says why it ended |
| [a progress](progress.md) | the button there is, or nowhere |

Under a box the place in the view beneath is kept, and is where it stands when the box has gone.

### How it moves

| Asked by | Moves |
|---|---|
| a way | one place, by where things are. From the browser's first row up to its buttons, along them, and down to the chosen row; a row's right end and back; from a deck's block to the other deck. On a panel it goes to the cell that way: up or down into a row whose cell of that column takes no touch it goes to that row's other cell (up from IMMEDIATE is LOCK), sideways towards a cell that takes none it stays, and past the edge towards the other deck it is on that deck. A move on a panel keeps it up |
| `object_next`, `object_previous` | to the next in reading order: a tab's rows; the browser's buttons from left to right, then its rows, each followed by its right end where that ejects a stick; a deck's block, or its panel's parts while it is whole. Past a section's last is the next section's first, and back from a section's first is the last of the one before. A tab with no rows is one place, where no mark shows. Under the pairing box only the mark on its CANCEL |
| `next` and a wheel | along the list it is in, by the value or the notches, held at its ends. From a button of the browser along its page, staying on the button where the page has no row to choose. With the decks alone nothing is moved, no mark is shown and no panel is kept up |
| a motion | `motion_step` counts along an axis are one place that way, and clear what the other axis had, so a roll that drifts does not wander. At most `motion_steps_most` places an input; what a longer motion has beyond them is dropped. Any input but a motion and a tick clears both axes, so a roll goes on from wherever a key, a turn or a touch put the selection |
| the secondary button | between the sections of the view that is up. Clicked, to the next; held, a sideways roll of `motion_step` counts goes to the one on that side, once a hold, and letting go is then no click. Under a box or a progress nothing moves, and a press that began there is spent: it moves nothing after that has gone. The middle button does nothing |
| a touch's press | there, where the view that is up has that target: on a row of the menu, on a deck's block or a part with the decks alone, and on the chosen row for a press anywhere on the browser. A press on a tab puts it on that tab's first row, and CLOSE on the first place of the view that it shows. Any other press leaves it where it was |

From nowhere on a browser's page, a move puts it on the first button, and `object_previous` on the last.

A row of the browser is the one target where `activate` differs from a touch: a touch chooses it, and `activate` and OPEN enter the one chosen.

### The mark

It shows where a turn in the menu or the browser, a push, a key that moves, a roll or a click put the selection, until a finger touches the panel.

- The first of them with no mark in sight shows it where the selection stands, and does nothing else.
- These act at once: a move to another of the menu's tabs, as the open tab is always seen, which puts the mark on the new tab's first row; the browser's
  chosen row, as its own bar always shows; a control or a key that names what it does (`menu`, `browser`, `load_first`, `load_second`, `source_first`, `source_second`, `back`,
  `home`, those of the views, and in the browser those of a page); and, where the selection stands nowhere, a move to the browser's buttons.
- Where something else has moved the selection (a knob brings a deck's panel out, or the panel goes, a code comes or ends, a page is met afresh with the
  selection on a row of it) no mark shows. An input or a knob that finds the selection elsewhere ends the mark, and it does not come back with the place.
  With neither, a mark on a deck's block shows again when that deck's panel has gone.
- A button of the browser keeps its mark as the page changes, so NEXT can be pressed again. A control that puts a view up or closes one keeps a mark
  that showed, on that view's first place.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| counts of motion for a place | 24 (`ui.motion_step`) | a first value |
| places a motion | 8 (`ui.motion_steps_most`) | a choice |
| a move | looks at a panel's nine parts at the most | follows |

## How it is checked

Core's tests, in `src/ui/model.zig`:

- the selection pressed leaves what a touch's press on that target leaves, the same model but for the selection and the same effects, but for the browser's chosen row
- the first turn in the menu or the browser, push, roll or click after a touch, or after something else moved the selection, shows the mark and does nothing else, but to another of the menu's tabs
- a roll down a panel stays in its column from wherever the selection was put, and what a roll had begun is gone after any other input but a tick
- a walk by objects, on and back, goes through every place of each view once and round, both decks' panels whole among them

The scene's tests: the mark is four fills over its target, or three on a target with the chosen bar along its foot. It is drawn only on a target that the
frame shows, under the pairing box or a deck's panel that covers it, and the largest frame holds it.

## Open

| Open | Decides it |
|---|---|
| The counts that are a place: a constant until the settings row `pointer.speed` has a place ([the plan](../ui-plan.md#decisions-for-the-owner)) | the owner, at the unit |
| A place in a list is the list's value and an entry's identity, so that a list sorted or read again keeps it. [A list that a deck follows](prepare-playlists.md) uses the same two | built with the browser's move to Core |
