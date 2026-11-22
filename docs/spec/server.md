# The server, as far as this library is concerned

**Decisions recorded and requests received; nothing here is designed or in code.** From the
zlktr-server session on 2026-11-22, which relayed Colin's decisions given there. The
server is Phoenix/OTP, in `../zlktr-server`.

## Decided

| | |
|---|---|
| Who the server talks to | browsers and desktops only, over HTTPS and WebSocket. It speaks no 9P |
| A controller never reaches it | and does not need to. A venue runs a desktop, always on and always connected, which validates the venue's account, its devices and the rest; somebody who brought their own gear is not locked out; this can be enforced on the local network |
| 9P2000 | stays what devices speak to each other: on a local network, and inside a tunnel the server passes unread |
| What it keeps of a library | versioned objects it does not open: a snapshot and the change batches after it, ordered by one compare and swap on the library's head. A library's data stays out of the server's database. Colin did not say the server must be **unable** to read an object: whether objects are sealed is open ([open.md](../open.md), O31) |
| Its own database | accounts, devices, venues and keys, and no track |
| The website | opens and edits a library with **this library's code running in the page** |
| A unit's identity | the factory's serial number and Ethernet address, kept in the boot loader |
| Locking a controller | a desktop locks a controller by a handshake with a challenge shown on the unit, lasting the life of the desktop's token, which rotates monthly on a current account |
| Device limits | the number of certificates the server issues, one a device; one used by a second device is invalid |

Withdrawn with these: the server's own records, tree files, commands and refusal words,
which are its HTTP answers now; an Elixir codec held to this library's vectors.

## A library's key

Decided the same way: **a drive carries a public signing key, one a library in the wild.**
The key tells a device that this library's owner may try to authenticate, and, say, start
a session; the keys can be used to encrypt traffic; the server knows the set of keys with
their libraries; a key can be invalidated at any time, after which a new one is made.

| | |
|---|---|
| The private half | stays with the desktop that prepared the drive; never on the drive or the server |
| What the key allows | a deck to ask; the account's own word begins the session |
| Who judges a key | the server, online, asked by a desktop. A deck has no clock and no list, and judges nothing |
| Expiry | a key may carry one |
| Without a valid key | online sync is not tried until the device is connected again with a key valid at that time. The drive still plays |
| Where it sits on a drive | a value of the library's own row in its database: the key's bytes and a number naming its algorithm (`model.enums.KeyAlgorithm`; Ed25519 is the first). Written by the desktop, read by a deck at mount. Proposed by xzii's Library/Disk position and here alike |

A library that carries no key refuses what needs one as `no_key`.

## Asked of this library

| | Request | What it means here |
|---|---|---|
| 1 | A WebAssembly build of the database module with its SQLite, as a versioned artifact the website fetches and pins: open a library from bytes; the browser's queries for lists and a list's tracks; the writes a list edit needs (make, rename, move, add, remove, reorder, with sort keys and positions); export of the change since a point as a batch | a new target, `wasm32`, and an exported surface of plain functions over bytes. The type layer is checked for it now ([design.md](../design.md#builds)); the database module is step 9 of [plan.md](../plan.md), and this is its third consumer |
| 2 | A library's portable forms, which the server stores as bytes: a **snapshot**, a library's database with nothing that must not leave a computer (`root.host_ref`, a local library's volumes and paths); and a **change batch** | the batch is what sync's `changes` and `apply` already move ([wire.md](wire.md)); the snapshot is new, and making one is a function of the database module |
| 3 | Whether a snapshot's pages can be read on demand by range, so a browser's first visit is not the whole file | the module's open takes a VFS by name ([schema.md](schema.md#threads-and-files)), which is the seam for it; whether SQLite's pages over HTTP ranges are fast enough is **to measure** |

## Gaps

| Gap |
|---|
| Whether a library's objects are sealed before they leave a computer ([open.md](../open.md), O31). Unsealed, the server opens nothing but whoever operates its store could; sealed, the page needs a key, and pages cannot be read by range without more design |
| The page is then a writer of a library. "One writer a library" becomes "one writer at a time, by a compare and swap on the head"; a batch the page makes is merged by a desktop as a drive's is, and the page itself never merges. Not yet agreed with the desktop |
| A unit's identity as its serial number and Ethernet address, against `Uid` as 64 random bits, which is what a `device` row and a play's `device` hold today. Proposed to Colin by the server: only a value derived from the two is ever stored or sent, and they stay on the unit and its own network, which keeps xzii's rule. Undecided |
| What protects the tunnel between two devices that the server passes unread ([open.md](../open.md), O30) |
| `DeviceKind.server` and `LibraryKind.remote` were written for a server that was a device with a library of rows. Their numbers stay, as every stored number does; what `remote` means now (a library held as objects, opened in a page) is to restate once the forms are designed |
