# A list as a file

Status: Built.
Source: `src/list/file.zig`.

A drive's `.zlktr/prepare.list`: [a list](list.md), and [its tie](list-tie.md) to a primary where it has one. It is written and read whole. No program writes one yet; when one does is [profile-files.md](profile-files.md#behaviour)'s.

## Implements

None: a prepare playlist has no definition yet.

## Interfaces

| Call | Does |
|---|---|
| `write(list, tie, out)` | the file's bytes, a slice of `out` |
| `read(bytes, list, tie)` | reads them into `list` and `tie`, and says whether it had a tie. `Malformed` for what is no such file, or one of another form: the two then hold nothing of use |

## Behaviour

One [record](records.md), then the XxHash64 of its bytes. So a file that is cut short, or changed anywhere, is refused and never read as another list.

| In the record, in order | Bytes |
|---|---|
| the form's number | 1 |
| the list's uid | 8 |
| its revision: the count, the id | 8 and 8 |
| a flag, and where there is a tie: the revision last taken, then the entries last taken, then those that were sent and not answered. Each of the two is a count, and for each entry its uid and its place's id | 1, 16, and 2 with 16 an entry, twice |
| the entries: a count, and for each its uid, its place's id, its title, its artist, and [its reference](track-reference.md#behaviour) | 2, and for each 8, 8, the texts with their lengths, and the reference |

What was sent to remove is not in it: an entry that is not in the list is owed again.

## Limits and budgets

At most 249,096 bytes for 500 entries (`list.file.bytes_most`): 64 KiB of paths, the drive's own copies' among them, 335 bytes an entry, 16 an entry of those last taken and 16 of the edit that was sent.

## How it is checked

- The tests in `src/list/file.zig`: a list and its tie read back; cut at any length, or with any byte changed, it is refused; one whose hash is right and whose contents are no list is refused, and never read past; and the longest is as long as is set aside for one.
- The vectors in `src/testdata/list.txt`, both ways.

## Open

None.
