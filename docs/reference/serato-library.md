# A library that Serato made

What the tags of one real library hold, and what `tags.texts` gives of them: why
[tags.md](../spec/tags.md) reads Serato's own count apart from the others, and two scales of a
rating's byte.

The conditions: 43,669 tracks on a test volume, read on 2026-12-04 on macOS, on an Apple M1.
Serato's `_Serato_/database V2` was 30,748,814 bytes, its version's text
`2.0/Serato Scratch LIVE Database`. The bytes were read by scripts apart from this library's code,
and then by `tags.texts` at 483fa09. The library is private and only counts were kept, so this
cannot be repeated from here. What holds `tags.texts` is its vectors.

| The library | |
|---|---|
| Tracks | 23,280 MP3, 11,092 WAV, 5,608 FLAC, 3,478 QuickTime, 211 AIFF |
| The count in Serato's database | a field `utpc`, four bytes big endian, on 4,877 tracks, from 1 to 106, and absent on a track never played |

| The count in the files | |
|---|---|
| Where | an ID3 `TXXX` frame described `SERATO_PLAYCOUNT`, decimal text, in an MP3, an AIFF and a WAV; a comment of that name in a FLAC. Written as 0 for a track never played |
| Against the database | of 2,441 MP3s with a count 2,413 are equal, 25 differ and 3 have none; of 150 without one all are. Of 150 FLACs with a count 148 are equal and 2 differ; of 150 without one all are. Of 150 AIFFs without one 149 are equal and 1 has none. In all 27 that differ the file says more |
| `PCNT` | in none of 1,357 MP3s |
| `POPM` | in 1,628 of 1,800 MP3s, every one under Traktor's address. Its counter is 0 in all. Its rating's byte is 0 in 1,563, 204 in 32, 153 in 28, 102 in 4 and 255 in 1: 51 a star. Serato has no rating |

So `plays` reads 0 from such a file, and its count is `serato_plays`.

| `tags.texts` over 3,320 of the files | |
|---|---|
| Which | up to 600 of a format with a count and 600 without: 1,200 MP3, 1,200 FLAC, 709 WAV, 211 AIFF, into a buffer of 16 KiB |
| What it gave | no error, no field `bad`, every text valid UTF-8, none cut |
| `serato_plays` | equal to the database's count in 3,214, more in 15 (9 FLAC, 6 MP3), absent in 91 (90 WAV, 1 AIFF) |
| `plays` | 0 in 1,099 MP3s, from Traktor's `POPM`; absent in every FLAC, WAV and AIFF |
| A genre | in 1,190 of 1,200 MP3s; the other 10 hold an empty `TCON` |
