# 9P implementation checks

The [wire contract](spec/ninep.md) defines pairing, sealing and state machines. The [discovery profile](spec/discovery.md) covers discovery outside the connection.

## The constraints, and how each is kept

[design.md](design.md)'s rules bind all of it. What they mean for a client:

| Constraint | Kept by |
|---|---|
| No blocking | the machine owns no socket and makes no call that waits: bytes received are handed in, bytes to send are handed out. Nothing in it can wait, so nothing in it can hold a thread |
| Asynchronous | a request is a value handed over; its result is another, taken later and matched by a token. Several may be outstanding. No callback, no function pointer |
| Constant time | each call does a stated, fixed amount: at most one pass over one message (at most `msize` bytes) and one scan of a table whose length is fixed at compile time. A request of several messages (an open is a walk, an open and a stat) advances one message a call, never in a loop |
| Constant memory | the tables of files and of requests are inside the machine, sized at compile time. Every buffer is the caller's. What does not fit is refused by name (`full`), never queued, grown or cut short |
| State | one value holds all of it, with no global and no hidden copy. A slot's and a file's states are closed unions switched without `else`. A token and a file carry a generation, so what belongs to an earlier request, or an earlier session, is known for stale and does nothing |
| Side effects | a call changes the machine and the buffers it is handed, and says which. No clock is read: the caller says a request is late. No random source: an opening is given its random bytes. Nothing is logged |
| The deck's processor | no atomics at all (one thread drives a connection), no `usize` in what is sent, no float, nothing large on the stack |

## The design, in brief

The interface and its rules are [spec/ninep.md](spec/ninep.md#the-client-machine); these
are the choices behind it and why.

| Choice | Why |
|---|---|
| The caller pulls the next message to send (`send(out)`), where the server pushes a reply a request | a request of several messages has a next message due whenever a reply lands, and the caller's one `SEND` may be busy then. Pulled, the machine needs no buffer of its own and the caller one to send from and one to receive into, whatever the number outstanding |
| Whole messages in, as the server takes them; a read's payload is copied by the machine into the buffer that asked for it | asked by the file-interface session, 2026-11-22, in place of a payload received straight into that buffer. The caller's socket then writes only into the connection's own receive buffer, never into memory a request lent, so a request given up frees its buffer with no condition: the rule the arena's seam rests on, one level down. It costs a copy of at most `msize` a read, at a link of 12 MiB a second a percent or two of a core (M3), and it removes a state, the short `Rerror` as a case, and a caution from every caller. A payload placed without a copy can be added beside it if a consumer needs one; the seal's opening will write from the receive buffer into the request's and so take the copy's place |
| A read lands in the caller's own buffer, never in an arena page | the file interface's rule (its X6): a page's safety on unload must not depend on a network read still in flight. It reverses the deck's plan |
| A file's read is asked on; a directory's is one message | within one request the machine asks again until the buffer is full or the file ends, so a short read means the end for every consumer. A directory's read is whole entries that fit, never asked on, and the machine holds 9P's rule for its offset (0, or the last offset and its count) |
| A path is text, split by the machine | names separated by `/` under the session's root; `..`, `.` and an empty name are refused before anything is sent, the same for the deck and the desktop |
| A request of several messages is stepped, never sent ahead | a server may answer in any order; a `Topen` of a fid still being walked is refused. If a later step is refused the machine clunks the fid before it reports, so no fid is lost |
| A read or a stat given up (`forget`) is flushed | found when the machine was written: this library's server never answers a request pending on a fid that is then clunked, so without a `Tflush` every unload of a lane with a read in flight would hold a slot for the session's life, and so would a read of `events` given up (the desktop's finding). The flush has a tag of its own for each slot, so it takes none; the buffer the request borrowed is the caller's again at once. An open given up is not flushed: it runs on and is clunked |
| Messages are sent in the order they came due | the deck's reader names what it wants most urgent first; with several reads in flight the machine must not reorder them |
| A late request is flushed and the session kept | the first build ended the session, the deck's rule; C8 changed it with no signature changed, since `late` already answered whether the session survives. Only a request found late again, its flush unanswered too, ends the session: the far end has stopped answering. So a caller may give a peer a deadline shorter than a drive's and ask a stalled read again, rather than lose every file on the peer |
| The session's end is one value | the caller turns it into "the volume is gone" for every file, as a pulled stick ("network disks should behave like local"). The machine reports no request one by one |
| The opening is a machine of its own | version, `Tauth` with CPace, attach. It gives the agreed `msize`, the server's uid and the session key; the client after it knows nothing of how the session was keyed, so the handshake is replaced without touching it |
| Not the machine's | connecting, reconnecting, backing off, keeping alive, the screen that asks for a code, deadlines' lengths: each program's own |

## What is measured

"Can we stream" is a number. What a deck plays needs 0.53 MB a second for two lanes of
24-bit stereo at 44,100 Hz and 4.2 MB for sixteen (`files-plan.md`, "The numbers"). A page
of source is 24,576 bytes and is one read. So with one read in flight a connection, sixteen
lanes need 171 pages a second, a round trip under 5.8 ms; two lanes need 21, under 49 ms.
The unit's port carries about 11.9 MiB a second.

| | Measure | Where | Passes when |
|---|---|---|---|
| M1 | A page's round trip: its spread over a minute, quiet and with both decks playing | the unit, from a host on its network | its worst is well inside the read's deadline, and its usual under 5.8 ms or M2 makes up for it |
| M2 | Bytes a second at one, two and four reads in flight | the emulator, then the unit | sixteen lanes' 4.2 MB a second with room; it fixes `Capacity.requests` |
| M3 | What a call costs on the Cortex-A9: `receive` of a page, and the opening's two scalar multiplications | the unit, on the disk thread at its class | a page's, its copy included, is a small part of a turn; the opening's is a reading and not a guess (the file-interface session expects it to fit the disk thread's turn: once a connection, beside a FLAC page's 4 ms) |
| M4 | A cable pulled, and a far end that stops answering: how long until every lane is `gone`, and how long a new session takes | the emulator's wire, then the unit | within the read's deadline; it says whether C8 is worth building |
| M5 | ChaCha20-Poly1305 over a page | the unit | plan step 15's own measure, before C9 |

The measuring is `zlktr-xz`'s program (its T3) with a peer as its volume; the far end is
its runner on the emulator (the server's machine over nodes a test names, reached over the
emulator's user network) and the desktop's `serve` on the unit; the program takes its
server on its command line, so one program gives the numbers in both places.

First capacities, the file interface's: 8 files and 4 requests a connection; a
read's deadline of 500 ms, the deck's plan's and unmeasured, held by the caller. The desktop's
to a deck: 16 files and 8 requests; a larger capacity costs only the tables.

### Readings

Each with who took it, where and on what. Three are from the unit: two unsealed sessions to a desktop over Wi-Fi, and a benchmark of the seal and the handshake.

| Date | Where | What | Reading |
|---|---|---|---|
| 2026-11-24 | `zlktr-xz`'s file layer: its probe `peer-read` (branch `peer-volume`, 215b5dc), the deck's session glue (`files/peer.zig`) over core main 0848cc0, a blocking TCP socket from a Linux container on a Mac, through Docker's network, to the desktop's `zlktr serve --code` (9cd5ba2) on that Mac | the first session over a real socket: paired by the code, `lib/` and a library's `audio/` listed, a 10.6 MB WAV opened and read whole | connect 1.6 ms; the opening 9.7 ms, 131,072 agreed (128 KiB asked); an open 4.2 ms. 64 KiB reads one at a time: 291 MB/s, 224 µs a read on average, 425 µs at most; four in flight: 319 MB/s. 512-byte reads, 200 of them: 95 µs least, 114 µs on average, 168 µs at most. No fault of the client's: no short buffer, no framing or tag error |
| 2026-11-24 | the unit, by `zlktr-xz`'s file layer with `xs` (its probe `peer-read`, `peer-volume` f9debaf; its reads block until answered and apply no deadline), to the desktop's `zlktr serve --code` on the owner's Mac. **Path: Wi-Fi** (the Mac's only addressed interface is its Wi-Fi); host load 1.4 to 2.6. Run 1, 64 KiB asked, 60 s | a 3.2 MB WAV | connect 13.8 ms; the opening 54.5 ms, its longest receive (M3) 9.4 ms; an open 35.7 ms. M2, pages of 24,576 bytes at 1 / 2 / 4 in flight: 1,209 / 2,073 / 2,514 kB/s. M1, one page at a time, 3,094 reads: 8.7 ms least, 19.4 ms mean, 44.2 ms at the 99th, 394 ms most; none under 5.8 ms, 3,074 under 49 ms (20 over) |
| 2026-11-24 | the same, run 2, 128 KiB asked, 30 s | the same file | connect 6.9 ms; the opening 64.9 ms, M3 10.7 ms; an open 36.8 ms. M2: 1,329 / 1,940 / 2,111 kB/s. M1, 1,435 reads: 9.0 ms least, 20.9 ms mean, 55.6 ms at the 99th, **907 ms most**; 1,414 under 49 ms (21 over) |
| 2026-11-29 | the unit, with `xs`: a benchmark of this library's own `seal` and `pairing` at core 689cb47 (a binary not kept; ReleaseSafe, the deck's target and processor), one thread in the default class, beside the running deck program (load 3.6), two runs | M5 and M3: the seal and the handshake's calls, no network | seal or open a page of 24,576 bytes: 1.07 to 1.10 ms at the median (about 22.5 MB/s), 1.66 ms at most; a 64 KiB message 2.95 ms (22.2 MB/s); an 11-byte message 4.7 µs. A server's offer with no code shown (Yr) 3.1 ms; with a code shown (Ya and Yr) 7.0 ms; judging a pairing 3.9 ms; judging a resume 3.8 ms. The client's resume 6.9 ms; its pairing (the challenge's receive) 7.7 ms. The two runs agree within 3 % |
| 2026-11-29 | the desktop ("zlktr-desktop"), by hand: its main (759c3a7) built against core 573916c (H3) from a plain export; `zlktr serve --code` and `probe`, `ls`, `cat` on one machine. **Path: loopback**, through a recording TCP relay of its own | the first sealed sessions over a real socket | each paired and attached; a 3 MB random file came back byte for byte; a wrong code refused `not_paired`. In the 3,004,570 bytes the relay recorded, none of 30 samples of 32 bytes taken from the file appears, nor the file's or the directory's name: only `9P2000`, from the `Tversion`, which crosses before the seal. Its tests: 8/8 steps, 20/20 |
| 2026-11-29 | the deck's network line ("9p and network code audit"): zlktr-xz main (db1e3f6) with its branch `net-test-links` (d731df3, tests only: the deck's test far ends and test desktop on core's links) and core.lock at 573916c. **Path: the emulator** (its 32-bit machine, the area `drive`) and a Linux container | the deck's `Files` and `Net` thread against a far end on core's link | `zig build test` passes, and the emulator's area `drive` ("1 test binaries passed ... in 100248 ms"): a sealed session opened, a resume by a key, a browse, a file loaded, a held read and its flush, all in records. Without the tests' change, three test files that spoke 9P by hand failed: they sent or expected clear text after the confirmation. The deck program needed no change. The area's time against the pinned core differed by 25 s on a host whose load moved between 6 and 21: nothing is read into it |

What it shows: the client and the opening work against a real socket and a server that is
not a test's, and several reads in flight work. What it does not: anything of the unit.
The Mac's processor, not the A9, decoded every message; the link was a host's, not the
unit's 100 Mbit port (11.9 MiB a second at most); and serve answers every read from memory.
What the seal and the handshake cost on the deck (M5, M3), from the run of 2026-11-29:

| | |
|---|---|
| A page sealed or opened | about 1.1 ms of one A9 core, 22.5 MB/s. Zig's ChaCha20-Poly1305 does not use the A9's NEON on this target |
| What a load of lanes costs | two lanes (0.53 MB/s): about 2.4 % of a core. Sixteen (4.2 MB/s): about 19 %. The wired port's ceiling (12.5 MB/s): about 55 %, every byte opened on the disk thread |
| So | the seal does not stop the deck streaming at any number of lanes the network carries, but at sixteen lanes it is a fifth of a core on the disk thread, beside a FLAC page's 4 ms. A faster ChaCha20-Poly1305 for the A9 (NEON) is the lever if a reading of the whole deck says that fifth matters; not built, not proposed until then |
| The handshake | every call under 8 ms, once a connection: the client's resume 6.9 ms, its pairing 7.7 ms. K3's price on a serving deck, one scalar multiplication a `Tauth`, is 3.1 ms |
| H3 | may proceed: M5 is read |

What the unit's runs over Wi-Fi show, against [what is measured](#what-is-measured):

| | |
|---|---|
| It works | the client, the opening and the deck's glue ran on the unit's A9 against a server that is not a test's, for 90 s, with no fault |
| Two lanes stream | they need 0.53 MB a second; one page in flight gives 1.2, four give 2.5. A round trip's mean of 19 ms is inside two lanes' 49 ms, with 0.7 % to 1.5 % of reads over it |
| Sixteen do not, over this Wi-Fi | they need 4.2 MB a second, more than 2.5 at four in flight, and no read came under 5.8 ms. Whether wired does is not read |
| 128 KiB buys nothing | run 2 is no faster than run 1. 64 KiB stands |
| The opening fits a turn | its longest call on the A9 is 9.4 to 10.7 ms, once a connection, against a FLAC page's 4 ms a turn |
| A stall near a second | run 2's slowest read took 907 ms. Nothing ended: the probe applies no deadline, and the deck gives a peer's read a drive's, `config.load.read_within_ms`, 10 s (the file layer; the 500 ms here before was the deck's proposal, never configured). But a peer given only a drive's deadline waits 10 s on a stall before it does anything. With C8 a late read is flushed and the session kept, so the deck can give a peer a shorter deadline and ask a stalled read again under its loader's three tries. The number is the file layer's, to set from a wired run. A deck that loads a whole track before most of it plays ("Whole track in cache for now") holds no window ahead of a playhead to size it from yet |

Still to verify on hardware: a wired path, M4 (a cable pulled), and both decks
playing.

## Gaps and risks

| | |
|---|---|
| Nothing over a network is measured | every number of a peer is the deck's plan's: the round trip, the deadline (500 ms), the rate |
| The first sessions are not sealed | after `Tattach` nothing is authenticated or encrypted ([spec/ninep.md](spec/ninep.md#pairing)); anyone on the network can read a connection or take it over. As built today; the seal is C9 (K1) |
| A write's bytes and the seal | a `Twrite` is sent as its header and the caller's bytes where they lie; a sealed record cannot leave them in the clear, so C9 either seals them in place or copies them. Unsolved until the seal has a form |
| Pairing on the disk thread | two scalar multiplications and a hash to the group in one call, the opening's `receive` of the challenge, unmeasured on the unit (M3). The longest call here; once a connection |
| No far end runs yet | the server's machine has been driven only by its own tests: its first real client may find it wrong (C7) |
| A server that is not ours | the machine is written against 9P2000, and tested against this library's server and plan9port's recorded messages; no foreign server is run against it |
| A slot held by a request given up | until its flush is answered; a far end that never answers holds it until the session ends, which the caller's deadline brings. An open given up is not flushed and holds its slot until its steps answer |

## How a deck meets a desktop

The deck finds desktops itself, by
discovery on the network; the deck shows the code and the person types it on the desktop;
the resume key is held in memory only.

| | |
|---|---|
| Who types is who is the client | pairing as built has the serving device show the code and the client type it, and its records' order rests on that: the side that shows judges the other's tag, spending a try, before it sends its own ([spec/ninep.md](spec/ninep.md#pairing)). So the code the deck shows is typed into a session in which the desktop is the client and the deck serves: exactly what is built. Nothing in the opening changes |
| The deck reading the desktop | a deck that plays a desktop's files is the client of the desktop's server. It needs no second code: it resumes under the key the pairing gave, which both hold in memory. Each host's own work, no change here: the deck's host keeps the key it accepted as a server and hands it to the opening as `Proof.session` when it connects out; the desktop's server host offers, for the deck's uid, the key it got as the client |
| One key both ways | made safe by the opening's refusal of a challenge in its own name ([spec/ninep.md](spec/ninep.md#the-opening)), added for it: without it, a key held as a server and as a client lets an attacker reflect a device's own challenge to it and attach as its peer |
| Not proposed | the deck as the client showing the code. Pairing's roles would reverse: the side that shows would send its tag first. It would be a new mode of pairing with its records in another order, a change of format |
| Who connects first | for the pairing the desktop opens the connection to the deck, so it needs the deck's address: by the same discovery (`_zlktr._tcp`), or the deck it was told of. The programs' to arrange |

## The handshake and keying (O42)

Use the [9P specification](spec/ninep.md) for the implemented handshake. Check both peers against the independent vectors.

### The seal (plan step 15)

| | |
|---|---|
| Where | in the link ([spec/ninep.md](spec/ninep.md#the-link)), between the socket's bytes and the machines, on both sides. The machines change only to say when the keys are ready |
| From when | `Tversion`, `Tauth`, the challenge, the response and the confirmation cross in the clear. Every message after, from `Tattach` on, crosses in a record. The client seals from its first message after the confirmation checks; the server opens records from the first message after it answered the confirmation's read, and an unsealed byte after that ends the connection |
| A record | length[4] of what follows; one whole 9P message, sealed by ChaCha20-Poly1305 under the direction's key, the nonce four zero bytes and a 64-bit count of that direction's records, the length as associated data; the tag[16]. 20 bytes over the message: `capacity.prefix` 4 and `suffix` 16, the room both machines already keep |
| Replayed, reordered, cut or changed | the record does not open, and the connection ends `malformed`. The count reaching its end ends it too |
| A read | opened in place in the receive buffer; the client copies its payload into the request's buffer, as it does now |
| A write | its body is copied into the record: no body sent where it lies under the seal. Closes the gap the client's spec names |
| Through the server's relay | records pass unread and unchanged |
| Its cost | M5: ChaCha20-Poly1305 over a page on the deck, at its class, before H3 is merged. Zig's own implementation may not use the A9's NEON; at Wi-Fi's 2.5 MB/s it will not matter, at a wired port's 11.9 MiB/s it may |

### What stays out

| | |
|---|---|
| Venue features | parked: the venue's key, the lock's signed commands, an attach proved by a lock's key. The binding and `Yr` are what they need from the handshake |
| A library's signing key (O37) | not a connection's key: the desktop signs a library, a deck reads it and judges nothing |

## A play written back to the library it came from

### What crosses

| | | Why |
|---|---|---|
| The line | `played <library> <play> file <version> <path>` on the holder's `ctl` ([spec/tree.md](spec/tree.md#ctl)): the library's uid as its directory names it, a uid the player makes for the play, the file's qid version as the player saw it at its open (decimal), and the path under the library's `audio/`, the rest of the line. `played <library> <play> track <uid>` for a player that loaded by a row; no deck does yet | the play, not a count: a count sent is lost when two decks play one track and doubled when a reply is lost. A play named by its uid is counted once however often it arrives. The version makes a file replaced since the play `unknown_item`, not a count against another file |
| One command a write | a `Twrite` carrying more than one line, or a line split across writes, is `malformed`, never assembled | each answer is exactly one play (the desktop; the network line) |
| The path | given by core's parser as names and checked as a walk is: no empty name, no `.` or `..`, no name beginning with a dot, nothing outside the library's `audio/` | one check for every holder (the desktop) |
| What it is | **the count's path, not the history's**: a play that counted, by core's one rule of what counts (below), raising the track's count. The holder fills a play's device (the asker, from the pairing) and the time it heard of it; the rest of a play's fields (its session, its deck, its times, how long it was heard) stay empty until sync's records carry whole plays (the library session; the network line) | the owner's word is "simple dumb syncing" for now |
| A `ctl` command, not a write into the file | the holder does the write | no client rewrites another device's audio bytes, and the one write path stays the holder's |

### What the holder does

| | |
|---|---|
| Its order | the play committed in its database in one transaction, with the count; the `ctl` write answered then; the file's tag written after, at once where the holder's rule allows, later where it does not. The tag is always written as the library's count for that track, an absolute number, never "one more", so a tag write deferred, repeated or lost converges (the library session; L15) |
| When the tag may be written | two kinds (L15, from the desktop's rule narrowed by the library session). The counter's own bytes written over at the same length (digits that do not grow; a `PCNT`'s or `POPM`'s bytes): at any time, since nothing moves and a reader sees the old number or the new. Anything else (a number whose digits grow and push the frames after it, a counter added, a tag that grows, the file written whole) only once no connection holds the file open, and on a deck only while no load reads that drive: a player's offsets come from the header it read, and frames shifting inside a tag can be met by a deck walking them for its picture and text. A deck never rewrites a file whole |
| A library with no database | the play counted in the file's tag alone. The holder keeps the play uids it has counted in a bounded set while it runs, so a play asked again is counted once, but **asked again after the holder restarted, it is counted twice**: the price of a library with no rows |
| Its qid version | changes whenever the file's bytes change, so a file replaced under one name is not counted for the old one: the line's version is only as good as the holder's (the network line) |
| Success | means the play is kept durably: in the database, or in the tag where there is none. Never a play held in memory only (the desktop). So a holder with no database whose tag write must wait (the file is open, the drive is being read) answers `busy`, and the player asks again later, by then perhaps having let the file go |

| The answer | The player |
|---|---|
| success | forgets the play |
| `not_kept`, a new word: this device cannot keep that play, and it is not to be asked again. The desktop's `serve` today, which has no database and no tag writer; a deck holding a stick with no rows whose file has no room for the count | forgets it |
| `unknown_item` (no such track or file, or the file's version differs), `no_such_library`, `read_only`, `malformed` | forgets it |
| no `ctl` at all: its open refused `no_such_file` (the desktop's `serve` today) | forgets it, as `not_kept`: a holder with no `ctl` cannot keep plays, and asking it again would only fill the player's list |
| `busy` | asks again later; a deck waits its reconnect wait (5 s) |
| the session ends before the answer | asks again, the same uid, on the next session to that device |

### Who may

| | |
|---|---|
| Any paired device, on its sealed connection | may report plays. Pairing is today's authority (a person at the holding device showed the code): a paired device may already read the library whole, and `played` can do nothing but raise a count |
| When venue features return | a lock may gate `played` as it gates other acts ([spec/lock.md](spec/lock.md), parked) |

### The deck as player (`zlktr-xz`'s network line)

| | |
|---|---|
| What it knows | at a load from a peer, the library's uid and the path under `audio/` (its lane keeps both). It must also keep **the holder's uid** at the load: "the peer" is whichever paired device is first in its list at the time, so a play reported later could go to another device. Its unanswered plays are kept by holder |
| Where it runs | the disk thread: a play is three ops on the peer volume (open `ctl` for writing, write the line, close), under its op deadline |
| What is lost | unanswered plays are in memory: a restart of the deck program loses them, and with session keys in memory a restart needs a person to pair again anyway. **lose them**; nothing is stored on the unit for them. The list's bound, and what gives way when it is full (the oldest, counted), are the deck's |
| What it keeps at a load | the holder's uid, the path under `audio/`, and the qid version its open gave (`Opened.version`) |
| What it needs first | **a rule of what a play is** (below), and core's client `write` |

### What counts as a play

**a load counts once, after it has been heard for 30
seconds in total**, heard being the model's `heard_basis` (today the channel's fader not at
the bottom). Cueing and previewing on headphones do not count. One rule, in core beside
`model.Play` ([spec/model.md](spec/model.md)): its number in `constants.zig` and the test in
a function both a deck and a desktop call, so they count alike (the network line). Built with
P2. Where a device reads no mixer and so knows nothing of heard, 30 s of playing counts,
muted or not. The deck reads its channel faders' bottom stops
(`zlktr-xz`'s control map), so it can give "fader up" as its basis.
