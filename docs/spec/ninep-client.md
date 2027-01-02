# A client's connection

Status: Built.
Source: `src/ninep/client.zig`.

One connection of a 9P client after its [opening](opening.md), the same on the player and on the
desktop: requests in as values, messages to send out, whole messages in, results out.

## Implements

| Definition | Here |
|---|---|
| spec:link/who-talks#given-up "What is asked and not answered within 10 s is given up, and the connection stays" | `late`: the first time it flushes, the second it ends the session. The times are the program's |
| spec:link/machines-files#path "where a file is" | a path is text, split here at each `/` |

## Interfaces

`Client(capacity)` is sized when it is compiled: `files` held open, `requests` outstanding, and the bytes
kept before and after each message for the seal.

| Call | Does |
|---|---|
| `init(msize)` | a machine for one session. A new session is a new machine |
| `submit(request)` | the request recorded and its first message due: a `token`, `full`, `refused`, or `ended`. Nothing is sent |
| `send(out)` | the message that has waited longest, as a `head` and a `body` to be sent after it, or `idle`. It is taken as sent: all of it goes before any other byte |
| `receive(message)` | one whole message taken: `done` when it finishes a request, else `none` |
| `forget(token)` | a request given up. Its result is never told, and nothing it borrowed is used from this call on |
| `late(token)` | its deadline has passed |
| `closed()` | the socket ended |
| `outBytes(msize)` | the room that `send` needs |

| Request | Its result |
|---|---|
| `open` a path, to read, write or both | `opened`: the file, its length, its stamp, its qid's number, whether it is a directory |
| `read` at an offset into a buffer | `read`: the bytes. Asked on until the buffer is full or the file ends, so fewer means the end |
| `read_once` | `read`: one answer, never asked on, for a file whose read waits for something to happen |
| `write` at an offset | `wrote`: the total, which is short where the far end took no more. One `Twrite` after another, never two at once, since a far end paces a sender by its answers |
| `stat` | `stat`: a view of the message it came in |
| `close` | `ok`. From its `submit` on the file is gone, and what was still asked of it is given up with no result told |
| Any | `refused`, with the far end's word, or null for a word this build does not know |

## Behaviour

### Requests

- An open is a walk for every sixteen names, a `Topen` and a `Tstat`, each sent once the one before has
  answered. Refused part way, the fid it took is let go before the refusal is told, so none is lost.
- A path has no `/` first or last. An empty one is the root. One that
  [no volume would take](files.md), or is not UTF-8, is refused `malformed` before anything is sent.
- A directory's read is one message of whole entries. Its offset is 0, or the last read's offset and
  count; another is `malformed`. One is outstanding at a time, and a second is `busy`. After one given up the next
  begins at 0.
- Refused at `submit` as well: a file not held (`unknown_fid`), a read or a write the file was not opened
  for (`not_open`), and a buffer of no bytes (`malformed`).
- Messages go in the order they came due, so requests are first sent in the order they were submitted.

### Giving up

| Given up | Then |
|---|---|
| Before it was sent | it is gone at once |
| A read, a write or a stat on its way | a `Tflush` is sent, and its place is free at the `Rflush`. An answer that comes before that is dropped |
| An open | it runs on, and what it opened is let go |
| A close | it is still sent |

A given-up request counts against `requests` until its place is free. The flush has a tag of its own for
each place, so it takes none. Without a flush each unload of a playing track would hold a place for the
session's life: a server never answers a request on a fid that is then let go.

A request late a second time, with its flush unanswered, ends the session.

### The end

The session's end is one value, and every call then gives it. The caller takes every file and request of
the session for gone.

| End | When |
|---|---|
| `closed` | the socket |
| `malformed` | bytes that are no message, a request from the server, an answer of another type, more bytes than were asked, more qids than names, a count over what was sent |
| `unknown_tag` | an answer to nothing outstanding |
| `late` | neither a request nor its flush was answered |
| `short_buffer` | the caller's `out` is too short |

### Lifetimes

- A path and a request's buffer are borrowed from `submit` until its result, its `forget` or the
  session's end. A read's buffer is written by `receive` alone, never by the socket, so a request given
  up frees it at once.
- A `File` and a `Token` carry a count of reuse, and are of their own machine alone. One kept past a
  session could name something in the next: its holder drops it.
- Every call is made by one thread or task.

### Why it is so

| Choice | Why |
|---|---|
| The caller takes the next message to send, where a server hands over each answer | a request of several messages has the next due whenever an answer lands, and the caller's one send may be busy. So the machine needs no buffer of its own |
| A read's bytes are copied from the message into the request's buffer | the socket then never writes into memory that a request lent. It costs one copy |
| A late request is flushed, and the session kept | one stalled read would otherwise lose every file of that machine |

## Limits and budgets

- A call is at most one pass over one message and one scan of each table. A request of several messages
  advances by one a call.
- The tables are in the value: a file a few words, a request a few more. The caller has one buffer to
  send from and one to receive into, whatever is outstanding.
- At most 32,767 requests.

## How it is checked

The tests beside the code, against the server's machine over a tree in memory: files and directories read
to their ends; paths of many names and paths that are none; several requests answered in any order; each
row of Giving up; each end; writes short, refused and longer than a message; the seal's room.

## Open

| Open | Settled by |
|---|---|
| An open given up is never flushed: a server that holds one of its steps keeps the place until the session ends | a case where that is met |
| Files made and removed on another machine: no request makes them | [files sent to a library](tree-rest.md#files-sent-to-a-library) |
