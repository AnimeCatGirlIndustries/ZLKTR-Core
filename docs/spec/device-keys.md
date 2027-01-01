# Device keys and visit records

Proposed device data. Only the signing key's algorithm and field limits are implemented here.

## A library's key

A drive may carry its own public signing key. Its private half stays on the preparing desktop.

The public key occupies the library row with its algorithm number. Enforce `constants.schema.sign_key_max_bytes` and refuse missing keys as `no_key` when a key is required.

## A drive's access key

Proposed, not built. A person gives a drive access to one library on a desktop. A deck
holding that drive then opens the library with no code typed.

This is not the library's signing key above. That one is public, says whose library the
drive holds and opens nothing. This one is a secret on the drive, and whoever holds the
drive, or a copy of it, has what it opens.

### What it opens

The attach is the usual one, with an empty `aname`, and the tree the usual tree
([tree.md](tree.md#the-tree)) with everything else left out of it. So a client's paths are the
same however it was let in.

| Of the tree | Over such a session |
|---|---|
| `device` | read, as by any client: it is how a client learns the versions |
| `lib/` | holds the one library |
| That library's `info`, `library.db`, `audio/`, `analysis/` | read |
| Its `query` and `changes` | asked: a request is opened, written and its answer read on these two alone |
| Any other open that writes, one that empties or removes at its close, and every create, remove and wstat | refused `read_only` |
| Every other name (its `apply` and `incoming/`, `ctl`, `state`, `events`, `settings`, `jobs`, another library) | `no_such_file`, and in no listing |

| | |
|---|---|
| An `aname` | the library's own uid is taken as [tree.md](tree.md#the-tree) has it; any other is refused `no_such_library` |
| The library is no longer served | the attach is refused `no_such_library` |
| All of it | a desktop serves one library, made of every folder the person added. Giving access says so to the person |
| A play | of a track loaded over such a session is not reported: there is no `ctl`, and the deck keeps none for later. Plays it already holds for that desktop are not asked over such a session, since a holder with no `ctl` has them forgotten: they wait for one opened by a session key |
| Who is trusted | the drive, not the deck. The deck's uid in `Tauth` is its own word here, so a host keys, names and ends nothing by `Peer.client` when `proved` is the drive, and keeps no session key for it |

### Which key a deck uses

| When | The deck |
|---|---|
| It has a session key for the desktop | resumes with it, since it opens more |
| That is refused `not_paired` (the desktop was restarted, or forgot it) | tries the drive's key at once, on a new connection. It keeps the session key: a refusal is not authenticated, so anyone answering at that address could otherwise make it forget a pairing |
| It is paired while a drive's session is open | goes on with that session, and uses the session key at the next |
| The drive's key is refused `not_paired` | does not try it again until the drive is mounted anew |
| It is refused `busy` | tries again after its usual wait. A desktop that cannot read its list yet, its store of secrets still locked, answers so |
| It is paired with one desktop and holds a drive for another | is not settled ([Gaps](#gaps)) |
| The drive goes | forgets the key and ends a session opened with it. One opened by a session key stays. A track already whole in memory plays on |

### The file

`.zlktr/access.key`, 96 bytes, integers little endian. One a drive.

| Bytes | Field |
|---|---|
| 8 | `ZLKTRKEY` |
| 2 | version, 1: Ed25519 and the exchange below |
| 6 | zero |
| 8 | the desktop's uid |
| 8 | the library's uid on that desktop |
| 32 | the desktop's public key for this drive |
| 32 | the drive's private key, as its Ed25519 seed |

Another length, mark or version, or a byte set where zero is due, is no access key: the
drive plays and opens nothing.

| | |
|---|---|
| Written | by the desktop alone, whole, by [the drive's rule](drive.md#what-a-drive-holds). That rule is built for the volume's root; this file needs it in `.zlktr/` |
| Read | by the same rule: the copy where it and `.ready` are there. A deck never writes the file, so it does not finish a save that was cut; the desktop does when it next has the drive |
| A copy left with no `.ready` | holds the secret too. The desktop removes it when it next has the drive |
| Kept private | the file and its copy are never served, synced, logged or shown. Names beginning with a dot are already passed over by a server (`listing.hidden`); a server that serves anything from `.zlktr/` names what it serves, and never these |

It is a file and not a column of `library.db` because a row is read by every reader of the
library and the deck needs the key with no database open.

### What the desktop keeps

An entry for each drive given access: the drive's public key, the private half of the
desktop's key for that drive, the library's uid, a name for a person to know it by, and while
it is new, that it is `pending` and which entry it replaces. Both pairs are made when access is
given. The desktop never keeps the drive's private key.

| A person | Then |
|---|---|
| Gives a drive access | a pending entry is kept, then the file is written. Once the file is whole the entry is no longer pending. Preparing a drive does not do it unasked |
| Gives it again | the same, with new pairs, the pending entry naming the one whose key the drive's file holds. Once the file is whole the entry it replaces is dropped, with any other pending one that was to replace it. The person is told that every other copy of the drive stops |
| Takes access away | the entry, and a pending one that replaces it, are dropped. The drive need not be there. If one is there whose file or copy holds that entry's key, the file, the copy and `.ready` are removed; a file with another key is left |

Dropping an entry ends its open sessions at once. An attach looks the entry up again, under the
lock a removal takes, and is refused `not_paired` when it is gone: the response may have been
judged before the removal. So the host is given the drive's public key with the peer.

A pull, a write that fails, or the program's end can come between the entry and the file. What settles it is the
key seen in use, by a proof from a deck or in the drive's file when the desktop next has it:

| The key seen | Then |
|---|---|
| a pending entry's | the file was written: the entry is no longer pending, and the one it replaces is dropped |
| an entry's that a pending one is to replace | nothing: the drive seen may be a copy made before, a backup as well as a stolen one, and the drive that was given the new key may hold it. The pending entry stays, marked unfinished |
| none, or the file is missing or damaged | nothing. Both entries stay in the list, the pending one marked unfinished, for a person to take away or give again |

A pull can also leave the new key in the copy alone, with the drive still read by its old file. Who
reads that copy and proves the new key ends the old one, and the drive is then refused until
access is given again: it errs to the closed side.

Until it is settled the old key still opens the library, and the list says so. Access that is
given again to a drive whose file is missing or damaged replaces no entry: the old one stays in
the list for a person to take away.

Access ends only when a person takes it away. An expiry is not proposed: the desktop could
judge one, and a drive that stopped opening a library during a set is worse than an entry a
person has to remove.

### The proof

A third response on the auth file, beside the code's and the session key's
([ninep.md](ninep.md#pairing)). The challenge is unchanged. The deck connects only to the
desktop whose uid the file names, and goes on only when the challenge gives that uid.

| Step | Bytes |
|---|---|
| The response | kind 8[1] Yc[32] drive public key[32] signature[64]: 129 bytes. Yc is a fresh point on the base point, as a resume's |
| The confirmation | kind 9[1] signature[64]: 65 bytes |

| | |
|---|---|
| The transcript D | lv_cat of `zlktr 9P2000 drive`, the server's uid, the client's, sid, Yr, Yc, the desktop's public key, the drive's public key, the library's uid. A uid is 8 bytes, little endian |
| The drive signs | the bytes of `zlktr 9P2000 drive client`, then D |
| The desktop signs | the bytes of `zlktr 9P2000 drive server`, then D, with its key for this drive |
| The signatures | Ed25519 as RFC 8032 has it, with no prehash and no context. A check refuses an encoding that is not canonical and a public key of small order |
| The seal's keys | the key schedule as it stands, its secret E = yr·Yc = yc·Yr alone, over the 89 bytes of the challenge and the 129 of the response |
| A kept key | none is made. Each connection is proved by the drive |

The desktop works in this order, and stops at the first that fails: the entry of the public
key; the signature; Yc decoded and E worked out, refused when it is the identity; its own
signature. Each failure is `not_paired`, one word for all; a list it cannot read yet is `busy`,
before any of them. The time still differs: who knows a
drive's public key can tell whether it is listed. A failure also spends the offer: every later
read or write of that auth fid is `not_paired` until it is clunked, and another try needs
another `Tauth`. A removed entry is no entry.
The deck refuses a Yr that does not decode or an E that is the identity before it sends
anything, and a kind 9 that does not check is `impostor`, as a wrong confirmation is now.

Why signatures and not a token: the desktop's list then holds nothing that opens it as a
drive, the secret never crosses, and the deck knows the desktop is the one that gave the
access. Both points are signed, so an end in the middle cannot take the exchange over.

| A person who | Can |
|---|---|
| finds or copies the drive | read that library, on the desktop's network, until its access is taken away |
| listens | see the drive's public key and the deck's uid, which cross before the seal, and so know the same drive again. Not the library, nor anything after the attach |
| records a connection and later gets the drive | not read the recording: E is gone |
| poses as the desktop | not complete it. They are sent the drive's public key |
| reads the desktop's list | pose as the desktop to those drives, and not as a drive |
| writes to the drive | put there a file naming a desktop of their own. The deck then reads that one's library and plays its audio with no code. Whoever can write a drive can already put audio on it; here it comes over the network |
| knows a drive's public key | make the desktop check one signature for each `Tauth`, beside the multiplication a `Tauth` costs already |

### Who changes what

| | |
|---|---|
| Core | the file's name and size in `constants.drive`, its reader and writer; `files.whole` in a directory; kinds 8 and 9, with a response's length known by its kind; `Opening`'s third `Proof`; `Session.key` absent when none was made; `Peer.proved` with the drive's public key and library; the host's answer for the entry of a public key; the tree as such a session sees it |
| Desktop | giving and taking away access, the list and what settles a pending entry, the check at attach, ending sessions, its log's words for a peer that is a drive |
| The deck | the read at mount, the choice of desktop by the file's uid, the order of keys, the session's end with the drive, plays asked only over a session opened by a session key |

### Tests it starts from

- An independent vector for each signature and for the keys they give.
- Every field of D changed in turn: refused. A kind 9 from another key: `impostor`.
- A read and a second response after a failed kind 8: refused with no signature checked.
- Each row of what such a session sees: read, asked, `read_only`, or `no_such_file` and in no
  listing. A walk of `..` from the library reaches `lib/` and shows nothing more.
- After such a session, the deck's uid has no key at the desktop: a resume is refused. A
  paired deck's uid claimed by a drive's session ends and renames nothing of that deck's.
- Access taken away during a read, and between the response and the attach: the session ends,
  or the attach is refused.
- A pull at each step of giving access and of giving it again, then each row of what settles it.
  An old copy put in the desktop after a pull: the drive with the new key still opens the library.
- Access given twice over with a pull between: one entry is left.
- Plays held for a desktop that is then reached by the drive's key: still held.
- A session key refused: the drive's key is tried, and the session key is still held.
- The file cut short at each length, and with each fixed byte changed: no key, the drive plays.

## Pairing keys across a restart

Proposed, not built. Both ends hold session keys in memory alone, so a restart of either
means typing a code again. Each end keeps them in one file, of one form, and takes them back
at its start. What the exchange sends is unchanged.

### The file

Integers little endian. One a device, of `32 + 72 n + 32` bytes for `n` keys.

| Bytes | Field |
|---|---|
| 8 | `ZLKTRPRS` |
| 2 | version, 1 |
| 2 | `n`, the keys that follow, at most `constants.ninep.pairing.kept_most` (64), which `Pairs` is held to as well |
| 4 | zero |
| 8 | the uid of the device the file is for |
| 8 | zero |
| 72 each | a peer's uid[8] and its session key[64], the key kept longest ago first |
| 32 | SHA-256 of all the bytes before |

Core has the reader and the writer, over bytes. It opens, syncs and names nothing. The check
finds damage and not a forger: who can write the file can write its check.

| Read | Then |
|---|---|
| The file is not there | no keys, and nothing is said: a first start, or a device that never paired |
| `n` over the most, or another length than `n` gives, mark, version or device, a byte set where zero is due, a uid twice, or a check that fails | no keys at all, none taken from the part that reads. The program runs, says so once, and the next write replaces the file, if this run may write it (below) |
| It is there and cannot be read (no handle left, a permission, a fault of the disk) | no keys, said once with the file's name, so that a person can mend or remove it. The file may be good, so this run does not write it (below), and the next start reads it |
| More keys than the program has places for | the newest that fit |

The device's uid is in it because both uids are in every resume's proof. A file carried to another
device, or one left by an identity since replaced, opens nothing and would hold places.

### What `Pairs` gains

| Call | Does |
|---|---|
| all keys | gives each peer's uid and key, the key kept longest ago first |
| take back | at a start, before the device serves or connects: holds the keys given, in that order. The view is untouched, so no screen shows a pairing |
| a key's number | each keeping of a key has one, from a count that only goes up while the program runs (`turn` today, which is private). `keep`, and `keyFor` and `forServer` for a resume, give it with the key, and `server.Peer` carries it, so a connection holds the number of the key it was proved by |
| drop a peer | its key is forgotten, and the answer says whether one was held. The code shown is untouched |

### Writing it

| | |
|---|---|
| When | a pairing keeps a key, whether this end served or connected, and a person forgets a device. A resume changes nothing and writes nothing |
| What | always the whole of what `Pairs` holds at the moment of writing. Two changes close together may be one write, and an older state is never written after a newer |
| How | whole, beside itself, synced, renamed over the file, and the directory synced. The new file is readable by its user alone before a byte of it is written |
| Not at all | by a run whose own uid is not kept: settings that cannot be read or that hold no uid, and a first start whose save of its uid failed, give that run one of its own, and the file is the real device's. It reads none of it and never writes it. Nor by a run that could not read the file. Each pairing and each device forgotten is then a write that failed, and is not tried again |
| One program | a device's file has one program at a time, which holds a lock from before its read to its end. Two would each write the whole of what they hold, and bring back what the other forgot. The lock is on something never renamed or removed, a file of its own beside this one or the directory: each write puts a new file in this one's place, and a lock on the old one would stop nobody. It may cover more than this file. A second program runs as a run that may not write, and says so. A device is forgotten by the program that runs |
| A new file left by a cut write | holds keys: the next start that may write removes it |
| By whom | never the thread that answers the network. The pairing does not wait for it, and the two ends' writes are not one step: a power cut between leaves one end with the key, whose resume is refused, and a code pairs them again |
| At the program's end | a write asked for before the program is told to stop is finished before it ends, and one that failed is tried once more |
| Afterwards | the copy the writer held is wiped, as are the bytes read at a start once `Pairs` has them |
| It fails for a pairing | the key stands in memory, and the person is told the pairing will not outlast a restart |
| It fails for a device forgotten | the key is gone from memory and its sessions are ended, but the file still holds it, and a restart would bring it back. The person is told the device is not forgotten for good. The write is tried again at the next change, and when the person asks again, though no key is held then |

### Forgetting a device

| | |
|---|---|
| A person forgets one | the key is dropped, the file written, and every session with that device that was opened by a code or by a session key ends, whichever end opened it |
| An attach on its way | its key's number is looked up again under the lock a removal takes, and the attach is refused `not_paired` unless that very keeping stands. A key of that uid is not enough: the device may have been forgotten and paired anew while a connection proved by the old key waited, or have paired again with no Forget. So the number goes to the host with the peer |
| A connection this end opens | has its key's number looked up again once it is open, and is ended when that keeping is gone. The other end still holds the key, and would let it in |
| The other end | holds a dead key. Its resume is refused `not_paired` and a code pairs them again |
| A refused resume | never drops a key at the client. The refusal is not authenticated, so anyone answering at that address could otherwise make it forget. The client says a code is needed |
| A key that gives way for a newer | is gone from the file at that write. Its open sessions go on, as now, and the device stays in the person's list while one does, so that forgetting it still ends them |
| With time | nothing ends. A key is good until a person forgets the device or its place is taken |

### Where

| | |
|---|---|
| Desktop | a file of its own in the application's directory, beside `desktop.conf` and never in it. The store of secrets that Desktop's spec describes needs a signing team; until there is one this file is the answer |
| The deck | `/var/lib/config/pairs`, mode 0600, the new file beside it: the first use of the `config` volume, which the owner has still to agree to. The disk thread writes it, as it writes `deck.conf`: the network thread changes `Pairs`, marks it changed and wakes the disk thread, which copies the whole under a lock that covers the copy and no I/O. The write, both syncs and the rename go on its io_uring ring or to its helper thread, as `deck.conf`'s do, so slow flash delays the word that the key is kept and not a playing track. That lock is new work: `Pairs` is the network thread's alone today, and the disk thread has published copies of the keys, so a Forget publishes the list again. The deck asks whether the volume is mounted before it reads or writes, since the bare directory can be read, and written where the root is in memory: one that is not is a read and a write that failed |
| Never | on a drive |
| Its content | never served, synced, logged or traced, the new file beside it included. What is said of it is its name, a count and why it was refused |

### What it costs

| Who has | Can |
|---|---|
| a stolen deck | open the desktops it paired with, until each forgets it |
| a copy of the desktop's file, a backup of that computer included | open every deck it paired with, until each forgets it |
| a backup, put back | the keys forgotten since it was made |
| either of the first two | pose as the other end too, since a session key is the same at both. Recordings stay closed: a resume makes its own exchange |

Today a restart ends all of that. Afterwards only a person does, so the command to forget a
device comes with the file and not after it.

### Tests it starts from

- A file of no keys, of one, and of the most: written, read back in order, and byte for byte
  one made by hand from the table above.
- Cut at each length, each byte changed in turn, a uid twice, another device's: no key.
- More keys than places: the newest, and the next pairing takes the oldest one's place.
- Keys taken back, then a pairing of each end: the order of giving way is the same as with no
  restart.
- Both ends restarted: a resume with no code. One forgotten at either end: refused, and its
  open session ended.
- A device forgotten between its response and its attach: refused. The same with the device paired
  again before the attach, and with a pairing again and no Forget.
- A device forgotten while this end opens a connection to it: ended once open.
- A file that cannot be opened at a start, then a pairing and a Forget: the file is as it was, the person
  is told of both, and the next start has its keys.
- A Forget whose write failed, then a stop: tried again. A second program, started
  before the first has written and after: refused the lock, and does not write.
- A write that fails, for a pairing and for a device forgotten: what the person is told, and
  the file as it was.
- A power cut at each step of the write: the old keys or the new, never none.
- A start with settings that cannot be read, a pairing, then a good start: the old keys are there.
- A program told to stop just after a pairing: the key is in the file.

Not measured: whether a write to the unit's flash slows the other work of the same CPU.

## A venue's visit

The desktop supplies a display record over the local network.

| Field | Is |
|---|---|
| `state` | a union: `pending` (asked, waiting for the visitor's word; a code shown only for a visitor with no drive), `active`, `ending`, `ended` with who ended it (`dj`, `deck`, `venue_admin`, `timeout`) |
| `venue` | the venue's name, at most `constants.names.venue_max_bytes` |
| `label` | the controller's label, at most `constants.names.label_max_bytes` |
| `visitor` | the visitor's display name, at most `constants.names.label_max_bytes` |
| `left_s` | the time left, in seconds counted from the message: a deck has no clock |

Names are UTF-8 in NFC, checked by the desktop before it sends and enforced by the deck.

## Gaps

- The cost of a signature and a check on the deck is not measured. A resume's longest call
  read 6.9 ms without them, in a benchmark. The signature falls in the call that takes the
  challenge and the check in the one that takes the confirmation.
- Where the desktop keeps its private halves before it has a keychain it can use is Desktop's
  to settle.
- One drive, one desktop. A second desktop giving access replaces the first's file, and
  the first's entry stays good for a copy of the old one until a person takes it away.
- The deck reaches one desktop at a time. Which one is the deck's to specify when two drives
  name different desktops, and when a deck paired with one holds a drive for another. The
  second is a visitor's drive in a house deck, a main use of this: as the deck chooses today
  the drive's key would not be used.
- exFAT has no permissions, so the file is readable on any computer the drive is put in, and
  a file removed may still be read from the space it left. Taking access away is what ends a key.
- A forged `not_paired` keeps a deck from using the drive's key until the drive is put in again.

Visit handling and enforcement of [venue settings](lock.md) are deferred.
