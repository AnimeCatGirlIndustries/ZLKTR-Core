# A tool at work

Status: Built.
Source: `src/ui/model.zig` (`progressed`, `progressTakes`), `src/ui/target.zig` (`Showing.Progress`), `src/scene/progress.zig`.

A tool's progress, in the menu's place. What it shows is [the design's](../../../docs/design/screens/progress.md), and every word but its button's the caller's. A player has none: the
maintenance program is what it is for, and does not show one yet.

## Implements

| Definition | Here |
|---|---|
| spec:library/views-and-selection#behind-a-box, spec:library/views-and-selection#in-a-box | it covers all else, and has the one button |
| spec:library/views-and-selection#back-one | `back` does nothing to one that runs, and leaves one that has ended |
| spec:library/views-and-selection#moved-by-else | no mark as it comes, and none after each change |

## Interfaces

The model knows no tool, only which button there is. The caller says that by `ui.progressed(model, progress, at)` whenever it moves.

| `ui.Progress` | Button |
|---|---|
| `none` | it is not up |
| `runs` | none |
| `stoppable` | STOP, which leaves the effect `stop` |
| `stopping` | none: its word in the button's place takes nothing |
| `ended` | BACK TO THE MENU, which leaves the effect `read`, as `back` does |

`Model.progress` is what the caller last said, `progress_at` when that last changed, and `progress_marked` whether the mark shows on its button.

`ui.progressTakes(changed, at)` says whether its button takes a press at a time, from `progress_at`. The caller gives the scene what it says at a frame's, so the button looks as it takes.

## Behaviour

| Rule | |
|---|---|
| It covers all else | nothing else in sight is pressed, moved or found while it is up: no deck's block or panel, no box, no row. A source's eject, which is none of these, acts. `back` does nothing until it has ended, so a habit stops no tool |
| It changes by its holder alone | a press leaves the effect, and the progress stands until the holder says otherwise, as with the pairing box's CANCEL. One may follow another with nothing between |
| The mark | none when it comes and none after each change. The first move, turn or push shows it on the button there is and presses nothing, so that a push meant for a button that has gone is not the next one's. A finger takes it away |
| The guard | for a time after each change its button takes no press, a finger's, a push's or `back`, so that one meant for another button or for what was beneath is not its own. A push in that time still shows the mark |
| A question | that is up when a progress comes goes at once: no answer, and no word of why it ended. One that comes under a progress is asked when that has gone, its guard from then |
| When it has gone | what was beneath is as it was, with no mark: the menu at its tab and its row |

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| the guard after each change | 400 ms, [a question's](question.md#limits-and-budgets) | a first value |

## How it is checked

Core's tests, in `src/ui/model.zig`: under each state every input but a press of its button and a source's eject leaves the model and the effects as they were,
over the decks, the menu, the browser and a code; its button is marked first and pressed second; a question that is up when it comes is never answered, and one that
comes under it waits; what was beneath is as it was.

## Open

None.
