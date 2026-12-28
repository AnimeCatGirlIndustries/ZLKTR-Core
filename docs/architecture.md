# Architecture

How the pieces of ZLKTR-Core fit, and how its main mechanisms work. Each section says
what a part does and why, and links to its specification for the exact rules. Where
something is unproven on the XDJ-XZ itself, the section says so.

## The shape of the library

ZLKTR-Core is shared by the deck program on the XDJ-XZ, the desktop program, and a web
page through a WebAssembly build. All three must agree on what a track, a library or a
device is, and on how two devices talk. So that agreement lives here, written once.

The library is two Zig modules.

- **`zlktr_core`** ([src/root.zig](../src/root.zig)) holds types and pure functions.
  It does no I/O, reads no clock, starts no thread, keeps no global state and allocates
  nothing the caller did not hand it. Every size is fixed when the program is compiled.
  It imports only Zig's standard library, so it builds for every target, freestanding
  ARM among them.
- **`zlktr_library`** ([src/library.zig](../src/library.zig)) is the library's database.
  It compiles SQLite in, so it is kept apart, and `src/root.zig` never reaches it.

One rule shapes almost every part: **the caller owns the effects**. A socket, a file, a
clock, a source of random bytes and a thread all belong to the program. Core's parts are
machines that are handed what happened (bytes arrived, the time is now this) and say what
to do next (send these bytes, wake at that time). The same machine then runs on the
deck's threads and in the desktop's tasks, and its tests need no network.

The rules are in [design.md](design.md). The numbers the formats fix are declared once,
in [src/constants.zig](../src/constants.zig) ([spec/constants.md](spec/constants.md)).

The deck's processor is a 32-bit ARM Cortex-A9 with no 64-bit atomics. So nothing in core
uses an atomic wider than 32 bits, and every change is built and tested as the deck's
32-bit program too ([design.md, Builds](design.md#builds)).

## Real-time primitives: `rt`

[src/rt/](../src/rt/), specified in [spec/realtime.md](spec/realtime.md).

The deck plays audio, so some of its threads must never wait. There are two ways one
thread hands another something here, and no third: a message goes through a **ring**,
and state is a **published value**. There is no lock.

Every operation on either takes a fixed number of steps, takes no memory, makes no
system call, never waits and never retries. Each value holds its own storage. It is
placed once, before the threads that use it start, and never moved. What goes in is
copied in and what comes out is copied out, so no thread holds a pointer into another's
data.

### The ring

`Ring(T, .{ .capacity, .element_bytes })` is a queue between exactly two threads: one
pushes and one pops.

- `push` returns false when the ring is full, and the item is dropped. Counting the drop
  is the caller's job.
- `pop` returns false when the ring is empty.
- Items come out in the order they went in. Nothing is reordered or duplicated, and
  nothing is lost except by a refused push.
- The capacity is a power of two. The element's size is written where the ring is
  declared and checked when the program is compiled, so a change to a message's size is
  seen at the declaration.
- The two counters and the items each sit on a cache line of their own, so the two
  threads do not fight over one line.

### The generation, and the published value

A **generation** ([src/rt/generation.zig](../src/rt/generation.zig)) is one 32-bit
counter that guards some data. It is odd while the data is being written and even when
it can be read. One thread writes, and any number may read.

- The writer calls `close` (the counter goes odd), writes the data, then `open` (even
  again).
- A reader calls `begin` to take the counter, copies what it wants, and calls `end` to ask
  whether the counter is still the same. If it moved, the copy may be torn and is thrown
  away.

A read is **one attempt**, never a retry loop. A reader with a real-time priority can
interrupt the writer halfway through a write on the same core. A retry there could not
succeed until the reader gave the core back, so it would spin for nothing. Instead the
reader keeps the last value it read and asks again on its next turn.

Two memory fences make this correct on ARM, which reorders loads and stores. The writer's
`close` is a read-modify-write with acquire ordering. The reader's `end` is a
read-modify-write with release ordering (an add of zero). A plain load or store would give
neither guarantee.

**`Published(T)`** ([src/rt/published.zig](../src/rt/published.zig)) is a value with a
generation: `publish` replaces it, and `read` copies it out or returns null.
**`PublishedList(T, capacity)`** does the same for up to `capacity` items with a count; a
list that is too long is refused, never cut short. A generation of zero means "never
published", and the counter skips zero when it wraps.

When a reader first looks a page up in a table and then reads the page, the generation
alone cannot prove the page still belongs to that table entry. `endNamed` takes the
reader's second look at the table entry as an argument, so that look always happens before
the check. The rule, and how a model check found the bug it prevents, are in
[spec/realtime.md, A table that names what a generation guards](spec/realtime.md#a-table-that-names-what-a-generation-guards).

**On hardware:** the ring's order test and the torn-read test passed on the emulator's
four cores and on the XDJ-XZ itself, beside the running deck program. Not yet run: the
exact case the single-attempt read exists for, a real-time reader interrupting the writer
on one core. The cost of the two fences on the Cortex-A9 is not measured.

## 9P between devices: `ninep`

[src/ninep/](../src/ninep/), specified in [spec/ninep.md](spec/ninep.md) with the rules
in [spec/wire.md](spec/wire.md). Devices share files and commands over
9P2000, Plan 9's file protocol, on TCP. The layers, from the bottom:

| Layer | File | Does |
|---|---|---|
| Codec | `protocol.zig`, `codec.zig`, `header.zig` | a whole message to bytes and back. Decoding gives a view into the bytes, never a copy. `header.zig` reads a message's length from its first four bytes and writes an `Rread`'s header alone, so a read's data are sent from where they lie |
| Pairing | `pairing.zig`, `pairs.zig` | proving two devices share a code a person typed, and the keys that come from it |
| Machines | `client.zig`, `opening.zig`, `server.zig` | one connection's state on each side |
| Tree | `tree.zig` | the places every device's tree is made of: their names, walks, stats and reads |
| Link | `link.zig` | a connection as one value: socket bytes on one side, a machine in the middle |
| Seal | `seal.zig` | each message encrypted and authenticated |

The codec is checked against messages recorded from plan9port's own `9p` client
([src/ninep/testdata/plan9port/](../src/ninep/testdata/plan9port/)).

### The client and its connection machine

[spec/ninep.md, The client machine](spec/ninep.md#the-client-machine).

The client machine (`client.zig`) is one connection of a 9P client after the session is
set up. The program hands it requests as values: open a path, read, read once, stat,
close. The machine turns each into the 9P messages it needs, and gives back results.

- `submit` records a request in a free slot and returns a token. It sends nothing.
- `send` writes the next message due into the caller's buffer.
- `receive` takes one whole message from the far end and may finish a request.
- `forget` gives a request up. `late` says the caller's deadline has passed: a read
  waiting on the far end is cancelled with a 9P flush, and a second deadline on that
  flush ends the session.

An open is several messages in turn (a walk for every sixteen path names, an open, a
stat), each sent only after the one before is answered. A read is asked on until its
buffer is full, so fewer bytes than asked always means the end of the file. Tables of open
files and outstanding requests are fixed in size when the program is compiled. When one is
full, `submit` says so by name and nothing is queued. Every call does a bounded amount of
work on one thread. There is no lock or atomic inside.

The **opening** (`opening.zig`) is a machine of its own that makes the session: it agrees
the protocol version, pairs or resumes (below), attaches to the far end's tree and closes
the authentication file. It is kept apart so the handshake can change without the client
changing.

The **server machine** (`server.zig`) is the other side. It serves a tree through a
`Host` type that the program chooses when it is compiled. A host may answer any request
later, with the token the machine gave it, so a slow read never blocks other requests.

### The link and its seal

[spec/ninep.md, The link](spec/ninep.md#the-link) and
[The seal](spec/ninep.md#the-seal).

Every program used to keep the same glue around the machines: gathering bytes into whole
messages, holding a message until it was sent, keeping a waiting request's buffers. The
**link** (`link.zig`) is that glue, written once. `link.Client` is the opening and then the
client machine; `link.Server` is the server machine with buffers for the requests its host
holds.

The program's loop is the same on both sides:

1. Receive bytes into `space()`, then say how many with `arrived(n)`.
2. Take what happened: `next()` on the client, `step(host)` on the server.
3. Send what `pending()` gives, then say how much went with `sent(n)`.

No call waits. What cannot be done yet is state in the link, never a call that has not
returned. A link is placed once and not moved, because a host that answers later writes
its reply where the link holds it.

Once pairing or a resume has checked, **every message both ways is sealed**, from the
attach on. The seal (`seal.zig`) puts each message in a record:

| Part | Size |
|---|---|
| Length | 4 bytes, little endian |
| Message | one whole 9P message, encrypted with ChaCha20-Poly1305 ([RFC 8439](https://www.rfc-editor.org/rfc/rfc8439)) |
| Tag | 16 bytes |

Each direction has its own key and its own count of records, and the count is the nonce.
So a record that is changed, cut, replayed, reordered or sealed under the other
direction's key does not open, and the connection ends. A version message after sealing
also ends the connection, which differs from plain 9P2000 (the keys belong to the pairing
a version would reset). There is no unsealed mode. The program never sees a record: it
hands over and is given plain messages, and the link adds the record's 20 bytes to its
own buffers.

**On hardware:** sealing or opening a 24 KiB page takes about 1.1 ms of one Cortex-A9 core
(22.5 MB/s), measured on the XDJ-XZ. Zig's ChaCha20-Poly1305 does not use the processor's
NEON unit. Sealed sessions have run between two desktop programs over loopback, and with
the deck's threads in the emulator. Check the consumer plans for physical pairing and recovery coverage. The readings are in
[ninep-plan.md, Readings](ninep-plan.md#readings).

## Pairing

[spec/ninep.md, Pairing](spec/ninep.md#pairing); the design and its reasons are in
[ninep-plan.md](ninep-plan.md#the-handshake-and-keying).

A device that serves files shows a six-digit code on its screen when a person asks it to.
The person types the code on the device that wants access. The code lasts a minute and
allows three wrong tries (`constants.ninep.pairing`).

The two devices run **CPace**, a password-authenticated key exchange
([draft-irtf-cfrg-cpace-21](https://datatracker.ietf.org/doc/draft-irtf-cfrg-cpace/)), over
ristretto255 with SHA-512, inside 9P's authentication file. Both reach the same key only
if they used the same code.

- Someone recording the exchange learns nothing to test guesses of the code against
  offline.
- Someone in the middle gets one guess per run, and each guess costs a try of the code.
- The server sends its confirmation only after the client's has checked. Otherwise anyone
  could collect a confirmation from each attempt and guess the code offline, at no cost.

A pairing leaves both sides holding a **kept key**. A later connection **resumes** with it
instead of a code. A resume makes a fresh exchange of its own, so a kept key stolen later
cannot decrypt connections recorded earlier. One key schedule (HKDF-SHA512) gives each
connection its two sealing keys and a binding value, for a pairing and a resume alike.

**What a server keeps** (`pairs.zig`) is the code on show, the kept keys by the client's
id, and what the screen draws. The server machine judges a response against a copy of the
code and reports the outcome. `Pairs` then spends a try, or uses the code up, under the
program's own lock. So two connections answering one code at once still get three tries
between them. The keys are in memory only: a restart of either device means pairing
again.

The test vectors come from separate Python implementations
([tools/resume_vectors.py](../tools/resume_vectors.py),
[tools/seal_vectors.py](../tools/seal_vectors.py)), checked against the published RFC
vectors first.

## Discovery: `mdns` and `discovery`

[spec/mdns.md](spec/mdns.md) and [spec/discovery.md](spec/discovery.md).

Devices find each other on the local network with multicast DNS
([RFC 6762](https://www.rfc-editor.org/rfc/rfc6762.html)) and DNS service discovery
([RFC 6763](https://www.rfc-editor.org/rfc/rfc6763.html)), under the service
`_zlktr._tcp`. A device announces a PTR, SRV and TXT record for itself, and an A record for
each IPv4 address and an AAAA record for each IPv6 address it can be reached at. The TXT
record carries its id, its kind (`deck` or `desktop`) and its display name. Multicast
carries no audio, library data, commands, codes or keys.

Two layers do this.

- **The codec** ([src/mdns.zig](../src/mdns.zig)) reads and writes bounded DNS messages
  with the record types above. A decoded value owns its bytes.
- **The machine** ([src/discovery.zig](../src/discovery.zig)) is one device's side on one
  network interface. The program gives it the time, the interface's addresses and each
  datagram received. The machine gives back datagrams to send and keeps a table of the
  devices it has heard until their records expire. `due()` says what is next and when, so
  one timer covers everything.

Names are made from the device's id, so no two devices on a link share one, and nothing is
probed for. A device keeps another only from a datagram that gives its whole chain of
records at once, as an answer to a question does. The full mDNS cache, conflict handling
and suppression rules are not built.

IPv6 rules for deck and desktop

- Each address family gets its own socket, with IPv6-only set explicitly.
- An IPv6 link-local address is reachable only on the interface it was heard on.
- A device connects over IPv4 first while IPv6 is unproven on the unit.
- A deck's IPv6 addresses are never made from its hardware address.

**On hardware:** IPv6 discovery has not been shown on a unit. Which programs run the
machine is tracked in [plan.md](plan.md), row 27.

## Settings: `settings` and `config_file`

[spec/settings.md](spec/settings.md) and [spec/config-file.md](spec/config-file.md).

A DJ's settings live in a text file at the root of the drive, `deck.conf`, which the deck
and the desktop both read and write. (Whether it should move into `.zlktr/` with the rest
is open: [spec/drive.md](spec/drive.md).) The two parts are kept apart.

- **The table** ([src/settings.zig](../src/settings.zig)) defines each setting once: its
  name (`group.key`), kind (integer, boolean or choice), default, scope (one value, or one
  for each deck) and class (the user's, or the system's). A new setting is a new line. A
  name is never reused for another meaning. A choice's options are only ever added at the
  end, and a test pins each one. Every value is 32 bits.
- **The codec** ([src/config_file.zig](../src/config_file.zig)) reads and writes the
  file's form, `group.key = value` one per line, over whatever table it is given when the
  program is compiled. A setting for one deck is written `deck1.group.key`. A setting
  the file does not name keeps its value from the base: the program's defaults, or the
  system's own file under a drive's. A file with one wrong line is refused whole,
  naming the line and the reason, because half a configuration is nobody's choice. A
  drive's file may set only the user's settings. The file is at most 16 KiB.

The test cases are hand-written files with what each should read as
([src/testdata/config_file.txt](../src/testdata/config_file.txt)).

## Everything else

These parts are specified, but not described here:

| Part | Specification |
|---|---|
| The data model, units and identities | [spec/model.md](spec/model.md), [spec/units.md](spec/units.md) |
| Audio headers, tags, and what identifies a file's audio | [spec/audio.md](spec/audio.md), [spec/tags.md](spec/tags.md), [spec/audio-key.md](spec/audio-key.md) |
| The resampler | [spec/sinc.md](spec/sinc.md) |
| The sort key for text | [spec/sort-key.md](spec/sort-key.md) |
| The library's database (its tables are a proposal, not agreed) | [spec/schema.md](spec/schema.md), [library-plan.md](library-plan.md) |

## How it is checked

Each change passes `zig fmt --check`, the tests on the host, a build for every target, and
the tests in the deck's 32-bit build, run in an ARMv7 container. Test vectors are made by
scripts in [tools/](../tools/), written apart from the Zig code, and every address and
serial number in them is made up ([design.md](design.md)).
