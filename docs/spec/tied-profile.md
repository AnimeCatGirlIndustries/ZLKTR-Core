# A tied profile

Status: Proposed.
Source: none yet.

A drive and a desktop joined into one profile. The player works on the drive's copy, always: nothing waits for the link, and a deck never notices one that drops. How two machines' copies of a list are brought
together, which is built, is [list-tie.md](list-tie.md).

## Implements

None: profiles have no definition yet.

## Interfaces

| Word | Means |
|---|---|
| Tied | the drive has a [key](device-keys.md#a-drives-access-key) that one desktop knows, and the two are one profile. A tie is kept for good, and opens nothing by itself |
| Grant | what one click on Enable on the desktop gives: this drive, in this player, until [it ends](device-keys.md#how-long-an-enable-lasts) |
| Primary | of a tied profile, the desktop: its lists are the profile's, and the drive has a copy |

Decided:

| | |
|---|---|
| A tie | joins a drive and a desktop into one profile. The desktop is primary, and the drive is synchronised from it |
| The key | is on the drive and not in the player, is a key pair, and is invalidated if the drive is lost or stolen. An invalidated one is not even asked about |
| A drive that is put in | only starts the handshake. The person clicks Enable on the desktop, every time: after each pull and each restart, on any player |

The rest here is a proposal.

### What the interface is told

The holder of the profile publishes its number, whether it is tied, the desktop's name, whether
that is linked, lost and being resumed, waiting for Enable (at a first tie with its digits), waiting for a person
here, away or refusing, and whether changes wait for the drive. Also how the last tie that was asked for ended (refused, too many
asking, the link lost, a no at the player, out of time), until another is asked for, the drive is linked, or it leaves.

## Behaviour

### In each case

| Case | |
|---|---|
| Linked, by a [grant](device-keys.md#how-long-an-enable-lasts) | a change shows at once where it is made, and within about a second on the other side (a goal, not measured) |
| The desktop away, or its person has not clicked Enable | the copy serves in full, and is changed as ever |
| The desktop back | the player reads its list, puts its own changes on top, and sends them as edits, [one at a time and in order](list-tie.md#in-order) |
| An answer is lost | [what was sent is kept](list-tie.md#an-answer-that-is-lost). It is on the drive only after the next write: if the power goes before that, a change made again with the desktop away can lose to the one that was sent |
| The drive in the Mac | the desktop does the player's part for it: it reads the drive's file, puts its changes on top of a copy of its own list, which also settles an answer that was lost, asks what is owed, applies each edit to its own list (after one that is refused, the changes are put on top of a new copy first), saves that, and only then writes the copy. Its own list is changed by edits alone: the list with changes on top is never kept as the desktop's. It knows the drive by its key file, and no Enable is asked for, as the drive is at the desktop itself. A drive that is blocked there is neither read for its lists nor written, and the desktop says so |
| A copy of the drive | is the same profile, and each has its own last-taken list. In two players one is linked and the other works as with the desktop away; in one player both are linked |
| A revision the desktop does not know: its data was lost, or put back from a backup, or it let the id go | the two lists are [joined](list-tie.md#both-sides-changed). A track removed before may be back |
| The tie ends | the drive keeps its last copy and is a drive alone |

Of values other than a list's entries:

| Both sides changed | Then |
|---|---|
| a playlist, deleted on one side and changed on the other | it stays, as changed |
| the selected playlist, or the place | the desktop's stands. It is used when the browser is next opened, and never moves an open one |

Additions that do not fit are refused, each by itself, as are files that the desktop does not serve. They leave the player's list as well, or they would be sent for ever: the player says how many, and the desktop keeps
their names for a person to see.

### The first tie

| | |
|---|---|
| The prepare playlist, the place | the desktop has none for this drive, so the drive's become its own |
| A playlist that both have, by its uid, and that differs | the desktop's stands, and the drive's is kept beside it under the drive's name and a uid of its own. All others are added |
| An entry for a track on the drive | goes on naming it |
| The profile | is a new one, or one the desktop has whose drive is gone: the person says which at Enable. With one it has, the lists are joined as [above](#in-each-case), and nothing is removed |
| A drive tied to another desktop | a person is asked on the player. With no answer nothing changes |

### What is synchronised

| | |
|---|---|
| The prepare playlist, the selected playlist, the place | both ways, and compared whole at each link |
| The other playlists | the same, once a library has [tables](tables.md#to-settle-before-the-tables-are-fixed) |
| [Samplers](samplers.md#a-tied-profile) | both ways, by the lists' rule |
| The tracks' rows | from the desktop, with the library |
| Plays | to the desktop ([plays.md](plays.md)) |
| Audio files | never. The desktop shows which listed tracks are on no drive, and a person copies what they want to play without it |
| Settings and look | never |

### The link

| | |
|---|---|
| Which | a tied drive's, to its desktop. It is asked for when that drive's profile is chosen |
| Held | from Enable for as long as the drive is in the player, whichever profile is chosen, so that choosing between two asks for no click. Two at the most: a third tied drive works from its copy, and the screen says so. A player holds only one so far; two are not measured |
| The drive is pulled | the drive's key and the grant's are wiped at once. The link stays for the reads that had begun and nothing else: no new load, no edit. A track only read ahead has not begun: it is let go, and its entry opened again as any [load](track-open.md). The desktop is told. It closes when each such track is whole in memory or let go. If it drops, it is not made again |
| The grant is ended, or the drive invalidated, at the desktop | the link ends at once, in the middle of a read too. The track plays on as far as it is in memory |
| The desktop refuses | the screen says so, and the profile goes on as with the desktop away. A refusal is not signed, so the player neither removes the tie nor writes the refusal down. It asks again when the drive is put in again, the player starts, or a person asks |
| A person unties the drive on the player | after a yes, the key and its copy are removed from the drive |

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| revisions that a desktop remembers of a list | the ids of the last 65,536, 1 MiB, so that a copy which lay in a drawer for a year is still known and brings nothing old back | a first value |
| links | two | not measured: a player holds only one so far |

## How it is checked

By tests, written first. In the player's program, with made drives and a made desktop: a link dropped at each step of an edit; a pull between the desktop's save and the drive's; a player stopped with changes waiting, and started with the desktop back; two copies of a drive; a drive that cannot be written. A drive put in with its desktop there: nothing of the library before Enable, and the copy serves meanwhile.

## Open

None.
