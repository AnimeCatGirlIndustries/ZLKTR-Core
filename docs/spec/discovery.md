# Discovery and multicast announcements

Draft 1, 2026-11-25, for [O35](../open.md). This is the shared profile for a
deck finding a desktop and a desktop finding a deck. The existing record names
and pairing roles are preserved; the completion requirements below are the
target contract, not a claim of current support. Implementation state, evidence
and owners are in [the work plan](../plan.md#discovery-and-multicast).

## Scope

| Topic | Contract |
|---|---|
| Discovery | A device browses and advertises `constants.ninep.service`, `_zlktr._tcp`, in `local.` using mDNS and DNS-SD. Automatic discovery is the normal deck flow |
| Supported network | IPv4 and IPv6 on an explicitly selected local interface. DHCP and IPv4 link-local addresses are usable, and IPv6 link-local and routable ones. Multiple interfaces are separate discovery scopes |
| Network path | Direct LAN communication between devices. No tunnels, VPN routing, SSH port forwarding or tunnel-based diagnostic workarounds; this also applies to tests and troubleshooting |
| Multicast | UDP group `224.0.0.251` for IPv4 and `ff02::fb` for IPv6 (`constants.mdns.group` and `group6`), port `5353` for both; outgoing IPv4 TTL and IPv6 hop limit 255. A querier may use either family's group. The platform owns joining, leaving and selecting the sending interface |
| Broadcast | In this profile, announcements of a service to the multicast group. There is no additional subnet-broadcast packet or private UDP discovery protocol |
| Application traffic | Files, commands, state and `events` use the device's TCP/9P connection. Multicast carries no audio, library contents, commands, pairing code or session key |
| Endpoint | Resolve the SRV target to a usable unicast address on the discovery interface, IPv4 from its A records or IPv6 from its AAAA records; use its nonzero SRV port. A consumer connects over whichever address family it got. Never derive the TCP port from UDP 5353 or the sender's source port |
| IPv6 link-local scope | An IPv6 link-local address (`fe80::/10`) is reachable only with its interface's scope. The record carries no scope: the consumer's socket carries it, the interface the record was received on. A link-local address is never used on another interface |
| Listener | Advertise an address only after the TCP listener is ready and reachable at it on the advertised interface. A loopback-only listener is not advertised on a physical interface |
| Port defaults | A deck defaults to 564; a desktop uses a configured unprivileged port. The advertised value is authoritative; neither default is a client-side assumption |
| Manual address | A diagnostic or explicit fallback, subject to the same pairing and identity checks. It is not a prerequisite for the normal deck flow |
| Outside this revision | Routed or wide-area discovery, relaying multicast, and application-data multicast. These need their own scope and tests before being added |

The mDNS mechanisms are defined by
[RFC 6762](https://www.rfc-editor.org/rfc/rfc6762.html); the service-record structure
and TXT conventions by [RFC 6763](https://www.rfc-editor.org/rfc/rfc6763.html).
The project-specific profile below supplements those documents.

## The service records

| Record | Owner | Data | Advertised TTL, seconds | Cache flush |
|---|---|---|---|---|
| PTR | `_zlktr._tcp.local.` | Service instance name | 4500 | No |
| SRV | Instance | Priority 0, weight 0, actual TCP port, host target | 120 | Yes |
| TXT | Instance | The fields below | 4500 | Yes |
| A | Host target | An IPv4 address reachable on this interface | 120 | Yes |
| AAAA | Host target | An IPv6 address reachable on this interface | 120 | Yes |

A host announces an A record for each IPv4 address and an AAAA record for each
IPv6 address it is reachable at on that interface, all under its host target, and
none for an address it has only on another interface. Its address records of both
types go in one response, since a cache-flush record replaces those of its name and
type received more than a second earlier
([RFC 6762 section 10.2](https://www.rfc-editor.org/rfc/rfc6762.html#section-10.2));
a response with records of one type carries the other type's in its additional
section ([section 6.2](https://www.rfc-editor.org/rfc/rfc6762.html#section-6.2)).

The initial instance label is `<name>-<uid>`; host labels are `deck-<uid>` and
`desktop-<uid>`. Names may change to resolve a DNS conflict without changing the
device UID. A browser follows the record references and never extracts identity
from a label or assumes that the SRV target uses either prefix.

| TXT key | Value |
|---|---|
| `uid` | Exactly 16 hexadecimal digits for `ids.Uid`; writers use lowercase, readers accept either case. The same UID is used for discovery, serving and outgoing pairing during that device identity's lifetime |
| `kind` | `deck` or `desktop`. These are discovery strings, not the numeric stored `DeviceKind`. An unknown kind may be shown, but is not automatically selected as a desktop |
| `name` | 1 to 32 bytes of valid UTF-8, without ASCII control characters or DEL. Display text only; never an identity, path or command |

Writers emit each required key once. Readers compare keys without ASCII case,
take the first occurrence of a duplicate, ignore unknown keys and validate each
required value. A missing or malformed required field leaves the instance
unusable. Oversized text is rejected, not truncated into a different identity or
broken UTF-8. Our TXT record is at most 255 bytes in total.

The advertised UID is public. The device's raw hardware identity, code and key
are never TXT fields. Changing a human-readable name does not change which key
belongs to a peer. A desktop process restart may create a new UID and loses its
memory-only pairing keys; no persistence is introduced by discovery.

Versioning proposal for review: emit `txtvers=1` first, and interpret its absence
as this same three-field profile for existing peers. Unknown explicit versions
would be unusable. This proposal does not add a field to either implementation
yet. The 9P dialect, tree version and schema version continue to be negotiated
or read through 9P; a TXT hint must not override them.

## Sending and receiving

Our small startup announcement includes the PTR, SRV, TXT and the host's address
records together. During the transition, the XZ browser depends on this bundle;
keep the independent desktop packet/XZ decoder compatibility test. This is a sender compatibility rule,
not a restriction on valid DNS-SD responses. A completed browser must assemble
records received separately, in any order and in the appropriate DNS sections.
It must resolve missing records rather than wait indefinitely for a complete
bundle. Standards-compliant suppression can also produce a partial answer.

The platform supplies the source and destination endpoint, receiving interface
and available IP metadata with each datagram. Preserve DNS section, class and
question flags through decoding so the discovery machine can distinguish a
query's known answers, probe authority records and an authoritative response.
Unsupported classes or message forms must not become peer records.

Required mDNS mechanisms, by reference:

| Mechanism | Reference and required result |
|---|---|
| Startup and conflict handling | [Sections 8–9](https://www.rfc-editor.org/rfc/rfc6762.html#section-8): probe unless uniqueness is otherwise established; resolve conflicts; announce at least twice, a second apart. This profile proposes probing rather than relying on the UID suffix alone |
| Queries and responses | [Sections 5–7](https://www.rfc-editor.org/rfc/rfc6762.html#section-5): browse backoff, refresh, randomized responses, known-answer and duplicate suppression, and the multicast rate limits, including their exceptions |
| Unicast | [Sections 5.4 and 6](https://www.rfc-editor.org/rfc/rfc6762.html#section-5.4): distinguish QU requests and legacy queries; preserve their destination, transaction and reply rules |
| Withdrawal and replacement | [Section 10](https://www.rfc-editor.org/rfc/rfc6762.html#section-10): goodbye and cache-flush grace periods, including the one-second rescue window |
| Platform coexistence | [Sections 11, 14–15](https://www.rfc-editor.org/rfc/rfc6762.html#section-11): source checks, interface scopes and coexistence with the system responder |

There is no periodic unsolicited presence broadcast. Browsing and refreshing
records discover missed announcements. A platform may use its system mDNS
service instead of raw sockets if it meets this same profile and the peer tests.

## Cache, interfaces and connection lifetime

A cache entry is a record on an interface: owner, type, class, data and its
own expiration. A resolved endpoint depends on a live matching PTR, SRV and TXT
chain and a live A or AAAA record for the address used. Expiry or withdrawal of
any dependency makes that candidate unavailable. A PTR-only goodbye can withdraw
a known instance without repeating its SRV, TXT and address records. Refreshing
one record does not extend the other records.

Keep candidates from different interfaces separate even when they claim the
same UID. Discovery alone cannot decide that two claims are the same trusted
peer. A selected candidate includes its UID, address, port, interface and a
generation; a change invalidates a pending selection before connection. A
conflicting claim must not replace a verified connection or overwrite its key.

On loss of an interface, stop advertising there, invalidate its discovery
candidates and leave the group. On address change or rejoin, rebuild the
interface's registration and browse state. Announce only the new reachable
endpoint, with the standards' conflict and cache-replacement rules. On orderly
stop, send a best-effort goodbye while the interface and socket still exist.
An abrupt loss relies on expiry and connection failure instead.

Discovery expiration is not key revocation and is not, by itself, a reason to
close an authenticated TCP connection. Connection failure and deadlines drive
the existing peer-volume removal behavior. Reconnection selects a current
candidate and proves the retained key again. A refresh, goodbye or spoofed TXT
record cannot grant access or initiate code pairing without the person's action.

Expose discovery failure separately from an empty peer list: no interface,
join or send failure, permission denial, name conflict and capacity exhaustion
must remain distinguishable in diagnostics. Do not silently fall back to IP
broadcast when multicast fails. Retry scheduling is bounded and owned by the
program; failure must not spin the network thread or interfere with audio.

## Pairing and trust

The deck shows the code; the desktop connects to the deck and completes CPace.
The deck then connects to the desktop and resumes with the key both retained in
memory. The full role contract is
[How a deck meets a desktop](../ninep-plan.md#how-a-deck-meets-a-desktop).

A discovery record supplies a candidate, not proof. Before making a connection
available to the application, compare the confirmed opening's server UID with
the selected candidate's UID. For resume, use only the retained key indexed by
that expected peer. A mismatch ends the attempt; it must not relabel the peer or
re-key it. A manual endpoint without a prior UID gets its peer identity from the
confirmed code pairing, not from DNS.

This check complements pairing; it does not repair the resume-binding gap or
provide the message seal. Those remain [ninep-plan.md's gaps](../ninep-plan.md#gaps-and-risks)
and O30/O42. Discovery cannot make an unsealed 9P session safe.

## Ownership and bounds

| Owner | Responsibility |
|---|---|
| Core | This profile, protocol constants, pure DNS codec, shared synthetic vectors; a cache/responder interface only after both consumers review it |
| XZ | Network-thread integration, bounded scheduling and publication, interface changes, pairing/UI and peer selection; switch and 32-bit measurements |
| Desktop | Listener/advertisement identity, native multicast or system-service integration, permissions, address changes, reciprocal pairing and independent interoperability checks |
| Platform adapters | Sockets, memberships, receive metadata, interface events, clocks, randomness and sending; none of these enter core |

The shared extraction must keep buffers and capacities caller-owned, expose
overflow or rejection, and bound decoding, compression traversal and work per
turn. An overfull table must not evict a live connection or its pairing key.
Cache capacity is a machine choice, not a new wire limit. The codec API is
[mdns.md](mdns.md)'s, with format and representation constants in
`src/constants.zig`. Cache and responder interfaces still need joint review.

Publishing candidates or changed pairing eligibility must schedule the
consumer's connection work even when that consumer is otherwise idle.
Publication alone is not notification: core's
[published values](realtime.md#the-published-value) make no system calls.
The consumer also schedules its reconnect deadlines without relying on a
user action or unrelated disk work to wake it.

Receive datagram, question, record and TXT limits need explicit tests and
diagnostics. An unrelated large TXT record must not discard a small usable
service in the same response. A truncated UDP datagram or structurally malformed
DNS message must not partially update the peer cache. Count the codec's stack
copies as well as its placed buffers before accepting it on the deck.

## Acceptance

| Check | Evidence required |
|---|---|
| Pure interoperability | Existing synthetic vectors preserved; independently produced split and reordered records; record-by-record TTLs, PTR-only goodbye, rescue, cache flush, missing records, duplicate keys, malformed compression/classes/flags and capacity limits |
| Scheduling | Caller-supplied time/randomness tests for probing/conflicts, simultaneous startup, browse backoff, suppression, QU/legacy replies, failed sends and bounded retry; no packet storm after loss or rejoin |
| Desktop socket path | Native announcement, query/reply and withdrawal observed by an independent mDNS implementation; coexistence with Bonjour, clean stop with an idle TCP connection, interface loss/rejoin and permission failure |
| XZ network path | Loopback and two-machine emulator-wire checks distinguished from host discovery; physical multicast through the unit's switch measured separately on wired and Wi-Fi paths |
| User flow | Automatic discovery, deck code entered on desktop, reverse resume, browse, selected-file LOAD, disconnect and reconnect; reject wrong UID/key and preserve a live session when only discovery expires |
| Resource cost | Full cache, unrelated multicast traffic and repeated queries cannot overrun the deck's stack or turn budget; measured bounds recorded by the owner |

Use synthetic identities in committed vectors and messages. Physical captures,
addresses and timing logs go in `xz-vault`; the work plan links evidence without
copying unit identities. Loopback success does not establish the physical path.

## Gaps

| Gap | Owner / next decision |
|---|---|
| O35 still needs the shared profile reviewed against both consumers | Core with XZ and desktop; the three existing TXT fields remain compatible |
| TXT versioning and the interface scope need explicit agreement | Core with both consumers; `txtvers` remains a proposal |
| Whether a deck listens on both families: joins `ff02::fb` and accepts TCP on IPv6 as well as on IPv4 | The consumers' to agree (O14) |
| The `IPV6_V6ONLY` behaviour: whether a consumer's IPv6 sockets, for mDNS on 5353 and for the TCP listener, also take IPv4 as mapped addresses or each family has its own socket | The consumers' to agree (O14); a platform's default is not relied on |
| Which family a consumer tries first when a host target has both, and when it falls back to the other | The consumers' to agree (O14) |
| Full cache and network-turn resource costs remain unmeasured | XZ with desktop; codec layout and adoption checks are recorded in [the work plan](../plan.md#discovery-and-multicast), not a complete stack or timing bound |
| Cache, responder and platform completion work remains | The owned work list and current source findings are in [the work plan](../plan.md#discovery-and-multicast) |
| Physical recovery and edge-case coverage beyond the main discovery-to-LOAD/audio path remains | XZ with desktop; in-flight selection/replacement, pagination boundaries, offline cached playback, link/address changes, withdrawal/reconnect and wired/Wi-Fi coverage; evidence is in [the work plan](../plan.md#discovery-and-multicast) |
| A future application broadcast has no protocol here | If required, specify payloads, ordering/loss, rate, authorization and group keying separately; do not reuse discovery packets |
