# Why something was refused

Status: Built.
Source: `src/refusal.zig`.

One closed set of reasons for what is asked of a machine's files, drives, libraries and connections, and refused. A reason is a word, and the same word
is what a log's line says and what 9P's `error` carries, so the two ends of a connection say one thing.

## Implements

| Definition | Here |
|---|---|
| spec:audio/files-that-play | the reasons of a file's format |

## Interfaces

| Call | Is |
|---|---|
| `Refusal` | the set, each with its number |
| `word()` | its tag's name, lower case |
| `capitals(out)` | the word as a screen writes it: in capitals, its parts spaced, `NOT MOUNTED` |
| `fromWord(text)` | the reason a word names. None for a word that is not known, as a newer machine's may be |
| `max_word_bytes` | the longest word, for a caller's buffer |

| Numbers from | Group | Said by |
|---:|---|---|
| 1 | a file and its place | whoever loads a track. `no_stick` comes of no error: the drive or the desktop is not there |
| 32 | a file's format | the same |
| 64 | what a machine has room for | the same, and a server |
| 96 | an action asked of a deck from elsewhere | `unknown_item`: a desktop, of a play of a file that it has not, and a player's loader. `locked`, `heard` and `no_such_deck` are said by nothing yet: they are kept for [a remote command](device-state.md#a-remote-command), which is proposed |
| 128 | a library, and the drive it is on | a desktop's server, and a player for what is in its sockets |
| 160 | a transfer | a server |
| 192 | 9P itself | [the client](ninep-client.md) and [the server](ninep-server.md) |

A socket's drive has three: `not_exfat`, whose first sector is another file system's, an encrypted volume's or nothing's;
`unreadable`, whose first sector could not be read; `not_mounted`, which holds exFAT and could not be mounted. Of a library `unreadable` is that a file of its own cannot be read or is damaged.

## Behaviour

- A case is here when a program says it, but for `locked`, `heard` and `no_such_deck`. One that no program says any more is taken out, and its number is not used again.
  Numbers are stated and never changed.
- An error becomes a refusal once, where its input is known:

| From | To | Where |
|---|---|---|
| a far end's refusal | a file operation's `Fault` | `files.peer.faultOf` ([peer-files.md](peer-files.md)) |
| an audio header's error | a refusal | `audio.refusal` |
| a system's error, a mount's, a load's step that failed | a `Fault` or a refusal | each program's own. A load says `open_failed` or `read_failed` by the step that failed, and its log has the `Fault`. It says `incomplete` itself for a header longer than its window |

- A reason that no other machine is told stays its own set: why a deck refused a press ([deck.md](deck.md)), why a track has no grid ([grid.md](grid.md)), what is wrong
  with a settings file ([config-file.md](config-file.md)).
- The service between people speaks HTTP, and has no words here.

## Limits and budgets

None.

## How it is checked

- The tests in `src/refusal.zig`: a word there and back, a word that is not known, and capitals with the longest word whole.

## Open

| Open | Decides it |
|---|---|
| A setting's refusals over a connection (`not_a_setting`, `wrong_value`, a file too long) get a group of their own, with a word for the file's length that is not `too_long` | the tree's settings file ([tree-rest.md](tree-rest.md)) |
