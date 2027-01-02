# The rest of the tree

Status: Proposed.
Source: none yet.

What is to join [the places that are built](tree.md): a machine's state and its events, its settings, its
library to browse and ask, its lists, and files sent to it.

## Implements

None. The definitions are to be written with it
([a player and a desktop](../../../docs/specs/README.md#a-player-and-a-desktop)).

## Interfaces

```
/
  state                  a value    the machine's state (device-state.md)
  events                 a stream   what has happened since the last read; with nothing, the read waits
  settings               bytes      the settings in force as a configuration file; a write stages one
  tie                    a value    what a tied drive keeps of this desktop (device-keys.md)
  jobs                   a value    a record a job: its kind, its state (waiting, running, done, failed), done and to do, its first error
  lib/<library>/
    info                 a value    the library's state (device-state.md)
    library.db           bytes      its database, read whole
    store                bytes      the tracks' store that the database names now (store.md)
    waveforms.small      bytes      the browser's waveforms that go with it (waveform-sizes.md)
    query                a request  rows, a track, lists, sessions, plays
    lists/<list>         a value    a list whole, with its revision (profiles.md)
    lists/edit           a request  an edit of one, and its answer (profiles.md)
    incoming/<name>      bytes      files on their way to this library
```

### Three kinds of file

| Kind | Used by |
|---|---|
| A value | reading it whole, from offset 0 |
| A request | opening it, writing one request, reading the answer on the same fid and letting it go. Each open is its own conversation |
| Bytes | reading and writing at an offset. `library.db`, `store` and `waveforms.small` are read only |

`ctl` and `events` are neither. A value and an answer hold [records](records.md), and commands and settings
are text, one a line.

### Commands

To join [`played`](ctl.md):

| Command | Does |
|---|---|
| `load <deck> <library> <track>` | a load as from the deck's own screen. It succeeds once the file is open; that it is ready comes as an event. [What refuses it](device-state.md#a-remote-command) |
| `unload <deck>` | takes the track off |
| `preview <deck> <library> <track> <frame>` | plays it on the deck's utility lane. Refused `heard` on a deck that is heard |
| `eject <library>` | its decks unloaded, its writes done, its drive let go; succeeds when it may be pulled |
| `scan <library>` | a desktop's job. A player refuses it |
| `commit <library> <name> <hash>` | a file in `incoming/` is whole. Given on the connection that wrote it |
| `cancel <job>` | |
| `clock <ms>` | the time of day, from a machine that has a clock: the player dates its session from it |
| `end` | the player ends [the grant](device-keys.md#what-a-grant-opens) that this session is by |

None plays, cues or moves a deck: transport stays in the DJ's hands at the unit.

### Questions of a library

A line of text, answered by records.

| Request | Answer |
|---|---|
| `rows list=<uid> sort=<column> [desc] [hide=played,explicit,not_clean,live,not_live] [after=<cursor>] [limit=<n>] [q=<text>]` | a screen of rows, the last key looked at, and whether the range ended. No offsets and no totals |
| `track <uid>` | the track, its files, points, tags and notes, and its song's other tracks |
| `lists` | folders, playlists and filters |
| `sessions [after=<cursor>]` | sessions, the newest first |
| `plays session=<uid>`, `plays track=<uid>` | plays in order, each with its timing |

`hide` is what the DJ [has switched off](tables.md#hiding), and `q` is found as
[a search on the deck](tracks.md#what-is-typed) finds it. One not UTF-8, or over 64 bytes, is refused.

## Behaviour

### Events

A read gives all since that fid's last read:

| Event | Says |
|---|---|
| `library` | it appeared, is being scanned and how far, is ready, is read only, was refused or is gone; and its revision |
| `deck` | what a deck is doing |
| `play` | one began, or ended |
| `job` | how far one is |
| `fault` | one was raised, or cleared |
| `settings` | they changed |

A reader too far behind is sent `resync` and reads `state` again. A deck's state is sent at most once a
frame and only when it changed, and its position a few times a second while it plays.

### On the player

- The server has a thread of its own. It hands a chunk to write and a file to read to the disk thread,
  and a question to [the library's](schema.md#the-thread-that-calls-it): a stick's files and its database
  have one owner each.
- `load`, `unload` and `preview` go where the same act from the screen goes
  ([a remote command](device-state.md#a-remote-command)).
- A question is bounded as the browser's own are, with a cap on the rows looked at. So a screen may come
  back short, with the cursor to go on from. One that would starve a playing deck is `busy`.
- `library.db` is read whole between the library's own commits, checked by SQLite's change counter; on a
  desktop under a read transaction or by the backup API. A player opens it read-only.
- `clock` sets no system clock.

### Files sent to a library

1. The sender makes `lib/<library>/incoming/<name>` and writes it in order. The holder writes it in the
   drive's own `incoming/`, so that it can be renamed into place.
2. `commit` names it with its hash. The holder compares, syncs and renames. A mismatch is refused, and the
   file is gone. It answers once synced, which may take as long as a set, so its reader sets no deadline.
3. Only then is a row written that names it.

- No file's stat is changed: a `Twstat` is refused everywhere.
- A chunk is no larger than a message. A write is answered once the disk thread has it: the sender is paced
  by the stick. One chunk is
  in its hands at a time, between page reads.
- Nothing is written while a deck holds audio of that stick.
- The hash is made as the bytes are written.
- What a lost connection or a pulled stick leaves in `incoming/` is removed at the next mount. A sending
  cut short begins again at the first file not committed.

## Limits and budgets

None yet: what a question costs behind a playing deck, and a file written to a stick over the network
while decks play, are to be read on the unit.

## How it is checked

Not built.

## Open

| Open | Settled by |
|---|---|
| The layout of each file's record | the record, with its vectors |
| The words for a hash that does not match, and for a `Twstat` refused | the first that is built |
| Whether a load from the network needs a person's yes at the deck | the owner |
| How rows cross with the files | [two libraries kept alike](library.md#7-two-libraries-kept-alike) |
| `<name>` is a path in the library, and a `Tcreate` makes one name in one directory: the path made one name, or its folders made first | Desktop and XZ, before files are sent |
| A drive with no library, in `eject` and `scan` | the same: its socket is to name it |
| How what is kept beside the database is read from another machine | [library.md](library.md#6-what-is-kept-beside-the-database) |
| A version of the tree's own | the first client that must refuse one |
