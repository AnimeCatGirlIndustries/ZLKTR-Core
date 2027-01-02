# What a machine says of itself

Status: Proposed.
Source: none yet.

The shape that another machine reads from a machine's `state` and `events` ([tree-rest.md](tree-rest.md)), and the command it may send. Of it the record `Device` alone is in code, as the tree's `device` file
([records.md](records.md), `src/model/device.zig`). The rest waits for [the kinds of deck](../plan.md#not-decided) before it is written as types.

## Implements

| Definition | Here |
|---|---|
| spec:link/machines-files | the record of a machine, and what its `state` is to hold |

## Interfaces

### A machine

| Field | Is |
|---|---|
| `device` | `Device` ([below](#machines-and-libraries)) |
| `libraries` | a list of `LibraryState` ([below](#machines-and-libraries)) |
| `decks` | a list of decks |
| `channels` | a list of mixer channels; empty on a device with no mixer |
| `timing` | the clocks and who follows which |
| `session` | the running session's uid, if any |
| `faults` | levels, each a source and a code, raised once and cleared once |
| `outputs_up` | optional: whether the device's outputs are up, as the program last asked of them. Not a measurement of sound |
| `settings_generation` | moves when the settings in force change |

### Machines and libraries

What is connected is state in memory, never in the database.

| Type | Is |
|---|---|
| `Device` | uid, kind (`DeviceKind`), name, the build it runs, and the connections it would take now ([records.md](records.md)). Built |
| `Link` | how another device is reached: absent, found, connecting, connected, refused, lost |
| `Where` | a union: `here` (mounted on this computer, with its mount), `on` (in a device on the network: its uid and the slot, its USB port), `local` (this computer's own library) |
| `LibraryPresence` | absent, appeared, scanning, ready, read_only, refused, ejecting |
| `LibraryState` | the `Library` row, its `Where`, its presence; the `Refusal` when refused, one of [the library's group](refusal.md); tracks and how many scanned; bytes free and in all |

### A deck

| Field | Is |
|---|---|
| `deck` | its index |
| `locked` | its load lock |
| `channel` | optional: the mixer channel it plays into. A mapping of this board, never an identity |
| `on_air` | `OnAir`, with its `OnAirBasis`. `unknown` is not `no`. No guard reads it: it is for a play's record and a screen |
| `follows` | the clock it follows, or none |
| `kind` | a union, one case a deck kind: the track deck, a deck program. Every reader names every case |

#### The track deck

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

#### A deck program

Its own state, in its own case of the union: at least its item and its name. What else is
its own note's to say, when the first one is designed.

### Channels

A list of its own, with its own count; a deck holds an optional channel. A channel's facts
are each optional **a channel**, not a board: one channel of a list may have a fact that
another lacks. Today one fact has evidence on
the XDJ-XZ: whether a channel's fader is at the bottom or up. No position, crossfader, EQ,
level or tempo is modelled until it is decoded; the mixer's state, when there is one, is an
optional, versioned record with room for facts a channel and facts of the mixer as a whole.

### Timing

Not one source for the machine. A device keeps several clocks at once and each follower
chooses its own.

| Part | Is |
|---|---|
| `clocks` | a list: for each clock that exists, which it is, its tempo, its transport, and its beat as of the sending |
| A clock | the device's own (global); master, whichever deck holds it; the Link session; a MIDI clock in on a named port |
| `followers` | a list: each deck, each MIDI port out, the Link session, the mixer; and what each follows, or none |
| `quantum` | beats a bar: one for the whole instrument |
| `master` | optional: the index of the deck that holds it. None only until a deck first holds it: the holder stays the holder until another takes it |
| `link` | on or off, and its peers |

A port is named by the device (`usb_b`, `usb_a_0`), not by a case here: another device has
other ports.

### A remote command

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

The answer is either accepted, with nothing more, or refused with a `Refusal`: `locked`, `heard`, `unknown_item`, `busy`, or the
disk thread's own. What an accepted command changed arrives in the state: a reader acts on
the state, never on the answer.

Ejecting is a library's, not a deck's: it is asked of the library a drive holds, and its
decks are unloaded by it.

Nothing a remote may send plays a deck's lanes, cues it or moves it; a preview plays on its
utility lane, under the preview's rule.

## Behaviour

| Rule | Because |
|---|---|
| Every position (a deck's, a loop's, a play's) is in the file's own frames | a deck may play a file at another rate than its own; what crosses means the same to a machine that never resamples ([units.md](units.md)) |
| No count is fixed: decks, stems, channels, clocks and followers are lists, each with its own length | another machine has others |
| What a machine may not know is optional, and says so | one with no mixer, no wall clock or no Link is a machine too |
| A state that can be true together with another is a flag, not a case | a deck can be at its end, reversed and scratched at once |
| A position is a fact, not a state | "at start" and "at end" are what a reader finds by comparing |
| Everything is as of the sending: to show, never to sync by | what relates two machines' clocks is the Link session, not a time in a message |
| It is its own type, made from the player's own values | those are sized by one machine and published a block; what is sent outlives both |

## Limits and budgets

None.

## How it is checked

None yet.

## Open

| Open | Decides it |
|---|---|
| The kinds of deck. Until then the kind's union and the stems are provisional | the owner |
| How the timing is made from what is built: a clock there has a tempo in frames a beat of the audio clock and a signature of its own ([timing.md](timing.md)), where this has one `quantum` for the whole instrument. And the unit of a tempo that crosses to a machine with another audio clock ([conventions](../../../docs/specs/conventions.md#open)) | the shared clock, and that work |
| Whether what is said of a deck is also what a desktop's own decks are, so that one reader serves both | the desktop's decks |
| How a port and a clock are named, so that a new machine adds none here | the first second machine |
| Which fields change often enough to be sent apart from the rest: position, a few times a second | the tree's `events` |
