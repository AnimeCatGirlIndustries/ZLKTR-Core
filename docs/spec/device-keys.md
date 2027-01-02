# Device keys and visit records

Proposed device data. Nothing of it is built.

## A library's key

A drive may carry its own public signing key. Its private half stays on the preparing desktop.

The public key occupies the library row with its algorithm number (Ed25519 is 1), and is at most 64 bytes. An act
that needs the key is refused by name where the library has none.

## A drive's access key

Proposed, not built. It is what ties a drive to a desktop ([profiles.md](profiles.md)): a key pair of the
drive's own, made in a player. With it a player that holds the drive asks for the desktop's library and this
profile's lists. **The key alone opens nothing: each connection waits until a person clicks Enable in the
desktop's application.** That is decided, as is that the drive only begins the handshake.

This is not the library's signing key above. That one is public and says whose library the
drive holds. This one is a secret on the drive, and whoever holds the drive, or a copy of it, can ask as it.

| Word | Means |
|---|---|
| Tie | what both sides keep for good: the drive its key and which desktop it is tied to, the desktop the drive's public key, its name and its profile |
| Request | a connection that has shown its key and waits for Enable |
| Grant | what one Enable gives: one drive, in one player, until the grant ends. It is in memory alone on both sides |

### From a drive put in to a link

| | A drive that is not tied | A tied drive |
|---|---|---|
| Who begins | a person on the player picks the desktop from those [found](discovery.md). While that page is up its rows keep their places: a new one comes at the end, and one that is gone stays, says so and takes nothing, so a press never lands on another than the one it was aimed at. Putting the drive in sends nothing | the player, when the drive's profile is chosen and its desktop is on the network |
| The key | is made in the player, if the drive has none, and written to it before anything is sent. Until [the drive can take it](profiles.md#what-is-on-the-drive) the player says that it waits for the drive, and leaving that page drops the request with nothing sent. A drive that cannot be written cannot be tied, and the player says so | is on the drive |
| Both screens show | six digits, the same on both | no digits: each end checks the other's signature |
| The person at the desktop | compares the digits and clicks Enable, for a new profile or for any it has. Beside one that has a drive it says that the old drive stops | clicks Enable, one click |
| The application then | says that it waits for a yes on the player, for at most 5 minutes from the click | is linked |
| The person at the player | says once, after the Enable, whether the desktop shows those digits. Only a yes goes on: the player then attaches | nothing |
| A no there, or no answer in those 5 minutes | the player closes the connection and ties nothing. The application, with nobody attached, keeps nothing of it and says that it ended at the player. Leaving the page is no answer: the drive's row says that it waits for a person | |
| Then | the desktop's entry stands from the attach, and only now does a profile's old drive stop. The player writes the tie to the drive, and the two are [synchronised](profiles.md#the-first-tie) | the two are synchronised |

Until Enable the player works from the drive's copy, as with the desktop away. Its drive's row says that it waits,
and for which desktop.

Both persons compare the first time because neither end knows the other yet. Without the one at the player, a
program on the network that calls itself by the desktop's name could enable itself and be tied to the drive. Where
the digits differ somebody may be between the two, who attaches to the desktop at once. The player cannot tell the
application so in a way it could believe, so the page after a no says to end the link and block it there as well.

The player asks with digits only when a person there presses for it, never again by itself, and says so when such a
request fails on its way: each one that fails unseen is a free try for whoever is between ([why C](#the-exchange)).

### How long an Enable lasts

That every connection is asked for is decided; what one connection is, is not. This is the working choice:

| | |
|---|---|
| A grant lasts | while the drive stays in that player, the player stays up and the application runs |
| The network is lost | for at most 10 minutes: the link is made again with no click. It is proved by the grant's own key, which only these two hold and only in memory, never by the drive's key. 10 minutes is a first value, to outlast a cable put back or a router's restart, and is not measured. It is counted on a clock that runs while the Mac sleeps (`.boot`) |
| After longer | the player asks again |
| It ends at once | when the drive is pulled or ejected, either side restarts, the player goes to standby, or a person ends it in the application. A player that ends one says so by [`end`](#what-a-grant-opens). After a pull the link it was made by [only finishes what it had begun](profiles.md#the-link) |
| A drive is pulled while its request waits | the request is withdrawn |
| Another profile is chosen | the grant stays, and its link too ([the link](profiles.md#the-link)), so going back needs no click |
| The same key asks while it has a grant | from the same player, where the link there was is gone: the request says that it asks again, as after a power cut, and its Enable takes the place of the grant there was. From another, or with that link alive: it says at which player the drive is linked now, since one of the two is a copy or was stolen. Either way the grant there was goes on until that Enable |
| Two copies of a drive in one player | are one key in one player, so one grant and one link serve both, each with its own list, until the last leaves |
| A grant with no tied drive | ends with the link's loss past the limit, at a restart of either side, or when a person ends it on either |

In a set this is one click for each drive put in. A DJ whose Mac is out of reach plays from the drive's copy,
and from the other files on the drive.

### The request in the application

| | |
|---|---|
| Shows, of a known drive | the name and the profile that the application itself has recorded, when it was last enabled, and the player's name, which is the player's own word. Apart from the new ones |
| Shows, of a new one | the drive's name and socket, the player's name and the digits. The names are the other side's word: cut to their most, with control characters removed. A known key whose drive has no tie yet, after a pull in the middle of the first, is shown so too |
| Says | what Enable gives: reading the whole library, and changing this profile's prepare playlist, and the library's playlists once they are served |
| Enable | answers that one request |
| Not now | ends it. The player says that it was not enabled, and asks again only when a person asks there or the drive is put in again. Beside asking again its page offers to tie the drive, since a desktop that lost its list can only refuse |
| Block | the key is remembered as blocked. It is refused at once from then on, and nothing is shown |
| Nobody answers | a known drive's request waits as long as the player's connection does, as the DJ may be far from the Mac. A new one's ends after 5 minutes, and a person on the player asks again |
| Places, of known drives | one request a key and player, 4 a key and 16 in all, first values. A copy that asks hides no other until the key's four places are taken: the application says how many players ask as this drive, and a person can block it. The player's uid is its own word, as is that it asks again |
| Places, of requests with digits | one an address and 4 in all, first values, a known key whose drive has no tie yet among them. **One that was given its digits keeps its place and its row for its 5 minutes, also when the one who asked has gone**, so no more than 4 digits are given in 5 minutes. Such a row says that the other side has gone, and its Enable is off. Not now or Block on it frees its place at once, as each is a person's click |
| No place | is `busy`, and is not shown. At a first tie the player then says that the application may still show an earlier request, to be dismissed there |
| Who takes whose | known requests, those with digits and the players that are linked each have places of their own. Four addresses can keep other new drives out for as long as they go on, and no known one. Who holds a copy of a key can take that key's four, and no other drive's. New keys cost nothing to make, so addresses and the total are counted |
| A switch | "Let new drives ask", on by default. Off, known drives still ask |

How it looks, that it takes no focus and that no key enables by default are Desktop's.

### What a grant opens

The attach is the usual one, with an empty `aname`, and the tree the usual tree
([tree-rest.md](tree-rest.md#interfaces)) with everything else left out of it.

| Of a desktop's tree | To a player, over a tied drive's grant |
|---|---|
| `device` | read: it is how a client learns the versions |
| `tie` | read: what the player writes to the drive ([the file](#the-file)) |
| `lib/` | holds the one library |
| That library's `info`, `library.db`, `audio/` | read |
| Its `query` | asked: a request is opened, written and its answer read on it alone |
| Its `lists/` | this profile's prepare playlist, read and [edited](profiles.md#an-edit); another profile's is in no listing. With the library's tables also its playlists, which are the library's and so other profiles' too |
| `events` | read, once it is built: that one of these lists moved, and nothing else |
| `ctl` | takes `played`, and `end`, by which the player ends the grant: no new open is taken, and the files that are open are read to their close. Every other command is refused `read_only` |
| Any other open that writes, one that empties or removes at its close, and every create, remove and wstat | refused `read_only` |
| Every other name (its `incoming/`, `state`, `settings`, `jobs`, another library) | `no_such_file`, and in no listing |

| | |
|---|---|
| An `aname` | the library's own uid is taken as [tree-rest.md](tree-rest.md#interfaces) has it; any other is refused `no_such_library` |
| The library is no longer served | the attach is refused `no_such_library` |
| A play | is reported as over any session, and is counted once by its uid ([plays.md](plays.md)) |
| A player with no tied drive | may ask for a desktop's library alone, by a key made for that run of the program and never stored. Both persons compare the digits each time. It opens the same, but for the prepare playlists and `tie` |
| A desktop that looks into a player | over a tied drive's grant opens a connection of its own, proved by the grant's key: [that drive at once, each other after a yes](profiles.md#a-yes-for-each-other-drive). With no tied drive there it asks as above, and is answered only while a person has the player's page for it open: else `busy`, and nothing comes up on the player's screen. The player gives digits once for each time that page is opened, and a request that ends or fails closes it with a word |
| Who is trusted | the drive, not the player: the player's uid and name are its own word, so a host ends nothing by them |

| Of a player's tree | To a desktop |
|---|---|
| `device` | read, with the sockets that have a drive, and for one it may not see nothing more |
| `lib/` | the drives it may see |
| Of such a drive: its folders and files, its `info`, its lists, its settings | read. Its lists are edited too |
| Its `query` | asked, once the player has the library |
| `events` | read, once it is built: that one of those lists moved, a drive came or left, or a yes was given or taken back |
| Everything else | as above: `read_only`, or `no_such_file` and in no listing |

### The code goes

Pairing by a typed code ([pairing.md](pairing.md)) is built, and is proposed to go when this is. With a click
for each connection it would be a second way in, which opens more and is not asked for. What it does for a player
with no tied drive, for a desktop that opens a player, and between two players is the request above with a key of
one run. It goes in the change that brings the request, so that there is never a build with neither. What is lost:
a code cannot be typed wrongly and pass, while digits can be clicked through without a look. What stays of it is
the resume, which is how a grant outlasts a lost network.

### The file

`.zlktr/access.key`, 136 bytes, integers little endian. One a drive.

| Bytes | Field |
|---|---|
| 8 | `ZLKTRKEY` |
| 2 | version, 1: Ed25519 and the exchange below |
| 1 | the length of the desktop's name |
| 5 | zero |
| 8 | the desktop's uid |
| 8 | the library's uid on that desktop |
| 8 | the profile's uid, drawn by the desktop |
| 32 | the desktop's public key for this drive |
| 32 | the drive's private key, as its Ed25519 seed |
| 32 | the desktop's name, UTF-8, zeros after it: the most of `discovery.Name`. For the screen while the desktop is away |

A drive with a key and no tie has zero in every field of the desktop's. Another length, mark or version, a byte set
where zero is due, a desktop's part that is neither whole nor all zero, or a name that is too long or not UTF-8,
is no access key: the drive plays and is not tied.

| | |
|---|---|
| Written | by the player, whole, by [the drive's rule](drive.md#what-a-drive-holds) and when [the drive can take a write](profiles.md#what-is-on-the-drive), so a request may wait for it: first the key, before the first request; then the desktop's part, which [`tie`](#what-tie-says) gives over the sealed link |
| Tied to another desktop | the key stays the drive's, and the old tie stands until the new one is whole: a request that comes to nothing costs no tie |
| A pull between the two | the drive has a key and no tie. A person asks again, and the desktop knows the key and offers the same profile |
| The drive has a key file that cannot be read as one | a person's asking replaces it, and never a mount |
| Read | by the same rule: the copy where it and `.ready` are there |
| Removed | when a person unties the drive on the player, after a yes: the file, its copy and `.ready` |
| In memory | the player wipes the key when the drive goes, and the bytes it read |
| Kept private | the file and its copy are never served, synced, logged or shown. Names beginning with a dot are already passed over by a server (`listing.hidden`); a server that serves anything from `.zlktr/` names what it serves, and never these |

#### What `tie` says

81 bytes, integers little endian: the library's uid[8], the profile's[8], the desktop's public key for this drive[32],
the length of the desktop's name[1], the name[32], zeros after it. Its checks are the file's.

The desktop's uid is not in it: the player takes that from the challenge it checked.

It is read at each link. Over a tied drive's link only the name may differ from the file's, which is then written
again. Any other difference ends the link, is said, and changes nothing: else a desktop could move a tie with nobody
asked.

It is a file and not a column of `library.db` because a row is read by every reader of the
library and the player needs the key with no database open. It is the tie: nothing else on the drive says
that there is one.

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

### The exchange

On the auth file, as a pairing and a resume are ([pairing.md](pairing.md)). The one that asks is the client.

| Step | Bytes |
|---|---|
| The challenge, from the server | as it stands, 89 bytes, and C[32] after it, 121 in all. N is 32 random bytes of this offer, so an offer takes 80 and not 48, and C the first 32 of SHA-512 over `zlktr 9P2000 commit`, sid and N |
| The request | kind 8[1], what is asked[1], socket[1], the player's name[32], the drive's[33], Yc[32], the asker's public key[32], signature[64]: 196 bytes. Yc is a fresh point on the base point, as a resume's. 33 bytes are the most of an exFAT volume's name. A name is UTF-8 with zeros after it and none in it, and a request with another is `malformed` |
| The opening of C | kind 9[1] N[32]: 33 bytes, read at once, for what is asked as 1 or 3, below. Both ends then have the digits |
| Waiting | kind 11[1]: the answer to a read while the person has not answered, given within 2 s. The asker then reads again. So a wait of any length is within the 5 s of an opening and the 10 s of silence that the programs hold a connection to, each counted from the last of these. A player whose own person has still to say that the digits agree reads the answer again in the same way, and gets the same one. Both ends seal from the message after the first kind 10, those reads included |
| The answer | kind 10[1] signature[64]: 65 bytes |
| An offer | takes one request. A second write to the auth fid is refused, whatever came of the first |

| What is asked | Number | The client's key | The server's signature |
|---|---|---|---|
| A first tie | 1 | the drive's | zero: nothing to check it by yet |
| A link for a tied drive | 2 | the drive's | by the desktop's key for this drive |
| A library, or a player's drives, with no tie | 3 | of this run, the drive's name and socket zero | zero |

| | |
|---|---|
| The transcript D | lv_cat of `zlktr 9P2000 request`, the client's uid of `Tauth` (8 bytes, little endian), the challenge's bytes, which hold the server's uid, and the request's before its signature |
| The client signs | the bytes of `zlktr 9P2000 request client`, then D |
| The server signs | the bytes of `zlktr 9P2000 request server`, then D |
| The signatures | Ed25519 as RFC 8032 has it, with no prehash and no context. A check refuses an encoding that is not canonical and a public key of small order |
| The digits | SHA-512 over `zlktr 9P2000 digits`, D and N; its first 8 bytes as a little endian number, its remainder by 1,000,000, written with all six digits |
| The seal's keys | the key schedule as it stands, its secret E = yr·Yc = yc·Yr alone, over the 121 bytes of the challenge and the 196 of the request |
| The grant's key | SHA-512 over `zlktr 9P2000 session`, E, and the SHA-512 over the challenge's bytes and the request's |
| A resume | names its grant, as one desktop may have granted two drives in one player: the first 8 bytes of SHA-512 over `zlktr 9P2000 grant` and the grant's key. Its response is kind 7[1], that name[8], Yc[32], tag[64]: 105 bytes in place of 97, the name in the transcript T after the two uids. A host is asked for a key by the name and not by the client's uid, and either end may be the one that connects |

**Why C.** Somebody between the two ends has a different E with each, so the digits differ. Without C they would see
Yr, and could try points Yc until the digits agreed, a million tries. With it each end's share is fixed before the
last random value is seen, so they have one chance in a million at each request that is given its N.

That holds only if such requests are few. They could finish with one end, so that its digits stand on its screen,
and then ask the other again and again, dropping each request whose digits do not fit: at 300 tries a second, one
in eleven within 5 minutes (worked out). So whoever serves gives few: a desktop 4 in 5 minutes, about one chance
in 20,000 over an hour of them, each a row that the person sees, and a player one for each opening of its page.
And whoever asks with digits does so once for each press of a person, and says when it failed.

The server works in this order, and stops at the first that fails: room under the limits, else `busy`, as is a
list it cannot read; the key not blocked, and known where a tied drive asks; the signature; Yc decoded and E
worked out, refused when it is the identity. Only then are N given and the person asked. Each refusal after the
first is `not_enabled`, one word, a person's "Not now" too. Who knows a drive's public key can still tell a
blocked key from a person's no, by how soon it comes. A failure spends the offer: another try needs another
`Tauth`.

The client refuses a Yr that does not decode or an E that is the identity before it sends anything, an N that is not
C's before it shows digits, and for a tied drive a signature that does not check: `impostor`. It goes on only when
the challenge gives the uid of the desktop it means. A refusal is not signed, so anyone answering at that
address could send one: the player never removes a tie for it and never writes it down.

### Who can do what

| A person who | Can |
|---|---|
| finds, steals or copies the drive | ask, on the desktop's network, and open nothing until somebody there clicks Enable. Once the drive is invalidated its key cannot even ask; but they can put a new key on it and ask as a new drive, under the name the person knows, with digits that no player of the person's shows. With a click given by mistake: read all the music and the database that the desktop serves; change, clear and delete this profile's prepare playlist, and the library's playlists once they are served; report plays; show the desktop false folders and titles. Not reach a file outside the served folders, change another profile's prepare playlist, a file, a tag or a setting. With no network: what is on the drive |
| listens | see the public key, both names, the drive's name and the player's uid, which cross before the seal, and so know the same drive again. Not the library, nor anything after the attach |
| records a connection and later gets the drive | not read the recording: E is gone |
| poses as the desktop | not complete it with a tied drive. At a first tie only if the person at the player says that the digits agree when they do not |
| poses as the player | not ask as a tied drive without its private key |
| reads the desktop's list | pose as the desktop to those drives, and not as a drive |
| writes to the drive | put there a tie to a desktop of their own. The player then asks that one, which enables itself: its library is shown, and it sees that drive, and another only after [a yes on the player's screen](profiles.md#a-yes-for-each-other-drive) |
| is on the network | raise requests, up to the limits. Each costs the desktop a signature's check and a multiplication, beside the one that a `Tauth` costs already |

### Who changes what

| | |
|---|---|
| Core | the file's name and size in `constants.drive`, its reader and writer; `files.whole` in a directory; C in the challenge; kinds 8 to 11 and the resume's name, with a response's length known by its kind; the digits; an opening that waits for a person; the refusal `not_enabled`, which is no word of [model.md](model.md#refusals) yet; grants in place of `Pairs`, and the resume that names one; `end` in `ctl`; when each side seals; `Peer.proved` with the public key, library, profile and grant; `tie` and the tree as such a session sees it. Then the code's removal |
| Desktop | the requests, Enable, Not now, Block and the limits; the stored list; invalidating; ending a grant; the connection to a player by a grant |
| The player | making a key and writing the file; picking a desktop; the digits and the wait on its screen; a grant's end with the drive; a person's untying |

### Tests it starts from

- Independent vectors: C, each signature, the digits with a leading zero among them, the seal's keys, the grant's
  key and its name.
- Every byte of the challenge and the request changed in turn: refused. An N that is not C's: no digits shown.
- An end in the middle, with a made random source: the digits of the two sides differ.
- A tied drive answered with a signature of zero, or by another key: `impostor`.
- Digits by the thousand from many keys and addresses, each dropped at once: no more than 4 in 5 minutes, and each
  leaves its row. At a player that asks: a request that
  fails after it was sent is said, and no second goes out by itself. At one that is asked: one N while its page is
  open, however often it is asked, and the page closes when the request ends.
- A row whose asker has gone: its Enable does nothing, and a person's Not now frees the place for the next.
- A second request on one offer: refused.
- An Enable, then a no at the player, no answer, and a pull: the desktop keeps nothing, and a profile's old drive
  still links.
- `tie` with each field but the name changed, over a tied drive's link: the link ends and the file is as it was.
- A request that waits for longer than an opening's and a silence's limits, answered: linked.
- Nothing is given before the click: an attach while the request waits, a resume by the drive's key, each refused.
- Each row of what such a session sees: read, asked, edited, `read_only`, or `no_such_file` and in no
  listing. A walk of `..` from the library reaches `lib/` and shows nothing more.
- Each way a grant ends, then a resume: refused. A network lost for less than the limit: resumed with no click. For
  longer: a request.
- A copy of the drive asks while the first has a grant: the first goes on, until the Enable.
- The same with two drives of one player granted by one desktop: each resumes its own.
- Not now, Block, no answer, and the limits at their most and one over, over many new keys from one address.
- An invalidation during a read, and between the answer and the attach: the session ends, or the attach is refused.
  The same with its save failed, then a stop: tried again, and the person told.
- A second program on the stored list, and a list that cannot be read: neither is written.
- A pull at each step of a first tie, and the drive put back: one entry at the desktop, one profile.
- The file cut short at each length, with each fixed byte changed, with a desktop's part half zero, and with a name
  that is not UTF-8: no key, the drive plays.

## A venue's visit

The desktop supplies a display record over the local network.

| Field | Is |
|---|---|
| `state` | a union: `pending` (asked, waiting for the visitor's word; a code shown only for a visitor with no drive), `active`, `ending`, `ended` with who ended it (`dj`, `deck`, `venue_admin`, `timeout`) |
| `venue` | the venue's name, at most 48 bytes |
| `label` | the controller's label, at most 32 bytes |
| `visitor` | the visitor's display name, at most 32 bytes |
| `left_s` | the time left, in seconds counted from the message: a deck has no clock |

Names are UTF-8 in NFC, checked by the desktop before it sends and enforced by the deck.

## Gaps

- The cost of a signature and a check on the unit is not measured. A resume's longest call
  read 6.9 ms without them, in a benchmark. A player that asks signs once and checks once at the most.
- Where the desktop keeps its private halves before it has a keychain it can use is Desktop's
  to settle.
- One drive, one desktop. Tied to a second, the drive's file names that one, and the first desktop's entry stays
  good for the drive's key, so for a copy of the old file, until a person invalidates it.
- A player holds one link to a desktop today. Two are specified ([the link](profiles.md#the-link)), and neither
  built nor measured.
- exFAT has no permissions, so the file is readable on any computer the drive is put in, and
  a file removed may still be read from the space it left. The click, and invalidating, are what guard the library.
- A forged refusal keeps a player from asking until the drive is put in again or a person asks.
- What a code opens today beyond the rows above (a desktop's `ctl` but for `played`, `settings`, `incoming/`, `jobs`)
  is given by no grant. Each needs a question of its own when it is built.

Visit handling is not designed, and neither is a venue that locks a deck's settings. Pairing gives
no right to lock them.
