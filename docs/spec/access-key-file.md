# A drive's access key as a file

Status: Proposed.
Source: none yet.

The [key](device-keys.md#a-drives-access-key) of a drive and the desktop that it is tied to, as they lie on the drive, and what a desktop says to be written there.

## Implements

None: a tie has no definition yet.

## Interfaces

`.zlktr/access.key`, 136 bytes, integers little endian. One a drive.

| Bytes | Field |
|---|---|
| 8 | `ZLKTRKEY` |
| 2 | version, 1: Ed25519 and [the exchange](access-key-exchange.md) |
| 1 | the length of the desktop's name |
| 5 | zero |
| 8 | the desktop's uid |
| 8 | the library's uid on that desktop |
| 8 | the profile's uid, drawn by the desktop |
| 32 | the desktop's public key for this drive |
| 32 | the drive's private key, as its Ed25519 seed |
| 32 | the desktop's name, UTF-8, zeros after it: the most of `discovery.Name`. For the screen while the desktop is away |

### What `tie` says

81 bytes, integers little endian: the library's uid[8], the profile's[8], the desktop's public key for this drive[32],
the length of the desktop's name[1], the name[32], zeros after it. Its checks are the file's.

The desktop's uid is not in it: the player takes that from the challenge it checked.

It is read at each link. Over a tied drive's link only the name may differ from the file's, which is then written
again. Any other difference ends the link, is said, and changes nothing: else a desktop could move a tie with nobody
asked.

It is a file and not a column of `library.db` because a row is read by every reader of the
library and the player needs the key with no database open. It is the tie: nothing else on the drive says
that there is one.

## Behaviour

A drive with a key and no tie has zero in every field of the desktop's. Another length, mark or version, a byte set
where zero is due, a desktop's part that is neither whole nor all zero, or a name that is too long or not UTF-8,
is no access key: the drive plays and is not tied.

| | |
|---|---|
| Written | by the player, whole, by [the drive's rule](drive.md#what-a-drive-holds) and when [the drive can take a write](profile-files.md), so a request may wait for it: first the key, before the first request; then the desktop's part, which [`tie`](#what-tie-says) gives over the sealed link |
| Tied to another desktop | the key stays the drive's, and the old tie stands until the new one is whole: a request that comes to nothing costs no tie |
| A pull between the two | the drive has a key and no tie. A person asks again, and the desktop knows the key and offers the same profile |
| The drive has a key file that cannot be read as one | a person's asking replaces it, and never a mount |
| Read | by the same rule: the copy where it and `.ready` are there |
| Removed | when a person unties the drive on the player, after a yes: the file, its copy and `.ready` |
| In memory | the player wipes the key when the drive goes, and the bytes it read |
| Kept private | the file and its copy are never served, synced, logged or shown. Names beginning with a dot are already passed over by a server (`listing.hidden`); a server that serves anything from `.zlktr/` names what it serves, and never these |

exFAT has no permissions, so the file is readable on any computer the drive is put in, and a file removed may still be read from the space it left. The click, and invalidating, are what guard the library.

## Limits and budgets

136 bytes a drive, and its copy.

## How it is checked

By tests, written first:

- `tie` with each field but the name changed, over a tied drive's link: the link ends and the file is as it was.
- The file cut short at each length, with each fixed byte changed, with a desktop's part half zero, and with a name that is not UTF-8: no key, the drive plays.

## Open

None.
