# A venue's visit

Status: Proposed.
Source: none yet.

The desktop supplies a display record over the local network. It says whose visit it is and how long it has left.

## Implements

None: a visit has no definition yet.

## Interfaces

| Field | Is |
|---|---|
| `state` | a union: `pending` (asked, waiting for the visitor's word; a code shown only for a visitor with no drive), `active`, `ending`, `ended` with who ended it (`dj`, `deck`, `venue_admin`, `timeout`) |
| `venue` | the venue's name, at most 48 bytes |
| `label` | the player's label, at most 32 bytes |
| `visitor` | the visitor's display name, at most 32 bytes |
| `left_s` | the time left, in seconds counted from the message: a deck has no clock |

## Behaviour

Names are UTF-8 in NFC, checked by the desktop before it sends and enforced by the deck.

Pairing gives no right to lock a deck's settings.

## Limits and budgets

The texts' lengths, above.

## How it is checked

None yet.

## Open

| Open | Decides it |
|---|---|
| How a visit is handled, and a venue that locks a deck's settings | the venue's own definition, which is not written |
