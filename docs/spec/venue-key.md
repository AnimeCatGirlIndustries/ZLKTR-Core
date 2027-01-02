# A venue's key as the proof

Status: Proposed.
Source: none yet.

A player that a venue has locked would keep the venue's public key, and the venue's desktop would prove
itself by it with no code read off the screen. It waits for
[accounts and venues](../../../docs/specs/README.md#a-player-and-a-desktop), and is to be thought through
again with them. The record kind 6 is kept for it, and the connection's `binding` is there for commands
signed by such a key.

## Implements

None.

## Interfaces

| Record | Carries |
|---|---|
| The challenge, with no code shown | the player's point on the base point, `Ya = ya·B`, under a kind of its own. A point on the code's generator cannot serve, since the client has no code |
| The response, kind 6 | `Yb = yb·B`, and an Ed25519 signature by the venue's key over a label, both uids, `sid`, `Ya` and `Yb`: 97 bytes |
| The confirmation | the one that is built |

## Behaviour

- Only a locked player takes one, and only against the challenge of that kind.
- It checks the signature with its lock's key, and both ends work out `K = ya·Yb`. The session key, the
  binding and the seal's keys come of that, under labels of their own.
- The venue is proved to the player. The player is proved only to hold that exchange's `ya`, having no
  lasting key. One who stands between cannot work out `K`.
- A resume is then no proof of the venue: it proves its key on each connection.

## Limits and budgets

One signature checked and one scalar multiplication more on the player for a `Tauth`. Not measured.

## How it is checked

Not built.

## Open

| Open | Settled by |
|---|---|
| All of it | the venues' definition, and a security review |
