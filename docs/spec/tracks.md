# Files, tracks, songs and lists

**Built: [a reference to a track](#a-reference-to-a-track) alone**, in [`src/list/reference.zig`](../../src/list/reference.zig). What a library is made of and how the parts name each other. How a library
learns what is on a disk is [scan.md](scan.md); the tables and the store follow both
([tables.md](tables.md#to-settle-before-the-tables-are-fixed)).

| Word | Means |
|---|---|
| File | one audio file, at a path in a library's folder or on a drive |
| Track | what a deck loads and a list names. It refers to one file, and has its own cues, loops, grid and bars, rating and plays |
| Song | the tracks that are forms of one piece: the album's version, the EP's, a club mix, a live one. It is for finding, and is never loaded or put in a list |
| List | tracks in an order: an album, an EP, a playlist. They are one thing under several names |
| Version | the words that tell a song's tracks apart: "Club Mix", "Live", "EP version" |
| Audio | the sound in a file, whatever its name and tags: its [media](library.md#1-when-two-files-hold-the-same-audio) |
| Stamp | a file's last modified time in whole seconds, by [one rule](files.md), which calls it the file's version. Here "version" is a track's alone |

## What is decided

| | |
|---|---|
| A track | refers to a file, and must. It has its own cues, loops and the like |
| A file in the library | has at least one track |
| A song | may have many tracks, and is an aid to searching. Plays are counted for each track, and the sum is shown for the song |
| A list | refers to tracks, never to songs. An album, an EP and a playlist work alike |
| How a list plays | can be set for that list: auto play, the time mode, the cue mode and the like |
| A list from a folder | may be made by default |
| Live and explicit | can each be filtered by |
| A file whose tags change | stays the same track |
| A track whose file is gone | goes only when nothing of a person's is on it |
| The list of all tracks | shows every track. By the filter in force it has a part of top results, grouped by song, that open and close, each [single, top or full](#songs-in-the-list-of-tracks). Each state is plain to see, easy to change, kept, has a default and can be cleared |

The rest is proposed.

## The audio, and the track on it

**The audio finds the sound. The track's uid finds the cues, the plays and the places in lists.** So one
audio may have several tracks, and nothing that finds a file by its audio may take that for the track.

| | File | Track |
|---|---|---|
| Known by | its folder or drive and its path | a uid, 64 random bits, the same in every library it is copied to |
| One audio in two files | two files | two tracks, each with its own cues, under one song |
| One file, two tracks | | a person makes the second. It begins with a copy of the first's texts, cues, loops, grid, sections and sampler, and from then on each goes its own way |
| Moved or renamed | its path changes | nothing changes |
| Retagged | its texts are read again | the file's [own track](scan.md#a-files-own-track) takes the new texts, but for [what a person set](scan.md#what-is-a-persons) |
| Other audio put at its path | another file | its file is gone ([scan.md](scan.md#a-file-that-is-gone)) |
| A person leaves a file out of the library | its row says so, so that no scan brings it back | its tracks go, after a yes that names what is lost. To remove a file's last track is to leave the file out, and is asked as that |

A track that plays may take its sound from any file of the same audio, as the [track
cache](track-cache.md) does. Its cues stay the track's.

A file that no deck plays [has a track too](scan.md#a-files-own-track), shown with the reason. An application may convert it.

### The same file met in a second place

A file with audio that is known is found. The first row that holds says what its tracks are:

| | Its tracks are |
|---|---|
| 1. The application put it there, its rows written or [still to be](scan.md#files-the-application-copies-to-a-drive) | those of the file it was copied from, by their uids, with their cues, versions and song |
| 2. In the same library a file of that audio is gone | those of the one that is gone: it moved ([which, of several](scan.md#which-file-is-which)) |
| 3. It is on a drive of this computer's library, and the application scans it | all the tracks of the computer's file of that audio, where none of them is on the drive yet |
| 4. Any other | one of its own, under the same song. Its cues are those in its own tags |

A drive is of this computer's library when it is tied to it, or when a person says so as they ask for a scan, which lasts until they say otherwise. A
guest's drive is not, whatever was copied there, and gets no cue from here but with a track that was sent.

Where the computer has several files of that audio, it is the one that says the same in its tags; of those, the one with the same file name; if that leaves none or
several, row 4. Where the drive has several and the computer one, [the same order](scan.md#which-file-is-which) chooses which of them gets the tracks, and the others are by row 4.

**A track made before the computer met it**, on a drive scanned in recovery: when the application next has the drive and row 3 would hold, a track with nothing
of a person's but plays becomes the computer's. Its plays move to the computer's track, and the drive's lists and prepare playlist name that one from then on,
in the same change. A track with more of a person's on it stays as it is, under the same song.

So a cue crosses from one file to another only on a drive of the same library, or when a file is gone. A person can copy cues from one track of a
song to another, as an act of its own.

## Songs

| | |
|---|---|
| By default | tracks of the same audio are one song. So are tracks with the same artist and the same title once the words for a version are taken off |
| The words for a version | one closed table in Core, looked for only inside brackets or after a dash at a title's end: album version, EP version, radio edit, club mix, extended, original mix, remix with a name before it, live, explicit, clean, instrumental, acapella, dub, remaster. What was taken off becomes the track's version |
| Compared | by the [sort key's fold](sort-key.md#the-fold-in-order): case, accents and width tell nothing apart |
| With no title, or no artist | only the audio counts |
| By hand | a person puts a track in a song or takes it out, and no scan changes that again |
| A song of one track | is not stored, unless a person made it |
| A track | is in one song at most |
| Retagged | a track that no person placed is placed again |
| One track would join two songs | that no person made: they become one, which keeps the lower uid. One that a person made: the others join it. Two that persons made: they stay two, and the track goes to the one that has its audio, else the one that has its title, else the lower uid |

A wrong song costs a wrong line in a search and nothing else: no cue, play or place in a list hangs on it. A
remix is a form of its piece here. Two pieces of one artist with one name become one song, and a person can part
them.

| Plays | |
|---|---|
| A track's own | the plays counted for it (`play`), and what its file's tags told when they were read (`told`) |
| What is new of it | `told` less what the library already had for that audio, counted and told, and never below 0 (`added`) |
| A song's | the sum over its tracks of the plays counted and `added`. So two files with one history, as a copy has, give it once, in whatever order they are met |
| A count written into a file | the number its tag has, and the plays counted for the file's tracks since it was last written. The row keeps the number written, and how many of its tracks' plays are in it (`file_plays`) |
| Read back | only what is more than the number in the row is new. It goes to the file's own track, as `told` and as `added` |
| A track goes, and its file's tag told plays | what it had as `added` passes to the audio's other tracks, to each at most what it was told and not given. So a copy that is deleted takes no plays from the song |
| A track comes to another file | the plays it has are taken as in that file's number already |

Two files of one audio with separate histories told by their tags, 7 and 5, show 7 and 5, and the song 7: nothing tells this from a copy.

## Live and explicit

Each is unknown, no or yes, on the track.

| | Read from | |
|---|---|---|
| Explicit | the advisory value that stores write (`ITUNESADVISORY`), and the version words "Explicit" or "Clean" in the title | |
| Live | the release's type where a tagger wrote one (`RELEASETYPE`, `MusicBrainz Album Type`), and the version words "Live" or "Live at …" in the title, [in brackets or after a dash at its end](#songs), as "Live" is a word in titles | |
| By hand | wins over both, and stays | |

The names of these tags and their values are to be checked against files of several stores before the reader
is written.

| A filter | Shows |
|---|---|
| Hide explicit | every track but those that are marked explicit. Unknown is shown, and marked as unknown while this filter is on |
| Clean only | those marked clean, and so none that is unknown |
| Hide live | every track but those marked live |
| Live only | those marked live |

One of the first two, and one of the last two, can be on at once.

## Songs in the list of tracks

Decided: [above](#what-is-decided). The list shows every track that the filter lets through, in its sort. Before it stands a part of **top results**: songs, each a
group that opens. Proposed:

| | |
|---|---|
| Shown | when the filter in force holds anything: a text typed, a genre, live only and so on. With none, the list alone |
| Songs in it | the first 8, a first value, that have a track the filter lets through |
| Their order | with a text typed, first those where one of the three texts begins with all of it, word for word, then the others; within the first the title, then the artist, then the album. Within that, and with no text, by the song's [rank](#the-rank) |
| A song's tracks | those the filter lets through, by the track's rank in its song |
| A group shows | **single**: the first track. **Top**: the first 3, a first value. **Full**: all of them |
| A song with one track there | is that track's row, with nothing to open |
| A group's row is a track's | it is loaded, added and rated as in the list. A song itself is never loaded |
| A drive with no library | has no such part, as it has no songs |

### The rank

| | Of two, the first is the one with |
|---|---|
| A song | more plays; then the higher rating of any of its tracks; then the later last play; then the title, in the sort's order; then the lower uid |
| A track in its song | more plays of its own; then the higher rating; then the better `quality`; then the one found first |

### What is kept

| | Kept | Default | Cleared |
|---|---|---|---|
| Single, top or full | a setting of the profile | single | by one act that puts all three back to the defaults, and one for each alone |
| The filter, but for the text | a setting of the profile (`browse.hide` and the like) | nothing hidden | the same |
| Groups that a person opened or closed against the setting | by the song's uid, which the store has beside its number, the last 32, with the [browser's place](profiles.md#what-is-on-the-drive) | none | the same, and when single, top or full is chosen |
| The text typed | while the program runs | none | the same |

The screen says each that is not at its default. How it looks is the design's.

### What the store gives for it

| | |
|---|---|
| `song` | a number for each track, of 32 bits. Songs are numbered in the order of their rank each time the store is written, so the lower is the better, and a song of one track has a number too |
| `song_place` | a byte for each track: its place in its song, by its rank. From 255 on all say 255 |
| `by_song` | an order: the tracks' numbers by song and then by place. So a song's tracks are one range, found by a binary search |
| In memory on the player | all three, 9 bytes a track: 393 KB for 43,669, of the [8 MiB proposed](store.md#the-track-store-beside-sqlite) |
| `song_uid` | the song's uid, read for the groups in sight alone |
| A text typed | finds tracks by [the beginnings of words](#what-is-typed). The pass reads the texts themselves, which are in memory: no index, and no read from the drive |
| A result | one pass over the tracks: a bit for each that the text and the filter let through, 5.5 KB, and the best 8 songs by their numbers. No sort, and no memory for each song |
| The pass gives too | how many tracks the text found, how many of them the filter hides. Where the track that was chosen now stands is then counted by a walk of the order in force, which is in memory, a new one read first, about 175 KB. So a filter, a view or an order can change under the chosen row. That walk goes at most 4,096 entries a turn too. Until it has ended no count is shown |
| A page of the list | is the order walked by those bits, in any of the [ten orders](tables.md#numbers), either way |
| Two numbers in a row | which two of tempo, length, key, plays and rating is a setting of the profile, tempo and length at first. All five are columns, the length by the frames and the rate |
| In a frame | the pass goes at most 4,096 tracks a turn (a first value), and with a text typed at most 128 KB of texts, so the whole library takes 11 turns, or some 26, and the part appears when it is done. A text typed anew begins it again. A turn's time is not measured on the unit |
| Plays since | the rank is from when the store was last written. A play moves a count that is shown at once, and a song's place at the next writing |

### What is typed

A track is found when **each word typed begins a word** of its title, its artist or its album, in any of the three and in any order. So "lights"
finds "Northern Lights", and "prince kiss" finds Kiss by Prince.

| | |
|---|---|
| Letters | as [the fold](sort-key.md#the-fold-in-order) has them, by case, accents and width. No article is passed over |
| A word | ends at anything that is no letter or digit, but for the three below |
| An apostrophe or a period | is dropped, as in the fold, and ends no word: "dont" finds "Don't", "nwa" finds "N.W.A". So "brien" does not find "O'Brien", nor "2" "Vol.2", where no space follows the period |
| A combining mark | belongs to its letter |
| A number | is its digits as written, so "80" finds "808 State". Zeros at a word's front count for nothing on either side, so "07" finds "7" and "7" finds "007". A word typed of zeros alone finds the words written with as many at their front |
| Nothing typed but signs | finds the texts that begin with those signs as they stand: "!!!" finds the band |
| How much | 64 bytes are held, and no more can be typed, so 32 words at the most |
| A limit | Japanese and Chinese are written without spaces: there a word begins at the text's start or behind a sign, and a title is not found by its middle |

## Lists

| | |
|---|---|
| A list | a uid, a name, what it is called (album, EP, playlist or nothing), how it plays, and its entries. What it is called changes nothing but the word shown |
| An entry | a uid of its own and a [reference to a track](#a-reference-to-a-track). One track may stand in a list twice |
| A list from a folder | made for each folder that holds audio itself, named by it. It is called an album when all its tracks name the same one |
| Its entries | are worked out from the folder: each file's [own track](scan.md#a-files-own-track), by disc and track number where every file has one, else by file name. A file that comes or goes does so in the list. They have no uid of their own: such an entry is known by its track |
| On a drive | they are stored when the drive is written or scanned, as a [filter view](tables.md#lists-and-filter-views)'s are, so that the player reads them as any list's |
| A person changes the entries | the list becomes an ordinary one, its entries stored as they stand, each with a uid, and the folder no longer changes it. It goes on standing for the folder, so no scan makes a second. A person can have it made from the folder again. Renaming it, or setting how it plays, does none of this |
| A person deletes it | its row says so, and no scan makes it again until a person asks |
| The folder is moved or renamed | its list follows when more than half of the files that [went from it unopened](scan.md#the-scan-in-order) are in one folder that has no list a person changed, and the old one has no audio left. The scan writes that before it writes what moved, so a stop between them loses nothing |
| The folder is gone, and followed by none | its list goes with it, unless a person changed anything of it: then it stays as an ordinary one, with the tracks that are still known |
| A filter view | is a rule and has no entries to change |

A track number and a disc number are [not read from tags today](tags.md#gaps), and are needed for this.

### How a list plays

A list may set any of a closed set, each of which is a [setting](settings.md) when it is built. None changes
what is heard of a track that plays.

| | |
|---|---|
| Auto play | the next track begins at the end of this one |
| Time mode | time played, or time left |
| Cue mode | the cue point at the track's start, or where its sound begins |
| Wrap | [TRACK SEARCH](deck-transport.md#track-search) at the list's end goes to its other end |

| For one deck, the first that applies | |
|---|---|
| 1. a key pressed on that deck, where its list sets that value | until the deck loads from another list. It is saved neither in the list nor as a setting |
| 2. the list's own value | from the load of a track out of the list, until the deck loads from another list |
| 3. the chosen profile's setting for that deck | as it is now, not as it was when the list began. Each of the four is a setting with a value for each deck, as `tempo.range` is |

Where no list sets the value, in a folder or a search too, the key changes that deck's setting, as the TEMPO RANGE key does.

So nothing has to be put back when a list ends: the deck reads the third line again. Two decks may play from
two lists, each by its own. A setting that is changed in the menu while a list decides is saved, and the
menu says that the list decides for that deck. A browsed folder, a search and a drive with no library set none of
these.

**Auto play is heard.** When another profile is chosen, its value waits for each deck until that deck does not play, as
[`tempo.range`'s](settings-store.md#the-chosen-drive) does. Changed by hand it is in force at once. The other three are not heard, and change at once.

## A reference to a track

What a list's entry and [a sampler's place](samplers.md#a-place) hold, and what is sent to name a track to another machine.

| Part | | Present |
|---|---|---|
| `track` | the track's uid | when its library has a row for it |
| `library` | the uid of the library that gave the track | with `track` |
| `source` | where the file was: a drive by its [identity](library.md#2-which-drive-it-is), or a desktop's library by its uid; the path as bytes; the length; the stamp | always |
| `audio` | the audio key, the number of [its rule](audio-key.md), the rate, and the frames but of an MP3, [whose count is no part of its audio](library.md#1-when-two-files-hold-the-same-audio) | when it is known |
| `copy` | the drive's own copy of a served file: path, length and stamp | when there is one |

It names **a track, with the file it was found in**. Title and artist stand beside it in the entry, to show when
nothing of it can be opened.

The first of these that can be opened is taken:

1. by `track`: the file that a library which is open here says the track has now, when that file is on a drive in the player. The library of the source's
   drive is asked first, then the profile's own. The file is as its row has it in length and time, or else its audio is checked against the row's: [three reads of 64 KiB at the most](library.md#1-when-two-files-hold-the-same-audio), by the thread that loads and in the time of the load, so that a press is answered before it
2. the source, at its path and length, on a drive in the player
3. the copy, at its path and length
4. any file on a drive in the player with the same `audio`
5. from the desktop that serves the source's library: the file it has for `track` now, else the source at its path and length

| A step | Then |
|---|---|
| finds nothing, or no device to ask | the next |
| finds a file of another length, other audio, or one no deck plays | the next. Where none is left, the first such reason is what the screen says |
| finds the file, and a read of it fails | the load ends there and says so. More files on a failing drive only take longer |

**It is done once for a load:** when the track is read ahead, or at the press where it was not. The file it gave is kept with the track in memory, so a drive
put in meanwhile changes nothing for it. It is done again only when the entry changes, or when the file's drive leaves before the track is whole in memory and it is not yet
loaded. What is in memory is known by the file that was opened, its drive, path, length and stamp, and by its audio ([the cache's key](track-cache.md#the-key)), and never by the
reference: two entries that open one file share it, and what is kept of a file at another stamp is used for it only once its audio is found to be the same.

| | |
|---|---|
| Its cues, loops and grid | are the track's, by `track`, from the library that answered in step 1, else from the profile's, moved by [the track's `skip` less the opened file's](library.md#1-when-two-files-hold-the-same-audio). With no library that knows it: those in the tags of the file that was opened. Which beats and which bars that gives, with what was found in the audio of the file that was opened, is [the library's rule](library.md#what-is-found-in-a-tracks-audio) |
| Its plays | are counted for `track`, in one library: that of the drive the file was opened from, if it has the track; else the one the file is served from, if it has; else the profile's. With none that has it, nowhere |
| The library knows the track, and its file is gone | steps 3 and 4 still find the sound |
| No `track` in the entry | the track is the file's: [below](#a-drive-with-no-library) |
| The track was deleted there | the entry stays and is shown as missing. Steps 2 to 5 are not for it |
| Another file now lies at the path | it is refused by its length, or by its audio where the reference has one. Another stamp alone refuses nothing. One of the same length, where no audio is known to compare, is not seen |

Steps 1 and 4 need the library's tables, and 4 an audio key in the reference. Until then a reference has a
source alone and is opened by 2, 3 and 5.

## A drive with no library

The player plays from it, and browses it by folder. It makes no library and formats nothing: both are done
[in recovery](scan.md#a-library-made-on-a-drive), and a library can be made in the application too.

| | |
|---|---|
| A list's entry for a file on it | has a source and no `track`. The drive is known by its volume, so the entry is found again after a pull |
| Its cues and grid | those in the file's tags. What is set on a deck is not kept |
| Its plays | are counted nowhere |
| A prepare playlist on it | can be made: it is [a file of its own](profiles.md#what-is-on-the-drive) and needs no library |
| When a library is made later | the drive's holder gives each entry the uid of the track that the scan made for its file, if the path and the length still agree. The list's revision moves once |
| A new uid for the drive | the volume id still matches, as [which drive it is](library.md#2-which-drive-it-is) says |

What the player says, where the library's lists, its sorts and its search would be: that this drive has no library,
that it is browsed by folder, and that one is made in the maintenance menu or in the application. It is on the
drive's page and in those sections, never in front of a deck. On a drive whose [first scan did not
end](scan.md#a-library-made-on-a-drive) it says that the library is not finished, and the same two places.

A file with no row on a drive that has a library, put there by another program since, is shown in its folder by its name
and can be browsed there, played and listed as above. It is not in the library's lists or its search until the next scan, in recovery or in the application.

## Tests, written first

Core, pure:

1. the title's version words: each in the table, in brackets and after a dash; "Live and Let Die" and "Clean" alone keep
   their whole title; two brackets; a title that is nothing but one
2. the song of each track over made-up rows, in any order of arrival: by audio, by title, by hand; a retag; a track that joins two songs,
   made by a scan and by persons
3. a song's plays with two copies of one file, each with a count in its tags, in either order, before and after a count is written, and after either copy is deleted
4. a count written to a file and read back adds nothing, with one track on the file and with two, and after a track came from another file
5. each filter over unknown, no and yes
6. a deck's four values through a key, a list, a change of list and a change of profile while it plays and while it does not, against a plain model
7. a reference: each step of the load with each part absent, and each failing by a read, by a length and by its audio; a track deleted; another file at the path, of the same length
   and of another; a drive put in after it was read ahead
8. a reference written and read back, cut at each length and with each byte changed: refused, or the reference
9. a folder's list through a new file, a rename of the folder, a change by a person, a deletion, and a scan stopped after each write
10. each row of "the same file met in a second place", several files on either side, a guest's drive, and one a file was sent to
11. each row of [what is typed](#what-is-typed), composed and decomposed, and made-up texts against a plain search that splits words
12. top results against a plain sort of all songs, over any filter; the pass cut at each turn; a song of one track, of 300; the state kept, and cleared
