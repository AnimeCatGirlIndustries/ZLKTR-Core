# audio form: a device that serves audio already in a deck's page form (proposed)

Proposed, not built, and a change to a record on the wire: it waits on the owner's approval
as a format decision. Agreed in outline by the deck's session, the library's and the
desktop's (2026-12-25). The owner's direction it answers: the desktop sends files
converted to the rate and width the device uses; a controller still converts what it
reads from a drive, and when the remote server supports it, takes the converted stream
straight into memory.

## What it is

| | |
|---|---|
| The page form, form 1 | a RIFF/WAVE file with one fixed header, so that it is checked with no decoder: a `fmt ` chunk of the plain form (format tag 1, 16 bytes; never the extensible one), 2 channels, 44,100 Hz, 24 bits a sample, block align 6, byte rate 264,600 |
| Its samples | signed, little endian, left then right, 6 bytes a frame: the bytes a deck's page holds (to cite, once the byte path exists, its first test: a page filled by the present loader from a 44,100 Hz 24-bit WAV, byte for byte the same file's `data`). The `data` chunk's size is the true count of frames times 6, so it is even |
| Before `data` | an `id3 ` chunk carrying the source's tags as ID3v2, whatever container the source had, then the waveform's chunk (below). The `id3 ` chunk holds only what a deck reads (the text, the tempo, the Serato objects): no picture (`APIC`) and no other frame, since a deck reads it for the marks before the samples and a cover of a megabyte there is most of a second on the link. A chunk of odd size carries RIFF's pad byte, and a reader walks chunks by size plus pad. Nothing after `data` |
| Where | at the source's own path under `lib/<library>/audio/`, under the source's own name: a FLAC keeps its name and holds WAV bytes. A reader picks a container by a file's first four bytes (`audio.parse`), never by its name |
| The samples | the source's frames converted by `audio.convert` to 44,100 Hz and made words by `audio.sample.wordOf` ([convert.md](convert.md#a-sample-as-a-word)): the words a deck's page would hold had the deck converted the source itself. A source already 44,100 Hz and 16 or 24 bits is its own samples, exact |
| The track's length | `units.framesAt(file_frames, file_rate, 44_100)`, the one length every program gives a converted track ([convert.md](convert.md)) |
| Who says so | the device, once, in its `device` record: `audio_form` (below). Every file still describes itself by its header |

## The record

`Device` ([tree.md](tree.md), `src/model/device.zig`) gains one field at its end:
`audio_form`, a `u8`, after `connections_free`.

| Value | Means |
|---|---|
| absent (the record ends before it), or 0 | files as they are: the reader picks a decoder from each file's bytes, as today |
| 1 | every file under `lib/<library>/audio/` is in the page form |
| any other | a form this reader does not know: treated as 0, never refused. The files describe themselves and are read as today; nothing is taken on trust, and the header check is what protects the pages |

A record is framed by its length and a reader passes over fields after those it knows
(`Device.decode`: "Fields after these, a newer writer's, are passed over"). So a deck built
before this reads a form-1 desktop's record as it reads today's, and loads each file by its
present WAV path: correct, bit for bit, without the speed. No refusal is needed between an
old deck and a new desktop, and none between a new deck and an old desktop.

Vectors for `src/testdata/device.txt`, made from `a-desktop` by the rule above:

| Name | Claim | Record |
|---|---|---|
| `a-desktop` (as it is) | the record ends before the field: `audio_form` reads as 0 | `440000001032547698badcfe00110053747564696fe2809973206c6170746f7011007a6c6b74722d6465736b746f7020302e31010000000100000000100000001000000000000008` |
| `a-desktop-form-1` | length one more, the last byte 1: `audio_form` is 1 | `450000001032547698badcfe00110053747564696fe2809973206c6170746f7011007a6c6b74722d6465736b746f7020302e3101000000010000000010000000100000000000000801` |
| `a-desktop-form-unknown` | the last byte 9: decoded as 9, and a reader treats it as 0 | `450000001032547698badcfe00110053747564696fe2809973206c6170746f7011007a6c6b74722d6465736b746f7020302e3101000000010000000010000000100000000000000809` |
| the present reader, given `a-desktop-form-1` | decodes every field it knows as in `a-desktop` and reports the whole length taken | the same bytes |

Checked against the reader as it is today (Core 634fc10): `a-desktop-form-1` added to the
vectors decodes, with the whole length taken; only the test's encoding back differs, by
the byte the present writer does not know.

## What a deck does with it

| | |
|---|---|
| From a device of form 1 | a file's header is checked against the form: PCM, 2 channels, 44,100 Hz, 24 bits, `data` a whole number of frames. If it is, the bytes of `data` are stored as pages with no decode, no conversion and no rounding. If it is not (the extensible `fmt `, another rate or width, a `data` not a whole number of frames), the load is refused by name; the deck never falls back to decoding what a device said was converted. The track's length is taken from `data`, not from the device; a `data` whose size is not the size the stat gave less the chunks before it (a file cut short, or still being written) is refused the same way |
| Where its cases are | the deck's `files` area for a page-form file from a network device, `stream` for one past the load window |
| From a drive, or a device of form 0 | as today: decoded and converted on the deck |
| Identity | the source's. The qid's path is the source's path; its version is one value for one source, and changes when the source changes, when the converter changes and when the form changes, so a deck never joins pages of two conversions. A play is reported against the source's path and version. A key of the audio (`audio_key`) is of the source's bytes, never the served ones |
| Size | a listing and a stat give the served file's size |
| Writes | none: the served tree is read-only, and a write back to a file's tags is to the source |

## The waveform with the file

A chunk before `data`, after `id3 `: the overview and the detail rows as `audio.waveform`
makes them ([waveform.md](waveform.md)), headed by what they were made from: the frame
count and the source's version. A deck takes it when both match the file it is loading and
makes its own otherwise. No hash of the samples travels: the deck would have to hash what
it is trying not to touch. The chunk's name and layout are settled with the deck's session
when its load path takes it (its transport plan, "Load cost").

## The desktop's side

| | |
|---|---|
| When it converts | the whole track when a deck asks about the file (a stat, an open, a read). Ahead of that, for the tracks of the prepare playlists it is given: about 5 s from the track's start and from each cue point and loop start, the residents' rule ([deck-transport.md](deck-transport.md)), its numbers taken from Core's constants when they land there |
| What it is given | a list of paths relative to the shared folder, in order: empty until the library supplies the prepare playlists; the on-demand path works alone meanwhile |
| What it holds | converted tracks in memory up to a setting, the largest it may hold; past it the least recently asked for goes first, never one a deck has open |
| A size before conversion | the served size is known from the source's header alone (the track's length times 6, and the chunks before it), so a stat does not wait for the conversion |
| Tags | a source whose tags are not ID3 (a FLAC's comments, base64 Serato objects) is written as ID3 frames in the `id3 ` chunk. Tested for each source container: the marks, the grid and the tempo read from the served file are those read from the source, and the served file's path maps back to one source |

## What it costs and what is not known

| | |
|---|---|
| Bytes | 15.9 MB a minute: 63.5 MB for 240 s, 111 MiB for seven minutes, whatever the source's size was |
| Over a 100 Mbit link | about 11.9 MiB/s at best: about 5.1 s for 240 s of audio read whole, before the seal and with reads one after another. Playable is sooner: the first 5 s and each cue point's 5 s are 1.3 MB each |
| An old deck against a form-1 desktop | reads the whole converted file through its present loader where it read a smaller compressed one: its load over the network gets longer for compressed sources. By how much is not measured |
| Not measured | the link's rate under the seal on the wire; the unit's port's speed (the deck reads it); a load with a deck playing, with underruns and late turns counted. The first sitting measures these |

## What this changes elsewhere, when built

- [decoders.md](decoders.md): "the desktop's library needs neither conversion nor the
  resampler" stops being true.
- [tree.md](tree.md): `audio/<path>` is the library's files as they are or in the device's
  form; `device` lists `audio_form`.
- `zlktr-xz`, files.md: "The desktop needs neither conversion nor the resampler for its
  library"; and the loader's refusals gain the form mismatch.
- `zlktr-desktop`: net.md, library.md, audio.md.
- [drive.md](drive.md), for later and the library's to settle: a file a deck stores on a
  drive in the page form is a derived file, whose row carries the source's key.

## Open, the owner's

1. The change to the record, as a format decision.
2. Whether the deck's byte path is built first in the present loader (whole track, front
   to back), then made ranges by need with the residents (its steps 7 and 8).
3. The load target: a whole track in 2 to 5 s holds at 100 Mbit only for tracks of about
   four minutes or less at 24 bits; playable in well under a second is what ranges by need
   give.
