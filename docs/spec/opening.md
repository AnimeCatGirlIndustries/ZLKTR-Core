# The opening of a session

Status: Built.
Source: `src/ninep/opening.zig`.

The messages that make a client's session, as a machine of their own: the version, `Tauth`, the
challenge read, the response written, the confirmation read and checked, the attach, and the auth fid let
go. It is apart from the [client](ninep-client.md), which is told the message size and nothing of how
the connection was proved, so the proof can change without the client.

## Implements

| Definition | Here |
|---|---|
| spec:link/who-talks#proved-first "until the machine that began it has proved a code or a kept key" | the attach is sent only once the confirmation has checked |
| spec:link/who-talks#the-one-chosen "Another that answers at that address by its own uid is given no proof, and its code stands" | a challenge that names another uid fails `another`, with no response sent |
| spec:link/pairing#comes-back "The player connects to the desktop again with the key" | `Proof.session` |

## Interfaces

| Call | Does |
|---|---|
| `init(ours, theirs, msize, aname, proof, random)` | an opening from this machine to that one. `theirs` is a machine's uid, never a library's or a drive's. `aname` is empty for the machine's tree, or a library's uid as text. `proof` is the code as typed or a kept key. `random` is 32 fresh bytes |
| `send(out)` | the next message, or `idle` while an answer is awaited |
| `receive(message)` | `more`, `session` or `failed` |
| `closed()` | the socket ended, or the caller's deadline passed |
| `sealing()` | the connection's keys once the confirmation has checked: the [link](link.md) seals from the attach on |
| `outBytes(aname_bytes)` | the room that `send` needs |

A `Session` has the message size agreed, the key to keep for a resume, the root's qid and the
connection's keys. The keys in it are the caller's: kept in memory alone, never stored, and wiped when the
session is over. The opening's own copy is not wiped: the link writes its
session over it.

| `Failed` | When |
|---|---|
| `ended` | bytes that are no message, an answer of another type or tag, a pairing's record that is none, a point that is none, a short `out`, the socket closed |
| `refused` | the server's word: `not_paired`, `busy`, `no_such_library`. Null for a word this build does not know |
| `version` | it does not speak 9P2000, or offers a message size below the least or above what was asked |
| `no_code_shown`, `not_a_code`, `bad_random` | before any response is sent |
| `impostor` | the confirmation does not check, or the challenge names this machine itself |
| `another` | another machine than the one asked for |

## Behaviour

- One message at a time. `Tversion` goes under `NOTAG` and the rest under tag 0.
- `receive` gives its end once, and the same again to any later call.
- The root is fid 0, and a session holds nothing else.
- **A challenge in this machine's own name fails `impostor` before a response is sent.** A machine may
  hold one key both as a server and as a client, and would otherwise answer its own server's challenge,
  sent back to it, and let whoever did that attach as the other.
- **A challenge in another's name fails `another`, also before a response.** So the code that machine
  shows is neither tried nor used up, and it keeps no key for a pairing that the client would then drop.
- The uid in a challenge is a claim until the confirmation checks. It stops a machine reached by mistake,
  not one that claims the uid asked for and shows the code that is typed.
- `aname` and a typed code are borrowed until the opening ends.

## Limits and budgets

The longest call is the `receive` of the challenge ([pairing.md](pairing.md#limits-and-budgets)), once a
connection. On the unit it was 9.4 and 10.7 ms in two sessions over Wi-Fi, off the disk thread. The
deadline over the whole opening is the caller's ([reach.md](reach.md)).

## How it is checked

The tests beside the code, against the server's machine: paired by a code and read through; resumed by a
kept key with no code shown; a wrong code, no code, a text that is no code; another version, a size out of
bounds, a name not attached; its own challenge reflected; another machine, whose code then still stands;
a forged confirmation; each of its ends.

## Open

| Open | Settled by |
|---|---|
| Its longest call on the unit's disk thread, at that thread's priority | a reading there |
