# What a connection costs

Readings that a limit of the [link](../spec/link.md), the [proof](../spec/pairing.md) or a program's
deadlines rests on. None was taken over a wire.

## What is needed

Two lanes of 24-bit stereo at 44,100 Hz are 0.53 MB a second, and sixteen 4.2 MB. A page is 24,576 bytes
and one read. With one read at a time two lanes need a round trip under 49 ms, and sixteen under 5.8 ms.
The unit's port carries about 11.9 MiB a second.

## The seal and the proof

On the unit, one thread at the default priority beside the running deck program, two runs that agree
within 3 % (2026-11-29, Core 689cb47, `ReleaseSafe`).

| | Took |
|---|---|
| A page sealed or opened | 1.07 to 1.10 ms at the median, 1.66 ms at most |
| A message of 64 KiB | 2.95 ms |
| A message of 11 bytes | 4.7 µs |
| A server's offer, with no code shown and with one | 3.1 ms, 7.0 ms |
| A server's judging of a code, and of a resume | 3.9 ms, 3.8 ms |
| A client's answer by a code, and by a kept key | 7.7 ms, 6.9 ms |

So two lanes cost 2.4 % of a core, sixteen 19 %, and the port's ceiling 55 %.

## A file read over Wi-Fi

On the unit, from a desktop, before the connection was sealed (2026-11-24, XZ f9debaf and Desktop 9cd5ba2). No read failed in 90 s.

| | A message of 64 KiB, 60 s | 128 KiB, 30 s |
|---|---|---|
| To connect | 13.8 ms | 6.9 ms |
| The opening | 54.5 ms | 64.9 ms |
| Its longest call | 9.4 ms | 10.7 ms |
| A file opened | 35.7 ms | 36.8 ms |
| A page's round trip: least, mean, 99 in 100, most | 8.7, 19.4, 44.2, 394 ms | 9.0, 20.9, 55.6, 907 ms |
| kB a second with 1, 2 and 4 pages asked at once | 1,209, 2,073, 2,514 | 1,329, 1,940, 2,111 |

- Two lanes stream over Wi-Fi with one page asked at a time, and sixteen do not with four.
- A longer message gains nothing, so both programs ask for 64 KiB.
- A read may stall for the better part of a second with nothing wrong.

## Between two programs on one computer

Through a container's network on the Mac, before the seal (2026-11-24, XZ 215b5dc over Core 0848cc0, Desktop 9cd5ba2; how they were built was not recorded): connected
in 1.6 ms, opened in 9.7 ms, and 291 MB a second with one 64 KiB read at a time. So the client's own work is
small. On the unit's processor it was not read apart.

## Open

| Open | Settled by |
|---|---|
| A page's round trip and the rate over a wire, quiet and with both decks playing | a run on the unit |
| How long until every lane is told when a cable is pulled, and how long a new session takes | the same |
| The seal's cost beside a whole deck that plays from a desktop | the same |
