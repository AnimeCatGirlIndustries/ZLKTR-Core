# The library (proposed)

What a track is, which drive it is on, how much of it is here, and the list it came from. This is
the one place for the library as it is to be: what the owner has answered, what is asked, and the
order of work. Sections 1 to 3 are specified in full, as [the track cache](track-cache.md) needs
them. Section 4 is an outline, 5 says where the rest stands, and 6 and 7 hold what was agreed of
parts that come later. How tracks are stored waits for question 9 and is proposed apart, in
[tables.md](tables.md), [schema.md](schema.md) and [store.md](store.md).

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
| [import.md](import.md), [deck-transport.md](deck-transport.md) | one track by the audio key and the frames | the rate as well |
| [import.md](import.md#a-file-in-the-page-form) | a converted file's source is a row of `converted`; with no row the file is its own track | the mark names the source, and the table goes |
| [audio-form.md](audio-form.md) | a mark of 40 bytes in a head of 84, the first sample within 65,636 bytes; two rows with two keys | 48 bytes in a head of 92, the first sample within 65,644; one track. Today's reader takes a longer mark for no mark at all, so every reader and writer of the form changes at once. A mark that differs drops the pages held and loads again; it is to drop them only where the source's key, rate or frames or the converter's version differ |
| [drive.md](drive.md) | a note of a file being added holds a page-form file's first 84 bytes | 92 |
| [audio-key.md](audio-key.md), [audio.md](audio.md) | an MP3's region is not defined | as above, if question 5 is yes |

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
| A list | a folder, a library's view, an album, a playlist or a prepare playlist, with the sort and search that made it. It answers the entry before and after, the end, or that the list is gone ([deck-transport.md](deck-transport.md#the-prepare-playlists)) |
| A deck follows one | the list its track was loaded from. TRACK SEARCH back and forward walk it |
| Leaving a list | proposed: the deck loads a track from another list, and browsing elsewhere is not leaving (question 2) |
| A prepare playlist | one a drive, kept on it ([profiles.md](profiles.md)). Proposed as a value, with its capacity and how a desktop reads a deck's ([deck-transport.md](deck-transport.md#a-prepare-playlist-as-a-value)). Questions 11 and 12 are open |
| A list that is changed | from the deck or the desktop, each change one [edit](profiles.md#an-edit), and [what it does](profiles.md#a-list-that-changes-under-a-deck-or-a-screen) to a deck that follows the list |
| To write | rows, and the screen |

## 5. The rest of the library (outline)

| Part | Where | Waits for |
|---|---|---|
| Files and tracks, what a scan does | [import.md](import.md), written in full | questions 5, 7 and 8 |
| How the track list is stored | [store.md](store.md) | 9 |
| Tables, and what the first library holds | [tables.md](tables.md#to-settle-with-question-9) | 9 |
| Waveforms, grids and artwork kept on a drive | section 6 | 9, and the owner's word on section 6 |
| Cue points, loops and grids a deck changes | no spec: today a load clears them | to write |
| Plays, and what a deck writes to a drive | [plays.md](plays.md), [the drive's log](drive.md#the-drives-log-proposed) | the log's approval |
| AAC | [convert.md](convert.md#aac-converted-by-the-desktop-proposed) | the owner: when |
| The drive's folder, and adding a track | [drive.md](drive.md) | to finish after 9 |
| Browsing a library on the deck | [browser.md](browser.md) for folders | to write after 9 |
| Two libraries kept alike | section 7 | later |

### The owner's answers

| | Answer |
|---|---|
| Play counts | they stay |
| A count in a file's tags | "play should be synced to the file, and seeded on import. We are going to set up a conversion tool, but that should use seratos values for instance." |
| Who writes into an audio file | "for now we should just have each device manage the library they are working with. If the controller has a 9p drive mounted and playing files, the play count should be updated." |
| A rating in a file's tags | "0/null is unrated. 57 one star, 114 two, etc. The ranges sound correct as well." Built ([tags.md](tags.md)) |
| The track list as columns | "yes, I was also thinking a columnar data store a la polars. Then the playlists just have the references to the tracks. The library data like playlists, history, filters, etc could be in sqlite. Then stream of whatever the columnar store is for the track itself." (relayed, 2026-12-03). What it holds is question 9 |
| Its format | "we can use a vanilla arrow file in our container format" ([store.md](store.md)) |
| One database file a library | and what can be made again from the audio, the beat grid among it, in a container format of our own. Assets are a table that points to a file, which the [store](store.md) would change. All of it under `.zlktr` (2026-11-29) |
| A library made on a deck | a deck's scan may make one on a stick that has none: yes, at the version the deck knows (relayed, 2026-11-22) |
| The deck's library | "the library thread should certainly be it's own thing" ([schema.md](schema.md#the-thread-that-calls-it)) |
| Settings | a file in the drive's one dot folder, which the library is in too; kept over a restart, saved as each is changed, and changed when the chosen drive is ([settings-store.md](settings-store.md#the-chosen-drive); 2026-12-24). Today `deck.conf` at the root. Proposed name: `.zlktr/settings.conf`. Not asked: settings with no drive in, and whether a controller makes the folder on a drive nobody prepared ([ui-plan.md](../ui-plan.md), 3 and 14) |
| Next and previous track | from the view the track was loaded from, in its order. A playlist may wrap at its end |
| Prepare playlists | one a drive: SHIFT + USB 1 shows the one of the drive in USB 1, SHIFT + USB 2 the other's. Adding goes to the chosen drive's, either deck plays from either, and it is kept on the drive when the player is switched off (relayed, 2027-01-02) |
| A drive and a desktop | may be tied into one profile, the desktop its primary. A drive put in only asks, and a person clicks Enable in the application every time. Lists are changed from both sides, and an entry is a reference to a file ([profiles.md](profiles.md#what-is-decided); relayed, 2027-01-02) |
| Two libraries kept alike | "simple dumb syncing" for now, taken up later |

Open too, for when their part comes: whether a rating is written to a file, and
into which field a count is, where the file holds Serato's and no standard one (proposed: the field
that is there); which count wins where a file's and the library's differ (proposed: the higher);
whether the "meta file" the owner spoke of is the store and the database together and not a new file
(taken so, to confirm); whether the first version leaves out a library made on a deck (proposed: yes,
a desktop makes them, which changes the answer above for a time); whether a drive prepared for
another program is read (proposed: no, a collection reaches a drive through Desktop's import).

## 6. What is kept beside the database

**Proposed; the owner has not been asked.** What can be made again from a track's audio: its overview,
its detail waveform, the analysed grid, the jog's artwork, an MP3's sample index. The form was worked
out with the deck and Desktop, and is specified byte by byte when it is built. For the owner to say:
whether a grid that a person edited is a row of the database, where the owner's words put the grid in
the container; packs of bounded size; who tidies them; and whether a deck keeps what it makes.

| | Because |
|---|---|
| A few packs of bounded size under `.zlktr`, any kind in any pack. Not a file a track, nor a file a kind | exFAT finds a name by reading its directory, and a library has 43,669 tracks; detail alone is 5.9 GiB, which one file could not be tidied without writing again |
| A pack is grown ahead in fixed steps, while no load reads the drive | a deck's write then takes no space and changes no directory. Measured on the deck's kernel in the emulator: 4 KiB written inside a grown file and synced wrote its own 4 KiB and nothing more |
| An entry is written past every entry a row names, and synced, and then its row is committed. Nothing is written over in place | a pull leaves bytes that no row names, and the old entry or the new one |
| An entry says what it is, its version, whose audio it is, and a hash of its body | one that does not pass is absent and made again |
| One entry for a track's whole detail, in blocks of 4 KiB that each have a hash, over the audio key and the block's number in the track's detail too, never its place in the pack | a row for each block makes the database nearly four times as large; a hash over the whole would read 144 KB to show ten seconds; a block left by another track cannot pass; and tidying copies blocks as they are |
| A grid that a person edited is a row of the database | it cannot be made again, so losing a pack loses nothing |
| No waveform for a row is kept | it is made from the overview |
| Desktop makes packs, tidies and deletes them. A deck adds to space already grown, and may grow a pack while no load reads the drive. With no room it writes nothing | tidying rewrites up to a pack |
| What a deck makes as it loads is its peaks alone, marked so, in rows of its engine's rate, 441 frames. Desktop puts a full one in its place | the deck makes no bands |
| First figures | 1 GiB a pack, grown 16 MiB at a time, 2,048 pairs at most in a sample index. 6.6 GiB in all for 43,669 tracks. An overview with its header is 4,132 bytes, so it takes two blocks |

## 7. Two libraries kept alike

Later, and not designed in full. What the tables are to allow, and what is proposed of the rest:

| | |
|---|---|
| What changed | each library counts its changes, and every row has the count of its last. What a peer lacks is then one range of an index. Never a clock: a deck has none |
| A row deleted | stays, marked, until every known peer has it |
| The same track in both | by `uid` if it was copied from one to the other. Else by section 1's media, and the receiver takes the sender's `uid` |
| Plays | both sides' are kept, each once by its `uid`, so counts add up |
| A tied drive's lists | as [profiles.md](profiles.md#a-tied-profile) has it: the desktop is the primary. A copy is kept aside only at a first tie |
| Anything else | changed on one side: that side's. On both: this computer's, the drive's kept aside and shown. Not agreed by the owner |
| A value a person set | wins over one a file gave, on either side. A point a person cleared is kept as long as its track, or the file's next reading brings it back ([import.md](import.md#what-is-a-persons)) |
| What a file told of plays (`file_plays`) | where the other side has those as plays, neither adding nor the higher is right. Open |
| A list changed on both sides, the drive not tied | both are kept, the other as a copy named for its drive |
| A row whose track the other side has not | the sender sends the track with it, or is asked for it |
| A track deleted here | whether it goes from a drive, and its file with it, is open |
| A library's key, where its files are, its packs' rows | never cross |
| Who does it | Desktop. A deck never joins two libraries |
| A file sent | whole and proved by its `content_hash` before a row names it |

## 8. Measured

| | Conditions |
|---|---|
| A flash drive alone reads 19.5 MiB/s on a jack and 19.3 behind a hub; two at once 14.2 each, as both jacks share one 480 Mbit/s port. 4 KiB at a new place takes 20 to 30 ms | the unit, 2026-12-24, `dd`, the deck running with no track playing |
| A database opens in 17.9 ms cold. 12 rows take 28.7 ms cold and 0.31 warm. Eight plays commit in near 200 ms, at worst 2 s. The drive stalls 1 to 6 s every 25 to 30 commits. A directory is read in near 65 ms | the unit, 2026-11-22, one exFAT drive, 43,669 made-up tracks, an earlier schema |
| The database is 246.3 MiB as [schema.sql](schema.sql) has it, and 50.4 with what [tables.md](tables.md#to-settle-with-question-9) proposes. The tracks as an Arrow file are 16.9 | a host, 2026-11-30, the same count of made-up tracks with short texts |
| 64 rows along a sort: 128 us, at worst 237 | an M1, 2026-12-03, the file cached |

## 9. Order of work

| | Work | Done when |
|---|---|---|
| 1 | [The track cache](track-cache.md), and sections 1 to 3, after questions 1 to 6 | the tests below |
| 2 | A path's bytes carried between macOS and the deck's exFAT ([O26](../open.md)) | the same bytes come back |
| 3 | The store, after questions 7 to 9 and the log's approval. Its reader before its writer | Desktop writes a library that opens again, and the deck's 32-bit build reads it |
| 4 | A prepared drive: Desktop writes `.zlktr`, and the deck browses and loads by it, and finds the texts that begin with what was typed ([schema.md](schema.md)) | on the unit: open within 36 ms cold, 12 rows within 58 ms cold and 0.62 warm, and no playing deck runs out while the log is written. The limits are twice the readings above. A text typed finds what test 9 says |
| 5 | A deck browses another device's library | a play heard for 30 s is counted once across a retry and a restart of the link |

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
9. a text typed finds every row that begins with it as [schema.md](schema.md#sorting-text-a-sort-key)'s rules for a typed prefix have it, and no other, in the sort's order, against a plain walk of the rows by the same rules: "80" finds "808 State"; "the be" finds The Beatles and "the" alone does not; a text that folds to the empty text finds the untitled, and "!!!", which does not, finds "!!!"; one cut at 64 bytes; one that no row begins with. Where the store keeps keys, which question 9 settles, a fold of another version refuses the search by name and the list still reads sorted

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
| 11 | At a prepare playlist's end: back to the list before it? | yes |
| 12 | Does a deck play from it as soon as it holds a track, or only when chosen? | as soon as it holds one |

[import.md](import.md) calls question 5 its 54, question 8 its 55, and question 9 its 28 and 29,
and says what changes there if the answer is another. 10 and 13 are [answered](#the-owners-answers). Two
smaller ones are in [deck-transport.md](deck-transport.md#the-prepare-playlists): whether a played entry leaves a
prepare playlist, and whether playing on, at a track's end,
skips one whose file is missing.
