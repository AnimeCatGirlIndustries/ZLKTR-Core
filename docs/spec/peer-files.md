# Another machine's files as a volume

Status: Built.
Source: `src/files/peer.zig`.

Another machine's session answers the ops that a drive does ([files.md](files.md)), so what reads a file
does not know which it is on. The player reads a desktop by it, beside its drives. The desktop's own
client is another shape: its calls wait, one at a time, and tell a refusal by its word.

## Implements

| Definition | Here |
|---|---|
| spec:link/machines-files#read-only "Nothing in the tree can be written, made, renamed or removed" | a file made, emptied, synced or removed is `read_only`, with nothing sent |
| spec:link/who-talks#given-up "Where that is not answered either, within another 10 s, the connection ends" | `overdue`, by `flush_within_ns` |
| spec:link/who-talks#ends-alone "The end of a connection stops no deck" | each op in flight fails `gone`; what was read stays the caller's |

## Interfaces

`Peer(Id, shape)`: `Id` names an op of the caller's. The shape has the files open, the requests at once,
the message size and a flush's time.

| Call | Does |
|---|---|
| `begin(ours, theirs, proof, random, asked)` | the session's opening |
| `submit(id, op, held)` | `flying`, `full`, or `refused` with a fault |
| `late(id, now)` | an op given up |
| `overdue(now)` | a flush past its time ends the session |
| `wake()` | the soonest flush's time, or null |
| `next()` | `opened`, `done` with an op's result, `ended` once and last, else `none` |
| `link` | moves the socket's bytes ([link.md](link.md)) |

A `Held` is a file as its session names it: a value the caller keeps in its table of files.

## Behaviour

| Asked | Then |
|---|---|
| Before the session is open | `full`, and nothing is kept. What would be refused is refused all the same, but for a path that is not UTF-8, which is `full` until then |
| After it has ended | `refused`, `gone` |
| A path no volume would take, no bytes, a list's buffer under `list_least` | `refused` |
| A read or a write of a directory, a list of a file, or an open that finds the other kind | `not_a_file`. What was opened is let go |
| A list | the directory's entries, whole, from the `Held`'s `next`; the result has the `next` to store |
| A list after one given up | from the directory's start it may be asked again once the flush is answered. Past the start it is `refused` until the directory is opened again, or the first entries would come twice |
| A close with an op of that file in flight | `full` |
| A write | `wrote` for every byte. Fewer is `failing` |

| The far end's refusal | The fault |
|---|---|
| `no_such_file` | `not_found` |
| `not_a_directory` | `not_a_file` |
| `read_only` | `read_only` |
| `busy` | `failing` |
| any other, and a word not known | `refused` |

- `late` fails the op at the next `next`, and from the call on nothing it borrowed is read or written. Its
  request is flushed after that, and the flush has a time of its own.
- At the session's end each op in flight fails `gone`, and then `ended` is given. An op given up before
  stays `late`. The flushes go too.

The caller's part:

- After each `late`, `overdue`, `closed`, `sent` and `arrived` it takes `next` until `none`, before it
  submits again.
- It lets go of every `Held` before the next session begins: an old one could name a new file.
- A close frees its entry whatever its answer. `full` alone keeps it, to be asked again.
- It keeps each op's deadline, and the socket.

## Limits and budgets

- No I/O, no clock, no log and no memory taken. A call is a scan of the ops in flight, and the
  [link's](link.md#limits-and-budgets).
- Results that wait are never more than the requests and one end.
- The player has 6 requests and 8 files of a desktop, and 10 s for an op and for a flush.

## How it is checked

The tests beside the code, against the server's link: each row above. XZ's `tests/system/deck/peer_test.zig`
runs it on a ring, and Desktop's `src/app/net/test.zig` against its real server.

## Open

| Open | Settled by |
|---|---|
| A player waits 10 s on one stalled read before it asks again, as on a drive | a time set from a run over a wire |
