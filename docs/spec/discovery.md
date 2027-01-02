# Discovery

Status: Built.
Source: `src/discovery.zig`.

One machine's side of [discovery](../../../docs/specs/link/discovery.md) on one network interface: the
same value in a player's program and in a desktop's. It is given the time, the interface's address and
each datagram received, and gives back the datagrams to send. The records are [mdns.md](mdns.md)'s.

## Implements

| Definition | Here |
|---|---|
| spec:link/discovery#says-twice "A machine announces itself twice, a second apart" | `addressIs`, then `send` |
| spec:link/discovery#says-when-asked "Asked for the service, for its entry or for its host, it announces itself" | the same four records in one datagram, whichever it was asked for. A question for an IPv6 address alone is not answered |
| spec:link/discovery#asks "when it joins a network, a second later, and once a minute" | the period is `Shape.browse_every_s`, the program's |
| spec:link/discovery#whole-or-none "A machine is known from one message that holds all four records, each right" | `heard`. The address is taken only of the host that the SRV names, never from a label or from the sender |
| spec:link/discovery#runs-out "when the shorter of its PTR's and its SRV's life is out, and at once at its goodbye" | `Peer.until_ns`; `due` says when, and `expire` lets go |
| spec:link/discovery#eight-kept "A ninth takes the place of the one that would be forgotten soonest" | the count is `Shape.peers`. The table knows no connection: a program that must not lose a connected machine keeps it apart, as both do |
| spec:link/discovery#keys-passed-over "Of one given twice the first stands" | `mdns.Txt.get` |

No two machines of one network share a name, since each has its uid in it: so nothing is asked for
before a name is used ([RFC 6762, 8.1](https://www.rfc-editor.org/rfc/rfc6762.html#section-8.1)).

## Interfaces

| Call | Does |
|---|---|
| `init(announced)` | this machine: its uid, its kind, its name, the start of its host's name and its TCP port, all copied. `BadName` for a name `nameOk` refuses, a host's name with no start or too long, and a port of 0 |
| `addressIs(address, now)` | the interface's address now, null for none. Another one is announced and keeps the machines heard. With none they are let go, nothing is sent, and the next address begins it all again. Both programs give none before another, since the link may have changed with it |
| `due()` | what is next, and when: an answer, an announcement, a question or a machine that runs out. So one wait covers all, and a program that delays its answers delays those alone |
| `send(now, out)` | the datagram due, for the group; asked again until null |
| `heard(bytes, now)` | one datagram. One that is not well formed changes nothing |
| `expire(now)`, `changed()`, `peer(uid)`, `table()` | the machines heard. One heard again with nothing new but its life is no change |
| `announcement(out, goodbye)` | this machine's records; with `goodbye` each has a life of 0 |

| Record | Replaces what a listener has kept |
|---|---|
| PTR | no: other machines have theirs under the same name |
| SRV, TXT, A | yes, each marked so (the cache-flush bit) |

The program has the socket and its join, the choice of the interface and its address, the check that a
datagram came by that interface and, where it can be told, with a time to live of 255, the sending, the
wait after a send or a join that failed, and what is published of the machines heard. It takes the
port from the announcement, never from `constants.ninep.port`, UDP's or the sender's.

## Behaviour

One heard with no `kind` is kept, as a kind that is not known.

A machine heard is a candidate and no proof. The opening is given the uid it means to reach, and
refuses another before it sends any proof ([opening.md](opening.md)). So a record that lies
can open nothing, and neither a machine that runs out nor a goodbye is a reason to close a connection
or to forget a key.

Published machines wake nobody ([the published value](realtime.md#the-published-value)): a program
that waits for one to connect to wakes that work itself, and times its own trying again.

## Limits and budgets

| | |
|---|---|
| `heard` | one decode of at most `mdns.datagram_most` bytes, then each record against each: 16 by default |
| Every other call | one pass over the table |
| Memory | the table and the room a datagram is decoded into are in the value, sized by `Shape`. `out` is the caller's: 512 bytes hold any datagram of these |
| A name | `name_most`, 32 bytes |

No I/O, no clock, no random source, no allocation, no atomics. The value has no pointer into itself and
may be moved.

## How it is checked

The tests beside the code, and [`src/testdata/discovery.txt`](../../src/testdata/discovery.txt), made
by `tools/discovery_vectors.py` apart from it, with documentation addresses alone: a desktop's
announcement with no name compressed, one with IPv6 addresses beside its own, one with an IPv6 address
alone, its goodbye, a uid of fifteen digits, and the service's question.

## Open

| Open | Settled by |
|---|---|
| What of the standard is not done | [proposed](discovery-rest.md) |
| What a full table and a network full of other programs' messages cost a player's network thread | a measurement on the unit |
