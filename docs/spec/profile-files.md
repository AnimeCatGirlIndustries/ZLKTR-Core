# What a profile keeps on its drive

Status: Proposed.
Source: none yet.

The files of `.zlktr/` that are a profile's, and when they are written. A drive's layout as a whole is [drive.md](drive.md#what-a-drive-holds).

## Implements

None: profiles have no definition yet.

## Interfaces

| File | Is | Written |
|---|---|---|
| `.zlktr/access.key` | the key and the tie ([access-key-file.md](access-key-file.md)) | by the player, when a person ties or unties the drive |
| `.zlktr/prepare.list` | the prepare playlist as it is now, and what ties it to its desktop ([list-file.md](list-file.md), which is built) | soon after each change |
| `.zlktr/place.conf` | the selected playlist, by its uid; the folder, by its drive or library and its path; the chosen row of each, by uid or name; the browser's section; the songs [opened or closed](track-list.md#what-is-kept), 32 at most; [the sampler](samplers.md#what-names-one) each deck had | when the profile is left: another chosen, an eject, a standby, a stop. And after 60 s with no further move, a first value |
| `.zlktr/samplers.list` | the profile's [samplers](samplers.md#where-it-is-kept), all of them | soon after each change |

## Behaviour

Each is written whole ([drive.md](drive.md#what-a-drive-holds)), so a pull leaves an older state and never a
mix, and an older state is safe: what the desktop has taken is taken once. A desktop has taken an edit when it
has saved it. It saves first, and then the drive gets its new copy.

| | |
|---|---|
| Who writes | the drive's holder alone: in a player, the player |
| When the drive can take it | every playing track is whole in memory, or on another drive; one too long to be whole has at least N seconds in memory the way it plays; and no load or refill reads the drive. N waits for a measurement on the player |
| In parts | no longer than a track's read |
| Until then | which may be minutes, the screen says that the change is not on the drive yet. An eject waits for it, or asks. With no answer nothing changes |
| Browsing alone | never makes `.zlktr/`. An addition to the prepare playlist does |
| What was kept is gone, or on a device that is not there | the nearest folder above that is there; no playlist selected; the first row |
| The browser's view and layout | each choice is a [setting](settings.md) when it is built. The songs a person [opened or closed](track-list.md#what-is-kept) are in `place.conf` |
| A search | is not kept |
| A browser that is closed | stays closed when a profile is chosen |

A drive seen for the first time has the default settings, an empty prepare playlist, and shows its playlists if
it has a library, else its top folder. Nothing is written to it.

## Limits and budgets

None beside [the file's](list-file.md#limits-and-budgets).

## How it is checked

None yet.

## Open

| Open | Decides it |
|---|---|
| How many seconds of a long track must be in memory before its drive is written | a measurement on the player |
