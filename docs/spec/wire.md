# Records, 9P and the device tree

**Outline; the codec is built ([ninep.md](ninep.md)), records and the tree's files are
not.** The tree is [tree.md](tree.md) and sync [sync.md](sync.md); this says the rules the
code keeps. Steps 5, 6 and 11 of [plan.md](../plan.md).

## Records

What a value or an answer in the tree holds: the model's types in a fixed layout.

| Rule | |
|---|---|
| Layout | little endian, fields in a stated order, no implied padding: a record's bytes are written field by field, never by copying a struct |
| Text | a `u16` length and UTF-8 bytes, as 9P's own strings |
| Optional | a presence byte, then the value |
| Enum | its stored number, in its tag's width |
| Growth | a record begins with its length (`u32`), so a reader skips what it does not know. A field may be added at a record's end and nowhere else: a reader of the older layout passes over it; a reader of the newer gives it its stated default when the record ends before it |
| Version | a type's layout is fixed by its test vectors; any change but a field added at the end is a new record kind, not an edit |
| Built | `src/record.zig` (the writer and reader); `model.device.Device`, the first record, with vectors in `src/testdata/device.txt` made by `tools/device_vectors.py` |

| The code | |
|---|---|
| Encode | into a caller's buffer: the bytes written, or `NoSpace`. No allocation |
| Decode | from a caller's buffer into a **view**: text fields are slices of that buffer, valid while it is. No allocation, no copy |
| Bound | one pass over the record; a length that runs past the buffer is `Malformed`, never followed |
| Unknown | an enum number this build does not know is reported, not guessed at |

What sync moves (`changes`, `apply`, `events`) crosses as records, never as the database's
pages: pages would tie sync to SQLite's file format, a page size and one writer's state.
Browsing is another matter: a reading deck takes another device's library as its whole
`library.db`, read as a file into a fixed reservation and opened read-only
([open.md](../open.md), O36). A drive already carries that file between devices, in the
form the schema module creates, so the wire gains nothing new. The serving side hands over
a consistent file: a deck reads it between its own commits, checked by SQLite's change
counter; a desktop under a read transaction or through the backup API.

## 9P2000

All thirteen requests of the original dialect and nothing added.

| Rule | |
|---|---|
| Shape | functions over whole messages: bytes in, a message out; a message in, bytes out |
| State | none between calls, and no tag or fid table in the codec: those are the caller's, of a capacity it fixes. `NOTAG` and `NOFID` are named constants |
| A header alone | a message's size, type and tag decode from its first 7 bytes, and an `Rread`'s or a `Twrite`'s count from its header, with no need for the payload to lie after them: a deck reads the header into its own buffer and the payload straight into its place |
| A header without its payload | a `Tread`'s, an `Rread`'s and a `Twrite`'s header encode alone: the payload is sent from where it already lies |
| The message size | the negotiated `msize` is an argument. A message that claims more is `Malformed` before anything more is read |
| Deadlines | the caller's. The codec states only that decoding a whole message is one bounded pass |
| I/O | none: the deck drives it from its ring, the desktop from `std.Io` |
| A reply's payload | a view into the caller's buffer: the codec copies nothing. The client machine takes whole messages and copies a `read`'s data into the buffer its request lent ([ninep.md](ninep.md)) |
| Sizes | `msize` is accepted between 32 KiB and the caller's own greatest; what a device asks for is its own (a deck 64 KiB, a desktop up to 1 MiB) |
| Errors | the reply's string is a `Refusal`'s word |
| Tested against | bytes recorded from an independent reference 9P2000 client and server, kept as vectors with their source named |
| Written by | the deck's 9P position, in a worktree and branch of its own, merged here: one codec for every program ([open.md](../open.md), O29) |

## The tree

One tree a device serves ([tree.md](tree.md)); three kinds of file (a value, a request,
bytes), with `ctl` and `events` beside them. A file sent to a library is committed one
way, `ctl commit <library> <name> <hash>`, which compares the hash and answers with a
refusal's word; the tree refuses `Twstat` (agreed by the desktop, 2026-11-22; the word is
to choose). The library holds the names, the records each file carries, the
requests' grammar and `ctl`'s commands, as data: a file is a row of a table, not a branch
in a server.

## Gaps

| Gap |
|---|
| No record's layout is defined; each comes with its vectors |
| The multicast discovery profile is drafted in [discovery.md](discovery.md); O35 and its implementation gaps remain open. Pairing is [ninep.md](ninep.md)'s |
| Every connection is sealed from `Tattach` on, a ChaCha20-Poly1305 record under keys from pairing or resume. Built beside the codec (`ninep/seal.zig`) and driven by the link: a record is sealed and opened in place ([ninep.md](ninep.md#the-seal)) |
