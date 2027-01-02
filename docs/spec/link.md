# The link and its seal

Status: Built.
Source: `src/ninep/link.zig`, `src/ninep/seal.zig`.

A connection as a value: a socket's bytes on one side, and on the other the
[opening](opening.md) and the [client](ninep-client.md), or the [server](ninep-server.md). It gathers
bytes into whole messages, holds a message until it is sent and a pending request's buffers until it is
answered, and seals all that crosses after the proof.

## Implements

| Definition | Here |
|---|---|
| spec:link/who-talks#sealed "everything in both directions is sealed. There is no other way to connect" | both ends seal from the attach on. The server refuses an attach until the client has read the confirmation, which is where its seal begins ([the proof](ninep-server.md#the-proof)) |
| spec:link/who-talks#broken-seal "ends the connection" | a record that does not open ends the client's session `malformed`, and the server's step says `drop` |
| spec:link/who-talks#given-up "Where that is not answered either" | `late`, asked again of a request already given up |

## Interfaces

Both ends:

| Call | Does |
|---|---|
| `init()` | made where it stays, in memory just had |
| `space()` | where the next bytes received go |
| `arrived(n)` | so many came |
| `pending()` | the bytes to send next, or null |
| `sent(n)` | so many went |

`Client(capacity, msize)`:

| Call | Does |
|---|---|
| `begin(ours, theirs, aname, proof, random, asked)` | a session's opening, the socket being connected |
| `submit`, `forget`, `late`, `closed` | the client's own. Until the session is open, `submit` gives `full`, and `late` ends it |
| `next()` | what happened: `opened`, `done`, `ended` once, else `none` |

`Server(Host, capacity, msize)`:

| Call | Does |
|---|---|
| `step(host)` | one message handed to the machine: `answered` (ask again), `idle`, or `drop` (close the socket) |
| `complete(host, token, done)` | the host's later answer |
| `closed(host)` | the socket ended |
| `waiting()` | how many requests the host holds |
| `peek()` | the next whole message, opened and not yet handed over, for a caller that tells what a connection does |

`seal.Direction` is one direction's key and count: `seal(record, message_len)`, `open(record)`, `wipe()`.

## Behaviour

### A connection

- The caller receives into `space` and says `arrived`, takes what happened by `next` or `step`, and sends
  what `pending` gives and says `sent`, in any order. No call waits.
- A link is never moved while it is in use: a host that answers later writes into it.
- A message taken is a view until `space` is next asked for.
- The server holds `pending` requests, each with a buffer for it and one for its answer. So one asked
  later may be answered first. Answers go in the order they are ready.
- With every request held, the next message is answered from a small buffer kept for it: a flush, a
  letting go or a version is done, which is how a held request is freed, and anything else is `busy`. A
  client with no more outstanding than the server's `pending` never meets that.
- With no buffer free and an answer on its way out, what arrives waits in the socket. Nothing is dropped,
  queued or grown.
- One message a `step`, so a host sets its time and random bytes fresh for each.

### The seal

A record is a length of four bytes, little endian, one whole message, and a tag of sixteen. The length
counts the message and the tag.

| Of a record | |
|---|---|
| The cipher | ChaCha20-Poly1305 (RFC 8439), under the direction's own [key](pairing.md#the-keys) |
| The nonce | four zero bytes, and the direction's count of records as eight bytes, little endian |
| Authenticated beside it | the length's four bytes |

- **What crosses in the clear**: the version, `Tauth`, the challenge, the response and the confirmation.
  The client seals from its first message after the confirmation checked, and the server from the message
  after it answered the confirmation's read.
- A message is sealed and opened where it lies, and the link adds the record's 20 bytes to its machines'
  buffers. A caller never sees a record.
- A message is sealed in the order it is sent, so each count follows what crosses.
- A record changed, cut, sent twice, out of order or under another key does not open. Nor do bytes in the
  clear once the connection is sealed. Either ends the connection.
- **A `Tversion` once sealed ends the connection**, where 9P2000 would begin it again: the keys belong to
  the proof that a version would forget. A new session is a new connection.
- A spent count (2^64 - 1 records) ends it too, and no nonce is used twice. A `Direction` is never
  copied, for the same reason.
- The link wipes its own copy of the keys when the connection ends, and at the next `begin`. So `init` is for
  memory just had, never for a link that has had a session. The copy in `opened` is the caller's to wipe.
- A length is checked before more is read: a record that could not hold a message and its tag, or would
  hold one over `msize`, is refused from its first four bytes.

## Limits and budgets

- No I/O, no clock and no memory taken. Each call is at most one pass over one message, and a write's
  bytes are copied once into their record.
- The client's link has two buffers of `msize` and 20 bytes. The server's has one to receive in, two for
  each pending request, and a small one for a refusal.
- On the unit a page of 24,576 bytes is sealed or opened in 1.1 ms, about 22.5 MB a second. Two lanes
  take 2.4 % of a core, and sixteen a fifth
  ([the readings](../reference/connection-timings.md#the-seal-and-the-proof)).

## How it is checked

The tests beside the code join the two links by a socket that carries 7, 1,500 or 65,536 bytes at a time:
a session opened and a file read; requests held and answered out of order; every request held and a flush
still through; a request given up, and late twice; bytes that are no message, a record changed, a message
in the clear and a version sealed, each of which ends it. The seal has RFC 8439's vector and vectors made
apart (`src/ninep/testdata/seal.txt`, by `tools/seal_vectors.py`). The programs are run against each other
by the umbrella's `tools/test desktop-deck`.

## Open

| Open | Settled by |
|---|---|
| What the seal costs the unit while it plays from a desktop | a reading on the unit, over a wire |
| A faster ChaCha20-Poly1305 for the unit's processor: Zig's does not use its NEON there | that reading, if the fifth of a core at sixteen lanes matters |
