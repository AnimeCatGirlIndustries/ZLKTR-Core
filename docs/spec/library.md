# The library (proposed)

The one place for the library as it is to be: what the owner has answered, what is asked, and the
order of work. What a library is made of is [tracks.md](tracks.md), and how it learns what is on a
disk [scan.md](scan.md). Here are the parts that [the track cache](track-cache.md) needs, in full:
when two files hold the same audio, which drive a file is on, and how much of it is here. Section 4
is an outline, 5 says where the rest stands, and 6 and 7 hold what was agreed of parts that come
later. How tracks are stored is proposed in [tables.md](tables.md), [schema.md](schema.md) and
[store.md](store.md).

Of sections 1 to 4, only the audio key and the region it is made of are built.

## 1. When two files hold the same audio

Two files are one **media** when all of these are equal:

| Part | Is |
|---|---|
| Audio key | XxHash64 over the length of the file's audio and three pieces of it, 64 KiB each, from its start, middle and end ([audio-key.md](audio-key.md)) |
| Frames | how many the audio has, at its own rate. Not of an MP3, [whose count is what one frame in it says](#1-when-two-files-hold-the-same-audio) |
| Rate | in hertz. Two WAVs can hold the same bytes and say another rate |

So a file moved, renamed, retagged or copied is the same media. The same song as an MP3 and as a
FLAC is two. A media is not a track: [several tracks](tracks.md#the-audio-and-the-track-on-it) may be on
one, each with its own cues.

**The audio** is the bytes between a file's tags:

| File | From | To |
|---|---|---|
| WAV, AIFF | as [the fingerprint](../../../docs/specs/audio/fingerprint.md#layout) has it, built | |
| FLAC | the first frame | the file's end, less the tags there |
| MP3 | the first frame of audio, behind the encoder's own frame | the file's end, less the tags there |

An MP3's and a FLAC's end is found by at most three short reads. From the file's end, each of these is taken
off once if it is there: an ID3v1 tag (the last 128 bytes, beginning `TAG`); an APE tag (its
32-byte footer, beginning `APETAGEX`, gives its size, and by a flag that a header of 32 bytes more stands before it); an ID3v2 tag with a footer (`3DI`). Each
is looked for at the end the one before left. A size that would leave no audio is
not a tag, and those bytes stay. A tag of another kind there, Lyrics3 among them, counts as audio, and so does one that stands in another order than this.

**The encoder's frame** (`Xing`, `Info` or `VBRI`) is the first frame of most MP3s and holds no sound: counts, and how many samples to leave out at either end. It is no part of
the key, as programs that write a tag write it anew. Measured on 12 generated files, by lame and by ffmpeg, at constant and variable rates: with it in the region, ffmpeg writing a title changed the
region of 3 files of 4; without it none, nor did adding or removing that frame. Leaving it out costs no read.

What it says of the length is then no part of the audio either. In those files one sound had 882,000, 883,055 or 883,584 frames by what the encoder's frame said. So:

| An MP3's | |
|---|---|
| frames | are never compared. Its key and its rate are its media |
| samples left out at its start (`skip`) | may change with the encoder's frame, mostly by 576, 13 ms, and two files of one audio may have two. The file's row keeps its own |
| a track's points, loops, grid and [sections](#what-is-found-in-a-tracks-audio) | are counted from the start of the track under one `skip`, which **the track keeps and is sent with them**. They are never rewritten. Whoever uses them on a file adds the track's `skip` less the file's: at a load of any file of the audio, after the track went to another file, on a drive whose copy has the old frame, and on a converted copy, whose mark has the `skip` of the source it was cut from |
| a point set while a file is open | is stored the other way: with the file's `skip` added and the track's taken off. So a cue set on an older copy lies right on every other. The same is done with a point from a file's tags. What is stored is signed and may be below 0; only what is used on a file is held inside it |
| one that falls outside the file | a cue, or an end of a loop, is put at the file's first or last frame, and a loop with no length left is not used. An anchor of the grid is never moved: one before the start gives way to the first beat of its stretch that is at 0 or later, or goes where the stretch has none; one past the end goes, and the tempo that led to it runs on |
| copies with two `skip`s, or two counts of frames | are one audio to a library, and two entries to the [track cache](track-cache.md#the-key), which holds samples |

### What a program may do to a file

| Done to an MP3 | Its key | Its track |
|---|---|---|
| A tag written, changed or removed, at either end, of the kinds and in the order [above](#1-when-two-files-hold-the-same-audio) | stands | the same |
| One of another kind at the end, or in another order | changes | the same, by the rule for a file changed in place, where its length in bytes is as before; else a new one |
| The encoder's frame written anew, added or removed | stands | the same, its points used as above |
| Padding, zeros or the rest of an old tag before the first frame | stands, as the region begins at the frame | the same |
| A second ID3v2 tag at the start | stands. Up to four in all are passed over ([audio.md](audio.md)) | the same. Texts are read from the first |
| A tag in the middle, as where two files were joined | is audio, and stands: a program that writes tags does not touch it | the same |
| Its loudness changed by a gain tool, which writes into every frame | changes. To leave the gain out, each piece would be taken apart frame by frame | the same, by [the scan's rule for a file changed in place](scan.md#which-file-is-which): its audio is as long as before and its tags say the same. That such tools keep the length follows from how they work, and no such tool was run |
| The same, and moved before the next scan | changes | a new one. The old one stays as missing if anything of a person's is on it |
| Cut short, or joined to another | changes, as the region's length is in it | a new one: cues past its end would be wrong |
| Encoded again | changes | a new one, but where it comes out as long in bytes, under the same `skip` and the same tags: then the same, and its points lie right. Encoding at one constant rate does: an MP3 encoded again at 192 kbit/s, by lame and by ffmpeg, was as long to the byte |

A WAV's and an AIFF's audio lies in a chunk of its own, so no tag changes their keys. A FLAC's tags stand before its audio, and one of the three above put behind it is no part of it.

**What it costs.** At most three reads of 64 KiB, an MP3's and a FLAC's short ones before them, and no
decoding. On a stick about 70 to 100 ms, and up to 190 for an MP3 or a FLAC, worked out from the unit's
measured reads. The cache seldom waits for it ([track-cache.md](track-cache.md#the-key)).

**Two hashes, two jobs.** The audio key says which audio a file holds. `content_hash`, XxHash64 over
the whole file, says that a copy arrived whole, and is made when a file is sent. Neither is
against forgery.

**Its limit**, `not-a-checksum` of [the fingerprint](../../../docs/specs/audio/fingerprint.md#the-number): two files of one length that differ only outside the three
pieces have one key.

**A file a desktop has converted** has other bytes than its source. Its mark is to carry the
source's audio key. It has the source's rate and frames already, so the source on a stick and the
converted file from a desktop are one media. In memory the two stay apart for now
([track-cache.md](track-cache.md#the-key)).

### What changes elsewhere

This is one rule for every document, and some say otherwise today. They change as it is built:

| | Says today | Becomes |
|---|---|---|
| [audio-form.md](audio-form.md) | a mark of 40 bytes in a head of 84, the first sample within 65,636 bytes; two rows with two keys | 48 bytes in a head of 92, the first sample within 65,644; one track. Today's reader takes a longer mark for no mark at all, so every reader and writer of the form changes at once. A mark that differs drops the pages held and loads again; it is to drop them only where the source's key, rate, `skip` or frames or the converter's version differ. It gets the source's `skip` with its key |
| [drive.md](drive.md) | a note of a file being added holds a page-form file's first 84 bytes | 92 |

## 2. Which drive it is

| Identity | From | On |
|---|---|---|
| Drive uid | `.zlktr/drive.conf`, 64 random bits drawn by what makes the drive a library, a desktop or recovery | a prepared drive |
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
| A list | a folder, a library's view, an album, a playlist or a prepare playlist, with the sort and search that made it. It answers the entry before and after, the end, or that the list is gone ([prepare-playlists.md](prepare-playlists.md)) |
| A deck follows one | the list its track was loaded from. TRACK SEARCH back and forward walk it |
| Leaving a list | proposed: the deck loads a track from another list, and browsing elsewhere is not leaving (question 2) |
| A prepare playlist | one a drive, kept on it ([profiles.md](profiles.md)). Proposed as a value, with its capacity and how a desktop reads a deck's ([list.md](list.md)). Questions 11 and 12 are open |
| A list that is changed | from the deck or the desktop, each change one [edit](list-edit.md), and [what it does](list-place.md) to a deck that follows the list |
| To write | rows, and the screen |

## 5. The rest of the library (outline)

| Part | Where | Waits for |
|---|---|---|
| Files, tracks, songs and lists | [tracks.md](tracks.md), written in full | |
| What a scan does, and a library made on a drive | [scan.md](scan.md), [drive-library.md](drive-library.md), written in full | |
| How the track list is stored | [store.md](store.md) | |
| Tables, and what the first library holds | [tables.md](tables.md#to-settle-before-the-tables-are-fixed) | the two above, agreed |
| Waveforms, grids and artwork kept on a drive | section 6 | the owner's word on section 6 |
| The cue point, hot cues, loops and stored cue points, and a track's start and end | [points.md](points.md) | the owner, on what is open there, and the tables |
| A grid that a deck changes | [section 6](#what-is-found-in-a-tracks-audio) has what is kept. Today a load clears it | the tables |
| Plays, and what a deck writes to a drive | [plays.md](plays.md), [the drive's log](drive.md#the-drives-log-proposed) | the log's approval |
| AAC | [aac.md](aac.md) | the owner: when |
| The drive's folder, and adding a track | [drive.md](drive.md) | the tables |
| Browsing a library on the deck | [browser.md](browser.md) for folders | the tables |
| Two libraries kept alike | section 7 | later |

### The owner's answers

| | Answer |
|---|---|
| Play counts | they stay |
| A count in a file's tags | "play should be synced to the file, and seeded on import. We are going to set up a conversion tool, but that should use seratos values for instance." |
| Who writes into an audio file | "for now we should just have each device manage the library they are working with. If the controller has a 9p drive mounted and playing files, the play count should be updated." |
| A rating in a file's tags | "0/null is unrated. 57 one star, 114 two, etc. The ranges sound correct as well." Built ([tags.md](tags.md)) |
| The track list as columns | "yes, I was also thinking a columnar data store a la polars. Then the playlists just have the references to the tracks. The library data like playlists, history, filters, etc could be in sqlite. Then stream of whatever the columnar store is for the track itself." (relayed, 2026-12-03). Beside SQLite, and tags, notes and filter views after the first version: yes (relayed, 2027-01-02) |
| Tracks, files and songs | a track refers to a file, and must; it has its own cues and loops. Every file in the library has at least one. A song may refer to many tracks: album, EP, club, live. Plays are counted for each and summed for the song. Albums, EPs and playlists are one kind of list, of tracks and never of songs, may set how they play, and may be made from a folder. Songs are to aid in searching. Live and explicit are each a filter ([tracks.md](tracks.md#interfaces), [songs.md](songs.md), [lists.md](lists.md); relayed, 2027-01-02) |
| A file whose tags change | the same track: yes (relayed, 2027-01-02). An MP3 is known by its audio for that (relayed). Which of its bytes are its audio is [the rule here](#1-when-two-files-hold-the-same-audio), chosen from measurements and not asked. A tag that a program puts behind a FLAC is no part of its audio either, so that it stays the same track: yes (relayed, 2027-01-02) |
| A track whose files are all gone | goes only when nothing of theirs is on it (relayed, 2027-01-02) |
| A scan | "ideally you check a last modified against the db"; "this can also be done on the application, and if you copy files correctly, should be fairly transparent" ([scan.md](scan.md), [drive-copy.md](drive-copy.md); relayed, 2027-01-02) |
| Its format | "we can use a vanilla arrow file in our container format" ([store.md](store.md)) |
| One database file a library | and what can be made again from the audio, the beat grid among it, in a container format of our own. Assets are a table that points to a file, which the [store](store.md) would change. All of it under `.zlktr` (2026-11-29) |
| A library made on the player | "this should be done from recovery", as is a format (relayed, 2027-01-02). It takes the place of an answer of 2026-11-22, by which a deck's own scan could make one. The running player never scans: a new file is browsed in its folder and played, and joins the library at a scan in recovery or in the application (relayed, 2027-01-02) |
| The list of all tracks | "every version but a top results, filtered however, grouped by song in an accordion with a single, top or full view, along when there is only a single result. These should have clear visual indicators and easy to change state, this state should also persist, have defaults, and clear" ([track-list.md](track-list.md); relayed, 2027-01-02) |
| The deck's library | "the library thread should certainly be it's own thing" ([schema.md](schema.md#the-thread-that-calls-it)) |
| Settings | a file in the drive's one dot folder, which the library is in too; kept over a restart, saved as each is changed, and changed when the chosen drive is ([settings-store.md](settings-store.md#the-chosen-drive); 2026-12-24). Today `deck.conf` at the root. Proposed name: `.zlktr/settings.conf`. Not asked: settings with no drive in, and whether a controller makes the folder on a drive nobody prepared ([settings-store.md](settings-store.md#open)) |
| Next and previous track | from the view the track was loaded from, in its order. A playlist may wrap at its end |
| Prepare playlists | one a drive: SHIFT + USB 1 shows the one of the drive in USB 1, SHIFT + USB 2 the other's. Adding goes to the chosen drive's, either deck plays from either, and it is kept on the drive when the player is switched off (relayed, 2027-01-02) |
| A drive and a desktop | may be tied into one profile, the desktop its primary. A drive put in only asks, and a person clicks Enable in the application every time. Lists are changed from both sides, and an entry is a reference to a track ([tied-profile.md](tied-profile.md#interfaces), [track-reference.md](track-reference.md); relayed, 2027-01-02) |
| Two libraries kept alike | "simple dumb syncing" for now, taken up later |

Open too, for when their part comes: whether a rating is written to a file, and
into which field a count is, where the file holds Serato's and no standard one (proposed: the field
that is there);
whether the "meta file" the owner spoke of is the store and the database together and not a new file
(taken so, to confirm); whether a drive prepared for
another program is read (proposed: no, a collection reaches a drive through Desktop's import).

## 6. What is kept beside the database

Decided: a track's [spectrogram](spectrogram.md) is kept on the drive, as its other data is, and made once, by the application or the player. Decided too: [what a track is analysed for](#what-is-found-in-a-tracks-audio), and that a person's correction stands. **The rest is proposed; the owner has not been asked.**

What can be made again from a track's audio: its waveform in [three sizes](waveform-sizes.md),
its spectrogram, its transients and the grid found in it, the jog's artwork, an MP3's sample index. The form was worked
out with the deck and Desktop, and an entry's bytes are [pack.md](pack.md)'s, which is built. For the owner to say:
whether a grid that a person edited is a row of the database, where the owner's words put the grid in
the container; packs of bounded size; who tidies them; and whether a deck keeps what else it makes.

| | Because |
|---|---|
| A few packs of bounded size under `.zlktr`, any kind in any pack. Not a file a track, nor a file a kind | exFAT finds a name by reading its directory, and a library has 43,669 tracks; the waveforms' rows alone are [11.8 GiB](waveform-sizes.md#interfaces), and the spectrograms about 5.6, or 10.6 at [50 steps a second](spectrogram.md), which one file could not be tidied without writing again |
| A pack is grown ahead in fixed steps, while no load reads the drive | a deck's write then takes no space and changes no directory. Measured on the deck's kernel in the emulator: 4 KiB written inside a grown file and synced wrote its own 4 KiB and nothing more |
| Nothing is written over in place, and an entry is [synced before its row is committed](pack.md#writing-one) | a pull leaves bytes that no row names, and the old entry or the new one |
| An entry says what it is, its form, whose audio it is, and has [a hash for each 4 KiB of its body](pack.md#an-entry) | one that does not pass is absent and made again |
| One entry for a track's whole detail, and one for its spectrogram, and none says its place in the pack | a row for each block makes the database nearly four times as large; a hash over the whole would read 144 KB to show ten seconds; a block left by another track, or of another kind, cannot pass; and tidying copies blocks as they are |
| A grid that a person edited is a row of the database | it cannot be made again, so losing a pack loses nothing |
| A browser row's waveform is in [a file with all the others'](waveform-sizes.md#the-small-ones-together), and in no pack | a page of the browser shows tracks from anywhere, and a place on a drive takes 20 to 30 ms to reach |
| Desktop makes packs, tidies and deletes them. A deck adds to space already grown, and may grow a pack while no load reads the drive. With no room it writes nothing | tidying rewrites up to a pack |
| What a deck makes of a waveform as it loads is its peaks alone, marked so, in rows made at its engine's rate. Desktop puts a full one in its place | the deck makes no bands |
| First figures | [a pack's](pack.md#writing-one); 2,048 pairs at most in a sample index. About 19.7 GiB in all for 43,669 tracks, 11.8 of it the waveforms' rows, 5.6 spectrograms and at most 1.8 [transients](#what-is-found-in-a-tracks-audio), or 24.7 with the spectrograms at 50 steps a second |

### What is found in a track's audio

Decided (relayed, 2027-01-02): a track is analysed for its transients and its beats, a best guess of where a bar begins is given
wherever it has beats, and what a person corrects is kept over it. A track whose signature nothing says is in 4/4. The rest is proposed, and agreed with
whoever defines the timing (the umbrella's `docs/development/timing-plan.md`), which has the method, its comparison with grids known to be right, and the form of a grid.
Here is what is kept, where, and when it is made.

| | Belongs to | Kept |
|---|---|---|
| The transients found: a frame and a strength each, 5 bytes, 25 for each second of the track at most, a first value | the audio: its key, its rule and its rate | an entry of their own in a pack. Never in a player's memory, as nothing there reads them. They go to a drive all the same: a person may correct a grid at a computer that has the drive and not the file's first library |
| The grid found: its beats, its sections, and how sure it is | the audio | an entry of its own. Where no beat was found it says so, so that it is not looked for again |
| The grid in a file's tags, or a tempo alone | the track | a row, from the file ([tables.md](tables.md#to-settle-before-the-tables-are-fixed)) |
| A grid a person made or moved | the track | a row, by a person |
| A section a person set: where a bar begins, and the signature from there | the track | a row each, by a person |

So two tracks with one audio share what was found, and what a person set on one is not on the other. Nothing found is ever written over a row.

Both entries say the rate and the `skip` that their frames are counted under, and those are the source file's own: two files of one audio may have two `skip`s. What is found in
[a converted copy](#what-changes-elsewhere), which has its source's key and another rate, is put in its source's frames before it is kept. Whoever uses an entry on a file adds the entry's `skip` less the
file's, and goes from rate to rate as `Marks.at` does for a point ([marks.md](marks.md)).

**The beats in use** are the first of these that has beats:

| | |
|---|---|
| 1 | a person's grid |
| 2 | the grid in the file's tags |
| 3 | the grid found |

A tempo alone, as a tempo tag gives, has no beats, so it gives way to a grid found, and the tempo shown is then the grid's. Where no beat was found it is used: there is a tempo, and no beat has a place.

**The bars in use** are the sections of the first of these that has any, over those beats:

| | |
|---|---|
| 1 | a person's sections, and with them those that the grid in use states |
| 2 | the found ones that a person's grid took with it; else those of the grid found, where the two grids agree. None of either once a person has cleared any section |
| 3 | one from beat 0 as the grid numbers it, in 4/4 |

| Case | |
|---|---|
| A section that the grid in use only took, as no source stated it | is none of these: a grid whose file says nothing of bars has the ones found |
| Two grids agree | when each beat of the one is within an eighth of a beat of one of the other's, one for one and both ways, from the later of their first anchors to the track's end: a first value, which the comparison is to test. So a grid at half or double does not |
| A person's sections and stated ones | lie together in order, and where two begin at one beat the person's is used |
| A person's sections over found ones | the found ones are not used at all |
| Before the first section | the first is carried back to the track's start, its signature with it. So the one put right at the 33rd beat is right from the start, and a 3/4 set in the middle of a track that states nothing is 3/4 from the start, which is right for a track in 3/4 throughout. Of a track that does change there, a person sets 4/4 near the start and 3/4 at the change |
| Where a person's section begins | at the beat nearest its frame, and of two as near the earlier. Of two of a person's that come to one beat, as in a grid at half the tempo, the one whose frame is nearer, then the later |
| More than the 16 a grid holds | a person's stay and the stated ones go, the last first. A person's 17th is refused when it is set, and so is a 17th clearing. Where two libraries together give more, the first 16 in the track are used |
| A person moves the grid | theirs begins as a copy of the one in use, with every section it states, and the found ones where there were any for it by the second row above, whether or not a person's section or a clearing hides them. Each keeps its word, stated or found, and goes with the beats. What hides one moves with it, and still hides it. The person's sections, and their clearings, move by the same frames in the same change, and the grid's row keeps the sum of its moves |
| SNAP GRID | moves the grid so that the beat nearest the cue point is on it, and sets a section there, in one change |
| A person's grid is taken back | the file's, or the found one, is in use again, and the person's sections and clearings go back by the sum of its moves in the same change, those set since a move too. There is no choice of no grid |
| A person's section, or a clearing, is taken back | what lies under it is used again |
| A person clears a stated section | a row says so at its frame. No section stated at the beat nearest it is used, whatever is read later, and no found one takes its place |
| A person clears a found one | the same row, and no found one is used for the track any more: a later analysis may name the same bars from another beat. What is left is the person's and the stated ones, else 4/4 from beat 0 |
| A person moves a section that is stated or was found | it is cleared and one of their own set, in one change. Taken back, both go |
| The track has no beats | the sections are kept and not used. There is no grid to move, by SNAP GRID or otherwise: refused |
| A person says where a bar begins on a track with a tempo alone | that makes a person's grid: one anchor there, at the tempo then shown, which it keeps whatever the file's tags say later, and a section there, in one change. It stands over what an analysis finds later. Taken back, both go, and the beats in use are again the first of the list above: a grid found since, else the tempo alone. With no tempo either it is refused |
| The file's sound was changed in place, and it is [the same track](scan.md#which-file-is-which) | the entries are another audio's, and are made. The rows stay |

**When it is made:** in one pass over the file, by the application, after [the scan](scan.md) has given the file its row, and never in the scan, which decodes nothing. So a collection
is listed, and plays, before it is analysed.

| | |
|---|---|
| The pass | decodes the file once, at its own rate, and makes [the waveform's three sizes](waveform-sizes.md), the spectrogram, the transients and the grid of it: those that are missing, and that [can be made](spectrogram.md) at its rate and its length. Transients and a grid can at any |
| Which files | the application's own folders, and a drive [tied to this desktop](scan.md#who-scans). Any other drive only when a person asks. Where the computer has the audio's entries already they are copied, and not made again |
| A file with no row, as on a drive with no library | may be analysed when a person loads it. What is found is kept until the program ends |
| A file that cannot be decoded to its end | is not tried again until it, or what reads it, has changed: its row keeps the number of the reader that failed (`unread`) |
| Which is next | one that a person loads or puts on a prepare playlist, then the rest in the order they came in, a first choice |
| The transforms | the grid's method begins from [the spectrogram's](spectrogram.md), one each 10 ms, before the greatest of them is taken for a step, and places each transient in the samples. It may take others of its own, and does not wait for a spectrogram |
| Each entry | has its form's number, and that of the method that made it. A newer method makes that entry again and no other. One from a newer program is left as it is, and used where its form can be read |
| A pass cut short | keeps the entries that were whole. The next makes the others |
| An entry that comes while its track is loaded | the old one is used until the new one's row is committed. What the new one changes is the plan's: the marks, and nothing that is heard |
| To a drive | each entry goes with the track's others ([drive-copy.md](drive-copy.md)) |
| While a file is converted for a player | the same samples could be analysed, and the result sent with them. Later |
| On the player | a track with none of these has its waveform made as it loads, and its spectrogram [once it is whole in memory](spectrogram.md). It has no grid found until the time that takes is measured there |

About 1.8 GiB of transients at the most, 5 bytes each, for 43,669 tracks of six minutes, and 171 MiB of grids, a block of 4 KiB each, worked out.

## 7. Two libraries kept alike

Later, and not designed in full. What the tables are to allow, and what is proposed of the rest:

| | |
|---|---|
| What changed | each library counts its changes, and every row has the count of its last. What a peer lacks is then one range of an index. Never a clock: a deck has none |
| A row deleted | stays, marked, until every known peer has it |
| The same track in both | by `uid`. A track with none of a person's things on it, whose audio the other side has, becomes the other's by [the rule for a file met in a second place](tracks.md#the-same-file-met-in-a-second-place) |
| Plays | both sides' are kept, each once by its `uid`, so counts add up |
| A tied drive's lists | as [tied-profile.md](tied-profile.md) has it: the desktop is the primary. A copy is kept aside only at a first tie |
| Anything else | changed on one side: that side's. On both: this computer's, the drive's kept aside and shown. Not agreed by the owner |
| A value a person set | wins over one a file gave, on either side. A point a person cleared is kept as long as its track, or the file's next reading brings it back ([scan.md](scan.md#what-is-a-persons)) |
| What a file told of plays (`told`, `added`) | what is new of it is worked out again by the side that takes it, against what that library has for the audio ([plays](songs.md)). Where the other side has those plays as rows that come later, they are counted twice. Open |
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
| The database is 246.3 MiB as [schema.sql](schema.sql) has it, and 50.4 with what [tables.md](tables.md#to-settle-before-the-tables-are-fixed) proposes, to which the spectrograms' rows add 3.2 and the transients' as much, worked out. The tracks as an Arrow file are 16.9 | a host, 2026-11-30, the same count of made-up tracks with short texts |
| 64 rows along a sort: 128 us, at worst 237 | an M1, 2026-12-03, the file cached |

## 9. Order of work

| | Work | Done when |
|---|---|---|
| 1 | [The track cache](track-cache.md), and sections 1 to 3, after questions 1 to 4 and 6 | the tests below |
| 2 | A path's bytes carried between macOS and the deck's exFAT ([not decided](../plan.md#not-decided)) | the deck lists what the Mac composed. That a Mac lists names decomposed, and composes them as it writes, is [known](store.md#a-path) |
| 3 | Tracks, songs and lists as values, and the scan's rule ([tracks.md](tracks.md), [scan.md](scan.md)), pure | their tests |
| 4 | The store, after the log's approval. Its reader before its writer | Desktop writes a library that opens again, and the deck's 32-bit build reads it |
| 5 | A prepared drive: Desktop writes `.zlktr`, and the deck browses and loads by it, and finds [the tracks by the beginnings of words](track-list.md#what-is-typed) | on the unit: open within 36 ms cold, 12 rows within 58 ms cold and 0.62 warm, and no playing deck runs out while the log is written. The limits are twice the readings above. A text typed finds what test 9 says |
| 6 | A deck browses another device's library | a play heard for 30 s is counted once across a retry and a restart of the link |

## Tests, written first

Core, pure, all over made files:

1. a file retagged at either end, renamed or copied is one media, for each kind of file
2. an MP3's and a FLAC's audio with each tag at its end, each pair, all three, and a false size; vectors by a second program
3. two WAVs of the same bytes and another rate are two media; an MP3 that does not say its length is the same one before and after it is counted
4. a converted file is its source's media
5. each row of the drive table, from made first sectors and `drive.conf`s
6. a file at the old path with another key fills nothing; one at another path with the key does
7. `Coverage` against a plain list of pages, through any order of sets and clears; an hour; the last page
8. after a turn of the cache, what it has published is exactly the pages that can be read; each of the four states
9. a text typed finds every track where each word of it begins a word of the title, the artist or the album ([track-list.md](track-list.md#what-is-typed)), and no other, in the sort's order, against a plain walk of the rows by the same rule: "80" finds "808 State"; "beat" and "the beat" find The Beatles; "lights" finds "Northern Lights" and "ights" does not; a word behind a bracket or a dash; "dont" finds "Don't", and "brien" does not find "O'Brien"; accents and width; one that no word begins with
10. which beats and which bars are in use, against [the two lists and the cases under them](#what-is-found-in-a-tracks-audio): a person's, the file's and the found there and absent,
    the file's a tempo alone, agreeing and not. Then: a 3/4 set in the middle, alone and with 4/4 set before it; a grid moved a little after a person's section was laid over a found one; one moved by more than half a
    beat and taken back, with a section and a clearing set before the move and after; the beat on the cue after SNAP GRID; a section taken back; a stated one cleared, and the file read again; a found one cleared, and
    found again a bar later; every stated one cleared beside a grid found; a stated one cleared, the grid then moved, and the clearing taken back, and the same with a person's section on its beat;
    a bar's beginning said on a tempo alone, before and after beats are found, and taken back; two sections on one beat; 17 of them; no beats. Two tracks of one audio where a person set a section on one. An entry used on a file with another `skip`, and on a converted copy at another rate

zlktr-xz, with made drives: a stick pulled half way through a load and put back is filled, each
frame right; put in the other socket; a copy on another stick; a changed file left alone (`drive`).

## Questions for the owner

The cache waits for 1 to 4 and 6:

| | Question | Proposed |
|---|---|---|
| 1 | What should time mode do for tracks in memory? | while it shows time remaining, or in a track's last 2 minutes, the next track is read on past its first 5 s |
| 2 | Is a playlist or album "left" when the deck loads from another one, or when you browse away? | when the deck loads from another |
| 3 | The same track on two sticks, or on a stick and a desktop: one track in memory, filled from either? | yes, for the same file. A desktop's converted copy stays apart until a test shows its frames line up |
| 4 | Playing into a part that is not here: silence with the track running on, or stop? | silence, running on, the gap shown |
| 6 | A whole stick copied to another has the same identity. May Desktop give the copy a new one when it sees both? | yes, after asking |

The rest of the library waits for these:

| | Question | Proposed |
|---|---|---|
| 11 | At a prepare playlist's end: back to the list before it? | yes |
| 12 | Does a deck play from it as soon as it holds a track, or only when chosen? | as soon as it holds one |

5, 7, 8, 9, 10 and 13 are [answered](#the-owners-answers). Two
smaller ones are in [prepare-playlists.md](prepare-playlists.md): whether a played entry leaves a
prepare playlist, and whether playing on, at a track's end,
skips one whose file is missing.
