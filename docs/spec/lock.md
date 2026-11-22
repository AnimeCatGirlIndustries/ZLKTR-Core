# A controller's lock, as the wire carries it

**Parked** (Colin, 2026-11-22, relayed by xzii's Runtime/Supervisor): "we need to park venue
features and think the hand shake and keying. Having the desktop app sign a key on a library
is good enough right now." Nothing here is built or continued until the handshake and keying
are rethought; it is kept as the record of what the reviews found. What stays is the desktop
signing a library with its key and a deck checking it ([server.md](server.md#a-librarys-key)).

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
| started by the venue's desktop, which pairs with the unit as any client does, the unit showing the code ([ninep.md](ninep.md#pairing)), and then proves the venue's key (below) | anything the server sends the unit: the server never meets a controller; the desktop answers to it for the venue's account and devices ([server.md](server.md#decided)) |
| ended by the venue's desktop, which sends `reset` when the server ends the lock (released by an admin, the venue's plan lapsed, the desktop revoked), and when its own token passes its life unrotated, which it knows by its own clock with no server. A unit has no clock and cannot count a month | a lock on a unit nobody locked, which is refused nothing |

The unit is named to the desktop, and by the desktop to the server, by its uid
([units.md](units.md#a-controllers-uid)), never by its serial number or Ethernet address.

## Across a restart and a reflash

| | |
|---|---|
| The unit's uid | holds: it is derived at every start from the factory's values in the boot loader's environment, which nothing writes at power-on and a reflash of the kernel or the root does not touch. Only a wiped environment loses it, and restoring that block restores the same uid (xzii's Runtime/Supervisor) |
| The lock's record | survives a restart once it is the deck's own record in its storage; whether it survives a reflash depends on where it lives, and a reflash that rewrites that region clears it. A lock holds against casual change, not against the unit's holder |
| A reset after the unit restarted | pairing's key is held in memory only, and every attach needs a pairing or a resume, so today the venue's desktop has no connection to a unit that restarted until someone there reads the code. Proposed (below, "Gaps"): an attach proved by the lock's own key, so a venue can reset a unit that restarted overnight. Until that is designed, the server plans no remote reset of a restarted unit |
| The reset at the unit | the unit's own recovery path clears its lock with no signature: the lock's floor. It holds against casual change, not against the unit's holder, and it is the way out when a venue's key is lost |

## Pairing is not authority

The code is shown on the unit's own screen, so whoever stands at the unit (a renter, a
visitor) can pair a desktop of their own. If any paired connection could send `reset`, a
renter could undo a rental's lock, and anyone could lock a unit already locked. So a lock
is held by a **key**, not by having paired (from xzii's 9P position's review):

| Rule | |
|---|---|
| The lock's record carries the venue's public key (Ed25519) | kept in the unit's own record of its lock |
| `lock` on a locked unit, and every `reset`, carry a signature by the venue's key | over the unit's uid, the lock record's sequence number, the connection's binding, the command and its record. The binding stops a command recorded on one connection being used on another; the sequence number stops one made for an earlier lock clearing a later one |
| The binding | a value both ends work out from the exchange that keyed that connection: under a label, a hash of the pairing's ISK, or of the session key and the resume's `sid`. A recorded command is then useless on any other connection, with no new message. The server machine hands it to the host at `attach` with the proven peer ([ninep.md](ninep.md#the-server-machine)) |
| A gated act | refused to every peer but one whose connection proved the venue's key |
| A new venue desktop | gets the venue key's private half from a desktop that holds it, on their own network, and checks its public half against what the server serves; the server never holds the private half |
| A new key | goes in by a re-key: a `lock` on a locked unit carrying the new public key, signed by the old key (the unit's authority) and by the new (proof of holding it) |
| A venue desktop revoked | still holds the venue's private key, so revoking it retires the key: the remaining desktops make a new one and re-key each unit. Until a unit is re-keyed the revoked desktop can still sign for it; for a unit no remaining desktop meets again, only O41's answer bounds that ([open.md](../open.md), O41) |
| Anyone may still pair | right for playing from another device's library, and harmless once the lock is held by the key |
| Until connections are sealed (plan step 15) | `lock` and `reset` are refused, never accepted in the clear |

## On the wire

| Part | |
|---|---|
| The command | `lock` and `reset` on the unit's `ctl` ([tree.md](tree.md#ctl)), on a sealed connection, carrying the lock's settings and, where the rules above ask, the venue's signature |
| The lock's settings | a record: the venue's uid, name and public key, the unit's label (`constants.names`), the pinned settings by name with their values, and the acts the lock gates, each allowed or refused. Rows of data, not cases here |
| The acts a lock may gate | copying to and from a drive, editing a library's rows, deleting, changing a setting the lock pins |
| A pinned setting | a drive's `deck.conf` naming it is refused `venue_locked`, as `system_setting` refuses a system row ([config-file.md](config-file.md)) |
| A gated act | refused, with a word still to choose that differs from `locked`, which is a deck's load lock and is also the server's word for another venue holding a unit |
| While a visitor plays | the venue's desktop sends the visit record the unit draws ([server.md](server.md#a-venues-visit)) |

## Gaps

| Gap |
|---|
| The lock's record's layout, and the `lock` and `reset` commands' grammar: with the tree's files (plan step 11) |
| An attach proved by the lock's key: a unit holding a lock accepts, in place of a code, a response signed by the lock's venue key over pairing's challenge (both uids, the `sid`, both ephemeral points), so the connection is keyed and sealed as a pairing's is and the venue is proved in the same step. It makes a remote reset of a restarted unit possible and narrows O41 to a venue that is gone. Proposed here from Runtime/Supervisor's review; pairing's records are xzii's 9P position's to extend |
| The words for a gated act and for `venue_locked`: numbered in `Refusal` before any vector uses them |
| Whether a library's signing key may stand in for the code when a DJ's own desktop serves the unit: not in the first build, since only the desktop that prepared a drive holds the private half |
| A lock nobody can free: a venue that lapses, closes or loses its desktop leaves its unit locked, against Colin's "a venue that stops paying frees its hardware" ([open.md](../open.md), O41) |
| How the unit keeps a lock across a restart and where its record lives: xzii's, waiting on the recovery path being proven and on Colin's word for any write to the unit's storage |
