# Constants

Status: Built.
Source: `src/constants.zig`.

A number or a name that the library fixes is declared once, in the one file, with its unit, what it
bounds and where it comes from. The values are not repeated here.

## Implements

None. A constant that a definition fixes is cited by the page of the part that uses it.

## Interfaces

A group is a `struct` in the file, for one part of the library. Its comment names the part's pages.
`time`, which is conversions alone, has none.

What may be declared there:

| Kind | Is | Declared |
|---|---|---|
| Format fact | true of what is stored or sent: every machine must agree, or a drive means something else | in `src/constants.zig` |
| System fact | true of every machine that takes part: the tempo range that a Link session allows | the same |
| Machine fact | one program's choice: decks, lanes, the audio rate, a page, a queue's length, a stack | in that program. A generic type here takes it as a compile-time parameter |
| Machine fact that a second program must agree with | the rates of the files that a deck takes, `audio.file_rates_hz`, which a desktop converts by | in `src/constants.zig`, which says whose it is |
| A user's choice | a default, a threshold, a palette's role, a setting's options | a row of [the settings' table](settings.md): data, and no constant |
| A number of another's format | a container's magic, a 9P message's type | in the source file for that format, once |

## Behaviour

- A constant marked `PROVISIONAL` waits on a decision in [the plan](../plan.md#not-decided). It is
  declared all the same, so that the decision changes one line.
- One called a first value or a choice rests on no hardware and on no other's format. It is changed
  where a measurement or a trial says so, and a definition that states it is changed with it.
- A format fact that changes is another form of what is stored, and what is stored has to say which
  it is: by the number of a form or a layout where the group has one, else as the part's page says.

## Limits and budgets

Every one is known when the library is compiled. Only the tables made from them take room.

## How it is checked

Only a review finds a number that is declared twice. What a constant makes is held by its part's
vectors and tests. Beside the constants is one test, "the tempo limits are a range".

## Open

| Open | Settled by |
|---|---|
| The seed of a hash, 0, is written out in `src/store.zig` and `src/list/file.zig` too | the next change of either |
