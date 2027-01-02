# The exchange of a drive's request

Status: Proposed.
Source: none yet.

On the auth file, as a pairing and a resume are ([pairing.md](pairing.md)). The one that asks is the client. Who asks, and what a person sees of it, is [device-keys.md](device-keys.md#from-a-drive-put-in-to-a-link)'s.

## Implements

None: a tie has no definition yet.

## Interfaces

| Step | Bytes |
|---|---|
| The challenge, from the server | as it stands, 89 bytes, and C[32] after it, 121 in all. N is 32 random bytes of this offer, so an offer takes 80 and not 48, and C the first 32 of SHA-512 over `zlktr 9P2000 commit`, sid and N |
| The request | kind 8[1], what is asked[1], socket[1], the player's name[32], the drive's[33], Yc[32], the asker's public key[32], signature[64]: 196 bytes. Yc is a fresh point on the base point, as a resume's. 33 bytes are the most of an exFAT volume's name. A name is UTF-8 with zeros after it and none in it, and a request with another is `malformed` |
| The opening of C | kind 9[1] N[32]: 33 bytes, read at once, for what is asked as 1 or 3, below. Both ends then have the digits |
| Waiting | kind 11[1]: the answer to a read while the person has not answered, given within 2 s. The asker then reads again. So a wait of any length is within the 5 s of an opening and the 10 s of silence that the programs hold a connection to, each counted from the last of these. A player whose own person has still to say that the digits agree reads the answer again in the same way, and gets the same one. Both ends seal from the message after the first kind 10, those reads included |
| The answer | kind 10[1] signature[64]: 65 bytes |
| An offer | takes one request. A second write to the auth fid is refused, whatever came of the first |

| What is asked | Number | The client's key | The server's signature |
|---|---|---|---|
| A first tie | 1 | the drive's | zero: nothing to check it by yet |
| A link for a tied drive | 2 | the drive's | by the desktop's key for this drive |
| A library, or a player's drives, with no tie | 3 | of this run, the drive's name and socket zero | zero |

| | |
|---|---|
| The transcript D | lv_cat of `zlktr 9P2000 request`, the client's uid of `Tauth` (8 bytes, little endian), the challenge's bytes, which hold the server's uid, and the request's before its signature |
| The client signs | the bytes of `zlktr 9P2000 request client`, then D |
| The server signs | the bytes of `zlktr 9P2000 request server`, then D |
| The signatures | Ed25519 as RFC 8032 has it, with no prehash and no context. A check refuses an encoding that is not canonical and a public key of small order |
| The digits | SHA-512 over `zlktr 9P2000 digits`, D and N; its first 8 bytes as a little endian number, its remainder by 1,000,000, written with all six digits |
| The seal's keys | the key schedule as it stands, its secret E = yr·Yc = yc·Yr alone, over the 121 bytes of the challenge and the 196 of the request |
| The grant's key | SHA-512 over `zlktr 9P2000 session`, E, and the SHA-512 over the challenge's bytes and the request's |
| A resume | names its grant, as one desktop may have granted two drives in one player: the first 8 bytes of SHA-512 over `zlktr 9P2000 grant` and the grant's key. Its response is kind 7[1], that name[8], Yc[32], tag[64]: 105 bytes in place of 97, the name in the transcript T after the two uids. A host is asked for a key by the name and not by the client's uid, and either end may be the one that connects |

## Behaviour

### Why C

Somebody between the two ends has a different E with each, so the digits differ. Without C they would see
Yr, and could try points Yc until the digits agreed, a million tries. With it each end's share is fixed before the
last random value is seen, so they have one chance in a million at each request that is given its N.

That holds only if such requests are few. They could finish with one end, so that its digits stand on its screen,
and then ask the other again and again, dropping each request whose digits do not fit: at 300 tries a second, one
in eleven within 5 minutes (worked out). So whoever serves gives few: a desktop 4 in 5 minutes, about one chance
in 20,000 over an hour of them, each a row that the person sees, and a player one for each opening of its page.
And whoever asks with digits does so once for each press of a person, and says when it failed.

### In what order

The server works in this order, and stops at the first that fails: room under the limits, else `busy`, as is a
list it cannot read; the key not blocked, and known where a tied drive asks; the signature; Yc decoded and E
worked out, refused when it is the identity. Only then are N given and the person asked. Each refusal after the
first is `not_enabled`, one word, a person's "Not now" too. Who knows a drive's public key can still tell a
blocked key from a person's no, by how soon it comes. A failure spends the offer: another try needs another
`Tauth`.

The client refuses a Yr that does not decode or an E that is the identity before it sends anything, an N that is not
C's before it shows digits, and for a tied drive a signature that does not check: `impostor`. It goes on only when
the challenge gives the uid of the desktop it means. A refusal is not signed, so anyone answering at that
address could send one: the player never removes a tie for it and never writes it down.

## Limits and budgets

| Limit | Value | Kind |
|---|---|---|
| a request that waits is answered | every 2 s | follows from the 5 s of an opening and the 10 s of silence |
| a resume's longest call on the player | 6.9 ms, without a signature | measured, in a benchmark |

A player that asks signs once and checks once at the most.

## How it is checked

By tests, written first:

- Independent vectors: C, each signature, the digits with a leading zero among them, the seal's keys, the grant's key and its name.
- Every byte of the challenge and the request changed in turn: refused. An N that is not C's: no digits shown.
- An end in the middle, with a made random source: the digits of the two sides differ.
- A tied drive answered with a signature of zero, or by another key: `impostor`.
- A second request on one offer: refused.
- A request that waits for longer than an opening's and a silence's limits, answered: linked.

## Open

| Open | Decides it |
|---|---|
| What a signature and a check cost on the player | a measurement there |
| A forged refusal keeps a player from asking until the drive is put in again or a person asks | nothing better is known |
