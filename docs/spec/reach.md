# Reaching another machine

Status: Built.
Source: `src/ninep/reach.zig`.

One outgoing connection's life as a value, from the connect to the socket's close: what it waits for,
when it is given up, and when the next may begin. The player runs it for its desktop, and the desktop for
each call it makes of a player.

## Implements

| Definition | Here |
|---|---|
| spec:link/who-talks#reached-within "A connection that is not made and proved within 5 s is given up" | `Times.open_ns`, over the connect and the opening together |
| spec:link/who-talks#reached-within "A player tries again 5 s after it ended" | `Times.again_ns`, from the socket's close |

## Interfaces

| Call | Does |
|---|---|
| `ready(now)` | whether a connection may begin |
| `begin(now, times)` | the connect begins |
| `connected(ok)` | its result. Open the session, or close the socket |
| `opened()` | the session is open |
| `ended()` | the session is over, whoever ended it |
| `due(now)`, `stop()` | what giving up asks of the caller, once: `cancel_connect`, `end_session` or `nothing` |
| `closed(now)` | the socket is closed. Why it is over: `no_answer`, `late`, `stopped` or `ended` |
| `wake(now)` | when to look again, or null |

## Behaviour

| State | What comes | Next |
|---|---|---|
| `idle` | `begin` | `connecting` |
| `connecting` | connected | `opening` |
| `connecting` | not connected | `leaving`, `no_answer` |
| `connecting` | the time is out, or `stop` | `cancelling`, `late` or `stopped` |
| `cancelling` | the connect's result, whatever it is | `leaving` |
| `opening` | `opened` | `present`, which has no deadline |
| `opening` | the time is out, or `stop` | `ending`, `late` or `stopped` |
| `present` | `stop` | `ending`, `stopped` |
| `opening`, `present` | `ended` | `leaving`, `ended` |
| `ending` | `opened` | no change: the session was told to end |
| `ending` | `ended` | `leaving`, its reason kept |
| `leaving` | `closed`, with nothing of the socket in flight | `idle` |

- The first cause stands. A connect given up is `late`, and not `no_answer` as well. What the link said of
  a session's end is the caller's to keep.
- A session told to end and its socket are two things: only `leaving` may be closed.
- With no socket to be had: `begin`, `connected(false)` and `closed`, and the next try waits as after any.
- Nothing is `ready` after `stop`. One whose own task is cancelled says `stop` before it tells what the
  cancelled call gave.
- While `idle`, a null `wake` means `ready` at that same `now`, or stopped. A caller about to sleep asks
  both with one `now`. A state that waits on the caller's own work has no time, and the caller sees to it
  that it looks again.

| Program | To connect and open | Before the next try |
|---|---|---|
| The player | 5 s | 5 s |
| The desktop | 5 s | none: each connection is made once |

Which machine is tried, and [who answered](opening.md#behaviour), are not this value's.

## Limits and budgets

A call is a fixed few steps. No I/O, no clock, no log.

## How it is checked

The tests beside the code: each row of the table; the time just before the deadline and at it; a connect
that succeeds and a session that opens after they were given up; the wait; `wake` in every state; a second
connection of one value.

## Open

| Open | Settled by |
|---|---|
| Whether a player goes on to the next desktop when the first does not answer or refuses its key | the owner ([who talks to whom](../../../docs/specs/link/who-talks.md#open)) |
| A machine that went away while nothing was asked of it | the player's line of work |
