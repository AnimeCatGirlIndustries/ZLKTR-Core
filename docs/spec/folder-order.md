# The order of a folder's rows

Status: Proposed.
Source: none yet.

Folders first, then files, each as a person reads them, in place of the order of their bytes.
Whether it is to be so is the owner's to decide: it is also possible to mix folders and files, or to
leave the order as it is.

## Implements

The proposed half of spec:library/finding-a-track#by-the-bytes "folders first, then names as a person
reads them".

## Interfaces

None yet. It is one function of two rows, by which a [window](listing.md) orders, pages and finds a
track's neighbours. Whoever shows a folder orders it, so nothing changes on a drive or between
machines.

## Behaviour

| Compared in turn | |
|---|---|
| 1. Kind | a folder before a file. With folders and files mixed this rule goes |
| 2. The name's [sort key](sort-key.md) | made with no article dropped: a list of folders shows names, so `The Wall` is under T here, though a library's list has the title under W. A file's key is made of its name without its last extension, so `Song.wav` is before `Song 2.wav`; a folder's of its whole name |
| 3. The name | its bytes, so that no two rows are equal and a page's edge is one place |

What the key settles is [its own](sort-key.md#behaviour): capitals with small letters, numbers by
their size, an accented letter with the plain one, other scripts after Latin, and punctuation at a
name's start passed over. Two names alike in the 64 bytes of a key stand by their bytes, so there
`10` is before `2`.

| What it asks of a window | |
|---|---|
| The boundary | a name and whether it is a folder; without rule 1, a name as now |
| A name that is not UTF-8 | has no key, and is no name to a window already |

## Limits and budgets

Each name's key is kept beside it, since making it again at each of 13 compares would not fit a turn.
4,096 names of 64 bytes then take 512 KiB of text and not 256: the shape is the program's to choose,
by a reading on the unit.

## How it is checked

To be checked by each line above as a pair of names in order; by a folder of every kind of name in a
random order, its pages equal to those of a plain sort by the three rules, forwards and back, under
and over the window's limits; and by a page's edge that is a folder, and one that is a file of the
same name.

## Open

| Open | Settled by |
|---|---|
| Folders first, mixed, or the order of bytes | the owner |
