# The multicast DNS codec

Status: Built.
Source: `src/mdns.zig`.

DNS messages as multicast DNS has them
([RFC 6762](https://www.rfc-editor.org/rfc/rfc6762.html),
[RFC 6763](https://www.rfc-editor.org/rfc/rfc6763.html)), read into values and written from them.
What is done with them is [discovery.md](discovery.md)'s.

## Implements

| Definition | Here |
|---|---|
| spec:link/discovery#keys-passed-over "Keys are the same in capitals" | `Txt.get`, which reads the whole text before it gives a key's value |
| spec:link/discovery#whole-or-none "From any other, nothing is learned" | a message that fails anywhere shows nothing of itself |

## Interfaces

| Value | |
|---|---|
| `Name` | a DNS name, uncompressed, with its last zero. `of` checks the labels; `eql` is without regard to case |
| `Txt` | strings, each after its length, at most `txt_most` bytes. `of` builds them. A key with no `=` has an empty value |
| `Question` | a name, a type, a class, and whether one machine alone is to be answered |
| `Record` | a name, a type, a class, its `section`, whether it replaces others, its life and its `data` |
| `Data` | an A, PTR, SRV or TXT; `txt_oversized`, well formed and longer than is kept; `other`, of an unknown type or a class that is not the Internet's. It is looked at before the data is read |
| `Section` | answer, authority or additional. A question's answers are what its asker knows, and its authority records a probe: neither is an answer |

| Call | |
|---|---|
| `Message(.{ .questions, .records })` | fixed tables, placed in the thread's storage |
| `decodeInto(datagram)` | one whole message. `questionSlice` and `recordSlice` are then its tables. `decode`, which gives the value back, makes large copies on the stack: it is not for a network thread |
| `Writer(N).init(buffer, id, flags)` | writes a message, remembering `N` names to compress by; 0 compresses none. Questions first, then records in their sections' order, then `finish` |

Nothing decoded points into the datagram, and the datagram does not lie in the message's storage.

## Behaviour

| A message is refused | For |
|---|---|
| `Malformed` | fields cut short or that do not agree, a bad TXT, name or address, bytes left over |
| `BadPointer` | a compressed name that points forward, or round |
| `TooMany` | more bytes, questions or records than there is room for |
| `Unsupported` | an operation or an answer's code other than 0, which multicast DNS says to drop |

- Any refusal empties the header and both counts, though earlier records were read. What lies beyond
  the counts is not to be used.
- A TXT too long to keep is checked whole and passed over, so that another program's does not cost a
  usable service in the same message.
- Of an unknown type the whole class field is kept, and no mark is read from it: in an OPT record it is
  a size.
- A failed `question` or `record` puts the writer back where it was, its names too. A type that is not
  its data's, a mark to replace in a question and a section out of order are refused.
- The mark that says a message was cut is given in `flags`, and no program reads it.

Where a message came from, its interface and whether the socket cut it are the program's to check.

## Limits and budgets

`constants.mdns` has the sizes, the group, its port and its time to live. Those of a TXT and of a
datagram, 255 and 9,000 bytes, are what is kept here, and not DNS's own. The work is bounded by the
tables, by the datagram and by a name's length, and so is the following of pointers. What it costs on
the unit is not measured.

## How it is checked

[`src/testdata/mdns.txt`](../../src/testdata/mdns.txt), by
[`tools/mdns_vectors.py`](../../tools/mdns_vectors.py) from python-zeroconf 0.136.0, and, labelled so,
from Python's own layout of the fields. The tests beside the code also cut an answer at every byte and
change every byte of a question and an answer once.

## Open

| Open | Settled by |
|---|---|
| Data of other types is not read, and a TXT too long is known and not kept | a service that needs them |
