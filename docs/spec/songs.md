# Songs

Status: Proposed.
Source: none yet.

The tracks that are forms of one piece, and how their plays are counted. A song is for finding: it is never loaded or put in a list. Decided: a song may have many tracks, and plays are counted for each track, with the sum shown for the song.

## Implements

None: a song has no definition yet.

## Interfaces

None yet: what is stored of one is [the tables'](tables.md).

## Behaviour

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

### Plays

| | |
|---|---|
| A track's own | the plays counted for it (`play`), and what its file's tags told when they were read (`told`) |
| What is new of it | `told` less what the library already had for that audio, counted and told, and never below 0 (`added`) |
| A song's | the sum over its tracks of the plays counted and `added`. So two files with one history, as a copy has, give it once, in whatever order they are met |
| A count written into a file | the number its tag has, and the plays counted for the file's tracks since it was last written. The row keeps the number written, and how many of its tracks' plays are in it (`file_plays`) |
| Read back | only what is more than the number in the row is new. It goes to the file's own track, as `told` and as `added` |
| A track goes, and its file's tag told plays | what it had as `added` passes to the audio's other tracks, to each at most what it was told and not given. So a copy that is deleted takes no plays from the song |
| A track comes to another file | the plays it has are taken as in that file's number already |

Two files of one audio with separate histories told by their tags, 7 and 5, show 7 and 5, and the song 7: nothing tells this from a copy.

## Limits and budgets

None.

## How it is checked

By tests, written first:

- the title's version words: each in the table, in brackets and after a dash; "Live and Let Die" and "Clean" alone keep their whole title; two brackets; a title that is nothing but one
- the song of each track over made-up rows, in any order of arrival: by audio, by title, by hand; a retag; a track that joins two songs, made by a scan and by persons
- a song's plays with two copies of one file, each with a count in its tags, in either order, before and after a count is written, and after either copy is deleted
- a count written to a file and read back adds nothing, with one track on the file and with two, and after a track came from another file

## Open

None.
