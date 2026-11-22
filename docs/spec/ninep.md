# 9P2000: the codec

[`src/ninep.zig`](../../src/ninep.zig), [`src/ninep/`](../../src/ninep). What the code
promises. The rules it keeps are [wire.md](wire.md)'s; the tree a device serves over it is
[tree.md](tree.md).

## Interfaces

| Function | Takes | Gives |
|---|---|---|
| `codec.decode(bytes, msize)` | one whole message: its size field equals `bytes.len`, which is at most `msize` | `{tag, message}`, a view: every string and every `Rread`'s or `Twrite`'s data is a slice of `bytes`, valid while `bytes` is unchanged. Or `Malformed` |
| `codec.encode(buffer, msize, tag, message)` | a message, which may borrow its strings and data from anywhere | the bytes written at the start of `buffer`, size field included; strings and data are copied, nothing is kept. `NoSpace` when it would exceed `buffer` or `msize`; `Malformed` for a string over 65,535 bytes, text with a zero byte, or a walk of more than sixteen |
| `codec.encodeStat(buffer, stat)`, `codec.decodeStat(bytes)` | one stat entry as a directory's read carries them, its own size[2] first: written at the start of `buffer`, or decoded from the start of `bytes` with how many bytes it took, so a client walks a directory's data entry by entry. The decoded text is a view into `bytes`. `Rstat` and `Twstat` carry the same entry after their count | the entry's bytes; `NoSpace` or `Malformed` as for a message |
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

Plan step 16. [`src/ninep/server.zig`](../../src/ninep/server.zig): one connection of a 9P server, the same machine on the deck and
on the desktop. Whole messages in, replies out, no I/O, no allocation, no clock and no
random of its own. The caller owns the socket, the thread, and the tree the machine
serves through `Host`.

```zig
pub const Capacity = struct {
    fids: u16,       // fids one connection may hold, auth fids included
    pending: u16,    // requests answered later, at once; each holds its tag and its reply buffer
    prefix: u16 = 0, // bytes the caller keeps before each reply for the seal's header (step 15)
    suffix: u16 = 0, // and after it for the seal's tag
};

pub fn Server(comptime Host: type, comptime capacity: Capacity) type {
    return struct {
        pub fn init(ours_msize: u32) Self;
        pub fn answer(self: *Self, host: *Host, in: []const u8, out: []u8) Outcome;
        pub fn complete(self: *Self, host: *Host, token: Token, done: Done, out: []u8) ?[]u8;
        pub fn reset(self: *Self, host: *Host) void;
    };
}

pub const Outcome = union(enum) {
    reply: []u8,      // send these bytes, a slice of `out`
    pending: Token,   // nothing to send yet; keep `out` for this token until it completes or is forgotten
    drop,             // close the connection, then `reset` (below)
};

pub const Token = struct { slot: u16, generation: u16 };
```

`Host` is a type chosen at compile time, never a pointer to functions. Every function
that answers returns `Answer(T) = union(enum) { done: T, refused: Refusal, pending }`: any
request may be answered later, with the machine's token, and finished by `complete` with
a `Done` of that request's kind. `Node` is the host's own value naming a file; the machine
stores it in the fid table and hands it back, and knows nothing else of it.

| Function | Answers | For |
|---|---|---|
| `attach(host, aname, peer: Peer, token) Answer(Attached)` (`Attached = struct { node: Node, qid: Qid }`) | the root a client attaches to: empty for the device's tree, or a library's uid as text for that library's directory, a shortcut to the same nodes the device's tree reaches. The machine keeps it as the fid's root, and every fid walked from it inherits that root | `Tattach` with an accepted auth fid |
| `walk(host, root: Node, from: Node, names: []const []const u8, qids: *[16]Qid, token) Answer(Walked)` (`Walked = struct { count: u8, node: Node }`) | the whole walk in one call: `count` names walked, their qids in `qids`, `node` the last; a walk that fails at its first name is a refusal, one that fails later answers the names before it. `..` at `root`, the fid's root, stays at `root`, as 9P has it, so no walk climbs out of what was attached. With no names it is a clone: the host may give the new fid a value of its own, or the same one | `Twalk` |
| `stat(host, node, text: []u8, token) Answer(Stat)` | a `Stat` whose strings lie in `text`, a part of `out` | `Tstat` |
| `open(host, node, mode: u8, token) Answer(Opened)` (`Opened = struct { node: Node, qid: Qid, iounit: u32 }`) | qid, iounit, and the value the fid holds from then on: the host may give each open a value of its own, which is how a request file keeps one conversation an open, a stream remembers what its reader has read, and a value or `library.db` is read across many `Tread`s from one snapshot. `clunk` releases it | `Topen` |
| `create(host, dir: Node, name, perm: u32, mode: u8, token) Answer(Opened)` | the new file, open; the fid then names it. What a create of a name already there does is the tree's rule ([tree.md](tree.md)), answered by the host | `Tcreate`, as a file sent to `incoming/` is |
| `read(host, node, offset: u64, into: []u8, token) Answer(u32)` | bytes put at the start of `into`, the reply's payload in `out` | `Tread` on a fid open for reading |
| `write(host, node, offset: u64, bytes: []const u8, token) Answer(u32)` | bytes taken; a later answer is how a sender is paced | `Twrite` on a fid open for writing |
| `remove(host, node, token) Answer(void)` | the file removed; the fid is clunked whether it was or not, as 9P has it | `Tremove` |
| `wstat(host, node, stat: Stat, token) Answer(void)` | the change made: a rename, or with every field unchanged a sync | `Twstat` |
| `clunk(host, node) void` | the node released | `Tclunk`, `Tremove`, and `reset` |
| `forget(host, token) void` | a pending request abandoned: whatever the host writes for it later is not sent | `Tflush` of a pending tag, and `reset` |
| `pairing(host, client: Uid) Pairing` | `Pairing = struct { server: Uid, shown: ?*pairing.Shown, session: ?pairing.Key, now: MonoNs, random: [48]u8 }`: this device's uid, the code, the key held, the time, fresh bytes | `Tauth`, and a read or write on an auth fid |
| `keepSession(host, client: Uid, key: *const pairing.Key) void` | the session key kept for that client | once, when a pairing is accepted |

`Peer = struct { client: Uid, proved: enum { code, session } }` is the client the connection's pairing or resume proved (`Tauth`'s uname, checked by the response) and how: by the code shown, or by a session key. It is handed to the host at `attach`, which keeps it with what it attached.

`Pairing.shown` points to the host's own `Shown`, valid during the call: `Shown.judge`
spends a try, and the code on acceptance, so judging a copy would give unlimited tries
and remove the one bound that makes a six-digit code safe. `session` is a copy of the key
held for `client`, null when none is. `random` is 48 fresh bytes: an offer's sid and its
scalar.

| Topic | Rule |
|---|---|
| Lifetimes | `in` and every view decoded from it are valid during `answer`, and for a request answered pending until `complete` or `forget`: the caller keeps `in` as it keeps `out`, so a pending `Twrite`'s payload is the bytes the host hands on (on the deck, the chunk the disk thread takes) with no copy. A caller therefore holds a receive buffer for each pending slot and one more. A host's answer (a `Stat`'s text, a name) is valid until the call returns, or for a pending request until `complete` returns: the machine encodes it then. `into`, `text` and `out` for a pending request are the caller's, kept until `complete` or `forget`; the host writes only inside the slice it was given, and nothing after its completion |
| `Done` | a union with one case a request's kind (`attached`, `walked`, `stat`, `opened`, `read`, `written`, `removed`, `wstat`; a create completes as `opened`) and `refused`. A `Done` of another kind than the request's is a fault of the host's, answered `malformed` so the client is not left waiting |
| Tokens | the machine allocates them: `slot` indexes its pending table, `generation` counts the slot's reuse. `complete` with a token whose slot was flushed or reset returns null and sends nothing |
| `Tflush` | of a pending tag: `forget` is called, the slot is freed, and only then is `Rflush` sent. Of any other tag: `Rflush` at once |
| A tag in flight used again | `drop`. An `Rerror` would carry that same tag, and the client could not tell it from the reply to the request still in flight: there is no right answer to send |
| Full tables | a new fid with the fid table full: `out_of_memory`. A request to the tree with the pending table full: `busy`, before the host is asked, since any request may pend. Its receive buffer, the spare one, is then free for the next message, so the connection can always read |
| `out` | holds `capacity.prefix`, the reply and `capacity.suffix`: `outBytes(msize)` for every reply to fit. Shorter, a read is cut to it and a stat that does not fit is refused `malformed`; too short for even a refusal, `answer` gives `drop` and `complete` sends nothing. Nothing a caller hands in stops the program |
| A random source that failed | `Pairing.random` that masks to a zero scalar refuses the `Tauth` `read_failed`, not `busy`, so a client does not try again for ever; the host should raise it as a fault of its own |
| Memory | a connection costs `(capacity.pending + 1) × msize` for receiving and as much again for replies, in the caller's buffers, and the machine's own tables: a fid a few words, a pending slot sixteen qids |
| A fid clunked with requests pending on it | they are forgotten (`forget`) and never answered: 9P has no reply to give them |
| A fid already open | walked from, opened or created in again: `fid_in_use` |
| `Tversion` | on a connection already agreed, the steps of `reset` run first (every pending request abandoned, every fid clunked), as 9P has it, then the version is answered |
| Auth | `Tauth`'s afid is a fid of its own kind. uname is the client's uid as 16 hexadecimal digits; anything else is refused `malformed`. A read of the auth fid gives the `Challenge`, then the `Confirmation` once a `Response` written to it has checked, whole, or `malformed` for a count too short to hold it; a refused response answers the write `not_paired`, and a `Tremove` of it is refused `read_only` and clunks it. One pairing at a time a connection: a second `Tauth` while one is held is `busy`. `Tattach` names an afid whose response checked, or is refused `not_paired` |
| The seal | `out` begins `capacity.prefix` bytes before the reply and ends `capacity.suffix` after it; the reply slice excludes both. Step 15 adds a stage that opens a record into a whole message before `answer` and seals the reply in place after it: no signature changes |
| `reset` | for a dropped connection: every pending token forgotten, every fid clunked, the version forgotten |
| Where `complete` is called | on the connection's own thread or task, as `answer` is: a host that finishes work elsewhere sends the completion back through its own queue |

New refusal words, for the protocol group:

| Word | Number | When |
|---|---|---|
| `unknown_fid` | 196 | a request names a fid this connection does not hold |
| `fid_in_use` | 197 | `Tattach`, `Tauth`, `Twalk` or `Tcreate`'s new fid is one already held |
| `not_a_directory` | 198 | a walk through a file, or a create in one |
| `no_such_file` | 199 | a walk to a name the directory does not hold: a path in a device's tree. Not `unknown_item`, which is an item named in a `ctl` command (a track, a deck program) that the library does not hold |
| `not_open` | 200 | `Tread` or `Twrite` on a fid not opened, or opened for the other direction |

The client's machine is the mirror and follows this one.

## Parked: a venue's key answering the challenge

Parked with venue features (open.md O42: the handshake and keying are to be thought
again). Kept so the rethink starts from it; nothing of it is built.

A locked unit keeps its venue's Ed25519 public key in its lock record, which survives a
restart where pairing's keys do not. A venue's desktop could then answer a `Tauth` by its
key, with no code read off the screen:

| Part | Design |
|---|---|
| The challenge | a challenge with no code shown carries the unit's ephemeral point on ristretto255's base point (`ya·B`), as a record kind of its own (5), in place of today's zero point; `pair` refuses it as `NoCodeShown`. A point on the code's generator cannot serve: a client without the code cannot meet it |
| The response | kind 6, `by_venue`: `Yb = yb·B` and an Ed25519 signature by the venue's key over a label, both uids, the sid, `Ya` and `Yb`; 97 bytes, the response's layout with the signature where the tag is |
| The unit | checks the signature with its lock record's key, works out `K = ya·Yb`, and from it, under labels of their own over the same transcript, the session key, a binding and the seal's keys; it answers with the existing `Confirmation`, an HMAC under a key from `K`, so the venue knows the unit holds `ya` before it sends anything. Accepted only on a locked unit, and only against a kind-5 challenge |
| What it proves | the venue to the unit; the unit to the venue only as holding that exchange's `ya` (a unit has no long-term key). A relay in the middle cannot work out `K` |
| The peer | `proved` gains `venue`; a resumed connection is `session`, never `venue`, so the venue proves its key on each connection |
| Cost | an Ed25519 check and a scalar multiplication on the deck a `Tauth`, unmeasured |

A connection's binding (a hash under a label of the exchange's secret, worked out by both
ends and never sent, so that a signed command means nothing on another connection) is on
the unmerged branch `ninep-binding`, for the same rethink.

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
build runs the same tests ([design.md](../design.md#builds)). The server machine, with a tree of four nodes in memory and a client made of the codec and pairing: a pairing by the code shown and an attach, a walk, an open, reads and a clunk; an attach unpaired and a uname that is no uid refused; a wrong code costing a try; a resume by the session key; a walk in full, stopped part way, refused at its first name, a clone, and `..` held at the root; a read answered later and completed in the kept buffer, and one flushed never sent; a tag reused while in flight dropping the connection; a completion of the wrong kind answered `malformed`; both tables full; `Tversion` forgetting and clunking; a read on a fid not opened, a stat, a refused remove that still clunks; a reply from the client dropping the connection. A directory's read: the entries plan9port's ramfs gave for `ls -l /`, each decoded and encoded back to its bytes. Pairing: the draft's B.3 vectors for ristretto255 and SHA-512 (lv_cat and prepend_len; the generator string, its hash and the generator; Ya, Yb, K and ISK in initiator-responder mode; the scalar multiplication of B.3.10; the points of B.3.11, Y_i1 and Y_i2, refused as the identity); a code accepted once with both confirmations checking and the same session key at both ends; a resume confirmed both ways, and refused under another key; a wrong code costing a try and the third spending it, and the minute spending it; a forged confirmation refused by the client; another client's response, a moved point and the identity refused; no code shown, a bad code and a bad server point refused before anything is sent; random bytes that mask to zero an error at both ends; the three records to bytes and back.

## Gaps

| Gap |
|---|
| A scalar multiplication's time on the deck's Cortex-A9, and so what a flood of `Tauth`s costs a serving deck within its bound on offers outstanding: **to measure** |
| The reference vectors hold no `Rauth`, `Tflush`, `Rflush`, `Twstat` or `Rwstat`: plan9port's `9p` client sends none of them. Those five are checked only against the manual |
