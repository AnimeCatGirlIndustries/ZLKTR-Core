# A request to enable a drive

Status: Proposed.
Source: none yet.

A player asks in a [drive's](device-keys.md) name, and a person at the desktop answers. What the desktop shows of it, how many it holds, and what it keeps of each drive.

## Implements

None: a tie has no definition yet.

## Interfaces

None yet: the host is given [what was granted](grant.md) with the peer.

## Behaviour

### The request on the screen

| | |
|---|---|
| Shows, of a known drive | the name and the profile that the desktop itself has recorded, when it was last enabled, and the player's name, which is the player's own word. Apart from the new ones |
| Shows, of a new one | the drive's name and socket, the player's name and the digits. The names are the other side's word: cut to their most, with control characters removed. A known key whose drive has no tie yet, after a pull in the middle of the first, is shown so too |
| Says | what Enable gives: reading the whole library, and changing this profile's prepare playlist, and the library's playlists once they are served |
| Enable | answers that one request |
| Not now | ends it. The player says that it was not enabled, and asks again only when a person asks there or the drive is put in again. Beside asking again its page offers to tie the drive, since a desktop that lost its list can only refuse |
| Block | the key is remembered as blocked. It is refused at once from then on, and nothing is shown |
| Nobody answers | a known drive's request waits as long as the player's connection does, as the DJ may be far from the Mac. A new one's ends after 5 minutes, and a person on the player asks again |
| Places, of known drives | one request a key and player, 4 a key and 16 in all, first values. A copy that asks hides no other until the key's four places are taken: the desktop says how many players ask as this drive, and a person can block it. The player's uid is its own word, as is that it asks again |
| Places, of requests with digits | one an address and 4 in all, first values, a known key whose drive has no tie yet among them. **One that was given its digits keeps its place and its row for its 5 minutes, also when the one who asked has gone**, so no more than 4 digits are given in 5 minutes. Such a row says that the other side has gone, and its Enable is off. Not now or Block on it frees its place at once, as each is a person's click |
| No place | is `busy`, and is not shown. At a first tie the player then says that the desktop may still show an earlier request, to be dismissed there |
| Who takes whose | known requests, those with digits and the players that are linked each have places of their own. Four addresses can keep other new drives out for as long as they go on, and no known one. Who holds a copy of a key can take that key's four, and no other drive's. New keys cost nothing to make, so addresses and the total are counted |
| A switch | "Let new drives ask", on by default. Off, known drives still ask |

How it looks, that it takes no focus and that no key enables by default are Desktop's.

### What the desktop keeps

An entry for each drive: its public key, the private half of the desktop's key for that drive, the uids of the
library and the profile, a name for a person to know it by, and whether it is blocked. That an entry is there is
no permission. A new entry is saved before Enable is answered, and an Enable that cannot be saved is not given; it is
dropped if the player never attaches. For a known drive only the date of its last Enable is saved, and one that
cannot be does not stop it.

| A person | Then |
|---|---|
| Ends a grant | its sessions end at once, in the middle of a read too. The drive may ask again |
| Invalidates a drive, lost or stolen | its entry is blocked and its grant ends. The drive need not be there. That key is not asked about again, unless the person enables it in the list. The profile and its lists stay, and another drive can be enabled for them |
| Enables another drive for a profile that has one | once that drive's player has attached, the profile has the new drive and the old one's entry is blocked. The person was told that every copy of the old drive stops |

An attach looks the grant up again, under the lock that an end takes, and is refused `not_enabled` when it is gone.
So the host is given the grant with the peer.

| The stored list | |
|---|---|
| One program | holds it, under a lock taken before its read and kept to its end. The lock is on something never renamed or removed, since each write puts a new file in the list's place. A second program never writes it, and says so |
| Written | whole, beside itself, synced, renamed over the file, and the directory synced; readable by its user alone before a byte of it is written. A new file left by a cut write holds secrets, and the next start that may write removes it |
| It cannot be read | this run answers every request `busy`, tells the person, and never writes it: it may be good |
| An invalidation that could not be saved | stands in memory. The person is told that it is not for good, and the write is tried again at the next change, when the person asks again, and at the program's end |
| A backup put back | brings back drives invalidated since it was made. They can ask, and still open nothing without a click |
| The list is lost | a tied drive is refused, since the desktop cannot prove itself to it. A person ties it anew from the player, which joins its lists as at a first tie |
| Its content | never served, synced, logged or traced |

A copy of the drive has the same key, and the desktop cannot tell the two apart. Each asks for itself, and
invalidating ends both.

A drive is tied to one desktop. Tied to a second, the drive's file names that one, and the first desktop's entry stays good for the drive's key, so for a copy of the old file, until a person invalidates it.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| requests of known drives | one a key and player, 4 a key, 16 in all | a first value |
| requests with digits | one an address, 4 in all, each for 5 minutes | the counts are first values, which [the exchange](access-key-exchange.md#why-c) rests on. The time is a choice |

## How it is checked

By tests, written first:

- Digits by the thousand from many keys and addresses, each dropped at once: no more than 4 in 5 minutes, and each leaves its row. At a player that asks: a request that fails after it was sent is said, and no second goes out by itself. At one that is asked: one N while its page is open, however often it is asked, and the page closes when the request ends.
- A row whose asker has gone: its Enable does nothing, and a person's Not now frees the place for the next.
- Not now, Block, no answer, and the limits at their most and one over, over many new keys from one address.
- An invalidation during a read, and between the answer and the attach: the session ends, or the attach is refused. The same with its save failed, then a stop: tried again, and the person told.
- A second program on the stored list, and a list that cannot be read: neither is written.

## Open

| Open | Decides it |
|---|---|
| Where the desktop keeps its private halves before it has a keychain it can use | the desktop |
