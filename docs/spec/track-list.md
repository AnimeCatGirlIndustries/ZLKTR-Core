# The list of all tracks

Status: Proposed.
Source: none yet.

Every track of a library, and what a person finds in it. Decided: it shows every track; by the filter in force it has a part of top results, grouped by song, that open and close, each single, top or full; and each state is plain to see, easy to change, kept, has a default and can be cleared.

## Implements

None: finding by text has no definition yet.

## Interfaces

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
| In a frame | the pass goes at most 4,096 tracks a turn (a first value), and with a text typed at most 128 KB of texts, so the whole library takes 11 turns, or some 26, and the part appears when it is done. A text typed anew begins it again. A turn's time is not measured on the player |
| Plays since | the rank is from when the store was last written. A play moves a count that is shown at once, and a song's place at the next writing |

## Behaviour

### Top results

The list shows every track that the filter lets through, in its sort. Before it stands a part of **top results**: songs, each a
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
| Groups that a person opened or closed against the setting | by the song's uid, which the store has beside its number, the last 32, with the [browser's place](profile-files.md) | none | the same, and when single, top or full is chosen |
| The text typed | while the program runs | none | the same |

The screen says each that is not at its default. How it looks is the design's.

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

## Limits and budgets

Those of [what the store gives](#what-the-store-gives-for-it).

## How it is checked

By tests, written first:

- each row of [what is typed](#what-is-typed), composed and decomposed, and made-up texts against a plain search that splits words
- top results against a plain sort of all songs, over any filter; the pass cut at each turn; a song of one track, of 300; the state kept, and cleared

## Open

| Open | Decides it |
|---|---|
| The first values, and how long a turn of the pass takes | a measurement on the player |
| How each state that is not at its default looks | the design |
