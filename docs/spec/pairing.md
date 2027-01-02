# Pairing and a connection's keys

Status: Built.
Source: `src/ninep/pairing.zig`, `src/ninep/pairs.zig`.

What the file that `Tauth` opens carries: a proof by the code a person typed, or by the key that a
pairing left, each given in both directions. Either way one key schedule gives the keys that
[seal](link.md#the-seal) the connection.

## Implements

| Definition | Here |
|---|---|
| spec:link/pairing#six-digits "It is six digits, drawn at random each time" | `codeFrom`, from the caller's random number |
| spec:link/pairing#a-minute "It stands for 60 s" | `constants.ninep.pairing.code_life_ns` |
| spec:link/pairing#three-tries "It allows three wrong codes" | `code_tries`, spent by `Shown.apply` |
| spec:link/pairing#only-asked "A code is shown only when a person asks for it" | `Pairs.pair` alone makes one; a `Tauth` never does |
| spec:link/pairing#one-code "A machine shows one code at a time" | `Pairs` holds one |
| spec:link/pairing#used-once "A right code is used up" | `Shown.apply` spends it |
| spec:link/pairing#cancelled "pairs nothing, even where the right digits were already on their way" | `Shown.apply` compares the code judged with the one shown now |
| spec:link/pairing#both-keep "A pairing leaves one key on both machines" | the session key, by the other's uid |
| spec:link/pairing#new-for-old "puts the new key in the old one's place" | `Pairs.keep` |
| spec:link/pairing#four-kept "A fifth takes the place of the one kept longest" | `Pairs(keys)`. The number is the program's |
| spec:link/pairing#key-not-sent "Neither the code nor the key is ever sent" | CPace, and an exchange of its own for every resume |

## Interfaces

| A code and its judging | Does |
|---|---|
| `Shown.issue(random, now)` | a code, its minute begun |
| `Offer.make(shown, server, client, sid, random)` | the server's challenge, with no code shown too |
| `Shown.judge(offer, response, now)` | `accepted` with the session key, the confirmation and the connection's keys; `wrong`; or `spent`. It changes nothing, so it is asked of a copy |
| `Shown.apply(against, right, now)` | what a judging came to, put on the code itself by whoever holds it: a try spent, or the code used up. Whether an acceptance stands |
| `Offer.resumeWith(session, response)` | a resume judged: the confirmation and the keys, or null |
| `pair(typed, challenge, client, random)` | the client's response by a code. `NotACode`, `NoCodeShown`, `Refused` for a point that is none, `BadRandom` |
| `resume(session, challenge, client, random)` | its response by a kept key. `Refused`, `BadRandom` |
| `Pending.confirm(confirmation)` | the server's confirmation checked: the session key and the connection's keys, or null |

`Pairs(keys)` is what a machine that serves keeps between its connections:

| Call | Does |
|---|---|
| `pair(random, now)` | a person asked: a new code, in the place of one shown |
| `settle(now)` | what has happened to the code by now: its tries out, its minute out. `forServer` calls it too |
| `judged(what)` | a judging put on the code. Right, it keeps the client's key and ends the code `paired`. Whether that stands |
| `keep(peer, key)` | a key kept by a machine's uid: an accepted pairing's, or one this machine was given as a client |
| `keyFor(client)` | a copy of the key kept |
| `forServer(uid, client, now, random)` | what the [server's machine](ninep-server.md) asks for one client: copies, with nothing pointing into the table |
| `cancel(now)`, `showing()` | the code taken away by a person; whether one is shown |
| `take()` | the `View`, once for each change |

A `View` is a value: the digits while shown, until when, the tries left, how the code ended (`paired`,
`expired`, `refused`, `cancelled`) and when, and the last machine paired.

## Behaviour

### The exchange

CPace, the balanced PAKE of draft-irtf-cfrg-cpace-21, for ristretto255 and SHA-512, with the server as
its initiator and its confirmation in both directions.

| CPace's | Here |
|---|---|
| The password | the code's six ASCII digits |
| The channel's identifier | `lv_cat` of `zlktr 9P2000 pairing`, the server's uid and the client's, 8 bytes each, little endian. The client's is the `uname` of its `Tauth` |
| `sid` | 16 random bytes of the server's, fresh for each `Tauth` |
| Associated data | none |
| A scalar | the draft's `sample_scalar`: 32 random bytes, the bits above 252 cleared |
| The tags | HMAC-SHA512, under the draft's `H("CPaceMac" \|\| sid \|\| ISK)` |

| Step | Carries | Bytes |
|---|---|---|
| The client sends `Tauth`, and the server makes an `Offer` | | |
| The client reads: a `Challenge` | kind 5, the server's uid, `sid`, `Ya` on the code's generator (zero with no code shown), `Yr` on the base point | 1, 8, 16, 32, 32 |
| The client writes: a `Response` | kind 2 by the code: `Yb` and its tag. Kind 7 by a kept key: `Yc` and its tag | 1, 32, 64 |
| The server judges it. Once it checks, the client reads: a `Confirmation` | kind 4 and the server's tag | 1, 64 |
| The client checks that, and attaches | | |

`Yr`'s scalar is `sample_scalar` of the first 32 bytes of
`SHA-512("zlktr 9P2000 resume scalar" || the offer's random bytes)`.

- **The server's tag goes only after the client's has checked.** The draft gives no order. A server
  that sent its tag first would let anyone take one from each `Tauth` and test guesses of the code
  against it offline, at no cost of a try.
- A point that does not decode, or gives the identity, is a wrong code and costs a try.
- A random source that gives zeros is `BadRandom`. Nothing that is handed in stops the program.

### A resume

- Both tags are HMAC-SHA512 under the kept key, over `zlktr 9P2000 resume client` or `… server` and the
  transcript: `lv_cat` of `zlktr 9P2000 resume`, the server's uid, the client's, `sid`, `Yr` and `Yc`.
  Both uids are in each tag, so one made for another pair of machines, or sent back to who made it, does
  not check.
- Its exchange gives E = yr·Yc = yc·Yr, which dies with the connection: a kept key learned later opens
  nothing recorded before.
- The server judges the client's tag before it works out E or gives its own.

### The keys

| | |
|---|---|
| The secret | CPace's `ISK` for a pairing; the kept key and E for a resume |
| Drawn out | HKDF-SHA512 under the salt `zlktr 9P2000 keys` |
| Made of it | 32 bytes each under `zlktr 9P2000 to server`, `zlktr 9P2000 to client` and `zlktr 9P2000 binding`, each followed by `SHA-512(challenge \|\| response)` |
| `Keys` | `to_server` and `to_client` seal the two directions. `binding` is never sent, and is the same at both ends: what is signed for one connection alone is signed over it |
| The kept key | `SHA-512("zlktr 9P2000 session" \|\| ISK)`, made by a pairing and kept by a resume as it is |

### The kinds

2, 4, 5 and 7 are in use. 6 is kept for [a venue's key](venue-key.md), and 8 to 11 for
[a drive's](device-keys.md#the-exchange); a server answers each of these `malformed`.

### What another on the network can do

| | |
|---|---|
| Attach without a proof | no |
| Record a pairing and guess its code afterwards | no: what is sent gives nothing to test a guess against |
| Stand between the two | one guess a pairing, which costs a try: three chances in a million a code |
| Pose as the machine that shows the code | it cannot finish, but the client's tag goes first: one guess each time a person types a code there |
| Keep a person from pairing | yes: three wrong responses end a code, and the person shows another |
| Make a server work | yes: each `Tauth` costs it a scalar multiplication, and another while a code is shown. The program bounds its connections |
| Read or change what follows the proof, without the code or the kept key | no |
| Open what was recorded, by a kept key learned later | no. Whoever has learned it can prove itself with it, so connections made from then on are not safe |

## Limits and budgets

- The three records are 89, 97 and 65 bytes.
- The longest call is a client's answer to the challenge: a hash to the group and two scalar
  multiplications. On the unit 7.7 ms for a code and 6.9 ms for a kept key; a server's offer 3.1 ms with
  no code shown and 7.0 ms with one, and its judging 3.9 ms
  ([the readings](../reference/connection-timings.md#the-seal-and-the-proof)).
- No I/O, no clock, no random source and no lock: each time and random number is given. `Pairs` is held
  under whatever a program's connections share.
- Keys are in memory alone.

## How it is checked

The tests beside the code: the draft's vectors for the generator, both points, `K` and `ISK`, and its
points that must be refused; a resume and its keys as vectors made apart
(`src/ninep/testdata/resume.txt`); a code right, wrong, spent, past its minute, cancelled and replaced; two
connections judging one code, with no try lost and one acceptance; a tag reflected, a point moved, a
forged confirmation; the table full.

## Open

| Open | Settled by |
|---|---|
| What a flood of `Tauth`s costs a player while it plays | a run on the unit with the program's bound on its connections |
| Nothing ties a code to a machine beforehand: one that claims the uid asked for gets one guess at the code typed there, and pairs if the code it shows is the one the person types | [device-keys.md](device-keys.md), and a security review of it |
