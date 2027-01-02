# The audio key

[`src/audio_key.zig`](../../src/audio_key.zig). Agreed with the disk subsystem,
which checked the vectors below with a second implementation written from this text alone.
Once a drive is written with it, it does not change.

**Its rule is number 1**: the regions, the windows and the hash below. The number is stored wherever keys are: once in a library's database, once in its
[store](store.md#the-columns-built), by the name of its form, by its layout in the head of each [entry of a pack](pack.md#an-entry), and in each [reference to a track](tracks.md#a-reference-to-a-track). Keys of two rules are never compared. A later rule gets the next number, and every key is then made again.
No program stores a key yet.

## What it is

A 64-bit name for a file's audio, whatever the file is called and wherever it lies. It
survives a move, a rename and a retag; it names a track's analysis; and it joins two
libraries that scanned the same file independently.

| Part | Is |
|---|---|
| The audio region | the file's bytes as they lie in it, never decoded audio. Found by whoever parsed the container, and given as an offset and a length |
| A WAV's, an AIFF's | the samples' bytes that are **present**: where the file is shorter than its chunk states, the length is what is there. A WAV's are its `data` chunk's body. An AIFF's begin after `SSND`'s `offset` and `blockSize` fields and the `offset` bytes they pass over, and run to the chunk's end; those eight bytes and the passed-over bytes are not in the region (core's session, 2026-11-29, closing what the text left open; no vector changed). A file cut short and the same file whole are two keys |
| A FLAC's | from its first frame to the file's end less the tags there, by an MP3's rule. Its own tags stand before its audio, so a retag moves the region and never changes it, and a tag that a program puts behind it, an ID3v1 mostly, is not in it |
| An MP3's | from its first frame of audio, behind the encoder's own frame, to the file's end less the tags there: [the rule, and what changes a key](library.md#1-when-two-files-hold-the-same-audio) |
| Hash | XxHash64, seed 0 |
| Fed, in order | the region's length as a `u64`, little endian; then the windows, in file order |
| A window | 64 KiB |
| A region of at most three windows | read whole, in order, in reads of at most one window |
| A longer region | three windows: at offset 0; at `(length - window) / 2`, rounded down; and at `length - window` |
| An empty region | the hash of the length alone |

The windows depend on the region's length and nothing else: not on a frame's size, nor on
the container. At exactly three windows the two rules name the same bytes.

Why three windows: the stems of one set are equal in length by definition and often
silent at their start, so a length and the first window alone would give them one key.

## The call

```zig
pub fn compute(reader: anytype, region: units.Span, scratch: *[window_bytes]u8) Error!AudioKey
```

| Topic | |
|---|---|
| `reader` | anything with `readAt(offset: u64, buffer: []u8) error{ReadFailed}!usize`, offsets from the file's beginning. Chosen at compile time. Called at most three times, each for at most one window |
| `scratch` | the caller's, one window long; used during the call, not kept. It is never on this function's stack |
| Work | at most three reads and 192 KiB hashed, whatever the file's length |
| Errors | `ReadFailed`, the reader's; `Truncated`, the file ended inside the region |
| Effects | none but `scratch` and whatever the reader does |

`plan(len)` gives the windows alone, for a caller that issues its reads itself: each a
`units.Span` at most one window long, its offset from the region's beginning.

## Vectors

Each input is `offset + len` bytes from the generator below, salted with `len % 251`; the
region starts at `offset`.

```zig
var x: u32 = 0x9E37_79B9 ^ salt;
for (bytes) |*b| { x ^= x << 13; x ^= x >> 17; x ^= x << 5; b.* = @truncate(x >> 24); }
```

| Region length | Offset | Key |
|---|---|---|
| 0 | 0 | `34c96acdcadb1bbb` |
| 1 | 0 | `8b88080de157e8b1` |
| 65,536 | 7 | `de1cd96c1479825b` |
| 196,608 | 0 | `8c34edafc4f86a79` |
| 196,609 | 44 | `fa550a3041a41f64` |
| 536,633 | 4,096 | `ee66c310d8d04a0c` |

## Gaps

| Gap |
|---|
| Not checked against real files on the unit's stick. That bears only on where each container's region begins, which is the header readers' |
| Two files whose audio differs only outside the three windows have one key. Accepted: a key is an identity for matching, checked with the length, not a checksum; a transfer is verified by a hash of the whole file |
