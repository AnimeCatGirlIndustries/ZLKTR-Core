# A browser's page

Status: Built.
Source: `src/browser.zig`.

What a browser shows: a page of rows, what each row is, and how the drive in a socket stands. What goes
through the folders makes a page, and the [scene](scene.md) draws it. The names and their order are
[listing.md](listing.md)'s.

## Implements

| Definition | Here |
|---|---|
| spec:library/finding-a-track#a-page "A page is 32 names" | `constants.browser.rows_most`. Going from one page to the next is the maker's |
| spec:library/finding-a-track#devices-first "One that is not there is shown, and cannot be entered" | `What.drive` and `What.desktop` are rows whatever they say, and `Row.opens` says which are entered |
| spec:library/finding-a-track#press-on-what-is-seen "A press counts for the page it was made on" | `Page.generation`. Comparing it is the maker's |
| spec:library/finding-a-track#not-a-name "passed over and counted" | `Page.passed_over` |
| spec:library/finding-a-track#whole-first "Nothing of a folder is shown until all of it has been read" | `State.reading` |

## Interfaces

| Type | Is |
|---|---|
| `Row` | a `name`, 64 bytes of it as a [`Text`](text.md), for the screen and never to open a file by; and `what` it is |
| `What` | `folder`, `file`, `drive` with its `Standing`, `desktop` with whether it is reached |
| `Row.opens()` | whether it is entered: a folder, a drive that is present, a desktop that is reached |
| `State` | `reading`, `ready`, or `failed` with the [fault](files.md) |
| `Page` | the `generation`, the `state`, the `path` (null on the page of the devices), whether there is somewhere `up`, `before` and `after`, the `rows`, where the page `stands` (its first row's index and how many names the folder has, where that is known), and how many names were `passed_over` |
| `Standing` | how a socket's drive stands. `word()` is the one word for each |
| `Standing.use()` | whether the drive may be pulled, which the light beside its socket shows ([the unit's map](../../../zlktr-xz/docs/mapping/drive.md)) |

The path and the rows are the maker's memory, and the page only points to them.

## Behaviour

| A drive is | Word | May be entered | `use` |
|---|---|---|---|
| `absent`: none is in | `EMPTY` | no | `free` |
| `checking`: it is being looked at | `CHECKING` | no | `in_use` |
| `refused`: it is none that is taken, or could not be had | `REFUSED` | no | `free` |
| `mounting` | `MOUNTING` | no | `in_use` |
| `present` | `PRESENT` | yes | `in_use` |
| `leaving`: it is being let go | `LEAVING` | no | `letting_go` |
| `ejected`: let go and still in | `EJECTED` | no | `free` |
| `stuck`: it could not be let go | `STUCK` | no | `in_use`, and still when it has been pulled |

`free` is that it may be pulled, or that there is none. Why a drive was refused is
[the model's](refusal.md#interfaces).

The player's page of details writes the word as it is. A row of the browser says `EMPTY` for `checking`,
`refused`, `mounting`, `leaving` and `stuck` too. That is at one place, `said` in `src/scene/browser.zig`,
and changes there alone.

## Limits and budgets

A page has at most 32 rows, and a player's controls count on it. Nothing allocates.

## How it is checked

The tests beside the code: what each row opens; which standing may be pulled; a word for each standing, no
two the same. The scene's tests have the pages as they are drawn.

## Open

| Open | Settled by |
|---|---|
| The browser's words for the five standings that it shows as `EMPTY`, and signs for a drive that takes no settings | [the definition's open point](../../../docs/specs/library/finding-a-track.md#open), then the design |
| A page of a library: the same `Page`, a row's name a track's title. Its other columns come with the first page that shows them | the library |
| What goes through the folders is the player's own. It comes here when a second program is to do it | such a program |
