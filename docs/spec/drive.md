# A drive: what is ours on it

Proposed layout. What is built of it is `deck.conf` (`constants.drive`); no program writes the
rest. The consumer owns mounting and filesystem operations.


## What a drive holds

| Path | Is | Written by |
|---|---|---|
| `.zlktr/` | the one directory of ours: everything below but `deck.conf` is in it, so a drive is cleaned of us by deleting it. `deck.conf` is to move into it (below) | |
| `.zlktr/library.db` | the library's database ([tables.md](tables.md), [schema.sql](schema.sql)) | its one writer at a time: the computer or the deck that holds the drive |
| `.zlktr/library.db-journal` | SQLite's rollback journal, kept and reused (`PERSIST`), never deleted, so a write creates no file ([schema.md](schema.md#what-a-drives-file-may-hold)) | SQLite |
| `.zlktr/pack-<nnnn>.zpk` | what can be made again from the audio: waveforms, spectrograms, sample indexes, the jog's artwork, the transients and the grid found. A few packs of bounded size, in [entries](pack.md) that the track store names by pack, offset and length. The bytes are built, and no program writes one yet. **Proposed**: [what they keep to](library.md#6-what-is-kept-beside-the-database) | the desktop; the deck as it fills what is missing, into space already grown |
| `.zlktr/waveforms-<n>.small` | **proposed**: every track's small waveform, for the browser's rows ([waveform-sizes.md](waveform-sizes.md#the-small-ones-together)) | the desktop |
| `.zlktr/drive.conf` | proposed, not built: text, as a [configuration file](config-file.md) is: the drive's uid, the layout's version, and the name and build of what prepared it. A folder without it is not a library. With a newer layout the library is refused and the drive browsed by folder | the desktop, or recovery on the player, when it [makes the drive a library](scan.md#a-library-made-on-a-drive) |
| `.zlktr/settings.conf` | decided, not built: `deck.conf`, moved into the folder. The name is proposed | the deck and the desktop. Whether a deck makes the folder on a drive nobody prepared is open ([ui-plan.md](../ui-plan.md), 14) |
| `.zlktr/`'s track store | proposed: [store.md](store.md) | the desktop, or recovery where it scans the drive |
| `.zlktr/`'s log | proposed: [below](#the-drives-log-proposed) | the desktop, or recovery where it makes the library, makes it; the deck adds to it |
| `.zlktr/access.key` | proposed, not built: the drive's key, by which it asks one desktop for its library and this drive's profile there ([device-keys.md](device-keys.md#a-drives-access-key)) | the deck, when a person ties the drive or unties it there |
| `.zlktr/prepare.list` | its layout is built (`list.file`), no program writes it yet: the drive's prepare playlist ([profiles.md](profiles.md#what-is-on-the-drive)) | the drive's holder, whole |
| `.zlktr/place.conf` | proposed, not built: where the browser was left, and the selected playlist (the same) | the drive's holder, whole |
| `.zlktr/samplers.list` | proposed, not built: the samplers of the drive's profile ([samplers.md](samplers.md#where-it-is-kept)) | the drive's holder, whole |
| `.zlktr/incoming/` | a file being sent, before its `commit`; removed at the next mount if left there ([tree-rest.md](tree-rest.md#files-sent-to-a-library)). It is flat (no directories) and holds at most one file a connection, so the removal is one directory read and a bounded number of unlinks: the deck never walks a drive unasked, and a walk costs about 65 ms a directory on the unit (measured) | the holder, for a sender |
| `deck.conf`, at the drive's root | the DJ's settings for a deck ([config-file.md](config-file.md)) | the deck's disk thread, whole; the desktop |
| the audio files | wherever their owner put them; audio a desktop sends goes under one directory it owns there, `Artist/Album/file` from the tags | the desktop; a deck only as it stores a file pushed to it, whole. A file's play count is written back into its tags: by whom and when is proposed with [the log](#the-drives-log-proposed). Points are not written back into a file's tags |

| Rule | |
|---|---|
| A file is written whole | the sequence, `files.whole` in Core: the bytes written into a copy beside the file, suffix `.copy`, and synced; an empty file, suffix `.ready`, made to say that the copy is whole; the file removed, made again, written and synced; `.ready` removed; the copy removed. The directory is synced before the first of these and after each. Where `.ready` and a copy are there the copy is read; else the file is. What a pull left is finished by a save. Nothing is renamed ([why](#a-tracks-file-added-to-a-drive-proposed)). Every writer follows it for a small file it replaces, a desktop writing a drive included. The database is the exception, being SQLite's |
| A drive is exFAT | what the deck mounts. Any other is refused `not_exfat`, an encrypted one among them, and an exFAT one it cannot mount `not_mounted` ([model.md](model.md#refusals)) |
| A name is bytes | as the drive has them, and compared so. A Mac lists them in another form, and [composes them](store.md#a-path) before it keeps or compares one |
| One library a drive | each with its own key ([device-keys.md](device-keys.md#a-librarys-key)); a deck with two drives has two libraries |
| What a Mac leaves | macOS writing to exFAT leaves an AppleDouble `._<name>` beside what it writes, and `.DS_Store`, `.Trashes`, `.fseventsd` and `.Spotlight-V100` at the root, so `.zlktr/` collects `._library.db` and the like whenever a Mac touches it. Inside `.zlktr/`, a deck's open, its `incoming/` cleanup and any repair at mount ignore every name beginning `._` and the name `.DS_Store`: never read as ours, never a reason to refuse the drive, never counted. The desktop suppresses them where macOS allows and marks the drive not to be indexed, but a Finder copy by hand still makes them (the desktop, 2026-11-29) |
| A drive read-only or full | plays; nothing is written, and nothing goes to a deck's own storage instead |

What a pull leaves of a file being written whole, and what is read back:

| Pulled | On the drive | Read back |
|---|---|---|
| before `.ready` is there | the file as it was; the copy absent, half written or whole | the file: what it was before this save |
| from `.ready` until it is removed | the copy whole; the file as it was, gone, half written or whole | the copy: this save's bytes, or those of an earlier save that was cut or failed and this one is written over |
| after `.ready` is removed | the file whole; the copy whole, gone, or a name whose bytes are lost | the file: this save's bytes |

So a half-written file is known by the `.ready` and the copy beside it, never by its contents,
and a half-written copy by there being no `.ready`. A `.ready` with no copy says nothing: the
file is whole. Every program that reads such a file reads it so, a computer's included: the
copy where both are there, not the file. Reading writes nothing, so a full drive or a
read-only one is read as any other. A program that may write the drive and has read the copy
then writes the same bytes again, which finishes the save the pull cut; not a copy longer
than it has room for, which it would cut short. Until it has, a
`deck.conf` edited by hand is passed over for the copy.

The sync between the file's removal and its making again keeps the space let go from being
taken by the new file while the old name may still be on the drive, two names for the same
bytes. The one between `.ready` and the copy keeps a copy from being read whose space is let go.

| A drive written before this rule | |
|---|---|
| `deck.conf` alone | read as it is |
| Two files named `deck.conf`, which a pull in the renames of the earlier sequence could leave | the one the file system finds first is read; which one that is cannot be told, and each is whole: the settings before or after that save. The next save leaves one |
| A `deck.conf.new` or `deck.conf.part` of the earlier sequence | neither read nor removed. With `deck.conf` there, that is read. With none, the earlier sequence was pulled between its last two changes: the settings are in `deck.conf.new` and are not taken up |
| A deck still on the earlier sequence, given a drive this rule was pulled on | it knows no `.ready` and reads `deck.conf`, which may be gone or half written; and what it then saves is passed over for the copy by a deck on this rule. Decks that share a drive run one version |

Limits:

- A sync that failed. Linux may let go of what it could not write and answer the next sync
  well, so what the directory shows may not be on the drive. After a failed sync, the program
  that writes does not write that drive again until it is mounted anew.
- The volume's root alone: `files.whole` syncs the root directory and takes a name with no
  directory. A file elsewhere (`.zlktr/access.key`, `prepare.list`, `settings.conf`, a note in `incoming/`) needs its own directory
  synced, which comes with the first of them.
- Two files of one name are known for `deck.conf` alone. Two copies of one name, or two
  `.ready`, are not looked for: this rule leaves neither, and Linux, which remembers a name
  just removed as gone, would not show the second.
- Another program that writes to the drive after a pull and before the save is finished may be
  given space that a name left behind still points at, and the next save then lets go of
  space that is that program's file's. No sequence on exFAT prevents it: a removal is itself
  two writes. A deck finishes the save as soon as it has read the copy. A copy left with no
  `.ready` is not looked for and stays until the next save.
- One program reads and saves a file in turn, never at once: a read that looks while a save is
  under way can find no `.ready` and then a file half written.
- The rule after a failed sync is kept by the settings' keeper alone, the one thing in the deck
  that writes a drive. The next writer needs it in the file layer.

Written so: `deck.conf`, by the deck (`xz:src/deck/disk/preferences.zig`), its only writer and
reader today. The desktop writes nothing to a drive yet. To be written so when built: `.zlktr/access.key`, `prepare.list`, `place.conf`, `samplers.list`, `settings.conf`,
`drive.conf`, a note of a file being added (below), a pack's first bytes. Not so: the database, which is
SQLite's, and audio (below).

## A track's file added to a drive (proposed)

Not built. It is for whoever puts a new audio file on a drive: a desktop preparing one, and
a device that holds one and is sent a file. It would replace writing under
`.zlktr/incoming/` and renaming into place.

Why not a rename between directories. By the deck's kernel source (`fs/exfat/namei.c`,
`exfat_move_file`; read, not reproduced), a move writes the new name's entries and then
marks the old name's deleted, in two directories' sectors, with nothing that orders the
two on the drive. macOS does the same (measured on an exFAT disk image, by its
directory's entries after a sync). A pull between them can leave both names, each pointing at the same
clusters. Removing the one in `incoming/` at the next mount then frees the clusters of the
file in place, and a later write goes over its audio. Nothing a program can ask of the
file system tells it that two names share clusters.

A rename within one directory is no safer: the deck's kernel changes the entries where they
are when the new name takes no more of them, and macOS writes new ones there too. A
rename over a file takes the old file's entries away after the new name is written, so a
pull can also leave two files of one name. So nothing of ours is renamed on a drive.

| Step | What |
|---|---|
| 1 | The room is known: the file's whole size (`form_file.Plan.size()` for a converted one) against the drive's free space. Too little is refused before anything is written. So is a path that has a file already: this adds files and replaces none, and the check comes before the note, since a note is leave to remove what is at its path |
| 2 | A note is written whole into `.zlktr/incoming/`, by the rule above: the path the file is to have, the size it is to have and its first 84 bytes (a page-form file's head and mark, known before it is written), under a name of 16 hex digits |
| 3 | The path's directories are made where they are missing |
| 4 | The file is written at its own path, front to back, in pieces (`form_file.Writing` gives them so), and synced after the first piece, so that what is there after a later pull is known for ours; at the end its last modified time set to its source's, synced and closed, and its directory synced |
| 5 | The note is removed and `incoming/` synced. The file is then the drive's. Only now does a row of the library name it ([scan.md](scan.md#files-the-application-copies-to-a-drive)) |

| After a pull, or a write that failed | |
|---|---|
| A note of a removal is there | it says so, and has the path, the size and the first bytes too. Whoever next holds the library to write it finishes it, never a running player: the rows, then the file, if it is still the one the note means, then the note ([taking a file off](scan.md#files-the-application-copies-to-a-drive)) |
| A note is there | whoever writes to the drive next, before it adds anything, looks at the note's path. A file there that is empty, or is no larger than the noted size and begins with the noted bytes, is removed; any other is another program's, put there since, and stays. The note is then removed. A path the rule for one refuses (`files.op.wellFormed`), or one that names a directory, removes nothing but the note |
| The file is whole and its note was not yet removed | it is removed too and is made again. Rare, and simpler than proving that it is whole |
| A program that knows nothing of notes, or a drive that is read-only | may show the unfinished file. A deck refuses one in the page form by its size against its mark ([audio-form.md](audio-form.md)); another kind is refused where its header counts more audio than there is |

Open:

- On macOS a sync that reaches the drive is `F_FULLFSYNC`, for a file and for a directory; both
  succeeded on an exFAT disk image, and neither is tried on a stick.
- The form of the note, and its writing: `files.whole` serves the root directory alone.
- A pull during the first piece's sync can leave a file that has a size and not the noted
  bytes. It is taken for another program's and stays, and its path is refused until a person
  removes it.
- Another program's copy of the same file begins with the noted bytes too, and is removed.
- Directories made for a file that was not finished stay.
- `Op` has no act that makes a directory, and none that says a drive's free space.
- Whether a file sent over 9P takes this too: the holder has the path only at `commit`
  today ([tree-rest.md](tree-rest.md#files-sent-to-a-library)).
- The order in which either system's writes reach a stick is not measured. The steps rely on
  no order but a sync's.
- A file made again from a changed source: removed and added, or written under another name
  and the row moved to it. For the library's phase.
- To reproduce on the deck's kernel: a directory's two sectors, one as before a move and one
  as after it, put on the drive by hand, then mounted; and the audio lost after one name is
  removed.

## The drive's log (proposed)

It waits for the owner's word. What a deck adds to a drive that has a library: plays. Cues
would be a further kind ([points.md](points.md#when-it-is-written)), and [the sampler a track names](samplers.md#what-names-one) another. A prepare playlist has [its own
file](profiles.md#what-is-on-the-drive). It is not called a journal, which is the name of SQLite's own file in the same folder.

It changes how an answer of the owner's is carried out, and needs the owner's word: [as
answered](library.md#the-owners-answers), a controller updates the count of what it plays, and the
proposal before this had it write its drive's database and the file's own tag. Here a deck adds the
play to the log and shows the count with it added, and Desktop brings the count into the database
when it next holds the drive. A track played from a desktop's library is counted in that library at
once, as answered.

The file's own tag is a matter of its own, however the deck keeps its plays. Writing a tag moves
the file's version. A deck compares it whenever it opens a file again to refill a long track, one
past about 17 minutes, and reads no more of a file that changed, so the track goes silent when what
it holds is played. A play counts at 30 s, so a tag written then does this in the middle of that
play, and nothing tells the desktop when the play ends. So the tag is written later than the count:

- by Desktop alone, and never while a deck is connected to it. A desktop that always has a deck
  connected never writes one;
- never into a file in the [page form](audio-form.md), whose length is part of its mark. Its
  count is the library's, and the tag goes to the source, where Desktop has it;
- as the library's count, a whole number and never one more, so a write put off, repeated or lost
  comes right at the next.

| | |
|---|---|
| Desktop, below | is whichever program holds the library to write it: Desktop, or recovery when it [makes a library or brings one up to date](scan.md#a-library-made-on-a-drive) |
| The file | made by Desktop with the library, at its full size, with a number new each time in its name and its header, and named by a row of the database with its number and length. It is written in place, so the row holds no hash. A deck never makes it or grows it, so an append changes no directory entry and takes no space. A drive with no library has none |
| Its size | 16 MiB proposed: 4,096 appends, about 2,000 plays if none are gathered. It is what a drive holds between two visits to Desktop |
| An append | begins at the next 4 KiB block after the last good entry, so bytes already synced are not written again; one sync. Entries that wait are gathered into it. The shuttle writes it, after its urgent reads, and only while every playing track that is still being read has more audio in memory than the longest stall allowed for. Entries that wait are lost if the power goes |
| An entry | its length, kind, a uid and a check. The check takes in the entry before it, and the first takes in the header's number, so an older entry left on the drive never reads as the next one |
| Its end | after an entry the next is directly behind it or, failing that, at the start of the next block. The log ends where neither passes the check that follows from the last good entry. A pull loses what was being added. Damage in the middle cannot be told from a pull and loses what follows it |
| Read by a deck | to its end once after a mount, by the shuttle behind its urgent reads and in pieces, to find where to append and the plays to add to the counts shown. A full log is about 0.8 s at 19.5 MiB/s, worked out. A play that counts before that is done waits |
| A read that fails | is not an end: the deck adds nothing to that log until the drive is mounted anew, and says so. The same after a failed sync, as [above](#what-a-drive-holds). Desktop never empties a log it could not read to its end |
| Full, or a drive that is read-only | the deck adds no more, says so once on the drive's row, and goes on playing |
| A play | two entries under the play's own uid. One when it counts, with its track, its session and its times so far; one when it ends, with the end. A deck switched off with a track loaded keeps the first. A load that never counts is not logged |
| Its track | by the row's uid, with the audio key where there is one; never by path and version |
| Folded in | by Desktop into the drive's database, in batches under the cap, and from there into [its own](library.md#7-two-libraries-kept-alike). A play is inserted, and counted, only if its uid is not there; its second entry fills in the end. So a fold cut short is done again and changes nothing, and a play that also came over the network counts once. A kind whose rows hold no such uid needs a rule of its own before it is added |
| Emptied | after the last batch, as a store is replaced: a new log written and synced with its directory, one commit that names it, the old one removed. Where a store is written after a fold, one commit names both, or a deck would show those plays twice or not at all. A pull leaves the old log or the new one, and a file no row names is ignored by a deck and removed by Desktop. The new one holds what could not be folded: a kind that Desktop does not know, a track it does not find. Those stay until a Desktop can fold them or the owner drops them. With no room for a second log the old one stays and is folded again; a store written then goes without the counts it added, or a deck would show those plays twice |
| Preparing a drive again | folds and syncs first, and carries the entries that were kept into the new log |
| A database left in the middle of a commit | SQLite must roll it back before it can be read, which is a write. A deck makes that one repair on the helper that makes its blocking mount calls, ordered by its shuttle: before anything else is read from the drive and never while it plays from it. On a read-only drive the library is refused, as [schema.md](schema.md) has it |

The [readings](schema.md) have a stall of 1 to 6 s behind some writes, so an append can hold
up a load that begins behind it. How long, and whether one drive's sync delays the other's reads,
is to be measured before it is fixed.

Until it is approved [tables.md](tables.md#what-the-deck-writes-while-a-set-plays) says what was
agreed before: a deck writes its plays and points as rows.

## A track's artwork for a deck's jog

An XDJ-XZ's jog shows a 240 by 240 JPEG and the deck decodes none: it passes bytes that already
have the jog's form. Library/Disk's and UI/Interaction's (the jog display), through the packs; no
graphics core draws it.

| | |
|---|---|
| Where | an artwork asset, named by the artwork's own hash so an album's tracks share one; the track's row names it |
| Made by | the desktop, from the art in the file (an ID3 picture frame, a FLAC picture block) or a cover beside it |
| The form | a baseline JPEG (SOF0), exactly 240 by 240, three components at 4:2:0 (2x2, 1x1, 1x1), no restart markers. The deck's test is a header check of those fields and the length |
| Size | at most 32 KiB, the deck's artwork slot: a choice of the deck's, not a limit known of the jog. The largest seen is 17,958 bytes. Larger is refused by the desktop, never cut |
| With no asset | a deck may pass embedded art already of exactly that form, read from the file; anything else shows none until a desktop has made it. Nothing is scaled or encoded on a deck |

## Gaps

| Gap |
|---|
| The rule is built for `deck.conf` alone. Tested on a host against a model of a drive that keeps any part of what the last sync left waiting; the model has no space map of its own and no entry that spans two sectors. Unproven on the unit: the write path beside playing lanes, a pull during a write, and what the syncs cost |
| Whether the deck makes directories for a pushed file's path |
| With no artwork asset, embedded art already in the jog's form is read from the file when a track is selected (a load reads no tags; selection may). The cost on the unit of finding embedded art in a file is not measured |
| `deck.conf` lies at the drive's root, as the deck built it, against the rule that everything of ours is in `.zlktr/`. Decided: settings are a file in the folder ([the owner's answers](library.md#the-owners-answers)). Not built |
| The artwork's form is the XDJ-XZ's jog. Another controller's display would be another asset kind; other JPEG forms are untested on the unit and unused |
| The jog's own byte limit is not known: 32 KiB is the deck's slot, not a measure |
| Larger artwork for the desktop's own screens has no place yet |
| Two drives in one deck: each its own library, one disk thread serving both. Proposed in the deck, not built |
