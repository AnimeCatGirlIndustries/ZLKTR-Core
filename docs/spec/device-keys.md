# Library keys and visit records

Proposed device data. Only the key algorithm and field limits are implemented here.

## A library's key

A drive may carry its own public signing key. A private key stays on the preparing desktop.

The public key occupies the library row with its algorithm number. Enforce `constants.schema.sign_key_max_bytes` and refuse missing keys as `no_key` when a key is required.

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

Visit handling and enforcement of [venue settings](lock.md) are deferred.
