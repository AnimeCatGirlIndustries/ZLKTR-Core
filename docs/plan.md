# Core development

Use the [spec index](README.md) for contracts and [design](design.md) for
module boundaries. XZ and Desktop each name the commit they build
with in `build.zig.zon` and take a newer one when they need it. Try a change in
an affected consumer with `zig build --fork` there before landing it here.

| Area | Available | Next check or dependency |
| --- | --- | --- |
| Deck and audio | [Deck](spec/deck.md) state, hot cues, loops, quantize, beat jumps and slip. MP3 decoding is a separate C-backed module. | Move the deck's turn, report, controls and master tempo here, per the [deck foundation plan](https://github.com/AnimeCatGirlIndustries/ZLKTR-XZ/blob/main/docs/components/deck/foundation-plan.md); the [proposed data model](spec/deck-engine.md) is walked through first. Specify reverse playback before binding the control. Verify physical feel separately from deterministic model tests. |
| Real-time transfer | [Published values and rings](spec/realtime.md) with fixed capacity | Check reader preemption on one core at real-time priority. Host concurrency tests cannot establish scheduling latency. |
| Library | SQLite creation and opening, schema and version checks, text extraction and Serato markers | Resolve [C9](library-plan.md) before implementing the Arrow reader. Reject truncated footers and invalid offsets before indexing. Resolve schema and version choices before writing drives. |
| Library identity | Audio keys for supported formats | Define the MP3 audio region before generating MP3 keys. Decoding support alone cannot identify the stable byte range. |
| 9P | [Pairing, sealed links, client and serving state machines](spec/ninep.md) | Verify cancellation, loss and reconnect across the two consumers. Check timing separately on the target. |
| Interface and settings | [The scene](spec/scene.md) and [draw list](spec/draw.md), the [settings table](spec/settings.md) and its [file](spec/config-file.md) | The [audit](ui-audit.md) and its [order of work](ui-plan.md) are proposed: decide its questions, then one settings value in a drive's dot folder ([settings-store.md](spec/settings-store.md)) and the interface's model ([ui.md](spec/ui.md)). |
| Play reporting | [Count and write contract](spec/ctl.md) | A request accepted by the transport still needs a durable write by the library holder. Test retries and avoid counting a load twice. |

## Discovery and multicast

Use the [shared profile and acceptance checks](spec/discovery.md). Test
publication, wake-up of a waiting consumer, endpoint selection and expiry
separately. Check a late announcement while idle and a replacement peer with
a different address. A successful pairing on loopback covers only the
connection path.

## The review

Use [open issues](open.md) for unresolved format decisions and
[the model review](review.md) for failure modes. Before adopting a prototype,
compare its assumptions about ownership, queue limits and persistence with
the current contracts.
