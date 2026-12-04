# A drive: what is ours on it

**Draft; in code only as the names in `constants.drive`.** What every program finds on a
drive and writes there: the deck, the desktop, a scan on either. Gathered from xzii's
`stick-plan.md`, `container-plan.md` and `config-plan.md` and from [tables.md](tables.md);
how the deck's disk thread mounts, reads and writes a stick stays xzii's (its
`spec/storage.md`). Plan step 18.

## What a drive holds

| Path | Is | Written by |
|---|---|---|
| `.zlktr/` | the one directory of ours: everything below but `deck.conf` is in it, so a drive is cleaned of us by deleting it. Its name is open ([open.md](../open.md), O9) | |
| `.zlktr/library.db` | the library's database ([tables.md](tables.md), [schema.sql](schema.sql)) | its one writer at a time: the computer or the deck that holds the drive |
| `.zlktr/library.db-journal` | SQLite's rollback journal, kept and reused (`PERSIST`), never deleted, so a write creates no file ([schema.md](schema.md#what-a-drives-file-may-hold)) | SQLite |
| `.zlktr/pack-<nnnn>.zpk` | what can be made again from the audio: waveforms, sample indexes, the jog's artwork, the analysed grid. A few packs of bounded size, entries named by the assets table's path, offset and length. **Proposed** in [container.md](container.md) (O10's shape is Colin's; the layout is a proposal he has not read) | the desktop; the deck as it fills what is missing, into space already grown |
| `.zlktr/incoming/` | a file being sent, before its `commit`; removed at the next mount if left there ([tree.md](tree.md#sending-files-to-a-library)). It is flat (no directories) and holds at most one file a connection, so the removal is one directory read and a bounded number of unlinks: the deck never walks a drive unasked, and a walk costs about 65 ms a directory on the unit (measured) | the holder, for a sender |
| `deck.conf`, at the drive's root | the DJ's settings for a deck ([config-file.md](config-file.md)) | the deck's disk thread, whole; the desktop |
| the audio files | wherever their owner put them; audio a desktop sends goes under one directory it owns there, `Artist/Album/file` from the tags ([sync.md](sync.md#files)) | the desktop; a deck only as it stores a file pushed to it, whole. A device writes a file's play count back into its tags, a deck as well, for a drive it holds or one it reads over 9P (Colin, 2026-12-04, relayed by the library session: "each device manage the library they are working with. If the controller has a 9p drive mounted and playing files, the play count should be updated"). How, under which write rule, and the tree's write for it are not specified ([library-plan.md](../library-plan.md), L15). Points are not written back into a file's tags |

| Rule | |
|---|---|
| A file is written whole | the deck's sequence, built in xzii for `deck.conf` and tested on a host only: written into a part file beside its place, suffix `.part`; synced and closed; renamed to a staged name, suffix `.new`, and the directory synced; the staged file renamed over the file, and the directory synced. A file under the staged name is always whole. exFAT's rename over a file is two changes, so a pull between them can leave the staged name and no file: a mount, before it reads the file, removes its part file and gives a staged file the file's name. Every writer follows it, a desktop writing a drive included. The database is the exception, being SQLite's |
| A drive is exFAT | what the deck mounts. A drive it cannot mount is refused `not_exfat`, an encrypted one among them ([model.md](model.md#refusals)) |
| A name is bytes | compared as bytes, never normalised, until the deck's kernel is shown to return what macOS wrote ([open.md](../open.md), O26) |
| One library a drive | each with its own key ([server.md](server.md#a-librarys-key)); a deck with two drives has two libraries |
| What a Mac leaves | macOS writing to exFAT leaves an AppleDouble `._<name>` beside what it writes, and `.DS_Store`, `.Trashes`, `.fseventsd` and `.Spotlight-V100` at the root, so `.zlktr/` collects `._library.db` and the like whenever a Mac touches it. Inside `.zlktr/`, a deck's open, its `incoming/` cleanup and any repair at mount ignore every name beginning `._` and the name `.DS_Store`: never read as ours, never a reason to refuse the drive, never counted. The desktop suppresses them where macOS allows and marks the drive not to be indexed, but a Finder copy by hand still makes them (the desktop, 2026-11-29) |
| A drive read-only or full | plays; nothing is written, and nothing goes to a deck's own storage instead |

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
| `deck.conf` lies at the drive's root, as xzii built it, against the rule that everything of ours is in `.zlktr/`. To settle with Library/Disk when O9 is decided |
| The container's layout, kinds and write rule are proposed in [container.md](container.md) (plan step 24), not yet reviewed |
| The artwork's form is the XDJ-XZ's jog. Another controller's display would be another asset kind; other JPEG forms are untested on the unit and unused |
| The jog's own byte limit is not known: 32 KiB is the deck's slot, not a measure |
| Larger artwork for the desktop's own screens has no place yet |
| Two drives in one deck: each its own library, one disk thread serving both. Proposed in xzii, not built |
