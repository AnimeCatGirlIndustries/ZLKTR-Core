# A library made on a drive

Status: Proposed.
Source: none yet.

A drive whose files have no library is given one. On the player recovery does it: it is a row of the maintenance program's menu, and follows a format by itself. In the
desktop it is done with the drive in the Mac. That much is decided. The drive's files are kept. The menu, its question and the format are
`zlktr-xz`'s and `zlktr-tools`'.

## Implements

None.

## Interfaces

What recovery holds the program that does it to:

| | |
|---|---|
| Given | the socket, and `--expect` with the identity of the drive that the person said yes to, as `zlktr-xz`'s maintenance spec has it. Another drive, or the same one put in again since, is refused. Mark and fill are given one identity, and after a format the one that its last line names, so mark changes nothing that the identity is made of |
| A full check | is asked for by `--full` |
| For | a drive that is exFAT. Any other is offered a format instead |
| Refuses, with nothing changed | a system that is not recovery, by `recovery` on the kernel's command line; the player's lock held by another; a drive that is mounted already; one that takes no writes |
| Holds | the player's lock while it runs |
| Mounts | the drive itself, from the socket, under `/run/stick/`, after it has worked out the identity. It lets go at its end and when it is stopped, and the supervisor of what is left |
| Says | the files found, with no total, while it walks; then files done of files, and how many could not be read. In a file that takes long, how much of it is read. A line at most four times a second and at least every 5 s, made by the work and not by a timer, and the same to `/run/zlktr-tools.progress`. A single read that hangs says nothing, and the menu stops a program whose line has not changed for 5 minutes |
| A read that fails | ends that file: none is asked for twice in a row, as one on a failing drive can take about 3 minutes (worked out) |
| Told to stop | ends after the read it is at, with what is committed whole |
| Ends with | 0 done, 1 refused with nothing changed, 2 stopped or failed on the way. A reason has at most 56 characters |

## Behaviour

| | |
|---|---|
| **Mark**, seconds | `.zlktr/` is made, and [`drive.conf`](drive.md#what-a-drive-holds) written whole: the drive's uid, the layout's version and what made it. One that is there and can be read stays as it is. One of a newer layout is refused |
| **Fill** | [the scan](scan.md#the-scan-in-order), into an empty library. At its end the [track store](store.md) is written and named and the drive's [log](drive.md#the-drives-log-proposed) made, and only then does the drive have a library to show. So plays are kept on a drive that no computer has seen |
| Stopped, pulled, or the power lost | the rows that were committed stand. The player browses the drive by folder, and says that its library is not finished. The same row, or the desktop, goes on from there |
| On a drive whose library is whole | brings it up to date: the log folded in, the scan, as ever, and a new store |
| On an empty drive | takes seconds |

## Limits and budgets

The time is [the scan's](scan.md#limits-and-budgets). What SQLite and the store's writer add to recovery's image is not measured. The images are 3.9 MB (`xz-uboot`, `docs/architecture.md`) in slots of 10 MiB.

## How it is checked

By tests, written first: "stopped after any write and begun again, the library is the same"; "a whole library is only brought up to date"; "a second drive in the socket is refused".

## Open

| Open | Decides it |
|---|---|
| What SQLite and the store's writer add to recovery's image | a build of it |
