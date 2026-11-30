# The mDNS codec

`core.mdns`, implemented by [`src/mdns.zig`](../../src/mdns.zig). The shared
service profile and completion requirements are [discovery.md](discovery.md);
implementation status and consumer adoption are in
[plan.md](../plan.md#discovery-and-multicast). The wire references are
[RFC 6762](https://www.rfc-editor.org/rfc/rfc6762.html) and
[RFC 6763](https://www.rfc-editor.org/rfc/rfc6763.html).

## Values and lifetime

| Value | Contract |
|---|---|
| `Name` | An owned uncompressed DNS name, including the final root byte. `len` is `u16` so the maximum mDNS name fits. `of` validates labels; `eql` compares without ASCII case. `wire` and `first` borrow the value |
| `Txt` | Owned length-prefixed strings within the profile's copied-text bound. `of` builds them; `get` validates the entire payload before returning the first case-insensitive key's value. A bare key has an empty value. Returned slices borrow the `Txt` |
| `Question` | Owned name, type, base `class` and `unicast` (QU). `isInternet()` accepts IN or the ANY question class |
| `Record` | Owned name, type, class, `section`, `flush`, TTL and tagged `data`. The default class is IN and default section is answer, preserving existing constructors |
| `Data` | Internet A (`[4]u8`), AAAA (`[16]u8`), PTR, SRV or TXT; `txt_oversized` for structurally valid text beyond the copy bound; `other` for an unknown type or foreign class. Inspect this tag before reading the payload, even when `Record.type` is TXT |
| `Section` | Answer, authority or additional, preserved separately. Query answer records are known answers, and query authority records may be probe data; neither is a response-cache update |

Decoded values retain no pointers into the datagram. The caller may overwrite
the input immediately after a successful decode. A slice of a decoded message
is valid until that message storage is changed; copy a value to keep it.

For the supported conventional record types, `class` excludes the cache-flush
bit. A foreign class is retained but its RDATA is opaque. For unknown types the
entire class field is retained and `flush` is false: an OPT record's size field,
for example, must not be interpreted as a cache-flush flag. `isInternet()` does
not imply the data tag is understood or usable.

The limits, group, port and bit constants are in `constants.mdns`; the familiar
`mdns.name_most`, `label_most`, `txt_most`, `datagram_most`, `group`, `group6`, `port`,
`class_in`, `class_any`, `top_bit` and `response_flags` are aliases. The TXT copy
and receive-buffer bounds are implementation limits, not general DNS limits.

## Decoding

`Message(.{ .questions = Q, .records = R })` owns fixed tables. Place it in the
network thread's storage and call `message.decodeInto(datagram)`. The input
must not overlap that storage. `Message.decode(datagram)` remains a convenience
wrapper returning the whole value; it can create large stack copies and is not
the network-thread entry point.

Either capacity may be zero. A message with entries in an absent table fails
with `TooMany`; an empty table needs no placeholder slot. With both capacities
zero, only a header with no questions or records can decode successfully.

| Result | Meaning |
|---|---|
| Success | Exactly one complete DNS payload was decoded; `questionSlice()` and `recordSlice()` borrow the populated tables |
| `Malformed` | Truncated or inconsistent fields, malformed TXT, invalid names/RDATA (an A's other than 4 bytes, an AAAA's other than 16) or trailing bytes |
| `BadPointer` | Invalid backward compression reference or traversal limit reached |
| `TooMany` | Datagram or caller's question/record capacity exceeded |
| `Unsupported` | Nonzero OPCODE or RCODE; an mDNS caller drops this packet |

Every error clears the header and both visible counts, including when a later
record fails after earlier records decoded. Contents beyond those zero counts
are unspecified. Apply nothing to a cache until the complete call succeeds.
This is single-threaded scratch storage, not atomic publication to another thread.

The decoder checks the entire TXT string structure even when its payload will
be skipped as oversized. It does not lose unrelated usable records merely
because a valid TXT is too large to copy. Unknown types and foreign classes
have their declared RDATA bounds checked, but their opaque layouts are not
interpreted. Profile validation of UID, kind, display text, endpoint and TXT
version remains the consumer's responsibility.

`id` and all received header flags are retained after validation. `isResponse()`
and `isTruncated()` expose QR and TC. TC does not permit a physically truncated
UDP payload to decode; it is information for the caller's response scheduler.
The caller supplies source/destination/interface metadata and rejects socket
truncation before decoding. No source trust, cache, timer or socket is hidden in
the codec.

Name decompression writes directly into the caller's record or question, follows
backward pointers outside an RDATA field only after a complete pointer, and
bounds both expanded name length and pointer work. Runtime work is bounded by
the configured tables and the datagram/name limits. Resource measurements belong
in the work plan; they are not an audio-thread timing guarantee.

## Encoding

`Writer(N).init(buffer, id, flags)` borrows a caller's output buffer and holds
at most `N` remembered name suffixes. Write all questions first, then records in
answer/authority/additional order. `record` uses `Record.section`; it writes the
corresponding count into the header at `finish()`.

Only understood Internet records can be encoded. Inconsistent type/data tags,
invalid owned names or TXT, cache-flush in a query, and backwards section order
are errors. `txt_oversized` and `other` have no retained payload to re-encode.
Compression uses earlier suffixes and safely emits uncompressed labels when its
table is full. `Writer(0)` retains no suffixes and writes uncompressed names.

A failed `question` or `record` restores the visible length and compression
table, leaving all previous successful entries intact. Bytes beyond the
restored length are unspecified. `finish` returns a slice of the output buffer,
valid until it is changed. The caller chooses the destination and the appropriate
multicast or legacy-unicast header/record policy; the codec does not infer it.

## Checks

The original six XZ/python-zeroconf vectors are preserved byte for byte in
[`src/testdata/mdns.txt`](../../src/testdata/mdns.txt). Generate them with
[`tools/mdns_vectors.py`](../../tools/mdns_vectors.py), pinned to python-zeroconf
0.136.0. Additional vectors cover sections/QU/TC, large and malformed TXT,
foreign classes, OPT and maximum-length names. The generator explicitly labels
the edge cases assembled independently with Python's DNS field layout.

Tests exercise those vectors, atomic failure visibility, owned-memory lifetime,
writer rollback and ordering, AAAA records written, read and refused at a
wrong length, a response with both A and AAAA for one host, every truncation of
the reference response, and every one-byte mutation of the reference query and
response. They do not use live multicast, captured identities or the sibling
projects to run.

## Gaps

| Gap | Owner |
|---|---|
| Per-record cache, split response assembly, expiry and withdrawal | The shared discovery work, MC2; this codec preserves the information it needs |
| Probing, conflict handling, suppression, jitter and QU/legacy destination rules | MC3, with platform receive metadata from MC5 |
| Only the profile's Internet A, AAAA, PTR, SRV and TXT payloads are interpreted | Another record type needs explicit support before consumers use it |
| Oversized TXT is observable but not retained | A service needing more text requires an agreed capacity/API change; a skipped record cannot be treated as empty TXT |
| Decode and writer helpers are bounded, but complete network-turn costs remain unmeasured | XZ and desktop; no physical readiness claim follows from codec tests |
