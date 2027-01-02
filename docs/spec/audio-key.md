# The audio key

Status: Built.
Source: `src/audio_key.zig`.

[The audio's fingerprint](../../../docs/specs/audio/fingerprint.md), made from a file that is open.
In the code it is the **audio key**, and a piece is a window. Which bytes of each kind of file are
its audio is [the audio readers'](audio.md) to find. The type is [`AudioKey`](units.md#identities).

## Implements

| Definition | Here |
|---|---|
| spec:audio/fingerprint#bounded "At most three pieces are read, however long the file is" | `plan` gives at most `constants.audio_key.windows` |
| spec:audio/fingerprint#audio-changes-it "and a file cut short each have another" | the region's length is hashed. The caller gives the region that is present, as `Header.region` does |
| spec:audio/fingerprint#not-a-checksum "does not prove a copy whole" | nothing here reads between the windows. A hash of the whole file, for one that is sent, is [proposed](library.md#1-when-two-files-hold-the-same-audio) |
| spec:audio/fingerprint#never-changed "What rule 1 gives for a file does not change" | the vectors in `src/audio_key.zig` |

The code has one rule, number 1. The number is not in a key.
[A reference to a track](track-reference.md) has it beside the key,
[a store](store.md#the-columns-built) says it by the name of its form, and
[a pack](pack.md#an-entry) by the layout of an entry's head.

## Interfaces

| | |
|---|---|
| `compute(reader, region, scratch)` | the key of the audio in `region`, a [`Span`](units.md#audio) from the file's beginning |
| `reader` | anything with `readAt(offset: u64, buffer: []u8) error{ReadFailed}!usize`, chosen at compile time. Offsets are from the file's beginning, and it gives fewer bytes than were asked for only at the file's end |
| `scratch` | the caller's, `window_bytes` long, used during the call and not kept |
| `plan(len)` | the windows of a region that long, and how many there are, for a caller that reads them itself. Each is a `Span` from the region's beginning |
| Called by | no program yet |
| `ReadFailed` | the reader's |
| `Truncated` | the file ended inside the region: the region is not this file's |

## Behaviour

- The windows depend on the region's length alone: not on a frame's size, nor on the kind of file.
- A region of exactly three windows is the same bytes read whole or as three.
- There are three windows because the stems of one set are equal in length and often silent at their
  start: by a length and a first window alone they would have one key.
- An empty region is not read, and its key is the hash of its length.

## Limits and budgets

| | |
|---|---|
| Work | at most three reads of 64 KiB each, and 192 KiB and 8 bytes hashed, whatever the file's length |
| Storage | `scratch`, which is not on this function's stack: a caller with a small stack chooses where it lies. Nothing is allocated |
| Waiting | only the reader's. This opens nothing and reads no clock |

## How it is checked

The tests beside the code:

- the windows of a region: whole when short, start, middle and end when long
- a key is the hash of the length and then the windows, in file order
- a key survives a retag and a move, and tells apart stems silent at their start
- a region the file does not hold is refused, and an empty one has a key
- vectors

Which bytes the region is, with tags put behind it, is held by
[the audio readers'](audio.md#how-it-is-checked).

### Vectors

The six are the [definition's cases](../../../docs/specs/audio/fingerprint.md#cases) 1 to 6, and
were checked by a second implementation, written from the text alone. A case's file is as many bytes
as its region's offset and length together, all made by this generator, whose `salt` is the region's
length modulo 251.

```zig
var x: u32 = 0x9E37_79B9 ^ salt;
for (bytes) |*b| { x ^= x << 13; x ^= x >> 17; x ^= x << 5; b.* = @truncate(x >> 24); }
```

## Open

| Open | Settled by |
|---|---|
| No key was made of files that were not generated. It bears on where a region begins and ends | the first scan of a real library, each file's region beside what another reader finds |
