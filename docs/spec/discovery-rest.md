# The rest of discovery's standard

Status: Proposed.
Source: none yet.

What [discovery](discovery.md) is still to do of multicast DNS and DNS service discovery
([RFC 6762](https://www.rfc-editor.org/rfc/rfc6762.html),
[RFC 6763](https://www.rfc-editor.org/rfc/rfc6763.html)), so that it holds beside other programs and
on networks where messages are lost or come apart.

## Implements

The part of [discovery's definition](../../../docs/specs/link/discovery.md#open) that is open: looking
whether a name is taken, leaving out answers that are known, and records heard apart.

## Interfaces

The machine of [discovery.md](discovery.md), with each datagram's source, destination and interface
given beside its bytes, and a random number where the standard asks for one. The [codec](mdns.md)
keeps a message's sections, classes and marks already, so that a question's known answers, a probe's
records and an answer are told apart.

## Behaviour

| Mechanism | Asked for |
|---|---|
| A record each | a cache entry is a record on an interface, with its own life. A machine is known while a matching PTR, SRV, TXT and A all live. To renew one does not renew the others, and a PTR's goodbye alone withdraws the machine. What is missing is asked for, and not waited for without end |
| A name taken ([8 and 9](https://www.rfc-editor.org/rfc/rfc6762.html#section-8)) | looked for before it is announced, and another taken where it is, with the uid unchanged |
| Questions and answers ([5 to 7](https://www.rfc-editor.org/rfc/rfc6762.html#section-5)) | questions further and further apart, answers after a random wait, those left out that the asker knows or another has given, and the limits on how often a record is sent |
| Answers to one machine ([5.4 and 6](https://www.rfc-editor.org/rfc/rfc6762.html#section-5.4)) | a question that asks for one, and one from an older resolver, each answered where it asks |
| Withdrawal and replacement ([10](https://www.rfc-editor.org/rfc/rfc6762.html#section-10)) | the second of grace after a goodbye and after a record that replaces others |
| A system's own responder ([11, 14 and 15](https://www.rfc-editor.org/rfc/rfc6762.html#section-11)) | where a message came from, each interface by itself, and a program beside Bonjour. A platform may use its system's service in place of a socket, if it passes the same checks |

- Two machines that claim one uid on two interfaces stay two candidates. Neither takes the place of a
  connection that is proved, nor of its key.
- A version, `txtvers=1`, is to be the TXT's first key. One without it is read as today's three
  fields, and one of another version is not used.
- That there is no interface, that a join or a send failed, that permission was refused, that a name was
  taken and that the table is full are told apart from there being nobody.

## Limits and budgets

The cache's size is the program's. A message that does not hold together, or is cut short by the
socket, changes no part of it. Trying again is bounded, and never takes from a deck.

## How it is checked

To be checked by records from another implementation that come apart and in any order; each record's
own life, a goodbye of the PTR alone, its second of grace, and replacement; names taken, two machines
that start at once, and failed sends, over a clock and random numbers that are given; a desktop beside
Bonjour; and a full cache beside other traffic on the player's processor.

## Open

| Open | Settled by |
|---|---|
| What to do where a network passes no multicast. There is no other way of finding a machine, and neither program takes an address typed by hand: one that did would need the machine's uid beside it | the owner |
| Whether all of it is wanted. Both programs send the four records together, so each finds the other without it | both programs' lines of work, with [discovery's checks](../plan.md#discovery) |
| IPv6, and networks with a router between | none asked for |
