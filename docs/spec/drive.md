# A drive: what is ours on it

Proposed layout. Core defines the names in `constants.drive`. The consumer owns mounting and filesystem operations.


## What a drive holds

| Path | Is | Written by |
|---|---|---|
| `.zlktr/` | the one directory of ours: everything below but `deck.conf` is in it, so a drive is cleaned of us by deleting it. `deck.conf` is to move into it (below) | |
| `.zlktr/library.db` | the library's database ([tables.md](tables.md), [schema.sql](schema.sql)) | its one writer at a time: the computer or the deck that holds the drive |
| `.zlktr/library.db-journal` | SQLite's rollback journal, kept and reused (`PERSIST`), never deleted, so a write creates no file ([schema.md](schema.md#what-a-drives-file-may-hold)) | SQLite |
| `.zlktr/pack-<nnnn>.zpk` | what can be made again from the audio: waveforms, sample indexes, the jog's artwork, the analysed grid. A few packs of bounded size, entries named by the assets table's path, offset and length. **Proposed** in [container.md](container.md) (O10's shape is the owner's; the layout is a proposal he has not read) | the desktop; the deck as it fills what is missing, into space already grown |
| `.zlktr/incoming/` | a file being sent, before its `commit`; removed at the next mount if left there ([tree.md](tree.md#sending-files-to-a-library)). It is flat (no directories) and holds at most one file a connection, so the removal is one directory read and a bounded number of unlinks: the deck never walks a drive unasked, and a walk costs about 65 ms a directory on the unit (measured) | the holder, for a sender |
| `deck.conf`, at the drive's root | the DJ's settings for a deck ([config-file.md](config-file.md)) | the deck's disk thread, whole; the desktop |
| the audio files | wherever their owner put them; audio a desktop sends goes under one directory it owns there, `Artist/Album/file` from the tags ([sync.md](sync.md#files)) | the desktop; a deck only as it stores a file pushed to it, whole. A device writes a file's play count back into its tags, a deck as well, for a drive it holds or one it reads over 9P. How, under which write rule, and the tree's write for it are not specified ([library-plan.md](../library-plan.md#a-tracks-state-written-in-one-place)). Points are not written back into a file's tags |

| Rule | |
|---|---|
| A file is written whole | the deck's sequence, built in the deck for `deck.conf` and tested on a host only: written into a part file beside its place, suffix `.part`; synced and closed; renamed to a staged name, suffix `.new`, and the directory synced; the staged file renamed over the file, and the directory synced. A file under the staged name is always whole. exFAT's rename over a file is two changes, so a pull between them can leave the staged name and no file: a mount, before it reads the file, removes its part file and gives a staged file the file's name. Every writer follows it, a desktop writing a drive included. The database is the exception, being SQLite's |
| A drive is exFAT | what the deck mounts. A drive it cannot mount is refused `not_exfat`, an encrypted one among them ([model.md](model.md#refusals)) |
| A name is bytes | compared as bytes, never normalised, until the deck's kernel is shown to return what macOS wrote ([open.md](../open.md), O26) |
| One library a drive | each with its own key ([device-keys.md](device-keys.md#a-librarys-key)); a deck with two drives has two libraries |
| What a Mac leaves | macOS writing to exFAT leaves an AppleDouble `._<name>` beside what it writes, and `.DS_Store`, `.Trashes`, `.fseventsd` and `.Spotlight-V100` at the root, so `.zlktr/` collects `._library.db` and the like whenever a Mac touches it. Inside `.zlktr/`, a deck's open, its `incoming/` cleanup and any repair at mount ignore every name beginning `._` and the name `.DS_Store`: never read as ours, never a reason to refuse the drive, never counted. The desktop suppresses them where macOS allows and marks the drive not to be indexed, but a Finder copy by hand still makes them (the desktop, 2026-11-29) |
| A drive read-only or full | plays; nothing is written, and nothing goes to a deck's own storage instead |

## A track's file added to a drive (proposed)

Not built. It is for whoever puts a new audio file on a drive: a desktop preparing one, and
a device that holds one and is sent a file. It would replace writing under
`.zlktr/incoming/` and renaming into place.

Why not a rename between directories. By the deck's kernel source (`fs/exfat/namei.c`,
`exfat_move_file`; read, not reproduced), a move writes the new name's entries and then
marks the old name's deleted, in two directories' sectors, with nothing that orders the
two on the drive. A pull between them can leave both names, each pointing at the same
clusters. Removing the one in `incoming/` at the next mount then frees the clusters of the
file in place, and a later write goes over its audio. Nothing a program can ask of the
file system tells it that two names share clusters.

A rename within one directory to a name that takes no more entries changes the entries
where they are, so it leaves no second name for the same clusters. The `.part` and `.new`
rule above only ever does that: each of its names is shorter than the one before.

| Step | What |
|---|---|
| 1 | The room is known: the file's whole size (`form_file.Plan.size()` for a converted one) against the drive's free space. Too little is refused before anything is written. So is a path that has a file already: this adds files and replaces none, and the check comes before the note, since a note is leave to remove what is at its path |
| 2 | A note is written whole into `.zlktr/incoming/`, by the rule above: the path the file is to have, one line, under a name of 16 hex digits. Its directory is synced |
| 3 | The path's directories are made where they are missing |
| 4 | The file is written at its own path, front to back, in pieces (`form_file.Writing` gives them so), then synced and closed, and its directory synced |
| 5 | The note is removed and `incoming/` synced. The file is then the drive's |

| After a pull, or a write that failed | |
|---|---|
| A note is there | whoever writes to the drive next, before it adds anything, removes the file at the note's path, then the note. The path had no file when the note was written, so nothing its owner had is lost, unless another program put a file there since. A path the rule for one refuses (`files.op.wellFormed`), or one that names a directory, removes nothing but the note |
| The file is whole and its note was not yet removed | it is removed too and is made again. Rare, and simpler than proving that it is whole |
| A program that knows nothing of notes, or a drive that is read-only | may show the unfinished file. A deck refuses one in the page form by its size against its mark ([audio-form.md](audio-form.md)); another kind is refused where its header counts more audio than there is |

Open:

- A file another computer puts at a note's path between the pull and the repair would be removed. The note could hold the file's size too, or the path be one only this program makes.
- `Op` has no act that makes a directory, and none that says a drive's free space.
- Whether a file sent over 9P takes this too: the holder has the path only at `commit`
  today ([tree.md](tree.md#sending-files-to-a-library)).
- What macOS does at a pull in the middle of a write to exFAT is not known. The steps rely on no
  order but a sync's.
- A file made again from a changed source: removed and added, or written under another name
  and the row moved to it. For the library's phase.
- To reproduce on the emulator: the two names after a cut between the sectors of a move,
  and the audio lost after one is removed.

## A track's artwork for a deck's jog

An XDJ-XZ's jog shows a 240 by 240 JPEG and the deck decodes none: it passes bytes that
already have the jog's form. Library/Disk's and UI/Interaction's (the jog display), through
the container plan; no graphics core draws it.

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
| The `.part`/`.new` repair is built for `deck.conf` alone and walks nothing: how a mount finds stray part or staged files elsewhere on a drive is not specified, nor a desktop's repair of a drive pulled from a deck. Unproven on the unit: the write path beside playing lanes, a pull during a write |
| Whether the deck makes directories for a pushed file's path |
| With no artwork asset, embedded art already in the jog's form is read from the file when a track is selected (a load reads no tags; selection may). The cost on the unit of finding embedded art in a file is not measured |
| `deck.conf` lies at the drive's root, as the deck built it, against the rule that everything of ours is in `.zlktr/`. Decided: settings are a file in the folder (`../library-development.md`, decision 13). Not built |
| The container's layout, kinds and write rule are proposed in [container.md](container.md), not yet reviewed |
| The artwork's form is the XDJ-XZ's jog. Another controller's display would be another asset kind; other JPEG forms are untested on the unit and unused |
| The jog's own byte limit is not known: 32 KiB is the deck's slot, not a measure |
| Larger artwork for the desktop's own screens has no place yet |
| Two drives in one deck: each its own library, one disk thread serving both. Proposed in the deck, not built |
