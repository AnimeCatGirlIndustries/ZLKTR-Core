# The library (proposed)

What a track is, which drive it is on, how much of it is here, and the list it came from.
Sections 1 to 3 are specified in full, as [the track cache](track-cache.md) needs them. Section
4 is an outline, and 5 says where the rest stands. The questions are at the end.

Of sections 1 to 4, only the audio key is built, for WAV, AIFF and FLAC.

## 1. What makes two files one track

Two files are one **media** when all of these are equal:

| Part | Is |
|---|---|
| Audio key | XxHash64 over the length of the file's audio and three pieces of it, 64 KiB each, from its start, middle and end ([audio-key.md](audio-key.md)) |
| Frames | how many the audio has, at its own rate |
| Rate | in hertz. Two WAVs can hold the same bytes and say another rate |

An MP3 that does not say its length is counted only as it is read whole. Until then its key and rate
decide: the same bytes have the same frames.

So a file moved, renamed, retagged or copied is the same media. The same song as an MP3 and as a
FLAC is two.

**The audio** is the bytes between a file's tags:

| File | From | To |
|---|---|---|
| WAV, AIFF, FLAC | as [audio-key.md](audio-key.md) has it, built | |
| MP3, new | the first frame, the encoder's own frame included | the file's end, less the tags there |

An MP3's end is found by at most three short reads. From the file's end, each of these is taken
off once if it is there: an ID3v1 tag (the last 128 bytes, beginning `TAG`); an APE tag (its
32-byte footer, beginning `APETAGEX`, gives its size); an ID3v2 tag with a footer (`3DI`). Each
is looked for at the end the one before left. A size that would reach before the first frame is
not a tag, and those bytes stay.

**What it costs.** At most three reads of 64 KiB, an MP3's short ones before them, and no
decoding. On a stick about 70 to 100 ms, and up to 190 for an MP3, worked out from the unit's
measured reads. The cache seldom waits for it ([track-cache.md](track-cache.md#the-key)).

**Two hashes, two jobs.** The audio key says which track a file is. `content_hash`, XxHash64 over
the whole file, says that a copy arrived whole, and is made when a file is sent. Neither is
against forgery.

**Its limit**, accepted in audio-key.md: two files of one length that differ only outside the three
pieces have one key.

**A file a desktop has converted** has other bytes than its source. Its mark is to carry the
source's audio key. It has the source's rate and frames already, so the source on a stick and the
converted file from a desktop are one media. In memory the two stay apart for now
([track-cache.md](track-cache.md#the-key)).

### What changes elsewhere

This is one rule for every document, and some say otherwise today. They change as it is built:

| | Says today | Becomes |
|---|---|---|
| [import.md](import.md), [sync.md](sync.md), [deck-transport.md](deck-transport.md) | one track by the audio key and the frames | the rate as well |
| [import.md](import.md#a-file-in-the-page-form) | a converted file's source is a row of `converted`; with no row the file is its own track | the mark names the source, and the table goes |
| [audio-form.md](audio-form.md) | a mark of 40 bytes in a head of 84, the first sample within 65,636 bytes; two rows with two keys | 48 bytes in a head of 92, the first sample within 65,644; one track. Today's reader takes a longer mark for no mark at all, so every reader and writer of the form changes at once. A mark that differs drops the pages held and loads again; it is to drop them only where the source's key, rate or frames or the converter's version differ |
| [drive.md](drive.md) | a note of a file being added holds a page-form file's first 84 bytes | 92 |
| [audio-key.md](audio-key.md), [audio.md](audio.md) | an MP3's region is not defined | as above, if question 5 is yes |
| [library-development.md](../library-development.md), decision 15 | the page form and its key as they are today | as here |

## 2. Which drive it is

| Identity | From | On |
|---|---|---|
| Drive uid | `.zlktr/drive.conf`, 64 random bits a desktop draws when it prepares the drive | a prepared drive |
| Volume id | the exFAT volume's serial number (4 bytes at byte 100 of its first sector) and its length in sectors (8 bytes at byte 72) | every drive |
| A desktop's library uid | its name under `lib/` in the desktop's tree ([tree.md](tree.md)) | a desktop, in place of both |

The deck reads that first sector already, so the volume id costs no read. A deck writes nothing to
a drive to know it again.

| Case | Is |
|---|---|
| Both have a uid | the same drive when the uids are equal |
| Either has none | the same when the volume ids are. One prepared since is then still known |
| A serial number of 0, and not both with a uid | not known again |
| Formatted again | another drive |
| Renamed, or put in the other socket | the same |
| A stick copied whole onto another | the same identity twice. In one deck at once they are kept apart by their sockets |

USB's own serial number is not used: many sticks have none, or share one.

**The drive only says where to look. The media proves what was found.** A file is never used to
fill a track until its audio key has been checked, so a copied stick, or one changed on a
computer meanwhile, cannot give a track another's audio.

**A drive put back.** For each track held with parts missing, the soonest needed first:

1. the same drive: the file at its old path. Else, or if it is not there:
2. the drive's library, when it has one: the file with that audio key, at any path;
3. the file's key is checked. Equal: the missing parts are read. Not equal: it is left alone, and
   the log says so.

A drive with no library is never searched. The track stays partial until the file is loaded by
hand, which joins it. Any other drive or desktop that has the same media in the same form fills it
too, by step 2.

## 3. How much of it is here

One structure in Core, `Coverage`, that the deck, the library and Desktop all read:

```zig
pub const Coverage = struct {
    media: Media,
    /// The form of the file it was read from: two entries can be of one media.
    form: Form,
    /// The track's pages, each 4,096 frames at 44,100 Hz (93 ms), and how many are here.
    pages: u32,
    here: u32,
    state: enum { whole, filling, window, partial },
    /// A bit a page, page 0 the lowest bit of the first word. An hour is 1,212 words.
    bits: [constants.media.coverage_words]u32,
};
```

| Call | Gives |
|---|---|
| `has(page)`, `whole()` | whether one page is here; whether all are |
| `next(from, .here or .missing)` | the next run of pages, first and end, or none |
| `set(page)`, `clear(page)` | the writer's: `here` moves with the bits |

| Rule | |
|---|---|
| One writer | the cache. It publishes the whole value (4.8 KB), at most once a turn of the disk thread and not for each page, so a copy may be a turn old. That harms nothing, as no audio is read by it |
| The deck's audio never reads it | it reads the pages themselves. This is for the screen, the library and the filling |
| The state | **whole**; **filling**, parts that are needed are still to be read; **window**, all that fits is here, and the rest is read as the deck moves; **partial**, parts missing, and the source away or not readable |
| The deck shows | the missing stretch on the waveform, marked as not here |
| The library shows | the track's row with its state. A partial track can be played by the deck that holds it, and not loaded anew until a source is back |
| Not stored | it is what is in memory now, so no database holds it |

## 4. The list a track came from (outline)

| Part | Stands |
|---|---|
| A list | a folder, a library's view, an album, a playlist or a prepare playlist, with the sort and search that made it. It answers the entry before and after, the end, or "changed" ([deck-transport.md](deck-transport.md#the-prepare-playlists)) |
| A deck follows one | the list its track was loaded from. TRACK SEARCH back and forward walk it |
| Leaving a list | proposed: the deck loads a track from another list, and browsing elsewhere is not leaving (question 2) |
| A prepare playlist | proposed as a value, with its capacity and how a desktop reads a deck's ([deck-transport.md](deck-transport.md#a-prepare-playlist-as-a-value)). Questions 10 to 13 are open |
| To write | rows and storage, the screen, and what a change to a list does to the deck following it |

## 5. The rest of the library (outline)

| Part | Where | Waits for |
|---|---|---|
| Files and tracks, what a scan does | [import.md](import.md), written in full | questions 5, 7 and 8 |
| How the track list is stored | [store.md](store.md) | 9 |
| Tables, and what the first library holds | [tables.md](tables.md), [library-plan.md](../library-plan.md) | 9 |
| Cue points, loops and grids a deck changes | no spec: today a load clears them | to write |
| Plays, and what a deck writes to a drive | [plays.md](plays.md), [the drive's log](../library-development.md#the-drives-log) | the log's approval |
| The drive's folder, and adding a track | [drive.md](drive.md) | to finish after 9 |
| Browsing a library on the deck | [browser.md](browser.md) for folders | to write after 9 |
| Two libraries kept alike | [sync.md](sync.md) | later |

## Tests, written first

Core, pure, all over made files:

1. a file retagged at either end, renamed or copied is one media, for each kind of file
2. an MP3's audio with each tag at its end, each pair, all three, and a false size; vectors by a second program
3. two WAVs of the same bytes and another rate are two media; an MP3 that does not say its length is the same one before and after it is counted
4. a converted file is its source's media
5. each row of the drive table, from made first sectors and `drive.conf`s
6. a file at the old path with another key fills nothing; one at another path with the key does
7. `Coverage` against a plain list of pages, through any order of sets and clears; an hour; the last page
8. after a turn of the cache, what it has published is exactly the pages that can be read; each of the four states

zlktr-xz, with made drives: a stick pulled half way through a load and put back is filled, each
frame right; put in the other socket; a copy on another stick; a changed file left alone (`drive`).

## Questions for the owner

The cache waits for 1 to 6:

| | Question | Proposed |
|---|---|---|
| 1 | What should time mode do for tracks in memory? | while it shows time remaining, or in a track's last 2 minutes, the next track is read on past its first 5 s |
| 2 | Is a playlist or album "left" when the deck loads from another one, or when you browse away? | when the deck loads from another |
| 3 | The same track on two sticks, or on a stick and a desktop: one track in memory, filled from either? | yes, for the same file. A desktop's converted copy stays apart until a test shows its frames line up |
| 4 | Playing into a part that is not here: silence with the track running on, or stop? | silence, running on, the gap shown |
| 5 | An MP3 stays the same track when its tags change? | yes |
| 6 | A whole stick copied to another has the same identity. May Desktop give the copy a new one when it sees both? | yes, after asking |

The rest of the library waits for these:

| | Question | Proposed |
|---|---|---|
| 7 | Two copies of a track in one library: one row? | yes |
| 8 | A track whose files are all gone, with nothing of yours on it: forget it? | yes |
| 9 | The track list as an Arrow file beside SQLite, and tags, notes and filter views after the first version? | yes to both |
| 10 | Prepare playlists 1 and 2: the left deck's and the right's, or either deck's? | either |
| 11 | At a prepare playlist's end: back to the list before it? | yes |
| 12 | Does a deck play from it as soon as it holds a track, or only when chosen? | as soon as it holds one |
| 13 | Is it kept when the unit is switched off? | no, at first |

[import.md](import.md) calls question 5 its 54, question 8 its 55, and question 9 its 28 and 29,
and says what changes there if the answer is another. Four smaller ones are in
[deck-transport.md](deck-transport.md#the-prepare-playlists): whether a prepare playlist belongs
to one drive, whether a played entry leaves it, what an entry whose file is missing shows, and
whether playing skips it.
