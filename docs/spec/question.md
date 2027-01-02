# A question before what cannot be undone

Status: Built.
Source: `src/ui/model.zig` (`Asking`, `Question`, `questioned`, `unanswered`, `questionTakes`), `src/scene/question.zig`.

A box with two buttons, CANCEL and the act. Who asks, and how it looks, are [the design's](../../../docs/design/screens/question.md), and its words the asker's. What an input does to it is here. No program
asks one yet.

## Implements

| Definition | Here |
|---|---|
| spec:library/views-and-selection#behind-a-box, spec:library/views-and-selection#in-a-box | [over what](#behaviour), and its own selection |
| spec:library/views-and-selection#turn-in-list | a turn between its two buttons |
| spec:library/views-and-selection#back-one | `back` is CANCEL, and nothing while the box says why it ended |
| spec:library/views-and-selection#moved-by-else | the mark goes as it comes and as it ends |

## Interfaces

A program has one **asker**, which holds the question for everything in it that asks. It publishes one at a time, the next when the last was answered or has said
why it ended, and gives no number twice while the program runs, nor 0.

| Type or call | Is |
|---|---|
| `ui.Asking` | what the asker says: the question's number, 0 when there is none, when it came, whether its act can be done now, and when it ended by itself, if it did. Never its words |
| `ui.questioned(model, asking)` | the step is told it |
| `Model.question` | the question as the asker last said it, or as it was answered; which of its two buttons the selection is on, and that mark |
| `ui.questionTakes(S, question, panels, at)` | whether the act takes a press at a time. The step asks it at a press, and the caller gives the scene what it says at a frame's time, so the act looks as it takes |
| the effect `answered` | the number, 32 bits, and yes or no, one a question. The box goes in that step |
| `ui.unanswered(model, number, at)` | an answer that could not be carried, given back |

The targets are one kind, `question`: 0 CANCEL, 1 the act, 2 the rest of the box, which takes a press and does nothing.

## Behaviour

| Rule | |
|---|---|
| It stands | from a number that is not the last one's until it is answered, until the asker says that it ended, or until the asker says none. No time answers it. The time it came is taken with its number, and a later word of the same number changes only whether its act can be done and whether it ended. A new number while one stands takes its place, and the one before has no answer |
| A touch while it is up | acts on the box, as its targets say, and on a deck's block or its panel, as ever. Anywhere else it does nothing: what is beneath is half covered |
| What else is taken | `activate`, `back`, and a move between its two buttons: `go_left`, `go_right`, a sideways roll, `next` and a wheel, held at the two, and `object_next` and `object_previous`, round. `go_up`, `go_down` and a roll up or down show the mark and move nothing. A source's eject [acts under any box](ui.md#actions). Every other action of the interface's does nothing and leaves nothing, and a press of the secondary button is spent. A deck's own controls are no action of the interface's |
| CANCEL | takes a press whenever it can be touched or has the mark. `back` is CANCEL |
| The act | takes a press, a finger's and the selection's alike, when the asker says it can be done, no deck's panel is in sight, and the box has been in sight with no panel over it for the guard's time. So with a panel out the time runs from when it has gone. It is worked out from when the question came and from the panels' own times, and nothing of it is kept |
| An answer given back | the question stands again as if it came at that time, where it is the last one the asker said and has not ended. Otherwise nothing |
| Whose yes it is | the asker acts on a yes only while the number is its own present question's, and checks again what the question was about |
| It ended by itself | the box says why for a time: one that stood, one that had ended by the time it was first said, and one answered yes, whose act was never begun. An act that was begun and came to nothing is told on [the progress](progress.md), and not here. One answered no says nothing more. The step shows whatever its asker says has ended, so which it is, is the asker's to keep. While it says why, its two buttons are gone and a touch is as while it stands. A source's eject acts, every other action does nothing, and the selection stands nowhere, so a push meant for a button that has gone reaches nothing beneath |
| The selection | the box has its own, on CANCEL when it comes, with no mark: the first move or push shows it there. The view's is left as it is but by a press on a deck's block or panel, so it is where it was when the box has gone. Its mark goes as with [the pairing box](selection.md#the-mark) |
| Over what | the menu, the browser and the pairing box, which is not drawn under it, has no target while it is up and whose times run on. A deck's panel lies over it |
| Its words | carry the question's number, and the scene is given the box only while that is the model's |

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| the guard: in sight before its act takes a press | 400 ms (`ui.question_guard_ms`) | a first value |
| it says why it ended | 3 s (`ui.question_said_ms`) | a first value |

## How it is checked

Core's tests, in `src/ui/model.zig`:

- two pushes one after the other on a question that has just come are a CANCEL
- a press on the act inside the guard, or with a deck's panel in sight, is nothing, by a finger and by the selection
- a question that ended is never answered, and one is answered once
- every action that is neither its own nor a source's eject leaves the model and the effects as they were, and so does a touch beside the box
- a push after it ended by itself reaches nothing beneath
- an answer given back puts up its own question alone, its guard anew, and the row beneath is the selection again after it

## Open

| Open | Decides it |
|---|---|
| `standby` while it stands: CANCEL, and then standby, whether or not the program then refuses it. While it says why it ended, standby | written here for [the action](ui-rest.md#actions), which is not built |
