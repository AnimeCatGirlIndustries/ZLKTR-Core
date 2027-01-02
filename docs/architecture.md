# Architecture

Core is what every ZLKTR program shares: what a track, a list, a machine and a deck are as data, and the rules
over them. The player's program, the desktop's and a web page agree because they run the same code.

## Two modules

| Module | Is |
|---|---|
| `zlktr_core` ([src/root.zig](../src/root.zig)) | types and pure functions. It imports Zig's standard library alone, so it builds for every target, freestanding ARM among them |
| `zlktr_mp3` ([src/mp3.zig](../src/mp3.zig)) | MP3 frames decoded, with minimp3 compiled in. It links C, so it is apart, and `src/root.zig` never reaches it |

**The caller owns the effects.** A socket, a file, a clock, a source of random bytes and a thread belong to
the program. Core's parts are machines that are told what happened (bytes arrived, the time is now this) and say what to
do next (send these bytes, wake at that time). So one machine runs on the player's threads and in the desktop's tasks,
and its tests need no network.

The player's processor is a 32-bit Cortex-A9 with no 64-bit atomics, and some of the threads there must never wait. The
[rules](development.md#rules) that the code is held to follow from those two facts.

## What belongs here

| In | Out |
|---|---|
| Types that are stored on a drive or sent between machines, and the units they are in | anything sized by one machine: its decks, a page of memory, a queue's length, the audio rate |
| Pure functions over those types: conversions, validation, codecs | anything that opens a file, a socket or a database, reads a clock or starts a thread |
| What two threads share a value through | the threads, their priorities and cores, and the operating system's own queues |
| The one list of constants and the one set of refusals | a second definition of something that a program still defines |
| What a control or a place on the screen means | a board's facts: a frame's layout, a byte's offset, a control's number, a light's place |

A number is one of three kinds. One that every machine must agree on, for a drive or a message to mean the same, is a **format fact** and is
declared in [`src/constants.zig`](../src/constants.zig) ([constants.md](spec/constants.md)). One program's choice is a **machine fact**: it stays there and
reaches a generic type here as a compile-time parameter. What a person may choose is neither: it is a row of [the settings' table](spec/settings.md), which is
data.

| Program | Takes | Brings |
|---|---|---|
| `zlktr-xz` | the deck, its controls, the interface, drawing, audio, the network's machines | threads, the board, its limits, I/O |
| `zlktr-desktop` | the model, the readers of files and tags, the converter, the network's machines | `std.Io`, its allocators, its queues |

## Where to find things

`src/root.zig` has a line for each part. Where a part has a directory, the file of its name has a line for each file in it (`src/audio.zig` for
`src/audio/`). Each part's [page](README.md) says what it promises.

| For | Look in |
|---|---|
| numbers, units, identities, refusals, text | `constants.zig`, `units.zig`, `ids.zig`, `refusal.zig`, `text.zig`, `sortkey/` |
| what is known of a track | `model/`, `timing/`, `serato.zig`, `tags.zig`, `import.zig` |
| an audio file, and what is made from its sound | `audio/`, `audio_key.zig`, `sinc/`, `pack.zig`, `mp3.zig` |
| a deck | `deck/`, `control/`, `jog/`, `plays/` |
| files, lists and a library | `files/`, `listing.zig`, `browser.zig`, `list/`, `store.zig`, `arrow.zig` |
| another machine | `mdns.zig`, `discovery.zig`, `ninep/`, `ctl.zig`, `record.zig` |
| settings | `settings.zig`, `config_file.zig` |
| the interface and the screen | `ui/`, `scene/`, `draw/` |
| what threads share | `rt/` |

## Between threads

[realtime.md](spec/realtime.md). A message goes through a **ring**, between exactly two threads. State is a **published value**: one thread writes, and any
number read. A flag that is only ever set may be one word. There is no lock.

Each operation takes a fixed number of steps, takes no memory, makes no system call, and never waits or tries again. A reader that catches the writer at work is told so, keeps the
value it had and asks at its next turn. It does not try again at once: a real-time reader that interrupted the writer on the same core would spin for ever, as the writer cannot go on until the reader
gives the core back.

## A deck

[deck.md](spec/deck.md). One function applies an event to a deck's state, one says the step of its next block of audio, and one says what the block
leaves. The program renders the block. Its lights, its screen and another machine read the same view of it, so none keeps a state of its own.

## The interface

[ui.md](spec/ui.md), [scene.md](spec/scene.md), [draw.md](spec/draw.md). Three steps, each of plain values:

1. `ui.step` takes an input (a key, a turn, a touch) and the model, and gives the new model and what is left to be done.
2. `scene` makes a frame from the model: a list of draw commands. What a touch or a press acts on is asked of the same geometry.
3. A target's display paints the list. The [reference painter](spec/draw-reference.md) is what each is checked against.

## Between machines

Machines find each other by multicast DNS ([discovery.md](spec/discovery.md)) and share files and commands over 9P2000 ([ninep.md](spec/ninep.md)). From the bottom:

| Part | Does |
|---|---|
| the codec | a whole message to bytes and back. Decoding gives a view into the bytes, never a copy |
| [pairing](spec/pairing.md) | proves that two machines share a code that a person typed, and gives both the keys |
| [the opening](spec/opening.md) | makes a session: version, pairing or a resume, attach. It is apart from the client so that the handshake can change alone |
| [the client](spec/ninep-client.md), [the server](spec/ninep-server.md) | one connection's state at each end, with tables of a fixed size. A server's host may answer later, so a slow read holds up no other |
| [the link](spec/link.md) | the connection as one value: a socket's bytes on one side, the machine on the other, and the seal between |
| [the tree](spec/tree.md), [commands](spec/ctl.md), [records](spec/records.md) | what the files of a machine are and hold |

A program's loop is the same at both ends: hand the link the bytes that came, take what happened, send what is pending. What cannot be done yet is state in the link, never a call that has not returned. Each
message after the handshake is encrypted under a key for its direction, and its number is part of the seal. So one that is changed, cut, repeated or out of order ends the connection.

## Files and tracks

An act on a file is a value, whatever holds the file ([files.md](spec/files.md)): the program hands it to a drive, or to a machine's session, and feeds back the result. So a browser, a load and a save are
written once for both. An audio file is [read](spec/audio.md) as its container has it, [decoded](spec/decoders.md) from a window of its bytes, and brought to the player's rate by [the
converter](spec/convert.md). A desktop may serve it [already converted](spec/audio-form.md), its waveform beside it.

What makes a track's sound known again under another name is its [audio key](spec/audio-key.md). The library, the tracks in memory and the lists rest on it, and are for the most part
[proposed](README.md#files-tracks-and-lists).

## What is not shown on the player

| | |
|---|---|
| A real-time reader that interrupts the writer on the same core | the case that the single attempt is for. The ring's order and a torn read were tested there |
| The cost of the published value's two fences on its processor | not measured |

What a connection takes there is measured: [connection-timings.md](reference/connection-timings.md).
