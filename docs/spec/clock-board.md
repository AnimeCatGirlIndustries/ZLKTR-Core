# The clocks side by side

Status: Built.
Source: `src/timing/board.zig`.

One place by which a program's threads give each other their clocks. No program uses it yet.

## Implements

No definition: it is what the others are built on.

## Interfaces

`Board(shape)` is placed once by a program. Each value on it is a published one
([realtime.md](realtime.md)) on cache lines of its own: a write never waits, and a read is one attempt.

| On it | Written by |
|---|---|
| each deck's clock | the thread that makes that deck's blocks, by `writer(name)` |
| the global clock, Link's, each MIDI port's in | the timing thread, by the same |
| `state`, of [who is master](master.md) | the timing thread |
| `audio`, the line and each stream's place | the timing thread |

| A reader | |
|---|---|
| `reader()` | one for each thread that reads. It holds its own copy of the board |
| `refresh()` | reads what has changed since. What was met as it was being written stays as it was, is counted in `torn`, and is read the next time |
| `clock(name)` | a clock as last read, and from it a beat, a bar or a tempo at any moment; null where none was ever read. The master's has `shift` added, to its count and to its bars' beginning alike |
| `state`, `audio` | as last read |

## Behaviour

The state is read before the clocks, so the clock of a deck it says is master is never older than the
state is, unless that clock was met as it was being written. The reader then has the one before, or
none: a follower told to follow a clock that is null goes on as it was until the next read.

## Limits and budgets

A write never waits, and a read of each value is one attempt. Every value has cache lines of its own.

## How it is checked

The tests beside the code:

- each clock read where it was written
- the master's from its deck's
- each kind of value met as it is written, kept, and read the next time
- two readers

## Open

Nothing.
