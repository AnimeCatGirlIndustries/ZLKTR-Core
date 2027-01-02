# 9P's messages

Status: Built.
Source: `src/ninep/protocol.zig`, `src/ninep/codec.zig`, `src/ninep/header.zig`.

9P2000 between machines: a whole message to bytes and back. All thirteen requests of the original
dialect and nothing added. What is made of the messages is on pages of its own:

| Page | Has |
|---|---|
| [records.md](records.md) | what a value in the tree holds |
| [pairing.md](pairing.md) | the proof a connection begins with, its keys, and what a machine keeps of it |
| [opening.md](opening.md) | the messages that make a client's session |
| [ninep-client.md](ninep-client.md) | one connection of a client |
| [ninep-server.md](ninep-server.md) | one connection of a server |
| [link.md](link.md) | a socket's bytes on one side and a machine on the other, and the seal |
| [reach.md](reach.md) | an outgoing connection from its connect to its close |
| [peer-files.md](peer-files.md) | another machine's files asked as a drive's are |
| [tree.md](tree.md) | the places every tree is made of |

## Implements

| Definition | Here |
|---|---|
| spec:link/machines-files#no-order "A folder is listed in no order" | a directory's read is stat entries in the order they were given |
| spec:link/who-talks#refusal-is-a-word "a word of" | an `Rerror`'s text is a refusal's word |

## Interfaces

| Call | Does |
|---|---|
| `codec.decode(bytes, msize)` | one whole message, whose size field equals `bytes.len`, as `{tag, message}`. A view: every string, and the data of an `Rread` or a `Twrite`, is a slice of `bytes`. Or `Malformed` |
| `codec.encode(buffer, msize, tag, message)` | the bytes written at the start of `buffer`, the size field included. Strings and data are copied. `NoSpace` past `buffer` or `msize`; `Malformed` for a text a reader would refuse, one over 65,535 bytes, or a walk of more than sixteen names |
| `codec.encodeStat(buffer, stat)`, `codec.decodeStat(bytes)` | one stat entry as a directory's read carries them, its own size first. One over 65,535 bytes is `Malformed`. Decoding gives its length too, so a directory's data are walked entry by entry |
| `codec.wholeStats(listing, offset, room)` | the entries of a listing that fit whole from an offset: a directory's read |
| `codec.textOk(text)` | whether 9P can carry a text |
| `header.frameSize(first, msize)` | a message's whole length, from its first four bytes |
| `header.encodeRreadHeader(out, msize, tag, count)` | an `Rread`'s eleven bytes alone, the same as the whole message's first. The data are sent from where they lie |
| `header.negotiate(theirs, ours)` | the message size two ends agree on: the lesser, or null below `constants.ninep.msize_min` |
| `header.maxRead(msize)`, `header.maxWrite(msize)` | the most data one `Rread` or `Twrite` carries |

`protocol` holds 9P2000's own numbers and the messages' shapes. `Message` is a tagged union over the
twenty-seven legal messages. A walk holds its names and qids in arrays of sixteen, so a decoded one
needs no memory of the caller's. `Stat.unchanged` is a `Twstat` that changes nothing, to be edited for
what is meant.

## Behaviour

A message is `Malformed` when:

- its size disagrees with the bytes given, is below seven, or is over `msize`;
- its type is none of 9P2000's: 106 (`Terror`), and anything outside 100 to 127;
- a field runs past its end, or bytes are left after the last field;
- a walk has more than sixteen names, or its answer more than sixteen qids;
- a stat's own size disagrees with its fields, or with the count before it;
- a text is not UTF-8, or holds a zero byte.

Nothing else is judged. A walk's names, a mode, a version's text, whether a fid exists and how a tag is
used are for the machines.

`Malformed` goes to the far end as the refusal `malformed`. `NoSpace` is the caller's own sizing and is
never sent.

### A directory's read

`wholeStats` gives whole entries, and nothing at the listing's end alone. With no room for the next
entry, or from an offset that is neither an entry's start nor the end, it is `Malformed`.

## Limits and budgets

- A call is one pass over the message, so at most `msize` bytes. The header's calls are a fixed amount.
- No memory is taken and no state is kept between calls.
- `msize` is an argument everywhere. A connection's is never below 32 KiB, so a page of a deck's memory
  and its `Rread`'s header are one message. What a program asks for is its own; both ask 64 KiB.

## How it is checked

Reference vectors: what plan9port's `9p` client and its `ramfs` said to each other, in
[`src/ninep/testdata/plan9port/`](../../src/ninep/testdata/plan9port), 158 messages, one connection a
file. Each decodes, encodes to the same bytes, and answers its request.
[`tools/ninep_record.py`](../../tools/ninep_record.py) records them again; it names plan9port's revision
in each file and puts letters u for the account's name, so no length changes.

The tests beside the code: three messages byte for byte as intro(5) has them; each of the twenty-seven
there and back; each malformed case above; 4,096 rounds of bytes mutated from valid messages, each of
which is `Malformed` or encodes back to itself; `NoSpace` for a short buffer and for `msize`.

## Open

| Open | Settled by |
|---|---|
| The vectors have no `Rauth`, `Tflush`, `Rflush`, `Twstat` or `Rwstat`, which plan9port's client never sends: those five are checked against the manual alone | a recording of another client that sends them |
| No server but ours has been used with our client | a run against plan9port's |
