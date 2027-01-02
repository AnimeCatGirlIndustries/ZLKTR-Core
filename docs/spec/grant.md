# What a grant opens

Status: Proposed.
Source: none yet.

The files that a [drive's link](device-keys.md) reaches on a desktop, and that a desktop's link reaches on a player.

## Implements

None: a tie has no definition yet.

## Interfaces

The attach is the usual one, with an empty `aname`, and the tree the usual tree
([tree-rest.md](tree-rest.md#interfaces)) with everything else left out of it.

## Behaviour

| Of a desktop's tree | To a player, over a tied drive's grant |
|---|---|
| `device` | read: it is how a client learns the versions |
| `tie` | read: what the player writes to the drive ([the file](access-key-file.md)) |
| `lib/` | holds the one library |
| That library's `info`, `library.db`, `audio/` | read |
| Its `query` | asked: a request is opened, written and its answer read on it alone |
| Its `lists/` | this profile's prepare playlist, read and [edited](list-edit.md); another profile's is in no listing. With the library's tables also its playlists, which are the library's and so other profiles' too |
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
| A desktop that looks into a player | over a tied drive's grant opens a connection of its own, proved by the grant's key: [that drive at once, each other after a yes](drives-served.md#a-yes-for-each-other-drive). With no tied drive there it asks as above, and is answered only while a person has the player's page for it open: else `busy`, and nothing comes up on the player's screen. The player gives digits once for each time that page is opened, and a request that ends or fails closes it with a word |
| Who is trusted | the drive, not the player: the player's uid and name are its own word, so a host ends nothing by them |

| Of a player's tree | To a desktop |
|---|---|
| `device` | read, with the sockets that have a drive, and for one it may not see nothing more |
| `lib/` | the drives it may see |
| Of such a drive: its folders and files, its `info`, its lists, its settings | read. Its lists are edited too |
| Its `query` | asked, once the player has the library |
| `events` | read, once it is built: that one of those lists moved, a drive came or left, or a yes was given or taken back |
| Everything else | as above: `read_only`, or `no_such_file` and in no listing |

## Limits and budgets

None.

## How it is checked

By tests, written first:

- Nothing is given before the click: an attach while the request waits, a resume by the drive's key, each refused.
- Each row of what such a session sees: read, asked, edited, `read_only`, or `no_such_file` and in no listing. A walk of `..` from the library reaches `lib/` and shows nothing more.

## Open

| Open | Decides it |
|---|---|
| Each thing that a typed code opens beyond the rows above: a desktop's `ctl` but for `played`, `settings`, `incoming/`, `jobs` | a question of its own, when it is built. No grant gives it |
