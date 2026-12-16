# 9P between the programs: the client, and the order of its work

The plan of the session Colin gave 9P to on 2026-11-22. It covers what every program
shares of 9P: the codec, pairing, the two connection machines and, later, the seal. The
first piece is the client's machine, [plan.md](plan.md)'s step 19. Whether a step is built
is said in [plan.md](plan.md) and nowhere else; what the code promises is
[spec/ninep.md](spec/ninep.md). A proposal: nothing here is decided unless it says who
decided it.

Its ids are its own: `C` a step, `M` a measure, `K` a question for Colin.

## What Colin asked

2026-11-22, to this session:

| His words | Read as |
|---|---|
| "we are going to be taking over the port 9p aspect common across this application" | one session holds 9P for every program, in this library |
| "The current big ask is a 9p client" | step 19 is built now; it no longer waits on his word |
| "CPak handshake is fine, we can eventually port" | CPace pairing and resume, as built, open the first sessions. The opening stays a part that can be replaced when the handshake is thought again ([open.md](open.md), O42) |
| "the main task we should aim for is, does this work, and can we stream on the system" | the first build is for evidence: a deck fills its arena from another device, and the rate and the round trip are measured on the unit. Completeness comes after |
| "no blocking, try to be async and expose those apis, we need to have constant time and constant memory usage, extremely mindful of state and side effects" | [the constraints](#the-constraints-and-how-each-is-kept) |

## Where this stands, for whoever picks it up

Written 2026-12-12, when Colin moved development into the umbrella repository `ZLKTR`, with
this library as one of its submodules, and wound down the sessions that worked in the
standalone folders. The session that held 9P ("9p protocol development plan") ends here;
its branch `ninep-client` is merged and deleted. Whether a step is built is
[plan.md](plan.md)'s rows 15 and 19; this says what is open, who holds each piece, and what
was learned.

| Done, in this library | |
|---|---|
| The client machine | the reading requests (C1), a late request flushed with the session kept (C8), and `write` (P1) |
| The opening | pairing by a code, resume by a kept key (C2); a challenge in its own name refused |
| The handshake and keying (O42) | CPace as built; a resume with a fresh exchange and both uids in its tags (H1); one HKDF schedule; the sealed record (H2); every message sealed in the link from the attach on, no unsealed mode (H3). Colin's K3 to K6 |
| A play written back | `played` parsed (`ctl.zig`), `not_kept` (163), and what counts as a play beside `model.Play`: 30 s heard in total, and 30 s of playing where no mixer is read (P2, K7) |
| Readings | the unit over Wi-Fi to a desktop (M1, M2); the seal's and the handshake's cost on the A9 (M5, M3); a sealed session desktop to desktop with nothing of a file in the clear on the wire; the deck's threads sealed against this library's link on the emulator ([Readings](#readings)) |

| Open | Held by | Where it stands |
|---|---|---|
| H5: a deck streaming from a desktop on the new core, over a real network | `zlktr-xz` and the desktop | the unit's image is `zlktr-xz` ac2e726, core lock a4ba20e; the desktop's main (0fa511e) locks 8586e776. The two interoperate: the handshake's and the wire's files are byte-identical between those commits (checked 2026-12-12). The first run pairs by Colin's flow: the deck shows its code under PAIR and serves on 564, the desktop's headless `pair` types it. Then the deck must resume to the desktop with that key: this library supports it (one key both ways is safe since H1); whether the image's deck does it is `zlktr-xz`'s, unchecked. When it runs, its readings go into [Readings](#readings) stated outright: the numbers and results, the builds, the path (Wi-Fi or wired), the date and who took them. Raw logs, captures and identity values stay out, and so does where they are kept |
| M1, M2 on a wired path; M4 (a cable pulled); both decks playing | `zlktr-xz`, with Colin at the unit | unread. Only a wired path answers whether sixteen lanes stream; Wi-Fi gave two with room |
| P3a: the desktop as holder of `played` | the desktop, and this library for L15 | waits on the desktop's library and L15's write. Until then the desktop serves no `ctl`, and a deck forgets the plays it reports there |
| P3b: a deck as holder | `zlktr-xz` | needs the tree served from the disk thread, a deck pairing with a deck, and the library's write on the deck. Not before a deck plays from a desktop |
| P4: the deck reporting plays | `zlktr-xz` | landed on `zlktr-xz`'s `main` at the cut-over to the umbrella; whether it stays is Colin's word ([open.md](open.md), W13). What tells it a play counted (a meter in the controls thread, from the faders' stops) is not built |
| C5's `create` and `remove` | this library, when a caller asks | wait on their first caller, and on the tree's choice for a path under `incoming/` ([spec/tree.md](spec/tree.md#gaps)) |
| A reason for a server link's drop | this library, when asked | proposed to the desktop, which will ask for it with its events; nothing needs it yet |
| A faster ChaCha20-Poly1305 on the A9 | this library | only if a reading of the whole deck says the seal's fifth of a core at sixteen lanes matters |
| Venue features | Colin | parked; the binding and the resume's point are what they will need of the handshake |

| Learned | |
|---|---|
| Build the consumers before a hand-over | a grep of their source missed two tests that broke on H1. The desktop takes a core by `-Dzlktr-core=PATH` and builds from an export; `zlktr-xz` takes one only at a committed hash through its `core.lock`, so its own checks are run at that hash. In the umbrella, how a consumer finds this library is [design.md](design.md#builds)'s |
| A reading says its path | tunnel, Wi-Fi or wired; Colin will have no tunnel to a server, ever: he runs the far end himself |
| The far end is Colin's | the desktop's server runs on his machine, started by him; his firewall allows each new build |

## The remediation, 2026-11-26

Colin, 2026-11-26: the network path blocks and need not; audit 9P and the network code in
this library, `zlktr-xz` and `zlktr-desktop`, fix the abstractions, and cut over whole,
with the old code deleted at each stage and no two systems kept.

### What the audit found

| Where | What | Effect |
|---|---|---|
| This library | the machines are sound: no I/O, several requests outstanding, a server's host may answer later | nothing here blocks |
| This library | the connection itself was nobody's: each program kept its own bytes-to-messages, its own send progress, its own pending buffers | three copies, one of them blocking |
| The desktop, `Serve.zig` | one connection at a time, one request at a time, in a loop with no deadline; `.pending` thrown away | a deck whose connection half-dies cannot connect again until the server is restarted; nothing is answered out of order |
| The desktop, `Serve.zig` | a file is read whole into memory at its open (to 512 MiB); a directory's open stats every entry three times; both inside the answer | every other request of the connection, a playing track's reads among them, waits for the disk |
| The desktop, `Client.zig`, `Transport.zig` | a blocking client written by hand before this library's existed, with its own opening | a second client; `serve --pair` blocks before serving starts, with no deadline |
| The desktop | the node table is the server's, treated as a connection's; a walk to the same fid leaks a node; the attach root is read after it is freed | found by its own readiness audit, never fixed |
| The deck | no call blocks: every socket is on a ring | |
| The deck, `files/op.zig` | no op lists a directory: a directory's read gives 9P stat bytes on a peer and cannot work on a drive | listing exists three ways (the helper's `getdents`, the loader's scan, the browser's scan); the browser serves a peer only |
| The deck, `browser.zig` | every page turned reads the whole directory again, and nothing is shown until its end | a large folder is slow by its size, each page |
| The deck, `Loader.zig`, `browser.zig` | each keeps one op in flight; a 256 KiB read is five round trips one after another; an abandoned load's read holds the load region to its deadline | latency is a sum of round trips; four request slots, one used |
| The deck, `Disk.zig`, `Files.zig` | a connect and the opening have no deadline; every op has a drive's 10 s; `flushing` outlives its session and can end the next one | a silent peer is `reaching` for ever; a stale flush ends a new session |
| The deck, `files/peer.zig` | a result's text was moved under its reader after each message | latent: nothing asks a stat yet |

It blocks on the desktop because the state is not there: a connection is a loop's locals
and a request is a call that has not returned. On the deck the state is there and the
wait is serial use of it.

### The stages

Each ends with the old code deleted and every project's tests passing. None is begun
before the one before is done.

| | Stage | Deletes | Done when |
|---|---|---|---|
| R1 | The link in this library: both sides of a connection as a value ([spec/ninep.md](spec/ninep.md#the-link)); the machine tells a host of a node left by a walk in place; a directory's whole entries (`codec.wholeStats`) | | built: host tests, every target, the deck's 32-bit build |
| R2 | The deck on the link: `Files` over `link.Client`, `Net.zig`'s connections over `link.Server`; a deadline for the connect and the opening together (`config.net.open_within_ms`), ended at once by the thread's stop; `flushing` cleared at a session's end | `files/peer.zig`; `Net.zig`'s own framing and reply progress | built, on `zlktr-xz`'s branch `net-async` (2e40d75): `zig build fmt`, `test` (pure and system, 19 s) and `check` pass, and the emulator's areas `deck` and `drive`; a system test for the stale flush, seen to fail without the fix. No test gives a peer that takes the connection and says nothing, so the new deadline itself is not run |
| R3 | The desktop on the link: a task a connection (`Server.zig`), each with a `link.Server` and nodes of its own; the host answers `.pending` and a walk's stats, a stat, an open and a file's read are each a task; a file read at the offset asked through its handle; `pair`, `probe`, `ls`, `cat` over `link.Client` (`Remote.zig`); the fake deck through the same `Server.zig`; an accepted socket kept alive | `Client.zig`, `Transport.zig`, `dirent.zig`, the fake deck's stat codec, the `available` shims and their build options, the whole-file load, the readiness probes | built, on `zlktr-desktop`'s branch `net-async` (e238492, and 1c79b15 for R4): its tests pass in about a second on any free port, 25 runs of the network tests without a failure; the binary run by hand: a folder listed, a 3 MB file read byte for byte, a wrong code and a missing name refused. Not run: against a deck |
| R4 | One way to list a directory: a directory's entries as values here (`listing`), and the deck's `list` op, the same for a drive (the helper's call, `files/dir.zig`) and a peer (a directory's read); the loader finds its file and the browser reads its page through it | the helper's `first` and its names; the loader's and the browser's stat scans; the desktop client's entry reader | built: here, on `zlktr-xz`'s `net-async` (d0c2cc9) and on `zlktr-desktop`'s (1c79b15). The emulator's areas `deck` and `drive` pass. The deck's `zig build test` and `check` pass, with a system test of a drive's directory listed a buffer at a time. Left: the op vocabulary itself stays the deck's (`files/op.zig`) until a second program asks ops of a volume; no op asks a path's facts, since nothing needs one; the browser still opens the peer, since choosing a drive is the controls' |
| R5 | The browser and the loader use what the session carries: a load given up forgets its read; reads ahead of the decoder in flight together; a listing shown as it arrives and kept across pages | the per-page rescan | begun: a load let go abandons its op in flight (`Files.abandon`), so a peer's read is flushed at once and the load region is the next load's then, not at a read's 10 s deadline; a system test, and the emulator's areas `deck` and `drive` (`zlktr-xz` 267e5b2); a machine test that held the next load until a held read came back was that behaviour's own, and now says the load begins at once. Not begun, and not to be without a reading on the unit: several reads in flight for one load (the loader keeps one op at a time, and a 256 KiB read is five messages one after another at 64 KiB), and the browser's page, which lists its whole directory for each page turned because a directory has no order |

R4's list on a drive is the deck's to place (the helper thread, or the ring).

What R2 and R3 leave, found on the way:

| | |
|---|---|
| The three branches land together | `zlktr-xz` and `zlktr-desktop` at `net-async` need this library's branch: neither builds against `main` until it is merged |
| The machine refuses `busy` when its table is full | every request takes an entry of `capacity.pending`, held or not; the link keeps a flush, a clunk and a version working then. A server's `capacity.pending` is at least what its clients keep outstanding (the desktop 8, a deck's client 4) |
| A deck's server still answers one request at a time | its tree answers at once; `capacity.pending` is 1 |
| A directory below the served folder swapped for a link | still followed by the desktop; a file is checked by its inode at its open |
| The deck's test far ends | each still gathers messages for itself (`tests/system/deck/peer_test.zig`, the emulator's runner): theirs to move to `link.Server` |
| The emulator | the deck's areas `deck` and `drive` pass on it after R2, after R4 and after R5's first piece (6 test binaries, about 136 s a run); `supervisor`, `boot` and `root`, which the changed paths also name, are not run |
| The unit, and a deck against a desktop | nothing here has run on the unit, and no deck has met the new `serve`: both ends are this library's machines, checked against each other here, and each program is checked against a far end of its own |

## Who uses it

| Consumer | Session | Needs |
|---|---|---|
| The deck, reading another device's files | `zlktr-xz`'s file-interface session; its `files-plan.md`, "A 9P source" | a machine driven from the disk thread's one `io_uring`: its `SEND` and `RECV` completions in, results out, on the thread that fills the arena. Colin chose one disk thread for a drive and a peer (relayed by that session, 2026-11-22). The first loads name a directory's entry, so a directory's read is on the first path |
| The desktop, for its jobs | the desktop's session | the same machine over `std.Io`, with several requests outstanding |
| The emulator's runner, as the far end of the deck's tests | through `zlktr-xz` | the server's machine as it is, serving bytes a test makes |
| The deck as a server | undecided where it runs | the server's machine; nothing asked yet |

An API both the deck and another program speak is agreed with `zlktr-xz` before it is fixed
(O14): the file-interface session speaks for `zlktr-xz` on the interface, by its
coordinator's word (2026-11-22), and the desktop reviews it as the second consumer. The
coordinator is brought only what crosses beyond that session's ground: what changes at the
wire in a way other programs see (the tree's files, refusals, what a deck serves as against
what it reads), what needs the unit or another project's work, and the measures when they
exist, since a run on the unit goes through xzii-services and Colin's word at the time.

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
| A read lands in the caller's own buffer, never in an arena page | the file-interface session's rule (its X6): a page's safety on unload must not depend on a network read still in flight. It reverses xzii's plan |
| A file's read is asked on; a directory's is one message | within one request the machine asks again until the buffer is full or the file ends, so a short read means the end for every consumer. A directory's read is whole entries that fit, never asked on, and the machine holds 9P's rule for its offset (0, or the last offset and its count) |
| A path is text, split by the machine | names separated by `/` under the session's root; `..`, `.` and an empty name are refused before anything is sent, the same for the deck and the desktop |
| A request of several messages is stepped, never sent ahead | a server may answer in any order; a `Topen` of a fid still being walked is refused. If a later step is refused the machine clunks the fid before it reports, so no fid is lost |
| A read or a stat given up (`forget`) is flushed | found when the machine was written: this library's server never answers a request pending on a fid that is then clunked, so without a `Tflush` every unload of a lane with a read in flight would hold a slot for the session's life, and so would a read of `events` given up (the desktop's finding). The flush has a tag of its own for each slot, so it takes none; the buffer the request borrowed is the caller's again at once. An open given up is not flushed: it runs on and is clunked |
| Messages are sent in the order they came due | the deck's reader names what it wants most urgent first; with several reads in flight the machine must not reorder them |
| A late request is flushed and the session kept | the first build ended the session, xzii's rule; C8 changed it with no signature changed, since `late` already answered whether the session survives. Only a request found late again, its flush unanswered too, ends the session: the far end has stopped answering. So a caller may give a peer a deadline shorter than a drive's and ask a stalled read again, rather than lose every file on the peer |
| The session's end is one value | the caller turns it into "the volume is gone" for every file, as a pulled stick (Colin: "network disks should behave like local"). The machine reports no request one by one |
| The opening is a machine of its own | version, `Tauth` with CPace, attach. It gives the agreed `msize`, the server's uid and the session key; the client after it knows nothing of how the session was keyed, so the handshake is replaced without touching it |
| Not the machine's | connecting, reconnecting, backing off, keeping alive, the screen that asks for a code, deadlines' lengths: each program's own |

## Steps

Each is a branch of this repository handed to its session, verified there
(`zig fmt --check`, `zig build` for every target, the deck's 32-bit tests) and merged.

| | Step | Shows it works | Needs |
|---|---|---|---|
| C0 | The interface, as a section of [spec/ninep.md](spec/ninep.md#the-client-machine): the requests, the results, the capacities, the token, the session's ends, the opening | the file-interface session and the desktop have read it and said where it does not fit; `zlktr-xz`'s coordinator copied | |
| C1 | The machine's tables and the reading requests: `open` (walk, open, stat as one), `read` (asked on until the buffer is full or the file ends), `stat`, `close`; `send`, `arriving`, `receive`; `forget`, `late`, the end. A directory's entries read through it | host tests against the server's machine with a tree in memory, the opening made by hand from the codec and pairing; a read asked on across messages, a directory's read held to its offsets, a request given up whose reply still comes, a late request, each of the session's ends; the deck's 32-bit build | C0 |
| C2 | The opening: version, pairing by a code, resume by a key, attach; each refusal an end with its word | host tests against the server's machine: a code accepted, a wrong code, a resume, a key the server does not hold, a version refused, a message size below the least | C0 |
| C3 | The first flow, in `zlktr-xz`: its `files/peer.zig` over the machine, the runner serving through the server's machine. It needs no 9P server on the deck: the test gives both ends one key, the runner's host offering it for the deck's uid and the deck opening with `Proof.session`, or the runner shows a code the test hands the deck (`Proof.code`). Colin's flow, in which the key comes from a desktop pairing with the deck's own server, waits on the deck serving, which is `zlktr-xz`'s to place and build over the server's machine | its own machine test: a WAV's pages from the runner's host into the arena, on the emulator. Not this library's code; this session answers what the machine does wrong | C1, C2; its T7 |
| C4 | The measures below, on the emulator for what is right and on the unit for what it costs | the numbers, written here, and the capacities and the deadline they give | C3, but for M3, which needs neither a network nor a far end. The unit may be used (K2); K1 for a session opened on it |
| C5 | The writing requests: `write`, `create`, `remove`; a file sent to `incoming/` and committed through `ctl`. From the desktop's reading: a file opened `read_write` is written and then read on the one `File` (a request file's conversation); a write longer than a message is sent as `Twrite`s one after another, never several at once, a short count asked on, its result the total, since the tree paces a sender by answering each; one request may wait minutes (`commit`, `apply`) while others go on, which is the caller never calling `late` for it; `create` takes a path as `open` does, once the tree says what a path under `incoming/` is (the gap in [spec/tree.md](spec/tree.md#gaps)) | host tests against the server's machine: a write paced by an answer made later, a create of a name already there, a remove refused that still clunks | its first caller; C1; the tree's answer on `incoming/` |
| C6 | The desktop's client on the machine: the remediation's R3 | its own tests; several requests outstanding against a deck | C1, C2 |
| C7 | What the deck as a server and the runner find wrong in the server's machine | as found | C3 |
| C8 | A late request flushed without the session's end (a request given up is flushed from C1); late again, its flush unanswered, the session ends | host tests: a late read flushed and the session kept, then a new read answered; late again with the flush unanswered, the end; an open found late run on to its clunk | the unit's runs over Wi-Fi: one read of 907 ms in 30 s. The files session, to give a peer a deadline shorter than a drive's, needs a late read not to end the session |
| C9 | The seal on both machines (plan step 15) | its own step's tests | O42; M5 |
| C10 | The opening replaced, when the handshake is thought again | the same tests as C2, on the new exchange | O42 |

C1 and C2 need only C0 and each other's shape; C1 comes first because the deck's tests can
make an opening by hand.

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

First capacities, the file-interface session's: 8 files and 4 requests a connection; a
read's deadline of 500 ms, xzii's plan's and unmeasured, held by the caller. The desktop's
to a deck: 16 files and 8 requests; a larger capacity costs only the tables.

### Readings

Each with who took it, where and on what. Three are from the unit: two unsealed sessions to a desktop over Wi-Fi, and a benchmark of the seal and the handshake.

| Date | Where | What | Reading |
|---|---|---|---|
| 2026-11-24 | `zlktr-xz`'s files session: its probe `peer-read` (branch `peer-volume`, 215b5dc), the deck's session glue (`files/peer.zig`) over core main 0848cc0, a blocking TCP socket from a Linux container on a Mac, through Docker's network, to the desktop's `zlktr serve --code` (9cd5ba2) on that Mac | the first session over a real socket: paired by the code, `lib/` and a library's `audio/` listed, a 10.6 MB WAV opened and read whole | connect 1.6 ms; the opening 9.7 ms, 131,072 agreed (128 KiB asked); an open 4.2 ms. 64 KiB reads one at a time: 291 MB/s, 224 µs a read on average, 425 µs at most; four in flight: 319 MB/s. 512-byte reads, 200 of them: 95 µs least, 114 µs on average, 168 µs at most. No fault of the client's: no short buffer, no framing or tag error |
| 2026-11-24 | the unit, by `zlktr-xz`'s files session with `xs` (its probe `peer-read`, `peer-volume` f9debaf; its reads block until answered and apply no deadline), to the desktop's `zlktr serve --code` on Colin's Mac. **Path: Wi-Fi** (the Mac's only addressed interface is its Wi-Fi); host load 1.4 to 2.6. Run 1, 64 KiB asked, 60 s | a 3.2 MB WAV | connect 13.8 ms; the opening 54.5 ms, its longest receive (M3) 9.4 ms; an open 35.7 ms. M2, pages of 24,576 bytes at 1 / 2 / 4 in flight: 1,209 / 2,073 / 2,514 kB/s. M1, one page at a time, 3,094 reads: 8.7 ms least, 19.4 ms mean, 44.2 ms at the 99th, 394 ms most; none under 5.8 ms, 3,074 under 49 ms (20 over) |
| 2026-11-24 | the same, run 2, 128 KiB asked, 30 s | the same file | connect 6.9 ms; the opening 64.9 ms, M3 10.7 ms; an open 36.8 ms. M2: 1,329 / 1,940 / 2,111 kB/s. M1, 1,435 reads: 9.0 ms least, 20.9 ms mean, 55.6 ms at the 99th, **907 ms most**; 1,414 under 49 ms (21 over) |
| 2026-11-29 | the unit, by this session with `xs`: a benchmark of this library's own `seal` and `pairing` at core 689cb47 (a binary not kept; ReleaseSafe, the deck's target and processor), one thread in the default class, beside the running deck program (load 3.6), two runs | M5 and M3: the seal and the handshake's calls, no network | seal or open a page of 24,576 bytes: 1.07 to 1.10 ms at the median (about 22.5 MB/s), 1.66 ms at most; a 64 KiB message 2.95 ms (22.2 MB/s); an 11-byte message 4.7 µs. A server's offer with no code shown (Yr) 3.1 ms; with a code shown (Ya and Yr) 7.0 ms; judging a pairing 3.9 ms; judging a resume 3.8 ms. The client's resume 6.9 ms; its pairing (the challenge's receive) 7.7 ms. The two runs agree within 3 % |
| 2026-11-29 | the desktop's session ("zlktr-desktop"), by hand: its main (759c3a7) built against core 573916c (H3) from a plain export; `zlktr serve --code` and `probe`, `ls`, `cat` on one machine. **Path: loopback**, through a recording TCP relay of its own | the first sealed sessions over a real socket | each paired and attached; a 3 MB random file came back byte for byte; a wrong code refused `not_paired`. In the 3,004,570 bytes the relay recorded, none of 30 samples of 32 bytes taken from the file appears, nor the file's or the directory's name: only `9P2000`, from the `Tversion`, which crosses before the seal. Its tests: 8/8 steps, 20/20 |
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
| A stall near a second | run 2's slowest read took 907 ms. Nothing ended: the probe applies no deadline, and the deck gives a peer's read a drive's, `config.load.read_within_ms`, 10 s (the files session; the 500 ms here before was xzii's proposal, never configured). But a peer given only a drive's deadline waits 10 s on a stall before it does anything. With C8 a late read is flushed and the session kept, so the deck can give a peer a shorter deadline and ask a stalled read again under its loader's three tries. The number is the files session's, to set from a wired run. A deck that loads a whole track before most of it plays (Colin: "Whole track in cache for now") holds no window ahead of a playhead to size it from yet |

Still to read, with Colin at the unit: a wired path, M4 (a cable pulled), and both decks
playing.

## Gaps and risks

| | |
|---|---|
| Nothing over a network is measured | every number of a peer is xzii's plan's: the round trip, the deadline (500 ms), the rate |
| The first sessions are not sealed | after `Tattach` nothing is authenticated or encrypted ([spec/ninep.md](spec/ninep.md#pairing)); anyone on the network can read a connection or take it over. As built today; the seal is C9 (K1) |
| A write's bytes and the seal | a `Twrite` is sent as its header and the caller's bytes where they lie; a sealed record cannot leave them in the clear, so C9 either seals them in place or copies them. Unsolved until the seal has a form |
| Pairing on the disk thread | two scalar multiplications and a hash to the group in one call, the opening's `receive` of the challenge, unmeasured on the unit (M3). The longest call here; once a connection |
| No far end runs yet | the server's machine has been driven only by its own tests: its first real client may find it wrong (C7) |
| A server that is not ours | the machine is written against 9P2000, and tested against this library's server and plan9port's recorded messages; no foreign server is run against it |
| A slot held by a request given up | until its flush is answered; a far end that never answers holds it until the session ends, which the caller's deadline brings. An open given up is not flushed and holds its slot until its steps answer |

## How a deck meets a desktop

Colin, 2026-11-23, relayed by `zlktr-xz`'s coordinator: the deck finds desktops itself, by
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

Colin, 2026-11-29, in core's main session: the handshake and keying is done in this
session, which continues with it ([open.md](open.md), O42). What it settles, as core's
session put it: whether CPace and resume stand; the resume tag binding both uids; what
keys the seal (plan step 15); whether the unmerged branch `ninep-binding` (4b13332) has a
use. A proposal: nothing below is built, and K3 to K6 are his.

### What stands

| | Why |
|---|---|
| Pairing by CPace, as built | a balanced PAKE after the CFRG draft and its vectors: one guess a run online, nothing offline. Both uids are in its channel identifier, so its keys are bound to the two devices. The serving device shows the code and judges, which is Colin's flow: the deck serves and shows, the desktop types ([how a deck meets a desktop](#how-a-deck-meets-a-desktop)) |
| Six digits, a minute, three tries; a code issued only by a person at the device | unchanged. The desktop's `serve`, which issues one at a `Tauth`, is for development only |
| The session key held in memory only | Colin, 2026-11-23. A deck that restarts pairs again |
| The confirmation's order: the side that shows judges first, then sends its tag | it is what makes the code safe ([spec/ninep.md](spec/ninep.md#pairing)) |
| Venue features parked | still; what follows keeps their door open (below) |

### What changes: the resume

| Found | Effect |
|---|---|
| Its tags bind the challenge (the server's uid, a fresh sid) but not the client's uid | a tag proves "holds the key", not "is the peer the key was made with". The reflection found on 2026-11-23 is one case; the opening's own-name check closes that case, not the class |
| It makes no fresh exchange | a resumed connection's seal keys could come only from the kept key and the server's sid. Whoever later learns the kept key reads every resumed connection ever recorded: no forward secrecy |
| The client adds no randomness of its own | its half of the run is fixed by the server's |

Proposed, a resume of its own kind:

| Part | |
|---|---|
| The challenge | gains a second point, `Yr = yr·B` on ristretto255's base point, always, beside the code's point (or zero). One record, 89 bytes: kind, the server's uid, sid, the code's point, `Yr` |
| The response | `Yc = yc·B` and a tag: 97 bytes, as today's, with the point used |
| Both work out | `E = yc·Yr = yr·Yc`, and a transcript `T`: lv_cat of a label, the server's uid, the client's uid, sid, `Yr`, `Yc` |
| The tags | HMAC-SHA512 under the kept key, over a label naming the side and `T`. Both uids are in every tag, so a reflected or relabelled challenge cannot check: the class closed |
| The connection's secret | from the kept key, `E` and `T`. `E` dies with the connection, so a kept key learned later does not open a recorded one |
| Its cost | the serving device: one more scalar multiplication a `Tauth` (for `Yr`) and one at judging; the client: two. Pairing's equivalent measured 9.4 to 10.7 ms on the deck (M3), once a connection |
| Records | new kinds, never the old numbers reused: the challenge with both points, and this response. Kinds 1 and 3 are retired. A build before cannot open a session with a build after (K4) |

`Yr` is also what the parked venue design needed in a challenge with no code shown
([spec/ninep.md](spec/ninep.md#parked-a-venues-key-answering-the-challenge)): a later
response kind may sign over the same `T`, with no change to the challenge.

### The key schedule

One function, for a pairing and a resume alike. Its input is the exchange's secret
(CPace's ISK for a pairing; the resumed secret above) and a hash of the challenge and the
response; HKDF-SHA512 under labels of ours gives:

| Output | |
|---|---|
| The seal's two keys | client to server, server to client: 32 bytes each |
| The connection's binding | 32 bytes, never sent, never kept past the connection; handed to the host at `attach` for what is to be signed over a connection (a lock's command, when venue features return). This is `ninep-binding`'s idea; the branch is not merged, and is core's to delete once this lands |
| The kept key | unchanged: made by a pairing only, as today. A resume keeps it as it is (K6) |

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
| A library's objects sealed for the server (O31) | a key of their own; a second desktop may get it through a pairing, sealed under that connection. Its own design, after this |

### Its steps

| | Step | Shows it works | Needs |
|---|---|---|---|
| H0 | This plan, agreed with the deck's files session and the desktop (it changes what crosses the wire, so `zlktr-xz`'s coordinator is told), and K3 to K6 answered | their answers | |
| H1 | The resume of its own kind and the key schedule, in `pairing.zig`; the opening and the server machine on the new records, the old refused | vectors as data under `testdata/`, made by a tool under `tools/` that does not import this library; host tests: a resume between the machines, a reflected challenge and a relabelled one refused by the tags, the binding equal at both ends; the deck's 32-bit build | H0 |
| H2 | `seal.zig`: a record sealed and opened, the counts, the ends | RFC 8439's ChaCha20-Poly1305 vectors, and this format's own, as data; a record changed, cut, replayed or reordered refused | H0 |
| H3 | The link seals, both sides | a session sealed end to end between the two machines; unsealed bytes after the confirmation ending it; a page opened in place; a write's body sealed | H1, H2; M5 read |
| H4 | M5 on the unit, and M3 again with the resume's cost | the readings, written here | H2 |
| H5 | The deck and the desktop move to it together | their tests; a deck against the new `serve` | H3; their sessions |

### Asked of Colin, for O42

| | Question | Proposed |
|---|---|---|
| K3 | Does a resume make a fresh exchange (forward secrecy), at one more scalar multiplication a `Tauth` on a serving deck and about 10 ms a resume on the deck? | **yes** (Colin, 2026-11-29, in this session) |
| K4 | May pairing's records change (new kinds), so that a build before cannot open a session with a build after? | **yes**, nothing has shipped (Colin, 2026-11-29) |
| K5 | Once the seal exists, is an unsealed connection still allowed for development? | **no**: one system; tests seal too (Colin, 2026-11-29) |
| K6 | Is the kept key replaced at every resume? | **not now** (Colin, 2026-11-29): an end that loses the confirmation would hold a key the other has dropped, and a person would pair again |

### From the review

The desktop's session and the network line's ("9p and network code audit", which wrote the
link) read the plan on 2026-11-29; core's main session merged it.

| | Settled |
|---|---|
| Builds that differ | the newer end says so by name: a server given a retired response kind refuses `unsupported_version`; a client given a retired challenge kind fails `version`. An older end cannot be taught to say it, and sees a record of the wrong length, `malformed` |
| A record's bound | `msize + 20` by definition: `msize` stays the size 9P agrees, and the link adds the seal's 20 bytes to every buffer and frame limit itself, so no consumer passes them |
| Tracing | above the link only: a program's `--trace` logs each message as it is taken. No key is ever written out, which would be an unsealed mode by another name. `link.Server.peek` gives the opened message |
| `serve --code` | stays, for development only: a fixed code is not an unsealed mode |
| `--listen-any` | loses `--i-know-it-is-unsealed`, which has nothing left to guard |
| When each side changes | the client's link while its phase is still the opening's, at the opening's own "keys ready", since the attach and the auth fid's clunk are the opening's messages. The server's between two steps, after the step that answered the confirmation's read: a step takes one message, so there is no batch to split |
| The counts | a reply is sealed when it is queued to be sent (`ready`) or sent (`pending`), never at `complete`, which is not in the order replies are sent. The client seals in `pending`, which makes a message only when the last is wholly sent |
| Opening in place | the Inbox's view of a message lasts until `space` is next asked for, so a record is opened where it lies. A server's held request is opened into its slot's buffer, taking the copy's place; when every slot is held, the message is answered where it lies |
| A `Tversion` once sealed | ends the connection: the keys belong to the pairing a version would reset. A client wanting a new session opens a new connection. A departure from 9P, which lets a version reset a connection, said so in the spec |

## A play written back to the library it came from

Colin, 2026-12-04, relayed by the library session through core's main session: "each device
manage the library they are working with. If the controller has a 9p drive mounted and
playing files, the play count should be updated." So a deck playing a file it reads over 9P
from another device asks that device to count the play; the device holding the library does
the write, under its own rules. What the write is (the file's tags and every database that
holds the track, in one stated order) is the library plan's L15
([library-plan.md](library-plan.md#a-tracks-state-written-in-one-place)); this is how the
ask crosses. Reviewed on 2026-12-04 by the library session, the desktop's session and
`zlktr-xz`'s network line; what each settled is below. A proposal: nothing is built.

### What crosses

| | | Why |
|---|---|---|
| The line | `played <library> <play> file <version> <path>` on the holder's `ctl` ([spec/tree.md](spec/tree.md#ctl)): the library's uid as its directory names it, a uid the player makes for the play, the file's qid version as the player saw it at its open (decimal), and the path under the library's `audio/`, the rest of the line. `played <library> <play> track <uid>` for a player that loaded by a row; no deck does yet | the play, not a count: a count sent is lost when two decks play one track and doubled when a reply is lost. A play named by its uid is counted once however often it arrives. The version makes a file replaced since the play `unknown_item`, not a count against another file (the library session) |
| One command a write | a `Twrite` carrying more than one line, or a line split across writes, is `malformed`, never assembled | each answer is exactly one play (the desktop; the network line) |
| The path | given by core's parser as names and checked as a walk is: no empty name, no `.` or `..`, no name beginning with a dot, nothing outside the library's `audio/` | one check for every holder (the desktop) |
| What it is | **the count's path, not the history's**: a play that counted, by core's one rule of what counts (below), raising the track's count. The holder fills a play's device (the asker, from the pairing) and the time it heard of it; the rest of a play's fields (its session, its deck, its times, how long it was heard) stay empty until sync's records carry whole plays (the library session; the network line) | Colin's word is "simple dumb syncing" for now |
| A `ctl` command, not a write into the file | the holder does the write | no client rewrites another device's audio bytes, and the one write path stays the holder's |

### What the holder does

| | |
|---|---|
| Its order | the play committed in its database in one transaction, with the count; the `ctl` write answered then; the file's tag written after, at once where the holder's rule allows, later where it does not. The tag is always written as the library's count for that track, an absolute number, never "one more", so a tag write deferred, repeated or lost converges (the library session; L15) |
| When the tag may be written | two kinds (L15, from the desktop's rule narrowed by the library session). The counter's own bytes written over at the same length (digits that do not grow; a `PCNT`'s or `POPM`'s bytes): at any time, since nothing moves and a reader sees the old number or the new. Anything else (a number whose digits grow and push the frames after it, a counter added, a tag that grows, the file written whole) only once no connection holds the file open, and on a deck only while no load reads that drive: a player's offsets come from the header it read, and frames shifting inside a tag can be met by a deck walking them for its picture and text. A deck never rewrites a file whole |
| A library with no database | the play counted in the file's tag alone. The holder keeps the play uids it has counted in a bounded set while it runs, so a play asked again is counted once, but **asked again after the holder restarted, it is counted twice**: the price of a library with no rows (the library session) |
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
| What is lost | unanswered plays are in memory: a restart of the deck program loses them, and with session keys in memory a restart needs a person to pair again anyway. Colin, 2026-12-04: **lose them**; nothing is stored on the unit for them. The list's bound, and what gives way when it is full (the oldest, counted), are the deck's |
| What it keeps at a load | the holder's uid, the path under `audio/`, and the qid version its open gave (`Opened.version`) |
| What it needs first | **a rule of what a play is** (below), and core's client `write` |

### What counts as a play

Colin, 2026-12-04, in this session (K7): **a load counts once, after it has been heard for 30
seconds in total**, heard being the model's `heard_basis` (today the channel's fader not at
the bottom). Cueing and previewing on headphones do not count. One rule, in core beside
`model.Play` ([spec/model.md](spec/model.md)): its number in `constants.zig` and the test in
a function both a deck and a desktop call, so they count alike (the network line). Built with
P2. Where a device reads no mixer and so knows nothing of heard, 30 s of playing counts,
muted or not (Colin, 2026-12-04). The deck reads its channel faders' bottom stops
(`zlktr-xz`'s control map), so it can give "fader up" as its basis.

### Its steps

| | Step | Shows it works | Needs |
|---|---|---|---|
| P0 | This plan and `played` in [spec/tree.md](spec/tree.md#ctl), agreed with the library session, the desktop and the network line | their answers, 2026-12-04 | |
| P1 | The client's `write` (C5's first part): bytes at an offset on a file opened for writing, sent as `Twrite`s one after another, a short count asked on, the result the total | host tests against the server machine; the deck's 32-bit build; the consumers' tests against the branch | P0 |
| P2 | `played` parsed and checked, here, as a value both holders read; `not_kept` in `Refusal`, at the next number free in the sync group (162 is claimed by the library session's kept branch for `batch_too_large`), told to the library session; and what counts as a play (K7: 30 s heard) as a constant and a function beside `model.Play` | vectors as data; a line refused for each case; the rule's edges (29.999 s, 30 s, heard in parts) | P0 |
| P3a | The desktop as holder: `ctl` in what it serves, running L15's write, with its library | its own tests; a deck playing a file from the desktop over 9P, its count risen in the file's tag | P1, P2, L15, the desktop's library (the macOS plan) |
| P3b | A deck as holder: the tree's files served from its disk thread, a deck pairing with a deck, and the library's write on the deck | its own tests | P3a's pieces; the disk and library line ("Filesystem and cache abstraction layer"); not before a deck plays from a desktop |
| P4 | The deck as player: its lanes keeping the holder's uid, the path and the version, the rule of what counts, a play's three ops, its list | its tests; P3a's run | P1, P2 |

## Asked of Colin

| | Question | What is known | Proposed |
|---|---|---|---|
| K1 | May the first sessions run unsealed, on the bench and the emulator | answered, 2026-11-23, relayed by `zlktr-xz`'s coordinator, to whom Colin said it: unsealed sessions are allowed for now, without restriction, until the seal exists. Sealing is decided (O30) and not built, behind the handshake's rethink (O42) | what was proposed, a test's network only and a build option off in what ships, is not required. A program may still choose it |
| K2 | When the unit may be used to measure | answered, 2026-11-23: "the unit is available any time and may be used." It also answers the file-interface session's Y4. A run still reaches the unit through xzii-services, and the unit is one thing only one session holds at a time | the measures no longer wait on his word, only on the program that takes them. M3 needs no network and no far end (an opening and a page's `receive` against the server's machine in one process), so it can be the first run on the unit, before C3 |

| K7 | What counts as a play, for a count written back and for a deck's own: one rule beside `model.Play` | the deck records no play today; the model holds what was heard (`heard_ms`, `heard_basis`: the fader not at the bottom) | **answered** (Colin, 2026-12-04, in this session): heard for 30 s in total counts once; cueing and previewing do not. And unanswered plays are lost on a restart, not stored |