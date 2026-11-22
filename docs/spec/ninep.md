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

## Pairing

[`src/ninep/pairing.zig`](../../src/ninep/pairing.zig): what `Tauth`'s file carries. The
serving device shows a code (`constants.ninep.pairing`: six digits, for a minute, three
tries); the person types it on the device that wants access. The two run CPace, the
balanced PAKE of draft-irtf-cfrg-cpace-21, for ristretto255 and SHA-512 (its section
8.3), in initiator-responder mode with the server as initiator, and the draft's optional
confirmation (its section 10.4) both ways.

| CPace's input | Here |
|---|---|
| PRS, the password | the code's six ASCII digits |
| CI, the channel identifier | lv_cat of `zlktr 9P2000 pairing`, the server's uid and the client's (8 bytes each, little endian); the client's uid is `Tauth`'s uname |
| sid | the server's 16 random bytes, fresh for each `Tauth` |
| ADa, ADb | empty |
| A scalar | the draft's `sample_scalar`: 32 random bytes with the bits above 252 cleared |
| MAC | HMAC-SHA512, under the draft's `H("CPaceMac" \|\| sid \|\| ISK)` |
| What both keep | `SHA-512("zlktr 9P2000 session" \|\| ISK)`, 64 bytes, in memory until the server stops |

| Step | Bytes |
|---|---|
| A person asks the serving device to pair; it issues a `Shown` code and puts it on its screen. Nothing on the network issues one | |
| The client sends `Tauth(afid, uname = its uid, aname)`; the server makes an `Offer`: a fresh sid and scalar, and Ya on the code's generator, or zero with no code shown | |
| The client reads `afid`: a `Challenge` | kind 1[1] server uid[8] sid[16] Ya[32]: 57 bytes |
| The client writes to `afid`: a `Response` | kind[1] Yb[32] tag[64]: 97 bytes. Kind 2 pairs (`pair`), with Yb and Tb; kind 3 resumes (`resume`), Yb zero and the tag an HMAC-SHA512 under the session key over the challenge |
| The server judges it (`Shown.judge` for kind 2, `Offer.resumeWith` for kind 3) and, when it checks, the client reads `afid` again: a `Confirmation` | kind 4[1] tag[64]: 65 bytes. Ta for a pairing, the server's resume tag for a resume. The client checks it (`Pending.confirm`) before it sends `Tattach` |
| `Tattach` with that `afid` succeeds; without a judged one it is refused `not_paired` | |

`Shown.judge` gives `accepted` with the session key and the confirmation; `wrong`, which
costs a try; or `spent` once accepted, past its minute or out of tries. A point that does
not decode or gives the identity costs a try. `pair` refuses before sending anything when
the typed text is not six digits (`NotACode`), when no code is shown (`NoCodeShown`), or
when the server's point is not one (`Refused`). `pair` and `Offer.make` return `BadRandom` when the random bytes mask to a zero scalar, which only a failed random source gives; nothing a caller hands in stops the program.

**The order of the tags is ours, and holds the design up.** The draft's confirmation gives none and works in parallel. Here the server sends its tag only after the client's has checked. A server that sent its tag first would let anyone take one from each `Tauth` and test guesses of the code against it offline, without ever answering, and so without costing a try. The client, the other way, sends its tag before it has seen the server's.

| What a person on the network can do | |
|---|---|
| Attach without being paired | no |
| Record a pairing and guess the code from it offline | no: K needs a scalar that never crosses, so a recording gives nothing to test a guess against |
| Stand in the middle of a pairing | one guess a run, which costs a try of the code shown: three chances in a million a code |
| Pose as the serving device to a client | it cannot complete: its confirmation needs the code, and the client sends `Tattach` only after checking it. But the client's tag goes first, so the impostor gets one guess of the code each time a person types it there: bounded by the person, not by a counter |
| Read or take over a connection after `Tattach` | yes: nothing after it is authenticated or encrypted |
| Keep a person from pairing | yes: three junk responses spend a shown code, and the person at the serving device shows another |
| Make the server work | each `Tauth` while a code is shown costs it a scalar multiplication. The caller bounds the offers it holds outstanding; what one costs on the deck is a gap |

## The server machine

**Proposed; the interface for review before any body is written** (plan step 16).
`src/ninep/server.zig`: one connection of a 9P server, the same machine on the deck and
on the desktop. Whole messages in, replies out, no I/O, no allocation, no clock and no
random of its own. The caller owns the socket, the thread, and the tree the machine
serves through `Host`.

```zig
pub const Capacity = struct {
    fids: u16,      // fids one connection may hold, auth fids included
    pending: u16,   // requests answered later, at once; each holds its tag and its reply buffer
    prefix: u16 = 0, // bytes the caller keeps before each reply for the seal's header (step 15)
    suffix: u16 = 0, // and after it for the seal's tag
};

pub fn Server(comptime Host: type, comptime capacity: Capacity) type {
    return struct {
        pub fn init(ours_msize: u32) Self;
        pub fn answer(self: *Self, host: *Host, in: []const u8, out: []u8) Outcome;
        pub fn complete(self: *Self, host: *Host, token: Token, result: Done, out: []u8) ?[]u8;
        pub fn reset(self: *Self, host: *Host) void;
    };
}

pub const Outcome = union(enum) {
    reply: []u8,      // send these bytes, a slice of `out`
    pending: Token,   // nothing to send yet; keep `out` for this token until it completes or is forgotten
    drop,             // the bytes are no message of 9P2000, a reply came from the client, or a tag in flight was reused: close the connection, then `reset`
};

pub const Token = struct { slot: u16, generation: u16 };
```

`Host` is a type chosen at compile time, never a pointer to functions. The machine calls:

| Function | Answers | When |
|---|---|---|
| `attach(host, aname: []const u8) Answer(Node)` | the root a client attaches to: a library's uid as text, or empty for the device's tree | `Tattach` with an accepted auth fid |
| `walk(host, from: Node, name: []const u8) Answer(Walked)` (`Walked = struct { node: Node, qid: Qid }`) | one step; the machine stops at the first refusal and answers `Rwalk` with the qids before it, or `Rerror` when it was the first | each name of a `Twalk` |
| `stat(host, node, buffer: []u8) Answer(Stat)` | a `Stat` whose text lies in `buffer` or in static memory | `Tstat` |
| `open(host, node, mode: u8) Answer(Opened)` | qid and iounit | `Topen` |
| `read(host, node, offset: u64, into: []u8, token: Token) Answer(u32)` | bytes put at the start of `into`, which is the reply's payload in `out`; or pending | `Tread` on an open fid |
| `write(host, node, offset: u64, bytes: []const u8, token: Token) Answer(u32)` | bytes taken; or pending, which is how a sender is paced | `Twrite` on an open fid |
| `clunk(host, node) void` | the node is released | `Tclunk`, `Tremove`'s end, and `reset` |
| `forget(host, token) void` | a pending request is abandoned: whatever the host writes for it later is not sent | `Tflush` of a pending tag, and `reset` |
| `pairing(host) Pairing` | what pairing needs from outside: the `Shown` code if a person asked for one, random bytes, the time, the session key held for a client uid, and where to keep a new one | `Tauth`, and a write or read on an auth fid |

`Answer(T) = union(enum) { done: T, refused: Refusal, pending }`; `pending` only from
`read` and `write`. `Node` is the host's own value naming a file; the machine stores it in
the fid table and hands it back, and knows nothing else of it.

| Topic | Rule |
|---|---|
| Lifetimes | `in` and every view decoded from it are valid only during `answer`. A host's answer (a name, a `Stat`'s text) is valid until the call returns: the machine encodes it at once. `into` and `out` for a pending request are the caller's, kept until `complete` or `forget`; the host writes only the first `into.len` bytes and nothing after its completion |
| Tokens | the machine allocates them: `slot` indexes its pending table, `generation` counts the slot's reuse. `complete` with a token whose slot was flushed or reset returns null and sends nothing |
| `Tflush` | of a pending tag: `forget` is called, the slot is freed, and only then is `Rflush` sent. Of any other tag: `Rflush` at once |
| Full tables | a new fid with the fid table full: `out_of_memory`. A pending answer with the pending table full: `busy`, and the host's work for it is forgotten at once |
| Auth | `Tauth`'s afid is a fid of its own kind. A read of it gives the `Challenge`, then the `Confirmation` once a `Response` written to it has checked; a refused response answers the write `not_paired`. `Tattach` names an afid whose response checked, or is refused `not_paired`. uname is the client's uid as 16 hexadecimal digits |
| The seal | `out` begins `capacity.prefix` bytes before the reply and ends `capacity.suffix` after it; the reply slice excludes both. Step 15 adds a stage that opens a record into a whole message before `answer` and seals the reply in place after it: no signature changes |
| `reset` | for a dropped connection: every pending token forgotten, every fid clunked, the version forgotten |

New refusal words, for the protocol group:

| Word | Number | When |
|---|---|---|
| `unknown_fid` | 196 | a request names a fid this connection does not hold |
| `fid_in_use` | 197 | `Tattach`, `Tauth` or `Twalk` names as new a fid already held |
| `not_a_directory` | 198 | a walk through a file |
| `no_such_file` | 199 | a walk to a name the directory does not hold |
| `not_open` | 200 | `Tread` or `Twrite` on a fid not opened, or opened for the other direction |

The client's machine is the mirror and follows this one.

## Limits

| Thing | Bound |
|---|---|
| Work a call | one pass over the message, so at most `msize` bytes; the header functions a fixed amount |
| Memory | none taken; a decoded walk is the largest value, sixteen slices or sixteen qids |
| A reply to a `Tread` | read as eleven bytes and then the rest. Safe against every zlktr device, whose shortest `Rerror` is longer (`header.min_rerror_bytes`); a foreign server's `Rerror` may be nine bytes (an empty text), and a reader waiting for eleven then waits out its deadline. The deck reads eleven: it plays only from zlktr devices, and a deadline missed drops the connection, which is a refusal and never a misread. A reader that must face any server takes seven with `decodeHeader` first |
| `msize` | an argument everywhere. A connection's is never below `constants.ninep.msize_min` (32 KiB), so a page of a deck's arena and its `Rread` header are one message |

## How it is checked

Reference vectors: what plan9port's `9p` client and its `ramfs` exchanged, in
[`src/ninep/testdata/plan9port/`](../../src/ninep/testdata/plan9port), one connection a
file: create, write, read, stat and remove a file, list the root, write and read 20,000
bytes in several messages, and read a file that is not there. 158 messages: `Tversion`,
`Tauth` refused by `Rerror`, `Tattach`, `Twalk`, `Topen`, `Tcreate`, `Tread`, `Twrite`,
`Tclunk`, `Tremove`, `Tstat` and their replies. Each decodes, encodes back to the same
bytes, and each reply answers its request's tag with the request's type or `Rerror`.
They are made again by [`tools/ninep_record.py`](../../tools/ninep_record.py), which
names the plan9port revision in each file's header and replaces the recording account's
name with as many letters u, so no length changes.

Host tests, beside the code: `Tversion`, `Tread` and `Rread` byte for byte as intro(5)
lays them out; every one of the twenty-seven messages encoded, decoded and encoded again to
the same bytes; each malformed case above; `NoSpace` for a short buffer and for `msize`; the
header functions against the whole messages' first bytes; `Rerror` told apart from `Rread`;
a page and its header within the least `msize`; `negotiate`'s floor; 4,096 seeded rounds of bytes mutated from valid messages (bytes flipped, cut short, lengthened, the size set to match), each decoded from a slice of exactly its length, to a message that encodes back to the same bytes or to `Malformed`. The deck's 32-bit
build runs the same tests ([design.md](../design.md#builds)). Pairing: the draft's B.3 vectors for ristretto255 and SHA-512 (lv_cat and prepend_len; the generator string, its hash and the generator; Ya, Yb, K and ISK in initiator-responder mode; the scalar multiplication of B.3.10; the points of B.3.11, Y_i1 and Y_i2, refused as the identity); a code accepted once with both confirmations checking and the same session key at both ends; a resume confirmed both ways, and refused under another key; a wrong code costing a try and the third spending it, and the minute spending it; a forged confirmation refused by the client; another client's response, a moved point and the identity refused; no code shown, a bad code and a bad server point refused before anything is sent; random bytes that mask to zero an error at both ends; the three records to bytes and back.

## Gaps

| Gap |
|---|
| A scalar multiplication's time on the deck's Cortex-A9, and so what a flood of `Tauth`s costs a serving deck within its bound on offers outstanding: **to measure** |
| The reference vectors hold no `Rauth`, `Tflush`, `Rflush`, `Twstat` or `Rwstat`: plan9port's `9p` client sends none of them. Those five are checked only against the manual |
| `auth`'s exchange (the challenge and response over `afid`) is not here: it is a file of its own beside the codec, to come |
