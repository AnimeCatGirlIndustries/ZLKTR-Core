# What a device says of itself

**Proposed. Of it, `Device` alone is in code**, as the record of the tree's `device` file
([`src/model/device.zig`](../../src/model/device.zig), [tree.md](tree.md)). The shape another
device reads from a device's `state` and `events`, and the command it may send. It is written from what the deck's
UI/Interaction, Timing and Mixer positions said a remote reader should see
([requirements.md](../requirements.md#device-state)), and replaces the `DeviceState`,
`DeckState` and `TimingState` of the desktop's draft where they differ.

The rest waits on the deck's deck kinds ([open.md](../open.md), O3) before it is written as types.

## Rules

| Rule | Because |
|---|---|
| Every position (a deck's, a loop's, a play's) is in the file's own frames | a deck may play a file at another rate than its own; what crosses means the same to a device that never resamples ([units.md](units.md#audio)) |
| No count is fixed: decks, stems, channels, clocks and followers are lists, each with its own length | two decks, eight lanes and four channels are the XDJ-XZ's |
| What a device may not know is optional, and says so | a device with no mixer, no wall clock or no Link is a device |
| A state that can be true together with another is a flag, not a case | a deck can be at its end, reversed and scratched at once |
| A position is a fact, not a state: "at start" and "at end" are what a reader finds by comparing | |
| Everything is as of the sending: to show, never to sync by | what relates two devices' clocks is the Link session, not a timestamp in a message |
| It is its own type, made from the deck's snapshot | the snapshot is sized by the board and published a block; the wire outlives both |

## A device

| Field | Is |
|---|---|
| `device` | `Device` ([below](#devices-and-libraries)) |
| `libraries` | a list of `LibraryState` ([below](#devices-and-libraries)) |
| `decks` | a list of decks |
| `channels` | a list of mixer channels; empty on a device with no mixer |
| `timing` | the clocks and who follows which |
| `session` | the running session's uid, if any |
| `faults` | levels, each a source and a code, raised once and cleared once |
| `outputs_up` | optional: whether the device's outputs are up, as the program last asked of them. Not a measurement of sound |
| `settings_generation` | moves when the settings in force change |

## Devices and libraries

What is connected is state in memory, never in the database. Moved from the desktop's
`model.md` at b721e81.

| Type | Is |
|---|---|
| `Device` | uid, kind (`DeviceKind`), name, the build it runs, the tree's version, the schema version it reads, and the bounds a device asking of it keeps to: the rows of one `apply` and of one `changes` answer, the audio a drive's write rule wants ahead, in ms, the connections it would take now ([tree.md](tree.md), [sync-records.md](sync-records.md#what-device-gains)). The deck and the desktop fill the connections; both send the versions and the other bounds as 0 |
| `Link` | how another device is reached: absent, found, connecting, connected, refused, lost |
| `Where` | a union: `here` (mounted on this computer, with its mount), `on` (in a device on the network: its uid and the slot, its USB port), `local` (this computer's own library) |
| `LibraryPresence` | absent, appeared, scanning, ready, read_only, refused, ejecting |
| `LibraryState` | the `Library` row, its `Where`, its presence; the `Refusal` when refused, one of [the library's group](model.md#refusals); tracks and how many scanned; bytes free and in all |

## A deck

| Field | Is |
|---|---|
| `deck` | its index |
| `locked` | its load lock |
| `channel` | optional: the mixer channel it plays into. A mapping of this board, never an identity |
| `on_air` | `OnAir`, with its `OnAirBasis`. `unknown` is not `no`. No guard reads it: it is for a play's record and a screen |
| `follows` | the clock it follows, or none |
| `kind` | a union, one case a deck kind: the track deck, a deck program. Every reader names every case |

### The track deck

| Field | Is |
|---|---|
| `load` | empty; loading; ready; or refused, with the `Refusal` |
| `item` | what is loaded: the library's uid, the track's uid, its length in frames, its rate, the running play's uid |
| `transport` | stopped; playing; or held, with what holds it: the cue, hot cue *n*, loop *n* |
| `reverse`, `wheel_held`, `slip`, `key_lock` | flags |
| `position` | frames |
| `tempo_ppm` | the deck's speed against the file's own, in parts a million: to show |
| `tempo_micro_bpm` | optional: what the deck sounds at |
| `key_shift` | semitones |
| `loop` | optional: the loop in force, in and out |
| `stems` | a list, one a stem that is present: its index (stem 3 is named 3 even when 0 to 2 are absent), muted, level, waiting (its audio at the playhead not resident yet) |

The stem a deck's controls are focused on is the controller's state, not the deck's: a
reader that shows it takes it from there.

### A deck program

Its own state, in its own case of the union: at least its item and its name. What else is
its own note's to say, when the first one is designed.

## Channels

A list of its own, with its own count; a deck holds an optional channel. A channel's facts
are each optional **a channel**, not a board: one channel of a list may have a fact that
another lacks. Today one fact has evidence on
the XDJ-XZ: whether a channel's fader is at the bottom or up. No position, crossfader, EQ,
level or tempo is modelled until it is decoded; the mixer's state, when there is one, is an
optional, versioned record with room for facts a channel and facts of the mixer as a whole.

## Timing

Not one source for the machine. A device keeps several clocks at once and each follower
chooses its own.

| Part | Is |
|---|---|
| `clocks` | a list: for each clock that exists, which it is, its tempo in nanoseconds a beat ([units.md](units.md), proposed), its transport, and its beat as of the sending |
| A clock | the device's own (global); master, whichever deck holds it; the Link session; a MIDI clock in on a named port |
| `followers` | a list: each deck, each MIDI port out, the Link session, the mixer; and what each follows, or none |
| `quantum` | beats a bar: one for the whole instrument |
| `master` | optional: the index of the deck that holds it. None only until a deck first holds it: the holder stays the holder until another takes it |
| `link` | on or off, and its peers |

A port is named by the device (`usb_b`, `usb_a_0`), not by a case here: another device has
other ports.

## A remote command

Arrives where a touch arrives: an input to the device's controller, so the same rules hold
whichever way a press comes.

| Field | Is |
|---|---|
| `deck` | which |
| `action` | a union, each case carrying what it needs and no more: `load` (an item), `preview` (an item and a frame), `unload` (nothing) |

An item is the library's uid and the track's uid.

| Action | Does |
|---|---|
| `load` | as a load from the deck's own screen |
| `unload` | takes the item off: a track deck left empty; a deck program giving way to an empty track deck |
| `preview` | plays the item on the deck's utility lane, never on a deck that is heard |

`heard` is the deck's own state, which every device knows: its transport is not stopped
(playing, or a cue held). `on_air` is no part of it: a deck that plays refuses a preview
even with its fader down, since the deck's output is what the preview would sum into.

A command carries no id of its own. Between devices it is a write to `ctl`, and its answer
is that write's reply, matched by 9P's own tag. Inside a device, the thread that takes the
command hands the controller a token of its own choosing to match the controller's answer:
that token is the device's, and never on the wire.

The answer is either accepted, with nothing more, or refused with a `Refusal`: `locked`, `heard`, `not_loadable`, `unknown_item`, `busy`, `queue_full`, or the
disk thread's own. What an accepted command changed arrives in the state: a reader acts on
the state, never on the answer.

Ejecting is a library's, not a deck's: it is asked of the library a drive holds, and its
decks are unloaded by it.

Nothing a remote may send plays a deck's lanes, cues it or moves it; a preview plays on its
utility lane, under the preview's rule.

## Gaps

| Gap |
|---|
| The deck kinds' seven decisions wait on the owner; until then the kind's union and the stems are provisional |
| How a port and a clock are named on the wire, so that a new device adds none here |
| The deck's record language (`control.Record`, `Button`, `Value`, `Levels`) is general enough to drive a desktop's virtual deck, by UI/Interaction's reckoning; whether it is shared is not decided |
| Which fields change often enough to be sent apart from the rest (position, a few times a second) |
