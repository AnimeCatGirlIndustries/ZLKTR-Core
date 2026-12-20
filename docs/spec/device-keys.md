# Library keys and visit records

Proposed device data. Only the key algorithm and field limits are implemented here.

## A library's key

A drive may carry its own public signing key. A private key stays on the preparing desktop.

The public key occupies the library row with its algorithm number. Enforce `constants.schema.sign_key_max_bytes` and refuse missing keys as `no_key` when a key is required.

## A venue's visit

The desktop supplies a display record over the local network.

| Field | Is |
|---|---|
| `state` | a union: `pending` (asked, waiting for the visitor's word; a code shown only for a visitor with no drive), `active`, `ending`, `ended` with who ended it (`dj`, `deck`, `venue_admin`, `timeout`) |
| `venue` | the venue's name, at most `constants.names.venue_max_bytes` |
| `label` | the controller's label, at most `constants.names.label_max_bytes` |
| `visitor` | the visitor's display name, at most `constants.names.label_max_bytes` |
| `left_s` | the time left, in seconds counted from the message: a deck has no clock |

Names are UTF-8 in NFC, checked by the desktop before it sends and enforced by the deck.

## Gaps

Visit handling and enforcement of [venue settings](lock.md) are deferred.
