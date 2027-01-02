# 9P2000: the codec

[`src/ninep.zig`](../../src/ninep.zig), [`src/ninep/`](../../src/ninep). What the code
promises. The rules it keeps are [wire.md](wire.md)'s; the tree a device serves over it is
[tree.md](tree.md).

## Interfaces

| Function | Takes | Gives |
|---|---|---|
| `codec.decode(bytes, msize)` | one whole message: its size field equals `bytes.len`, which is at most `msize` | `{tag, message}`, a view: every string and every `Rread`'s or `Twrite`'s data is a slice of `bytes`, valid while `bytes` is unchanged. Or `Malformed` |
| `codec.encode(buffer, msize, tag, message)` | a message, which may borrow its strings and data from anywhere | the bytes written at the start of `buffer`, size field included; strings and data are copied, nothing is kept. `NoSpace` when it would exceed `buffer` or `msize`; `Malformed` for a string over 65,535 bytes, text a reader refuses (a zero byte, not UTF-8), or a walk of more than sixteen |
| `codec.encodeStat(buffer, stat)`, `codec.decodeStat(bytes)` | one stat entry as a directory's read carries them, its own size[2] first: written at the start of `buffer`, or decoded from the start of `bytes` with how many bytes it took, so a client walks a directory's data entry by entry. The decoded text is a view into `bytes`. `Rstat` and `Twstat` carry the same entry after their count | the entry's bytes; `NoSpace` or `Malformed` as for a message |
| `header.frameSize(first, msize)` | a message's first four bytes | its whole length, for a reader that then takes `size - 4` more bytes. `Malformed` under a header's length or over `msize` |
| `header.encodeRreadHeader(out, msize, tag, count)` | a payload's length; the payload stays where it lies | the `Rread`'s eleven-byte header alone, identical to the whole message's first bytes. `NoSpace` beyond `msize` |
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

Nothing else is judged: a walk's names, a mode, a version string, a fid's existence and a
tag's use are the caller's.

## A header apart from its payload

A reader of a stream takes four bytes, learns the message's length from them with
`frameSize`, and receives the rest into its own buffer: every message is read whole and
decoded by `decode`, whose `Rread` and `Twrite` data are views into that buffer. The
client copies a read's data from there into the buffer that asked for them.

A sender of an `Rread` writes the header made by `encodeRreadHeader` and then the data
from where they lie: the server's file fills the reply's area after the header's eleven
bytes, and nothing is copied to frame them.

## Pairing

[`src/ninep/pairing.zig`](../../src/ninep/pairing.zig): what `Tauth`'s file carries. The
serving device shows a code (`constants.ninep.pairing`: six digits, for a minute, three
tries); the person types it on the device that wants access. The two run CPace, the
balanced PAKE of draft-irtf-cfrg-cpace-21, for ristretto255 and SHA-512 (its section
8.3), in initiator-responder mode with the server as initiator, and the draft's optional
confirmation (its section 10.4) both ways. A connection made again resumes under the kept
key with a fresh exchange of its own, and either way one key schedule gives the
connection's seal keys and its binding (the design and its reasons:
[ninep-plan.md](../ninep-plan.md#the-handshake-and-keying)).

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
| The client sends `Tauth(afid, uname = its uid, aname)`; the server makes an `Offer`: a fresh sid and scalar, Ya on the code's generator (zero with no code shown), and Yr on the base point from a scalar of its own (the draft's `sample_scalar` of `SHA-512("zlktr 9P2000 resume scalar" \|\| the offer's random bytes)`, its first 32 bytes) | |
| The client reads `afid`: a `Challenge` | kind 5[1] server uid[8] sid[16] Ya[32] Yr[32]: 89 bytes |
| The client writes to `afid`: a `Response` | kind[1] Y[32] tag[64]: 97 bytes. Kind 2 pairs (`pair`): Yb and Tb. Kind 7 resumes (`resume`): Yc on the base point, and HMAC-SHA512 under the kept key over `zlktr 9P2000 resume client` and the transcript T (below) |
| The server judges it (`Shown.judge` for kind 2, and the holder of the code applies what that came to, `Shown.apply`; `Offer.resumeWith` for kind 7) and, when it checks, the client reads `afid` again: a `Confirmation` | kind 4[1] tag[64]: 65 bytes. Ta for a pairing; for a resume the same HMAC with `server`. The client checks it (`Pending.confirm`) before it sends `Tattach` |
| `Tattach` with that `afid` succeeds; without a judged one it is refused `not_paired` | |

| A resume | |
|---|---|
| The transcript T | lv_cat of `zlktr 9P2000 resume`, the server's uid, the client's (8 bytes each, little endian), sid, Yr, Yc. Both uids are in every tag, so a tag made for one pair of devices, or a challenge reflected back to its maker, does not check: the class closed, not one case |
| The exchange | E = yr·Yc = yc·Yr. E dies with the connection, so a kept key learned later opens no connection recorded before: forward secrecy |
| Its order | the server judges the client's tag before it works out E or gives its own |

| The key schedule | for a pairing and a resume alike |
|---|---|
| Its secret | CPace's ISK for a pairing; the kept key and E (`key \|\| E`) for a resume |
| Extract | HKDF-SHA512 under the salt `zlktr 9P2000 keys` |
| Expand | 32 bytes each, under `zlktr 9P2000 to server`, `zlktr 9P2000 to client` and `zlktr 9P2000 binding`, each followed by `SHA-512(challenge record \|\| response record)` |
| `Keys` | `to_server` and `to_client`, the seal's keys for each direction ([the seal](#the-seal)), and `binding`, never sent and never kept past the connection: what something signed over one connection alone is signed over. `Shown.judge`'s `accepted`, `Offer.resumeWith` and `Pending.confirm` give them, the same at both ends |
| The kept key | made by a pairing only, `SHA-512("zlktr 9P2000 session" \|\| ISK)`, and kept by a resume as it is |

| Kinds | |
|---|---|
| 2, 4, 5, 7 | the response by code, the confirmation, the challenge, the response by key |
| 6 | kept for the parked venue response |
| 8 to 11 | proposed: a request by a key, what both ends make their digits from, its answer, which waits for a person, and that it waits ([device-keys.md](device-keys.md#the-exchange)). With them the challenge grows by 32 bytes, a resume by 8, and kind 2, the response by code, [is to go](device-keys.md#the-code-goes). Not built: a server refuses them `malformed` |

`Shown.judge` gives `accepted` with the session key, the confirmation and the keys; `wrong`; or
`spent` when the code as judged was already accepted, past its minute or out of tries. It
changes nothing, so it is asked of a copy. `Shown.apply(against, right, now)` then changes
the code itself, in the hands of whoever holds it: a response that did not check costs a
try, one that did spends the code, and it says whether an acceptance stands. It does not
stand, and nothing is taken, when the code is no longer the one judged (another was shown
since: the digits and the minute are compared) or was spent meanwhile. A point that does
not decode or gives the identity is `wrong`, and costs a try. `pair` refuses before sending anything when
the typed text is not six digits (`NotACode`), when no code is shown (`NoCodeShown`), or
when the server's point is not one (`Refused`); `resume` refuses a resume point that is not one (`Refused`). `pair`, `resume` and `Offer.make` return `BadRandom` when the random bytes mask to a zero scalar, which only a failed random source gives; nothing a caller hands in stops the program.

**The order of the tags is ours, and holds the design up.** The draft's confirmation gives none and works in parallel. Here the server sends its tag only after the client's has checked. A server that sent its tag first would let anyone take one from each `Tauth` and test guesses of the code against it offline, without ever answering, and so without costing a try. The client, the other way, sends its tag before it has seen the server's.

| What a person on the network can do | |
|---|---|
| Attach without being paired | no |
| Record a pairing and guess the code from it offline | no: K needs a scalar that never crosses, so a recording gives nothing to test a guess against |
| Stand in the middle of a pairing | one guess a run, which costs a try of the code shown: three chances in a million a code |
| Pose as the serving device to a client | it cannot complete: its confirmation needs the code, and the client sends `Tattach` only after checking it. But the client's tag goes first, so the impostor gets one guess of the code each time a person types it there: bounded by the person, not by a counter |
| Read or take over a connection after `Tattach` | no: from the attach on every message is sealed ([the link](#the-link)). Before the link sealed, yes: nothing after it is authenticated or encrypted |
| Keep a person from pairing | yes: three junk responses spend a shown code, and the person at the serving device shows another |
| Make the server work | each `Tauth` costs it a scalar multiplication (Yr), and one more while a code is shown. The caller bounds the offers it holds outstanding; pairing's longest call read 9.4 to 10.7 ms on the deck ([ninep-plan.md](../ninep-plan.md#readings)) |
| Learn a kept key later and read what was recorded | no: a pairing's keys come from ISK, a resume's from E, and neither crosses |

### What a server keeps

[`src/ninep/pairs.zig`](../../src/ninep/pairs.zig): `Pairs(keys)`, what a
serving device holds of pairing between its connections: the code shown, the session keys
accepted pairings gave, and what a screen draws. The deck, the
desktop's server and its emulated deck use this one table. It is what a host's `pairing` and `judged`
([the server machine](#the-server-machine)) are answered from. No I/O, no clock, no random
source, no lock: the caller gives each time and random number, and holds the value under
whatever its connections share. How many keys are kept is each program's own: it is memory of
that program's, and a client whose key gave way pairs again.

| Call | Does |
|---|---|
| `pair(random: u64, now)` | a person asked to pair: a new code from `random` (`Shown.issue`), replacing one shown |
| `settle(now)` | what has happened to the code by `now`: out of tries, ended `refused`; past its minute, ended `expired`; a try spent, the view's `tries` follows. Called whenever the view is wanted; `forServer` calls it itself |
| `judged(Judged) bool` | the server machine's judging applied to the code itself: a wrong response costs a try; a right one spends the code, keeps its key for the client and ends the code `paired`, and true says it stands. False with no code shown, another shown since the one judged, or the code spent meanwhile |
| `keep(peer, key)` | a session key kept by a peer's uid: what `judged` does with an accepted pairing's, and what a device does with the key it was given when it paired outward as a client. A peer's key replaces its own. With every place held, the key kept longest ago gives way, a key replaced counting as kept then. The code shown is untouched |
| `keyFor(client) ?Key` | a copy of the key kept for that uid |
| `forServer(uid, client, now, random: [48]u8) server.Pairing` | what the server machine asks for one client: this device's uid, a copy of the code shown, a copy of the client's key. Nothing in it points into the table. It settles the code first, so one that no longer stands at `now` is ended and never given |
| `cancel(now)` | a person at the device ended the code shown: ended `cancelled`. With none shown, nothing |
| `showing() bool` | whether a code is shown |
| `take() ?View` | the view, once for each change since it was last taken |

`View` is a value: `code` (the six digits as values 0 to 9, while shown), `until` (when it
stops standing), `tries` (wrong responses still allowed), `ended` (`paired`, `expired`,
`refused`, `cancelled`) with `ended_at`, and `paired` (the last client's uid). Its `text()`
is the code as six ASCII digits, while shown. A device's
own additions (the deck's name of the paired peer, from discovery) are its own, beside it.

A code is shown only when a person asks for one at the device, on the deck and on the desktop
alike. A `Tauth` never issues one.

## The server machine

[`src/ninep/server.zig`](../../src/ninep/server.zig): one connection of a 9P server, the same machine on the deck and
on the desktop. Whole messages in, replies out, no I/O, no allocation, no clock and no
random of its own. The caller owns the socket, the thread, and the tree the machine
serves through `Host`.

```zig
pub const Capacity = struct {
    fids: u16,       // fids one connection may hold, auth fids included
    pending: u16,    // requests answered later, at once; each holds its tag and its reply buffer
    prefix: u16 = 0, // bytes the caller keeps before each reply for the seal's header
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
| `clunk(host, node) void` | the node released: no fid names it any more | `Tclunk`, `Tremove`, `reset`, and a `Twalk` that moves a fid in place to another node (a host that makes a node a walk is then told of the one left; a walk of no names tells nothing) |
| `forget(host, token) void` | a pending request abandoned: whatever the host writes for it later is not sent | `Tflush` of a pending tag, and `reset` |
| `pairing(host, client: Uid) Pairing` | `Pairing = struct { server: Uid, shown: ?pairing.Shown, session: ?pairing.Key, now: MonoNs, random: [48]u8 }`: this device's uid, a copy of the code, the key held, the time, fresh bytes | `Tauth`, and a write on an auth fid |
| `judged(host, Judged) bool` | `Judged = struct { client: Uid, against: pairing.Shown, now: MonoNs, session: ?*const pairing.Key }`: what a response by the code came to. With no `session` it did not check: the host takes a try from its code. With one it did: the host spends its code and keeps the key for the client, and answers whether that stands | once for each response by the code that was judged `wrong` or `accepted` |

`Peer = struct { client: Uid, proved: enum { code, session }, binding: pairing.Binding }` is the client the connection's pairing or resume proved (`Tauth`'s uname, checked by the response), how (by the code shown, or by a session key), and the connection's binding from the key schedule. It is handed to the host at `attach`, which keeps it with what it attached.

`sealing() ?pairing.Keys` gives the connection's keys once the client has read the confirmation, for the link to seal with from the next message on ([the link](#the-link)); the same the client's opening gives. They outlive the auth fid, and `reset` (and so a `Tversion` before the seal) wipes them.

`Pairing` is a value: nothing in it points into the host, which may answer under a lock
and let it go. `shown` is a copy of the host's `Shown` as it stands. The machine keeps
the copy its offer was made on, judges the response against it (`Shown.judge`, which
changes nothing), and hands what that came to back by `judged`. The host applies it to
its own code (`Judged.applyTo`, `Shown.apply`), under whatever guards the code: that is
where a try is spent and the code accepted, once, so the bound that makes a six-digit code
safe holds over any number of connections judging at once. A response is refused
`not_paired`, however right, when `judged` says the acceptance does not stand: the code
was spent by another connection, cancelled, replaced or past its minute between the offer
and the response. `session` is a copy of the key held for `client`, null when none is. `random` is 48 fresh bytes: an offer's sid and its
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
| Auth | `Tauth`'s afid is a fid of its own kind. uname is the client's uid as text ([units](units.md#identities)); anything else, a sign or a separator among its sixteen places included, is refused `malformed`. A uname that is the server's own uid is refused `not_paired` before a challenge is offered: no key or code of this device's is another's. It is not what stops a reflected resume, whose reflector claims the peer's uid; [the opening](#the-opening)'s check does that. A read of the auth fid gives the `Challenge`, then the `Confirmation` once a `Response` written to it has checked, whole, or `malformed` for a count too short to hold it; a refused response answers the write `not_paired`, a record that is no response, by its length or its kind, answers it `malformed` and costs no try, and a `Tremove` of it is refused `read_only` and clunks it. One pairing at a time a connection: a second `Tauth` while one is held is `busy`. `Tattach` names an afid whose response checked, or is refused `not_paired` |
| The seal | `out` begins `capacity.prefix` bytes before the reply and ends `capacity.suffix` after it; the reply slice excludes both. The link opens a record into a whole message before `answer` and seals the reply in place after it ([the link](#the-link)) |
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

## The client machine

Its choices and their reasons are [ninep-plan.md](../ninep-plan.md).
`src/ninep/client.zig`: one connection of a 9P client after its opening, the same machine
on the deck, driven from the disk thread's ring, and on the desktop. Requests in as values,
messages to send out, whole received messages in, results out. No I/O, no allocation, no
clock and no random of its own. The caller owns the socket, the thread, every buffer and
every deadline.

```zig
pub const Capacity = struct {
    files: u16,      // files held open at once, the root apart
    requests: u16,   // requests outstanding at once, each holding a tag; several are legal. At most 32,767
    prefix: u16 = 0, // bytes the caller keeps before each message for the seal's header
    suffix: u16 = 0, // and after it for the seal's tag
};

pub const File = struct { index: u16, generation: u16 };   // a file held open
pub const Token = struct { slot: u16, generation: u16 };   // a request outstanding

pub const Request = union(enum) {
    open: struct { path: []const u8, access: Access },     // Access = enum { read, write, read_write }
    read: struct { file: File, offset: u64, into: []u8 },       // bytes at an offset, asked on until `into` is full
    read_once: struct { file: File, offset: u64, into: []u8 },  // one reply: what a stream's read gives
    stat: File,
    close: File,
    write: struct { file: File, offset: u64, bytes: []const u8 },  // Twrites one after another
};

pub const Done = union(enum) {
    opened: struct { file: File, bytes: u64, version: u32, path: u64, directory: bool },
    read: u32,
    wrote: u32,
    stat: Stat,
    ok,
    refused: ?Refusal,
};

pub const End = enum { closed, malformed, unknown_tag, late, short_buffer };

pub fn Client(comptime capacity: Capacity) type {
    return struct {
        pub fn init(msize: u32) Self;
        pub fn submit(self: *Self, request: Request) Submit;
        pub fn send(self: *Self, out: []u8) Sending;
        pub fn receive(self: *Self, message: []const u8) Event;
        pub fn forget(self: *Self, token: Token) void;
        pub fn late(self: *Self, token: Token) ?End;
        pub fn closed(self: *Self) void;
    };
}

pub const Submit = union(enum) { token: Token, full: enum { requests, files }, refused: Refusal, ended: End };
pub const Sending = union(enum) { idle, message: Send, ended: End };
pub const Send = struct { head: []u8, body: []const u8 };
pub const Event = union(enum) { none, done: struct { token: Token, done: Done }, ended: End };
```

`File`, `Token`, `End` and every case of `Submit` are values. A `Request` and a `Done` are
views: what they borrow and for how long is in the table below.

| Function | Does | Work a call |
|---|---|---|
| `init(msize)` | a machine for a session an [opening](#the-opening) made: the message size agreed, the root attached. A session that ended is not begun again: a new session is a new machine, with every table empty and every count of reuse at its start, so a `File` or a `Token` is its own machine's alone. One kept from an earlier machine may name something in the new one, which cannot tell: its holder drops them with the machine | |
| `submit(request)` | records a request in a free slot and marks its first message due. Writes and sends nothing. `full` when no slot, or for an open no file, is free: nothing is queued, the caller asks again. `refused` for what is wrong before anything is sent (below) | a scan of each table; for an open, a pass over its path |
| `send(out)` | the message that has waited longest, written into `out` after `capacity.prefix`; `idle` when none is. Messages go in the order they came due, so requests submitted in an order are first sent in it. A message returned is taken as sent: the caller sends all of it, `head` then `body`, before any other byte. `body` is a request's own bytes where they lie, for a vectored send; empty for every message of the reading requests | a scan of the requests; one message encoded |
| `receive(message)` | takes one whole message: its size field equals `message.len`. `done` when it finishes a request; `none` when it advances one (another message is then due), or answers a request given up | one pass over the message; for a read, a copy of at most `msize` bytes into the request's buffer |
| `forget(token)` | gives a request up: its result is never reported and nothing it borrowed is used again, from this call on. What then becomes of its slot is below. A stale token, and one already given up, does nothing | fixed |
| `late(token)` | the caller's deadline for a request has passed. The first time, the request is given up as by `forget` (a read or a stat flushed, an open run on to its clunk) and the session goes on: null. Late again while its slot is still held, which is the caller's second deadline, on the flush itself, the far end has answered neither the request nor its flush: the session ends `late` and the end is returned. Null for a stale token | fixed |
| `closed()` | the caller's socket ended or failed: the session ends `closed` | fixed |

The caller frames: a message's first four bytes are its size, `header.frameSize(first, msize)`,
refused when over the agreed size or under a header's; the caller receives that many bytes
into its one receive buffer and hands them over.

| Topic | Rule |
|---|---|
| An open | one request of several messages: a walk from the root for every sixteen names of the path, a `Topen`, a `Tstat`. Each is sent when the one before has answered, never ahead: a server may answer in any order. `bytes` is the stat's length, `version` and `path` the qid's. Refused part way (a name not there, an open refused), the machine clunks the fid it took and reports the refusal when the clunk has answered, so a fid is never lost and the file's entry is free again when the result is read |
| A path | text, names separated by `/`, under the session's root; no `/` first or last. An empty path opens the root. `submit` refuses `malformed`, before anything is sent, a path a volume would not take ([files.md](files.md)'s `wellFormed`: an empty name, a `.` or a `..`, a zero byte, a name past 765 bytes, a path past 4,096) and one whose bytes are not UTF-8. Every walk of a path it takes fits one message of the least size a session may have |
| A read of a file | `into.len` bytes at `offset`, asked on within the one request (each `Tread` at most `header.maxRead(msize)`) until `into` is full or a reply carries nothing. So fewer bytes than asked means the file's end, for every caller. Right for a file of bytes and for a request's answer, which ends with an empty reply |
| A read taken once | `read_once`: one `Tread` and its one reply, never asked on, for a file whose read is not bytes at an offset: `events` answers what has happened and otherwise waits, so asking on would hold back what it gave (the desktop's finding). Its result is `read`, the reply's count |
| A read of a directory | by `read` or `read_once` alike, one message, never asked on: the bytes of whole stat entries that fit `into`, for `codec.decodeStat`; 0 is the end. `offset` is 0, or the last read's offset and its count, as 9P has it; any other is refused `malformed` at `submit`. One read of a directory is outstanding at a time, a second refused `busy`; after one given up, the next begins again at 0 |
| A stat | a view: its text lies in the `message` handed to `receive`, valid until the caller changes that buffer |
| A close | a `Tclunk`. The `File` is stale from `submit` on; its entry is free again when the clunk has answered, refused or not. Reads and stats outstanding on the file are given up, as by `forget` |
| A refusal | the `Rerror`'s text as a `Refusal`, or null for a word this build does not know (a newer device's, or a server that is not ours). The request is finished; the session goes on |
| Refused at `submit` | a `File` that is stale or not open: `unknown_fid`; a read of a file opened for writing only: `not_open`; a second read of a directory while one is outstanding: `busy`; an empty `into`, a bad path or a directory's offset out of step: `malformed` |
| Lifetimes | a path, and a read's `into`, are borrowed from `submit` until the request's `done`, its `forget`, or the session's end. `into` is written only by `receive`, on the caller's thread, and never by the caller's socket: a request given up frees it with no condition. `out` is the caller's until it has sent the message; `message` is read during `receive` and not kept, a stat's view apart |
| Tokens and files | the machine makes them. `slot` and `index` name entries of its tables, `generation` counts an entry's reuse within the machine. A token's slot is its tag on the wire, so no two requests outstanding share a tag. A file's fid is its entry's index plus one; the root is fid 0 |
| A request given up | not yet sent, it is gone at once and nothing goes out. A read or a stat whose reply is awaited is flushed: a `Tflush` of its tag is sent, and the slot is free when the `Rflush` arrives; a reply that comes before it is dropped, and none comes after, as 9P has it. So a read that waits (`events`) is given up in one round trip. An open given up is not flushed: it runs on, and the machine clunks what it opened. A close given up is still sent. A given-up request counts against `requests` until its slot is free |
| Why a flush | this library's server never answers a request pending on a fid that is then clunked (9P has no reply to give it). Without the flush, a file closed with a read outstanding, which is every unload of a playing lane, would hold a slot for the session's life |
| A flush's tag | the tag it flushes plus `capacity.requests`: a second tag for each slot, so a flush takes no slot of its own |
| The session's end | one value, by `receive`, `send`, `late` or `closed`, and from then by every call. `malformed`: bytes that are no message of 9P2000, a request from the server, a reply of another type than its request's, a read's reply carrying more than was asked, a walk answered with more qids than names. `late`: a request the caller found late, found late again, so neither it nor its flush was answered. `unknown_tag`: a reply to no request outstanding, or to one not yet sent, or an `Rflush` to no flush. `short_buffer`: an `out` too short for the message due, the caller's fault. The machine reports no request one by one: the caller takes every file and every request of the session for gone |
| Full tables | `full`, by name, with nothing changed. A request given up still counts until its reply comes |
| `out` | holds `capacity.prefix`, the message and `capacity.suffix`: `outBytes(msize)` for every message to fit. Nothing a caller hands in stops the program |
| Memory | the machine's tables: a file a few words, a request a few more. The caller's: one buffer to send from and one to receive into, each `msize` and the seal's room, whatever is outstanding |
| The seal | the link does it, not the machine ([the link](#the-link)): it seals a message in place after `send`, copying a `body` into the record beside its head, and opens a record into a whole message before `receive`; `prefix` and `suffix` are its room |
| Where it is called | every call on one thread or task: the machine has no atomics and no lock |
| Not the machine's | connecting, connecting again, keeping alive, how long a deadline is, the screen that asks for a code |
| A write | `bytes` at `offset` on a file opened for writing (`write` or `read_write`), sent as `Twrite`s one after another, each at most `header.maxWrite(msize)`, the next when the last has answered: never several at once, since a far end paces a sender by its answers. A short count is asked on; a count of 0 ends the request with what was taken. The result is `wrote`, the total. A count over what was sent ends the session `malformed`. Refused at `submit`: `not_open` for a file opened for reading only, `malformed` for no bytes. `bytes` is borrowed as a read's `into` is; under the link's seal each message is copied into its record |

`create` and `remove` follow, for sending files to a device as the tree has it ([tree.md](tree.md#sending-files-to-a-library)): created under `incoming/`, written, and committed through `ctl`. 9P2000's only rename is a `Twstat`, which the tree refuses, so the machine offers no rename and no sync. A play is reported by a write to `ctl` ([plays.md](plays.md))

### The opening

`src/ninep/opening.zig`: what makes a session, as a machine of its own with the same
`send` and `receive`, so the handshake can be thought again
without the client changing. Today's: `Tversion`, `Tauth`, the challenge read, the response
written, the confirmation read and checked, `Tattach`, and the auth fid clunked.

```zig
pub const Proof = union(enum) {
    code: []const u8,              // what a person typed: pairs
    session: *const pairing.Key,   // a key kept from an earlier pairing: resumes
};

pub const Opening = struct {
    pub fn init(ours: Uid, theirs: Uid, msize: u32, aname: []const u8, proof: Proof, random: pairing.Random) Opening;
    pub fn send(self: *Opening, out: []u8) Sending;
    pub fn receive(self: *Opening, message: []const u8) Opened;
    pub fn closed(self: *Opening) void;
    pub fn outBytes(aname_bytes: usize) usize;
    pub fn sealing(self: *const Opening) ?pairing.Keys; // once the confirmation has checked: the link seals from the attach on
};

pub const Opened = union(enum) { more, session: Session, failed: Failed };
pub const Session = struct { msize: u32, key: pairing.Key, root: Qid, keys: pairing.Keys };
pub const Failed = union(enum) {
    ended: End,          // as the client's; and a record of pairing's that is not one, or a server's point that is no point
    refused: ?Refusal,   // the server's word: `not_paired`, `busy`, `no_such_library`
    version,             // it does not speak 9P2000, or offers a message size below the least or above what was asked
    no_code_shown, not_a_code, bad_random,   // pairing's own, before a response is sent
    impostor,            // the confirmation does not check: it never saw the code, or holds another key
    another,             // the challenge names another device than `theirs`; no response was sent to it
};
```

| Topic | Rule |
|---|---|
| What it is given | this device's uid, the uid of the device that must answer, the message size to ask, the attach's name (empty for the device's tree, a library's uid as text for its directory), the proof, and 32 random bytes for a pairing's scalar. It reads no clock and no random source. `aname` and a typed code are borrowed until the opening ends |
| What it gives | the agreed size for `Client.init`; the session key, the caller's to keep in memory for a resume and never to store; the root's qid. The client is told the size and nothing of how the session was keyed |
| Order | one message at a time, each sent when the one before has answered: `send` is `idle` while a reply is awaited. The confirmation is checked before `Tattach` is sent, so nothing more goes to what never saw the code. `Tversion` goes under `NOTAG`, the rest under tag 0 |
| Its end | `receive` gives `session` or `failed` once, and the same again to any later call; `send` is then `idle`, or `ended` for a failure that is an `End`. `closed()` is the caller's socket ended, or its deadline passed |
| `out` | `outBytes(aname.len)` holds every message, the longest being the attach; shorter, the opening fails `short_buffer`. Messages before the attach are never sealed, so it keeps no room for the seal |
| Its longest call | the `receive` that takes the challenge: a hash to the group and two scalar multiplications for a pairing, one HMAC for a resume. Once a connection. On the deck 9.4 and 10.7 ms for a pairing in two sessions over Wi-Fi, and 7.7 ms for a pairing and 6.9 ms for a resume in a benchmark with no network, one thread in the default class ([ninep-plan.md](../ninep-plan.md#readings)); not measured on the disk thread at its class |
| A deadline | the caller's, over the whole opening; a late opening is `closed()` |
| Fids | the root is fid 0; the auth fid is clunked before the session is given, so a session holds the root and nothing else |
| A reflected challenge | a challenge whose server uid is this device's own fails `impostor` before a response is sent. A device that holds one session key both as a server and as a client (a deck that resumes to the desktop that paired with it) would otherwise answer its own server's challenge, reflected to it, and its tag would let whoever reflected it attach to that server as the peer. A resume tag is bound to the challenge, and so to the server's uid, which is what makes the check enough |
| Another device | a challenge whose server uid is not `theirs` fails `another`, after the check against this device's own and before a response is sent. That device has had a `Tversion`, a `Tauth` and a read: the code it shows is neither tried nor spent, and it keeps no key, where a check after the session opened would leave it paired with a device that holds no key for it. It happens when a device has another's address and a person types the code that it shows |
| `theirs` | always given: a deck resumes to the desktop it chose by uid, and Desktop pairs with a device by the uid it was heard under. A device's uid: a library's or a drive's is a name to attach, never who answers |
| What the challenge's uid does not prove | it is a claim until the confirmation has checked. A device that lies about it still needs the key, or the code typed: the uid is in both transcripts. So the check stops a device reached by mistake. It does not stop one that claims the uid asked for and shows the code that the person types: nothing ties a code to a uid beforehand |

## The link

[`src/ninep/link.zig`](../../src/ninep/link.zig): a connection as a value,
the bytes of one socket on one side and a machine in the middle. What each program kept
around the machines for itself (bytes gathered into whole messages, a message held until
it is sent, a pending request's buffers kept until it is answered) is here once. No I/O,
no allocation, no clock; no call waits. What cannot be done yet is state in the value,
never a call that has not returned.

```zig
pub fn Client(comptime capacity: client.Capacity, comptime msize: u32) type  // the opening, then the client machine
pub fn Server(comptime Host: type, comptime capacity: server.Capacity, comptime msize: u32) type

// both
pub fn space(self: *Self) []u8;           // where the next bytes received go
pub fn arrived(self: *Self, n: usize) void;
pub fn pending(self: *Self) ?[]const u8;  // the bytes to send next
pub fn sent(self: *Self, n: usize) void;

// Client
pub fn init(self: *Self) void;            // in place, once, in memory just had; a value of its defaults needs none
pub fn begin(self: *Self, ours: Uid, theirs: Uid, aname: []const u8, proof: opening.Proof, random: [32]u8, asked: u32) void;
pub fn submit(self: *Self, request: client.Request) client.Submit;
pub fn forget(self: *Self, token: client.Token) void;
pub fn late(self: *Self, token: client.Token) void;
pub fn closed(self: *Self) void;
pub fn next(self: *Self) Event;           // none, opened, done, ended (said once)

// Server
pub fn init(self: *Self) void;            // in place: the value is two buffers a request held
pub fn step(self: *Self, host: *Host) Step;  // one message: idle, answered (ask again), or drop: close the socket
pub fn complete(self: *Self, host: *Host, token: server.Token, done: Done) void;
pub fn closed(self: *Self, host: *Host) void;
pub fn waiting(self: *const Self) usize;  // requests the host holds
pub fn peek(self: *Self) ?[]const u8;
```

| Rule | |
|---|---|
| The caller's loop | receive into `space`, say `arrived`; take what happened (`next`, or `step`); send what `pending` gives, say `sent`. In any order, as its ring or its tasks complete |
| A link is not moved in use | a read's reply is written where the link holds it, and a host that answers later writes there |
| The server holds `capacity.pending` requests | each with a buffer for its request and one for its reply, so a host answers any of them later (`complete`) and in any order, and a request asked after them is answered before them |
| Replies are sent in the order they are ready | not the order asked |
| A request the machine lets go frees its buffers | flushed, its fid clunked, the version asked again, the connection closed: the host is told (`forget`) and its late `complete` does nothing |
| Every request held | the next message is answered from a small buffer kept for it: a `Tflush`, a `Tclunk` or a `Tversion` is done, which is how a held request is let go; anything else is refused `busy`, as the machine refuses what its table has no room for. A client that keeps no more outstanding than the server's `capacity.pending` never meets it |
| A reply on its way out and no buffers free | what arrives waits in the socket (`space` is empty): nothing is dropped, queued or grown |
| A message taken is a view | until `space` is next asked for; what is left moves to the buffer's start once a receive, not once a message |
| One message a `step` | the server hands the machine one message a call and says `answered`, so a host sets its time and random bytes fresh for each; the caller asks again until `idle` |
| `peek` | the server's next whole message, not yet handed over: a view, for a caller that says what a connection does. Under the seal it is the opened message, never the record; `*Self`, since a record is opened in place the first time it is looked at |
| Sealed | once a connection's pairing or resume has checked, every message both ways crosses in a record ([the seal](#the-seal)): from the attach on. A caller never sees a record: it hands over and is given messages, and its own `prefix` and `suffix` stay as they were, since the link adds the record's 4 and 16 bytes to the capacities it gives its machines. Its buffers and frame limit are `msize + 20`. No unsealed mode exists |
| When each side seals | the client from the first message after the opening has checked the confirmation (`Opening.sealing`), while its phase is still the opening's, since the attach and the auth fid's clunk are the opening's messages. The server from the message after it answered the confirmation's read (`server.sealing`), between two steps; that reply itself crosses in the clear, since the client checks it before it seals |
| The counts | each direction's record count is its nonce. The client seals a message as it makes it, which is only once the last is wholly sent; the server seals a reply as it is queued, and replies go in the order they are queued. So each count follows what crosses |
| What ends a sealed connection | a record that does not open (changed, cut, replayed, reordered, under another key), bytes in the clear after the change, or a sealed `Tversion`: the client's session ends `malformed`; the server's step says `drop` |
| A `Tversion` once sealed | ends the connection: the keys belong to the pairing a version would reset. A client wanting a new session opens a new connection. A departure from 9P2000, which lets a version reset a connection at any time |
| The keys | wiped where they lie when the session or connection ends, and on `begin` |
| `server.holds(token)` | whether the machine still holds a request for the host: how the link knows a pending request's buffers are free |
| Not the link's | the socket, connecting, deadlines and their clock, how a host does its work |

Checked by host tests that join the two links by a socket carrying 7, 1,500 or 65,536
bytes at a time: a session opened by the code shown and a file read whole; two requests
held by the host while one asked later is answered first, the held answered in the order
the host finishes; every request held and a flush still through; a far end of less
capacity than the client refusing `busy` and going on; a request given up freeing the far
end's buffers, its late answer nothing; the socket's end forgetting the rest; bytes that
are no message ending either side; a late request flushed, and late again ending the
session.

### Reaching a peer

[`src/ninep/reach.zig`](../../src/ninep/reach.zig): one outgoing connection's life as a
value, from the connect to the socket's close. No I/O, no clock, no log: the caller gives
each time, does what it is told and says what came of it.

Both programs run it: the deck in its disk thread (`xz:threads/Disk.zig`: `reach`,
`connected`, `told`), Desktop in each call it makes of a device
(`dt:src/app/net/Outward.zig`).

```zig
pub const Times = struct {
    open_ns: u64,   // the connect and the opening, together
    again_ns: u64,  // from the socket's close to the next try
};
pub const Why = enum { no_answer, late, stopped, ended };
pub const State = enum { idle, connecting, cancelling, opening, present, ending, leaving };
pub const GiveUp = enum { nothing, cancel_connect, end_session };

pub const Reach = struct {
    pub fn ready(self: *const Reach, now: MonoNs) bool;
    pub fn begin(self: *Reach, now: MonoNs, times: Times) void;
    pub fn connected(self: *Reach, ok: bool) enum { open, close };
    pub fn opened(self: *Reach) enum { present, nothing };
    pub fn ended(self: *Reach) void;            // the session is over, whoever ended it
    pub fn due(self: *Reach, now: MonoNs) GiveUp;
    pub fn stop(self: *Reach) GiveUp;
    pub fn closed(self: *Reach, now: MonoNs) Why;
    pub fn wake(self: *const Reach, now: MonoNs) ?MonoNs;
};
```

| State | Event | Next, and what the caller does |
|---|---|---|
| `idle` | `begin`, when `ready` | `connecting`: connects its socket |
| `connecting` | `connected(true)` | `opening`: begins the session's opening |
| `connecting` | `connected(false)` | `leaving`, `no_answer` |
| `connecting` | the time is out, or `stop` | `cancelling`, `late` or `stopped`: cancels the connect |
| `cancelling` | `connected`, whatever its result | `leaving`. A connect that succeeds as it is cancelled is a failed one |
| `opening` | `opened` | `present` |
| `opening` | the time is out, or `stop` | `ending`, `late` or `stopped`: ends the session |
| `present` | `stop` | `ending`, `stopped`: ends the session |
| `opening`, `present` | `ended` | `leaving`, `ended` |
| `ending` | `opened` | `ending`: nothing, the session was told to end |
| `ending` | `ended` | `leaving`, the reason kept |
| `leaving` | `closed`, once nothing of the socket is in flight and the caller has closed it | `idle`, `ready` after `again_ns`. Gives the reason |

| Rule | |
|---|---|
| The time covers both | the connect and the opening share `open_ns`. A session that is `present` has none here |
| Given up once | `due` and `stop` ask the caller to cancel or end one time; asked again they say `nothing` |
| One reason | the first cause stands: a connect given up is `late`, not also `no_answer`, so a log says one line. Which rule ended it is all it says: what the link said of its end (no code shown, a code not confirmed, another device) is the caller's to keep |
| The session's end and the socket's are two | a session told to end is `ending` until the caller hears that it has. Only `leaving` may be closed; `closed` in any other state is a defect, asserted |
| No socket could be made | `begin`, `connected(false)` and `closed`, with no socket at all: the next try waits as after any other |
| `stop` | nothing is `ready` after it. A caller that is done with a session ends it so too, and one whose own task is cancelled says `stop` before what the cancelled call gave, so the reason is `stopped` |
| `wake` | the deadline while it is reached; the end of the wait while it is not over; else null, so a caller with nobody to reach is not woken again and again. While `idle`, null means `ready` at that same `now`, or stopped: a caller about to sleep asks both with one `now`, after any `closed`, or a wait that ended between the two is lost and its next try with it. A state that waits on the caller's own work (`cancelling`, `ending`, `leaving`) has no time: the caller sees to it that it looks again |
| Which peer, and the times | the caller's. [The opening](#the-opening) checks who answers |

The deck gives `net.open_within_ms` and `net.reconnect_ms`, 5 s each. It looks again each
turn in every state but `idle` and `present`, so a socket with nothing in flight is closed
though no completion comes. A stop ends a session that is `present` at once, before the
settings are written: the disk thread stops last, with nothing playing from the peer.

Desktop gives 5 s for the two, a choice: over Wi-Fi the unit's two runs took 13.8 and
6.9 ms to connect and 54.5 and 64.9 ms to open ([readings](../ninep-plan.md#readings)), and
a person has typed the code before the connect. It makes each connection
once, so its wait is 0.

A request's own limit stays outside, in each program. The deck has one an op. Desktop's
is on silence, 10 s, a choice: what a deck gives an answer.

| Desktop's silence | |
|---|---|
| Counted | from the last byte moved either way while something is due: a send the far end does not take counts, and a slow answer that keeps arriving does not. Never on a whole file, which may rightly take long |
| Given per request, and may be none | a read of `events` waits by design, and a `commit` [has no deadline](tree.md). Neither is asked yet |
| When it is out | with one connection a request, the connection is closed and a person is told. Proposed, for a connection that is held: `late(token)`, which flushes, and the second time ends the session, as [the client machine](#the-client-machine) has it |

Open: trying the next desktop when the first does not answer or refuses the key, and
noticing a peer that went away while nothing is asked of it. Both change what the deck does
and are decided apart from the move.

### A session as a volume

[`src/files/peer.zig`](../../src/files/peer.zig): another device's session answers the ops a
drive does ([`files.op`](files.md)), so what reads a file does not know which it is on. No
I/O, no clock, no log.

The deck reads a desktop by it, in its file layer beside its drives (`xz:files/Files.zig`).
Desktop's own client is another shape: `dt:src/app/net/Remote.zig` moves a stream's bytes and
waits, and asks the link's own requests, one at a time. It stays as it is: what it reports is
the refusal's own word, which the ops' faults do not carry, and the word is not added to them
for it.

```zig
/// `Id` names an op of the caller's.
pub fn Peer(comptime Id: type, comptime shape: Shape) type {
    pub const Event = union(enum) {
        none, opened, done: struct { id: Id, result: Result }, ended: link.Ended,
    };
    link: Link,                       // its `pending`, `sent`, `space`, `arrived`, `closed`
    pub fn begin(self: *Self, ours: Uid, theirs: Uid, proof: opening.Proof, random: [32]u8, asked: u32) void;
    pub fn submit(self: *Self, id: Id, asked: op.Op, held: ?Held) Submit;
    pub fn late(self: *Self, id: Id, now: MonoNs) void;
    pub fn overdue(self: *Self, now: MonoNs) void;
    pub fn wake(self: *const Self) ?MonoNs;
    pub fn next(self: *Self) Event;
}
/// A file as its session names it, a value in the caller's table of files.
pub const Held = struct { file: client.File, directory: bool, next: u64 = 0 };
pub const Submit = union(enum) { flying, full, refused: op.Fault };
pub const Result = union(enum) {
    opened: struct { held: Held, bytes: u64, version: u32 },
    read: u32, listed: struct { bytes: u32, next: u64 }, wrote, ok, failed: op.Fault,
};
```

| Rule | |
|---|---|
| Before the session is open | `submit` says `full` to what it would otherwise ask: nothing is kept, ask again. What it would refuse it refuses, open or not, but for a path that is not text, which the session finds once open |
| After it has ended | `submit` says `refused`, `gone`, from the end on, whether or not `ended` has been taken: a caller told `full` would ask for ever |
| What a peer is never asked | a file made, emptied, synced or removed, or a device opened: `read_only`, with nothing sent |
| A path, a length, a kind | a path that is not `wellFormed`, no bytes, or a list's buffer under `list_least` is `refused`. A read or a write of a directory, or a list of a file, is `not_a_file` |
| An open of the other kind than asked | `not_a_file`, and the far end is told to let the file go |
| A list | the directory's entries, whole, from the `Held`'s `next`. The result has the `next` the caller stores |
| A list after one given up | at the directory's start it may be asked again once the flush is answered, and is `refused` before. Past it, `refused` until the directory is opened again: the session reads a directory on from where it was or from its start, and from its start it would give the first entries twice |
| A close with an op of that file in flight | `full`: the client would give the op up with no result |
| A write | `wrote` for every byte. A count short of it is `failing` |
| A refusal | one mapping, `faultOf`: `no_such_file` is `not_found`, `not_a_directory` is `not_a_file`, `read_only` itself, `busy` is `failing`, any other `refused` |
| `late(id)` | that op fails `late` at the next `next`, before a byte has moved, and from the call on nothing it borrowed is read or written. Its request is flushed after, and the flush has `flush_within_ns`. For an id not in flight, or late already, nothing |
| A flush past its time | ends the session, at `overdue`. Each has its request's own slot, so none is dropped however many are given up: a later one in the slot means that the one before was answered. An op given up after the session's end has none: it is `late`, and nothing is awaited |
| `wake` | the soonest flush's time, or null; null after the end. A caller with nothing else to wait for wakes by it |
| The session's end | every op in flight fails `gone`, each given by `next` before `ended`; one already given up stays `late`, once. The flushes go in the same step: the next session's tokens begin again, and one left behind would end it |
| `ended` and the socket | `ended` is given once, last. Nothing in flight on the socket is not enough to close it: the caller has taken `ended` first |

| The caller's | |
|---|---|
| Results | after each `late`, `overdue`, and the link's `closed`, `sent` and `arrived`, it takes `next` until `none`, before it submits anything else. What waits is never more than `requests` results and an end |
| A `Held` | is let go before the next session begins: that one's names begin again, and an old one could name a new file |
| A close | frees the file's entry whatever its answer, `refused` with `gone` too; only `full` keeps it, to be asked again |

| Stays the deck's | |
|---|---|
| The ring | the sends and receives, the socket's shutdown, `quiet` |
| The tables | which op flies on which volume and its deadline, a drive's and a peer's alike, and the files' table, whose entries hold a `Held` |

The deck's system tests run it on a ring (`xz:tests/system/deck/peer_test.zig`). Desktop's run
it against Desktop's real server (`dt:src/app/net/test.zig`). It has not been run on a unit.

## The seal

[`src/ninep/seal.zig`](../../src/ninep/seal.zig): one whole 9P message as a sealed record,
as every message crosses once a connection's pairing or resume has checked.
Its keys come from the handshake
([ninep-plan.md](../ninep-plan.md#the-handshake-and-keying)); the link seals and opens
with it ([ninep-plan.md](../ninep-plan.md#the-seal)).

| Part | Bytes |
|---|---|
| length | 4, little endian: what follows, the message and the tag. A message is at most the agreed `msize`, so a record is at most `msize + 20` |
| message | one whole 9P message, sealed by ChaCha20-Poly1305 (RFC 8439) under the direction's key. The nonce is four zero bytes and the direction's count of records as eight bytes, little endian. The associated data is the length's four bytes |
| tag | 16 |

```zig
pub const Direction = struct {
    key: Key,        // 32 bytes, one direction's
    count: u64 = 0,  // records sealed or opened: the next nonce
    pub fn init(key: Key) Direction;
    pub fn seal(self: *Direction, record: []u8, message_len: usize) error{ Exhausted, NoSpace }![]u8;
    pub fn open(self: *Direction, record: []u8) error{ Forged, Exhausted }![]u8;
    pub fn wipe(self: *Direction) void;
};
pub fn frameSize(first: *const [4]u8, msize: u32) error{Malformed}!u32;
```

| Topic | Rule |
|---|---|
| In place | `seal` takes the message where it lies at `record[prefix..]`, writes the length before it and the tag after it, and returns the record; `open` returns the message as a view into the record. `prefix` is 4 and `suffix` 16: the room a machine keeps before and after each message |
| A direction | one key and one count each way: client to server, server to client. Each end holds one `Direction` to seal and one to open. A `Direction` is placed, never copied: two copies would seal two records under one nonce |
| `Forged` | the record does not open at the next count: changed anywhere, cut, replayed, taken out of order, or sealed under another key. The count does not move and what the record held is lost; the connection ends |
| `Exhausted` | the count is spent (2^64 - 1 records): the connection ends rather than use a nonce twice |
| `NoSpace` | `record` is shorter than the message and the 20 bytes: the caller's sizing, answered with nothing changed, never a stop. The link's buffers are `msize + 20`, so it never meets it |
| `frameSize` | a record's whole length from its first four bytes: `Malformed` when it could not hold a 9P header and a tag, or would carry a message over `msize`, before anything more is read |
| `wipe` | the key zeroed where it lies, when the connection ends |
| Work a call | one pass over one message, at most `msize` bytes |

## A directory's entries

[`src/listing.zig`](../../src/listing.zig): a directory's entries as values, the same
whatever holds the directory. A listing's bytes are 9P's own, stat entries one after
another as a directory's read carries them, so another device's directory is a listing as
it stands and a drive's entries are written into the same form. What lists a directory
reads entries, never a stat.

```zig
pub const Entry = struct { name: []const u8, directory: bool, bytes: u64, version: u32 };
pub fn entryBytes(name_bytes: usize) usize;                  // what a buffer holds for one more
pub fn next(listing: []const u8, at: *usize) Error!?Entry;   // null at the end
pub fn put(into: []u8, entry: Entry) Error!?usize;           // null when it does not fit
pub fn stat(entry: Entry, path: u64) Stat;                   // as sent, with its qid's path
pub fn hidden(name: []const u8) bool;                        // a name that begins with a dot
```

A hidden name is one that begins with a dot. It is the rule for what shows a directory to a
person, which leaves such a name out, and for a `ctl` line's path, which may not hold one;
the file layer still opens it, as it must for a drive's own folder. `hidden` is the rule's
one statement in code. In Core the `ctl` path uses it; leaving such names out of a window is
its caller's ([files.md](files.md)).

| Rule | |
|---|---|
| An entry is whole or absent | a server gives whole entries that fit (`codec.wholeStats`), and nothing at the end alone. With no room for the next entry, or from an offset that is neither an entry's start nor the end, the read is `malformed`; a folder read from a disk may hold a client to where its last read ended ([tree.md](tree.md#the-fixed-places-defined-once)). `put` writes one or none |
| No order | a directory has none of its own: whoever wants one looks at every entry |
| A name 9P's text cannot carry | is no entry: `put` says `Malformed`, and a lister passes it over |
| `version` | the file's version: its time in seconds (`files.op.versionOf`), a qid's version |

## Parked: a venue's key answering the challenge

Parked with venue features: the handshake and keying are to be thought
again. Kept so the rethink starts from it; nothing of it is built.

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
| A reply to a `Tread` | read whole, as every message is: four bytes for its length, then the rest, into the reader's one buffer. An `Rread`'s data are then copied once, into the buffer that asked for them |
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
the same bytes; each malformed case above; `NoSpace` for a short buffer and for `msize`;
an `Rread`'s header alone against the whole message's first bytes; a message's length held to a header's and to `msize`;
a page and its header within the least `msize`; `negotiate`'s floor; 4,096 seeded rounds of bytes mutated from valid messages (bytes flipped, cut short, lengthened, the size set to match), each decoded from a slice of exactly its length, to a message that encodes back to the same bytes or to `Malformed`. The deck's 32-bit
build runs the same tests ([design.md](../design.md#builds)). The server machine, with a tree of four nodes in memory and a client made of the codec and pairing: a pairing by the code shown and an attach, a walk, an open, reads and a clunk; an attach unpaired, a uname that is no uid and a uname in the server's own name refused; a wrong code costing a try; a resume by the session key; a walk in full, stopped part way, refused at its first name, a clone, and `..` held at the root; a read answered later and completed in the kept buffer, and one flushed never sent; a tag reused while in flight dropping the connection; a completion of the wrong kind answered `malformed`; both tables full; `Tversion` forgetting and clunking; a read on a fid not opened, a stat, a refused remove that still clunks; a reply from the client dropping the connection. The client machine, against the server's machine over a tree in memory, its opening made by hand from the codec and pairing: a file opened as one request, read to its end, stated and closed, its entry taken again under a new generation; a read asked on across four messages to the file's end, one that fills its buffer exactly, and one taken once; a directory read two entries a message to its end, each entry decoded, an offset out of step and a second read refused, and the beginning asked again after one given up; a path of nineteen names in two walks; an open refused at its first walk, within it, in its second walk and at its open, the fid clunked first wherever the server held one, and no entry lost; nine paths that are no path, a name past 765 bytes and a path past 4,096 refused, each taken at its limit refused before anything is sent, with a stale file, an empty buffer and a read of a file open for writing; four requests outstanding answered out of order, and a fifth refused `full`; a request given up before it is sent, flushed, answered before its flush is sent, and answered across it with the slot held until the flush's answer, no buffer written in any; an open given up clunked by the machine; a file closed with a read of `events` waiting, the read flushed and every slot and entry free after; a late read flushed with the session kept, its slot free at the `Rflush` and a new read answered after it; a read late again with its flush unanswered ending the session, every call saying so; an open found late running on to its clunk with the session kept; a new machine with nothing open refusing a file of the last; each of the session's ends; a refusal in an unknown word; the seal's room. The opening, against the server's machine: a code typed pairing in seven messages, with the key the server kept and the root's qid, and a client then opening and reading a file through the session; a kept key resuming with no code shown, and a key the server does not hold refused; a wrong code refused at the cost of a try; what is no code, a random source of zeros and no code shown each failing after three messages with no response sent; a version refused, a message size offered above what was asked or below the least, a name the server does not attach; a forged confirmation taken for an impostor's with no attach sent; a challenge in this device's own name, as a reflector would hand it on, refused with no response sent, whoever was asked for; another device than the one asked for refused with no response sent, by the very code it shows, neither tried nor spent, and by a key it holds; each of its ends; every message within `outBytes`. The places every tree is made of: each one's qid and stat, every step from one to another and what each refuses, a directory's read an entry at a time, and a library's path taken apart. A directory's read: whole entries and the end; no room, an offset that is no entry's start and a listing cut inside an entry refused; the entries plan9port's ramfs gave for `ls -l /`, each decoded and encoded back to its bytes. Pairing: the draft's B.3 vectors for ristretto255 and SHA-512 (lv_cat and prepend_len; the generator string, its hash and the generator; Ya, Yb, K and ISK in initiator-responder mode; the scalar multiplication of B.3.10; the points of B.3.11, Y_i1 and Y_i2, refused as the identity); a code accepted once with both confirmations checking and the same session key at both ends; a resume confirmed both ways, and refused under another key; a wrong code costing a try and the third spending it, and the minute spending it; a forged confirmation refused by the client; another client's response, a moved point and the identity refused; no code shown, a bad code and a bad server point refused before anything is sent; random bytes that mask to zero an error at both ends; the three records to bytes and back.

`Reach`, beside the code: each row of its table; the deadline just before and at it, for the
connect and for the opening; a connect that succeeds, and a session that opens, after it was
given up; each asked once; the first reason kept; a stop in every state, and nothing ready
after it; the wait; the time to wake at in every state, none with nobody to reach, and
`ready` or a time at every one; and a second connection of one value.

`Pairs`, beside the code: a code shown as its digits for its minute and gone at its end; a
try spent, and the last ending it; a judging accepted, its key kept by uid, and replaced by
the same client; two connections' judgings of one code each applied, the first acceptance
alone standing; a judging that does not stand against a code cancelled, replaced or past
its minute; a full table giving up the key kept longest ago; a code cancelled; what the
server machine is given, a copy; and a code out of time or tries ended and not given. The code itself (`pairing.zig`): judgings by several
connections applied one at a time with no try lost and one acceptance; a judging not
applied to another code or past the minute. The server machine, two connections of one
host: two wrong responses cost two tries, of two right ones the first is accepted and the
second refused and unable to attach; a right response refused when the code was spent,
cancelled, replaced or timed out between its offer and its response.

## Gaps

| Gap |
|---|
| A scalar multiplication on the deck's Cortex-A9 is 3.1 ms a `Tauth` ([ninep-plan.md](../ninep-plan.md#readings)). What a flood of `Tauth`s costs a serving deck within its bound on offers outstanding: **to measure** |
| The reference vectors hold no `Rauth`, `Tflush`, `Rflush`, `Twstat` or `Rwstat`: plan9port's `9p` client sends none of them. Those five are checked only against the manual |
| The client machine and the opening have met real sockets: unsealed from the unit to a desktop over Wi-Fi (2026-11-24), and sealed only over loopback (desktop to desktop) and in the emulator (the deck's threads). No sealed session over a real network is measured ([ninep-plan.md](../ninep-plan.md#readings)) |
| The opening's longest call on the deck's disk thread at its class: **to measure**. Off it, 7.7 to 10.7 ms |
| Under the seal a write's body is copied into the record beside its head, one copy of up to `msize` bytes a write ([the link](#the-link)); its cost on the deck is not measured apart from the seal's |
| A late read is flushed, and its slot is free only at the `Rflush`: a far end that answers neither holds it until the caller finds the request late again. How long a deadline is, and so how soon a stall is flushed and the read asked again, is each caller's, from its readings |
| An open is never flushed: a server that holds an open's step for ever holds its slot until the caller's deadline ends the session |
| The client is tested against this library's server only; no server that is not ours is run against it |
| The seal's cost on the deck's A9: about 1.1 ms a page, 22.5 MB/s (ninep-plan.md, Readings): a fifth of a core at sixteen lanes, on the disk thread. Zig's ChaCha20-Poly1305 does not use NEON there |
| The keys `Pairs` keeps are in memory only: a restart of either end means pairing again. Proposed: it stays so, and every connection [is asked for](device-keys.md#how-long-an-enable-lasts) |
| A sealed session between a deck and a desktop has not crossed a real network: sealed sessions have run desktop to desktop over loopback, and the deck's threads against core's link on the emulator ([ninep-plan.md](../ninep-plan.md#readings)); a deck against the desktop's `serve` on the new core has not run |
