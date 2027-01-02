# Keys on a drive

Status: Proposed.
Source: none yet.

A drive may carry two keys: its library's, which is public and says whose library it holds, and its own access key, a secret that ties it to a desktop.

| Page | Has |
|---|---|
| This one | the two keys, a tie from the drive put in to the link, and how long an Enable lasts |
| [access-key-file.md](access-key-file.md) | the key and the tie as bytes on the drive |
| [enable.md](enable.md) | the request as the desktop shows it, its places, and what the desktop keeps |
| [access-key-exchange.md](access-key-exchange.md) | the bytes of the request and its answer |
| [grant.md](grant.md) | what a link opens, each way |

## Implements

None: a tie has no definition yet.

## Interfaces

### A library's key

A drive may carry its own public signing key. Its private half stays on the preparing desktop.

The public key occupies the library row with its algorithm number (Ed25519 is 1), and is at most 64 bytes. An act
that needs the key is refused by name where the library has none.

### A drive's access key

It is what ties a drive to a desktop ([tied-profile.md](tied-profile.md)): a key pair of the
drive's own, made in a player. With it a player that holds the drive asks for the desktop's library and this
profile's lists. Whoever holds the drive, or a copy of it, can ask as it.

Decided: the key alone opens nothing. Each connection waits until a person clicks Enable on the desktop, and the drive only begins the handshake. The rest here is a proposal.

| Word | Means |
|---|---|
| Tie | what both sides keep for good: the drive its key and which desktop it is tied to, the desktop the drive's public key, its name and its profile |
| Request | a connection that has shown its key and waits for Enable |
| Grant | what one Enable gives: one drive, in one player, until the grant ends. It is in memory alone on both sides |

## Behaviour

### From a drive put in to a link

| | A drive that is not tied | A tied drive |
|---|---|---|
| Who begins | a person on the player picks the desktop from those [found](discovery.md). While that page is up its rows keep their places: a new one comes at the end, and one that is gone stays, says so and takes nothing, so a press never lands on another than the one it was aimed at. Putting the drive in sends nothing | the player, when the drive's profile is chosen and its desktop is on the network |
| The key | is made in the player, if the drive has none, and written to it before anything is sent. Until [the drive can take it](profile-files.md) the player says that it waits for the drive, and leaving that page drops the request with nothing sent. A drive that cannot be written cannot be tied, and the player says so | is on the drive |
| Both screens show | six digits, the same on both | no digits: each end checks the other's signature |
| The person at the desktop | compares the digits and clicks Enable, for a new profile or for any it has. Beside one that has a drive it says that the old drive stops | clicks Enable, one click |
| The desktop then | says that it waits for a yes on the player, for at most 5 minutes from the click | is linked |
| The person at the player | says once, after the Enable, whether the desktop shows those digits. Only a yes goes on: the player then attaches | nothing |
| A no there, or no answer in those 5 minutes | the player closes the connection and ties nothing. The desktop, with nobody attached, keeps nothing of it and says that it ended at the player. Leaving the page is no answer: the drive's row says that it waits for a person | |
| Then | the desktop's entry stands from the attach, and only now does a profile's old drive stop. The player writes the tie to the drive, and the two are [synchronised](tied-profile.md#the-first-tie) | the two are synchronised |

Until Enable the player works from the drive's copy, as with the desktop away. Its drive's row says that it waits,
and for which desktop.

Both persons compare the first time because neither end knows the other yet. Without the one at the player, a
program on the network that calls itself by the desktop's name could enable itself and be tied to the drive. Where
the digits differ somebody may be between the two, who attaches to the desktop at once. The player cannot tell the
desktop so in a way it could believe, so the page after a no says to end the link and block it there as well.

The player asks with digits only when a person there presses for it, never again by itself, and says so when such a
request fails on its way: each one that fails unseen is a free try for whoever is between ([why C](access-key-exchange.md#why-c)).

### How long an Enable lasts

That every connection is asked for is decided; what one connection is, is not. This is the working choice:

| | |
|---|---|
| A grant lasts | while the drive stays in that player, the player stays up and the desktop's program runs |
| The network is lost | for at most 10 minutes: the link is made again with no click. It is proved by the grant's own key, which only these two hold and only in memory, never by the drive's key. 10 minutes is a first value, to outlast a cable put back or a router's restart, and is not measured. It is counted on a clock that runs while the Mac sleeps (`.boot`) |
| After longer | the player asks again |
| It ends at once | when the drive is pulled or ejected, either side restarts, the player goes to standby, or a person ends it on the desktop. A player that ends one says so by [`end`](grant.md). After a pull the link it was made by [only finishes what it had begun](tied-profile.md#the-link) |
| A drive is pulled while its request waits | the request is withdrawn |
| Another profile is chosen | the grant stays, and its link too ([the link](tied-profile.md#the-link)), so going back needs no click |
| The same key asks while it has a grant | from the same player, where the link there was is gone: the request says that it asks again, as after a power cut, and its Enable takes the place of the grant there was. From another, or with that link alive: it says at which player the drive is linked now, since one of the two is a copy or was stolen. Either way the grant there was goes on until that Enable |
| Two copies of a drive in one player | are one key in one player, so one grant and one link serve both, each with its own list, until the last leaves |
| A grant with no tied drive | ends with the link's loss past the limit, at a restart of either side, or when a person ends it on either |

In a set this is one click for each drive put in. A DJ whose Mac is out of reach plays from the drive's copy,
and from the other files on the drive.

### Who can do what

| A person who | Can |
|---|---|
| finds, steals or copies the drive | ask, on the desktop's network, and open nothing until somebody there clicks Enable. Once the drive is invalidated its key cannot even ask; but they can put a new key on it and ask as a new drive, under the name the person knows, with digits that no player of the person's shows. With a click given by mistake: read all the music and the database that the desktop serves; change, clear and delete this profile's prepare playlist, and the library's playlists once they are served; report plays; show the desktop false folders and titles. Not reach a file outside the served folders, change another profile's prepare playlist, a file, a tag or a setting. With no network: what is on the drive |
| listens | see the public key, both names, the drive's name and the player's uid, which cross before the seal, and so know the same drive again. Not the library, nor anything after the attach |
| records a connection and later gets the drive | not read the recording: the [secret](access-key-exchange.md#interfaces) it was sealed by is gone |
| poses as the desktop | not complete it with a tied drive. At a first tie only if the person at the player says that the digits agree when they do not |
| poses as the player | not ask as a tied drive without its private key |
| reads the desktop's list | pose as the desktop to those drives, and not as a drive |
| writes to the drive | put there a tie to a desktop of their own. The player then asks that one, which enables itself: its library is shown, and it sees that drive, and another only after [a yes on the player's screen](drives-served.md#a-yes-for-each-other-drive) |
| is on the network | raise requests, up to the limits. Each costs the desktop a signature's check and a multiplication, beside the one that a `Tauth` costs already |

### The code goes

Pairing by a typed code ([pairing.md](pairing.md)) is built, and is proposed to go when this is. With a click
for each connection it would be a second way in, which opens more and is not asked for. What it does for a player
with no tied drive, for a desktop that opens a player, and between two players is the request above with [a key of
one run](grant.md#behaviour). It goes in the change that brings the request, so that there is never a build with neither. What is lost:
a code cannot be typed wrongly and pass, while digits can be clicked through without a look. What stays of it is
the resume, which is how a grant outlasts a lost network.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| a yes at the player, after the Enable | 5 minutes | a choice |
| a network lost, with the grant kept | 10 minutes, to outlast a cable put back or a router's restart | a first value, not measured |

## How it is checked

By tests, written first:

- An Enable, then a no at the player, no answer, and a pull: the desktop keeps nothing, and a profile's old drive still links.
- Each way a grant ends, then a resume: refused. A network lost for less than the limit: resumed with no click. For longer: a request.
- A copy of the drive asks while the first has a grant: the first goes on, until the Enable.
- The same with two drives of one player granted by one desktop: each resumes its own.
- A pull at each step of a first tie, and the drive put back: one entry at the desktop, one profile.

## Open

| Open | Decides it |
|---|---|
| How long an Enable lasts | the owner: what is written here is the working choice |
| Whether the typed code goes | the owner, with the change that brings the request |
