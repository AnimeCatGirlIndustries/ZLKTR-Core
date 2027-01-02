# A server's connection

Status: Built.
Source: `src/ninep/server.zig`.

One connection of a 9P server, the same on the player and on the desktop: whole messages in, answers
out. The tree it serves is its caller's, reached through a `Host`, a type chosen when it is compiled.

## Implements

| Definition | Here |
|---|---|
| spec:link/who-talks#proved-first "A connection gives nothing until" | an attach names an auth fid whose response checked and whose confirmation was read, or is refused `not_paired` |
| spec:link/pairing#no-key-no-entry "A machine with no key and no code is refused" | the same |
| spec:link/who-talks#refusal-is-a-word "What is refused is refused with a word" | each refusal is a [`Refusal`](../../src/refusal.zig) |

## Interfaces

`Server(Host, capacity)` is sized when it is compiled: the `fids` a connection may hold, auth fids
included, the requests `pending` at once, and the bytes kept before and after each answer for the seal.

| Call | Does |
|---|---|
| `init(ours_msize)` | a connection just taken |
| `answer(host, in, out)` | one whole message. `reply`: the bytes to send. `pending`: nothing yet, for this token. `drop`: close the connection, and then `reset` |
| `complete(host, token, done, out)` | a pending request finished: its bytes, or null where it was given up meanwhile |
| `holds(token)` | whether a request is still the host's |
| `sealing()` | the connection's keys, once the client has read the confirmation |
| `reset(host)` | the connection dropped: each pending request forgotten, each fid let go, the keys wiped |
| `outBytes(msize)` | the room that every answer fits |

The host's functions. Each that answers gives `done`, `refused` or `pending`, and a pending one is
finished by `complete` with a `Done` of its kind. A `Node` is the host's own value for a file.

| The host's | Gives |
|---|---|
| `attach(aname, peer, token)` | the root for that name: the machine's tree, or a library's directory. `peer` is the client's uid, whether a code or a key proved it, and the connection's `binding` |
| `walk(root, from, names, qids, token)` | how many names were walked, their qids and the last node. Failing at the first name is a refusal, and later gives the names before. `..` at `root` stays there. No names is a second fid for the same file |
| `stat(node, text, token)` | a stat, its strings in `text` |
| `open(node, mode, token)` | the qid, the `iounit`, and the value the fid holds from then on: an open may have one of its own, as a stream's reader or a snapshot |
| `create(dir, name, perm, mode, token)` | the new file, open |
| `read(node, offset, into, token)` | bytes put in `into`, which lies in the answer |
| `write(node, offset, bytes, token)` | how many were taken. A later answer is how a sender is paced |
| `remove(node, token)`, `wstat(node, stat, token)` | done. A removal lets the fid go whether it was done or not |
| `clunk(node)` | told that no fid names the node any more |
| `forget(token)` | told that a pending request was given up: what the host makes of it is not sent |
| `pairing(client)` | this machine's uid, copies of the code shown and of the client's key, the time, 48 fresh random bytes ([`Pairs.forServer`](pairing.md#interfaces)) |
| `judged(what)` | what a response by the code came to, for the host to put on its own code. Whether an acceptance stands |

## Behaviour

### A request

- Any request to the tree may be answered later, in any order.
- `Tflush` of a pending tag tells the host, frees the place and is then answered. Of any other tag it is
  answered at once.
- A fid let go with requests pending on it gives them up, and they are never answered: 9P has no answer
  for them.
- A `Done` of another kind than its request is the host's fault, and is answered `malformed` so that the
  client does not wait.
- `complete` is called on the connection's own thread or task, as `answer` is.

| Refused | When |
|---|---|
| `unsupported_version` | anything asked before the version is agreed |
| `unknown_fid` | a fid that this connection does not hold |
| `fid_in_use` | a new fid that is held, or a fid already open walked, opened or made again |
| `not_open` | a read or a write of a fid not opened for it |
| `out_of_memory` | a new fid with the table full |
| `busy` | a request with every pending place taken, before the host is asked; a second pairing at once; or one on a connection that is sealed already, which does not pass: a new proof is a new connection |
| `malformed` | a stat that does not fit, a `uname` that is no uid, a pairing's record of another length or kind, which costs no try |
| `not_paired` | an attach with no proof, or before the confirmation was read; a wrong code; a key not held; a second response after one was accepted; a stat of the auth fid, or a change to it; and a client in this machine's own name |
| `read_failed` | a `Tauth` while the random source gives zeros: not `busy`, so nobody tries for ever |

The connection is dropped for bytes that are no message, for an answer sent by the client, and for a tag
used again while its request is pending: a refusal would carry the same tag and could not be told from
the answer still to come.

### The proof

- The auth fid's read gives the challenge, and the confirmation once a response has checked. Too short a
  count is `malformed`. A remove of it is refused `read_only` and lets it go, as any remove does, and nothing
  can then be proved or attached by it.
- **No attach is taken before the confirmation was read.** The server seals from its read on, so a client
  that attached without it would have a session in the clear. One proof a connection: with it sealed, another is refused, as its
  keys would be in no use and its `binding` not that of the keys that are. So every attach of a connection is made before its auth fid is let go.
- The code is judged against the copy that the offer was made on, and the host puts what that came to on
  its own code, under whatever guards it. So the three tries hold over any number of connections, and a
  code used up, cancelled, replaced or run out between the offer and the response pairs nothing.
- The keys outlive the auth fid, and go with the connection or with its version.

### The version

A version that begins `9P2000` is answered `9P2000`, with the lesser message size. Any other, or a size below
the least, is answered `unknown`, and nothing more is taken until one is agreed.

Asked again: each pending request is given up and each fid let go, and then it is answered.
[Once sealed](link.md#the-seal) it ends the connection.

### Lifetimes

`in` and `out` stay as they are until the answer, or until a pending request is completed or given up. So
a pending write's bytes are handed on with no copy. The host writes only in the slice it was given, and
nothing after its completion.

## Limits and budgets

- A call is one pass over one message and a scan of each table. No memory is taken.
- A connection costs (`pending` + 1) messages to receive into and as many to answer from, in the
  caller's memory, and the tables: a fid a few words, a pending place sixteen qids.
- With an `out` too short for even a refusal, `answer` says `drop`. Nothing handed in stops the program.

| Program | Fids | Pending |
|---|---|---|
| The player | 16 | 1 |
| The desktop | 32 | 8 |

## How it is checked

The tests beside the code, with a tree in memory and a client made of the codec and pairing: a pairing to
a file read and let go; a resume; each refusal above; two connections judging one code; walks whole, cut
short, refused, of no names, and `..` at the root; an answer given later, and one flushed; full tables; a
version asked again.

## Open

None.
