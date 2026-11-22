# 9P2000: the codec

[`src/ninep.zig`](../../src/ninep.zig), [`src/ninep/`](../../src/ninep). What the code
promises. The rules it keeps are [wire.md](wire.md)'s; the tree a device serves over it is
the desktop's `api.md`.

## Interfaces

| Function | Takes | Gives |
|---|---|---|
| `codec.decode(bytes, msize)` | one whole message: its size field equals `bytes.len`, which is at most `msize` | `{tag, message}`, a view: every string and every `Rread`'s or `Twrite`'s data is a slice of `bytes`, valid while `bytes` is unchanged. Or `Malformed` |
| `codec.encode(buffer, msize, tag, message)` | a message, which may borrow its strings and data from anywhere | the bytes written at the start of `buffer`, size field included; strings and data are copied, nothing is kept. `NoSpace` when it would exceed `buffer` or `msize`; `Malformed` for a string over 65,535 bytes, text with a zero byte, or a walk of more than sixteen |
| `header.decodeHeader(bytes[0..7], msize)` | a message's first seven bytes | its size, type and tag; how many bytes follow is `size - 7` |
| `header.decodeReadReply(bytes[0..11], msize)` | the first eleven bytes of a reply to a `Tread` | `rread {tag, count}`, with `count` bytes of data to follow; or `rerror` with the header, the whole message then decoded by `decode` |
| `header.decodeTwriteHeader(bytes[0..23], msize)` | a `Twrite`'s first twenty-three bytes | its tag, fid, offset and count |
| `header.encodeRreadHeader(out, msize, tag, count)`, `header.encodeTwriteHeader(out, msize, tag, fid, offset, count)` | a payload's length; the payload stays where it lies | the header alone, identical to the whole message's first bytes. `NoSpace` beyond `msize` |
| `header.negotiate(theirs, ours)` | the size the other end said and the most this end allows | the lesser, or null below `constants.ninep.msize_min` (the connection is refused) |
| `header.maxRead(msize)`, `header.maxWrite(msize)` | | the most data one `Rread` or `Twrite` carries |

`protocol` holds 9P2000's own numbers (the message types, `no_tag`, `no_fid`,
`max_walk_names`, the header sizes, a qid's type bits, the open modes, the stat's mode
bits) and the messages' shapes. `Message` is a tagged union over `Type`, whose cases are
the twenty-seven legal messages. `Twalk` and `Rwalk` hold their names and qids in fixed
arrays of sixteen, so a decoded walk needs no storage of the caller's. `Stat.unchanged` is
a `Twstat` entry that changes nothing, to be edited for what is meant: a rename, or nothing
at all, which asks for a sync.

The errors are Zig errors. Their refusal words are `malformed` for `Malformed`; `NoSpace`
is the caller's own sizing, and is never sent.

## Behaviour

| Malformed when | |
|---|---|
| The size | it disagrees with the bytes handed over, is below seven, or exceeds `msize` |
| The type | it is no 9P2000 message: 106 (`Terror`) and anything outside 100–127 |
| A field | it runs past the end of the message, or bytes are left over after the last |
| A walk | it has more than sixteen names, or an `Rwalk` more than sixteen qids |
| A stat | its own size field disagrees with its fields' length, or with the count before it |
| Text | it is not UTF-8, or it holds a zero byte |
| A reply to a `Tread` | it is neither `Rread` nor `Rerror`, an `Rread`'s count disagrees with its size, or an `Rerror` is shorter than eleven bytes |

Nothing else is judged: a walk's names, a mode, a version string, a fid's existence and a
tag's use are the caller's.

## Reading a payload into its place

A reader of a stream takes eleven bytes, decodes them with `decodeReadReply`, and for
`rread` reads the next `count` bytes straight into the buffer that asked for them (the
deck: an arena page, by a vectored read on its ring). For `rerror` it reads the rest into
its own buffer and decodes the whole. Eleven bytes are safe to wait for because every
`Rerror` a zlktr device sends is longer (`header.min_rerror_bytes`, from the shortest
refusal word). A reader that may face another server's shorter `Rerror` takes seven with
`decodeHeader` first.

A `Twrite` arrives the same way: twenty-three bytes, then its data into the chunk the
serving side hands on. A sender writes a header made by `encodeRreadHeader` or
`encodeTwriteHeader` and then the payload from where it lies.

## Limits

| Thing | Bound |
|---|---|
| Work a call | one pass over the message, so at most `msize` bytes; the header functions a fixed amount |
| Memory | none taken; a decoded walk is the largest value, sixteen slices or sixteen qids |
| A reply to a `Tread` | read as eleven bytes and then the rest. Safe against every zlktr device, whose shortest `Rerror` is longer (`header.min_rerror_bytes`); a foreign server's `Rerror` may be nine bytes (an empty text), and a reader waiting for eleven then waits out its deadline. The deck reads eleven: it plays only from zlktr devices, and a deadline missed drops the connection, which is a refusal and never a misread. A reader that must face any server takes seven with `decodeHeader` first |
| `msize` | an argument everywhere. A connection's is never below `constants.ninep.msize_min` (32 KiB), so a page of a deck's arena and its `Rread` header are one message |

## How it is checked

Host tests, beside the code: `Tversion`, `Tread` and `Rread` byte for byte as intro(5)
lays them out; every one of the twenty-seven messages encoded, decoded and encoded again to
the same bytes; each malformed case above; `NoSpace` for a short buffer and for `msize`; the
header functions against the whole messages' first bytes; `Rerror` told apart from `Rread`;
a page and its header within the least `msize`; `negotiate`'s floor; 4,096 seeded rounds of bytes mutated from valid messages (bytes flipped, cut short, lengthened, the size set to match), each decoded from a slice of exactly its length, to a message that encodes back to the same bytes or to `Malformed`. The deck's 32-bit
build runs the same tests ([design.md](../design.md#builds)).

## Gaps

| Gap |
|---|
| No vectors yet from an independent reference client and server: the byte-for-byte tests are written from the manual. Vectors recorded from one, with its name and version and how they were recorded, are owed (wire.md) |
| `auth`'s exchange (the challenge and response over `afid`) is not here: it is a file of its own beside the codec, to come |
