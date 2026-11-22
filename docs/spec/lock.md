# A controller's lock, as the wire carries it

**Draft; nothing here is in code.** A venue's claim on a controller: its label, the
settings it pins, which acts it allows. Gathered from xzii's `streaming-plan.md` ("A
controller locked by a venue or a rental") and the server's `spec/devices.md` and
`spec/venues.md`. What this library holds is what crosses between a venue's desktop and
the unit: the command, the lock's settings, and the refusals. How the unit keeps a lock
(its record in the unit's storage, the restart into recovery that writes it) is xzii's.
Plan step 18.

## What a lock is

| It is | It is not |
|---|---|
| the venue's settings for a unit, held so the person using it cannot change them: its label, its branding, the settings it pins; and that no other venue may lock it | a lock on playing. A locked unit with no venue desktop near plays drives as any other, and still plays other devices' libraries |
| started by the venue's desktop, which pairs with the unit as any client does, the unit showing the code ([ninep.md](ninep.md#pairing)) | anything the server sends the unit: the server never meets a controller; the desktop answers to it for the venue's account and devices ([server.md](server.md#decided)) |
| ended by the venue's desktop: when its token lapses or the venue retires the unit it asks for the reset. A unit has no clock and cannot count a month | a lock on a unit nobody locked, which is refused nothing |

The unit is named to the desktop, and by the desktop to the server, by its uid
([units.md](units.md#a-controllers-uid)), never by its serial number or Ethernet address.

## On the wire

| Part | |
|---|---|
| The command | `lock` and `reset` on the unit's `ctl` ([tree.md](tree.md#ctl)), on a paired, sealed connection, carrying the lock's settings |
| The lock's settings | a record: the venue's uid and name, the unit's label (`constants.names`), the pinned settings by name with their values, and the acts the lock gates, each allowed or refused. Rows of data, not cases here |
| The acts a lock may gate | copying to and from a drive, editing a library's rows, deleting, changing a setting the lock pins |
| A pinned setting | a drive's `deck.conf` naming it is refused `venue_locked`, as `system_setting` refuses a system row ([config-file.md](config-file.md)) |
| A gated act | refused, with a word still to choose: `locked` is a deck's load lock and says something else |
| While a visitor plays | the venue's desktop sends the visit record the unit draws ([server.md](server.md#a-venues-visit)) |

## Gaps

| Gap |
|---|
| The lock's record's layout, and the `lock` and `reset` commands' grammar: with the tree's files (plan step 11) |
| The words for a gated act and for `venue_locked`: numbered in `Refusal` before any vector uses them |
| Whether a library's signing key may stand in for the code when a DJ's own desktop serves the unit: not in the first build, since only the desktop that prepared a drive holds the private half |
| How the unit keeps a lock across a restart and where its record lives: xzii's, waiting on the recovery path being proven and on Colin's word for any write to the unit's storage |
