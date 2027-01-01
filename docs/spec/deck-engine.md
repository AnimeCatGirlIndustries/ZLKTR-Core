# Deck engine and tempo: data model

Decided by the owner: "The deck should own its state, and it should be
only defined once", nothing else manages it, and "the messages should get
applied as they come in". The first step is built ([deck.md](deck.md),
"One stream of events"): nothing is published beside a deck's events, and
SLIP and QUANTIZE are the deck's. What that rule decides is marked
decided below. The tempo range, master tempo and the single view are
proposed, and their questions are open. The order of the work is the
[deck state audit](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ/blob/main/docs/components/deck/state-audit.md)
and the [deck foundation plan](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ/blob/main/docs/components/deck/foundation-plan.md).
[The deck's current contract](deck.md) stays authoritative until a stage
lands. "Today" describes the code before the first step.

## Today

Read at Core `b428cf0` and XZ `6a0616d`.

### How a deck is told things: three channels

| Channel | Type | Carries | Problem |
|---|---|---|---|
| Events | `sent.Command` | Load, loop keys, pads, TEMPO RESET, and `fade` and `start` | `fade` and `start` are XZ's thread lifecycle. The model ignores them |
| Levels | `sent.Surface` | SHIFT held, brake, start and lift times, which loop end is adjusted, the slider's tempo, QUANTIZE, SLIP | Mixes what a hand holds (SHIFT, a loop key) with settings (times) and latched toggles (QUANTIZE, SLIP) |
| Jog reply | `model.Reply` | Platter edges, and PLAY, CUE down and CUE up | Transport exists only inside a jog reply. A target with no jog cannot play |

### Where a deck's state lives: four copies

| State | Core deck | XZ control state | XZ report | Screen and jog display |
|---|---|---|---|---|
| Tempo value | `Tempo.ppm` | The slider's ppm, computed there | `tempo` | `DeckView.tempo_ppm`; jog display `tempo` as a 16-bit number |
| Tempo locked, slider caught | `Tempo.locked`, `.caught` | None | None | Shown nowhere |
| Tempo range | None | A constant, ±10% | None | Jog display sends a copied constant |
| Master tempo | None | None | None | Jog display sends a copied constant |
| SLIP on | `Deck.slip`, copied from the surface each turn | Owned here, "off at a start, kept nowhere" | Only the slip position | None |
| QUANTIZE on | `Deck.quantize`, copied each turn | Owned here, from preferences | None | A GPIO light and the screen, from control state |
| Brake, start, lift | `Deck.settings`, copied each turn | Owned here, from the settings table | None | The screen's overlay, from control state |
| SHIFT, loop key held | `Deck.shift`, `Deck.holds` | Owned here | None | None |

A latched toggle is owned by the target's control code and copied into the
deck every turn. Core therefore cannot answer "is slip on" for a second
target without that target rebuilding XZ's control state. The deck's
answer to a reader is assembled three times by hand: XZ's `Report`, the
screen's `DeckView` and the jog display's `View`.

### Tempo today

1. XZ reads the slider, applies one unit's calibration and a fixed range,
   and sends parts a million with a reading count.
2. The deck stores it unless locked or not yet caught.
3. `stepOf` clamps to a compile-time limit and makes the step.

The range is not deck state, so it cannot be changed, shown, saved or sent
to the jog display. The screen's tempo text stops at 99.99%. Lock and
caught are deck state that no display reads.

### What the description forces

`Description` requires a jog's numbers, the rate and the block's frames at
compile time. A deck without a platter must invent a jog. The 240-byte
limit on a deck is XZ's cache budget, asserted in Core for every target.

## The model

### One input type

```
Input = union {
    transport: enum { play, cue_down, cue_up },
    command: Command,        // load, loop keys, pads, toggles, tempo keys
    slider: Slider,          // a normalised position, see Tempo
    platter: platter.Reply,  // only for a deck described with a jog
}
```

- PLAY and CUE are transport inputs from any source: a jog's key, a
  keyboard, a network peer.
- `fade` and `start` leave Core. A target's thread owns its stream.
- What a hand holds (SHIFT, a loop key, a pad) is an event when it goes
  down and one when it comes up. There is no level beside the events.

### The deck owns its latched state

| State | Changed by | Persisted |
|---|---|---|
| Slip on | `command.slip` (toggle) | No, as now |
| Quantize on | `command.quantize` (toggle) | Settings row |
| Vinyl mode, brake, start, lift | Settings rows and their commands | Settings rows |
| Tempo range | `command.tempo_range` (cycle) or a set | Settings row, a deck |
| Master tempo on | `command.master_tempo` (toggle) | Settings row, a deck |
| Tempo lock | `command.tempo_reset` with SHIFT, as now | No |

The target sends the key; Core holds the state. Every target reads the
same answer and no control state is rebuilt per target.

### Tempo

```
Tempo = struct {
    range: u8,           // its place in control.tempo.ranges_ppm
    position: i32,       // the slider, parts a million of the range, -1e6..1e6
    ppm: i32,            // the tempo in force
    locked: bool,
    caught: bool,
    master: bool,
}
```

| Step | Owner | Rule |
|---|---|---|
| Reading to position | Target | Its calibration and centre hold, through Core's `control.tempo` as now. The result is a share of the travel, not a tempo |
| Position to tempo | Core | `ppm = position × range`. The ranges are the options of the settings row `tempo.range` ([settings.md](settings.md)) |
| Range change | Core | The tempo follows the slider's position at the new range at once, unless locked or not caught. This is the stock unit's behavior |
| Limit | Core | The widest range is the limit. The compile-time `tempo_limit_ppm` goes |
| Reset, lock, catch | Core | As now |

### Master tempo

A deck renders a block one of two ways:

| Path | When | Speed | Pitch |
|---|---|---|---|
| Resample | Master tempo off; or the platter is held, nudged, spun or scrubbed; or the motor is starting or braking | The step | Follows the step |
| Stretch | Master tempo on, platter free, motor at the tempo | The step | The track's own |

The change between paths is a crossfade of a stated length inside one
block sequence, so a hand on the platter is heard at once. The stretcher's
cost is measured against the turn's budget before the key is bound
(foundation plan, stage 3). WIDE with master tempo is refused or bounded;
that is a decision below.

### One view out

Core produces one `View` a turn: transport, place, tempo with its range,
lock, caught and master, cue, loop, slip, quantize, hot cues, and what the
last block was. A target adds its device clock beside it. The screen's
`DeckView`, the jog display's record fields, the lights and a network
peer's report are all read from that one view. Lights are a function of
the view and the time. Built, the view has no hot cues, and the lights are
given them beside it.

### The description

| Field | Proposed |
|---|---|
| `jog` | Optional. Without it the deck has no platter state and the platter input does not exist |
| `rate`, `block_frames` | Stay compile-time: the block's arithmetic depends on them |
| `tempo_limit_ppm` | Removed; the widest range |
| Size limit | A target asserts its own cache budget on its deck type |

## Decided

| Question | Decision | Built |
|---|---|---|
| Who owns latched toggles | The deck | SLIP and QUANTIZE |
| What a hand holds | Events down and up, in the order they happen; no level beside the events | SHIFT and the loop keys; pads were already |
| Key holds | The deck's: it holds its loop keys and times their holds | LOOP IN, LOOP OUT and 4 BEAT (`Deck.holds`) |
| Pad modes, marks edits, lights | The deck's, by the same rule | Pad modes (`Deck.pads`); the lights' rule ([deck.md](deck.md), "A deck's lights"). Marks edits not yet |

## Open

| Question | Options | Proposed |
|---|---|---|
| Slider message | Normalised position scaled in Core; or parts a million from the target | Position |
| A range change with the slider away from centre | Tempo jumps to the new range's value; or holds until the slider moves | Jumps, as stock does |
| Master tempo under a hand | Resample while the platter is not free; or stretch always | Resample under a hand |
| Master tempo at WIDE | Refuse; or allow to a stated limit | Refuse beyond ±16% until measured |
| Master tempo's key | Bound only when a stretcher renders it; or its state and light first | When it renders |
| Tempo lock and caught on a display | Show on the screen and jog display; or leave unseen | Show |
| Range and master tempo persistence | A deck's settings rows; or volatile | Settings rows |
