# browser: a page's rows, a source's state, and text held in a value

**Built.** One type each for text held in a value, a browser's row and page, and the state of
a socket's drive. The deck uses all of them. Desktop holds its text by `Text`; its window, a
sorted table, has no use for a row, a page or a drive's states.

## Text held in a value

`text.Text(most)`, in `src/text.zig`:

| | |
|---|---|
| `bytes`, `len`, `max` | `most` bytes, those past `len` zero, so two of the same text are equal field by field; `len` a `u16`, so `most` is at most 65,535, held at compile time; `max` is `most`. Not equal as raw memory: for an odd `most` the last byte of the value is padding, which nothing sets |
| `of(text)` | null when it is longer than `most`: for a name that is used as a name |
| `cut(text)` | as much as fits, cut at a character's end: for text that is only shown |
| `slice()` | the text |

A device's name is `discovery.Name`, a `Text(32)`, wherever a value holds one: this device's own
in `Discovery`, a peer's, the last one's in the pairing a screen shows, the deck's `Outgoing`, and
Desktop's state and `Serve`.

The deck's `info.Text` and `lane.Name` are `Text(64)`, made by `cut`. Its `volume.Name` is a type
of its own for the plug and its two comparisons: it refuses an empty text and holds a `Text(31)`.

Not a `Text`: Desktop's `State.words`, which ends what it cuts in a mark; the navigator's
`Path`, which ends in a zero for the kernel and is made only well formed; `mdns.Name` and
`mdns.Txt`, which are in their wire form. Nor are the name held by the deck's `os.net.Interface`
and the text held by Desktop's `State.Event`, each a buffer and a length in a larger value.

## A source's state

`browser.Standing`, in `src/browser.zig`: `absent`, `checking`, `refused`, `mounting`,
`present`, `leaving`, `ejected`, `stuck`. The deck's `volume.State` is a union tagged by it,
so a state added to one is added to the other or does not compile. `Standing.word()` is the
one word for each. INFO writes that word, then the device's name, and for `refused` the
[refusal](model.md#a-sockets-drive-and-the-mappings) after it.

`Standing.use()` is whether the drive may be pulled, which a light beside its socket says:

| `Use` | A drive that is | The light |
|---|---|---|
| `in_use` | `checking`, `mounting`, `present`, `stuck`. A stuck one stays so when it has been pulled | lit |
| `letting_go` | `leaving` | blinks |
| `free` | `absent`, `refused`, `ejected` | dark |

## A row and a page

| Type | Fields |
|---|---|
| `browser.Row` | `name: Text(64)`, for the screen, never used to open a file; `what` |
| `browser.What` | `folder`, `file`, `drive: Standing`, `desktop: bool` (reached or not) |
| `Row.opens()` | a folder, a present drive, a reached desktop |
| `browser.State` | `reading`, `ready`, `failed: files.Fault` |
| `browser.Stands` | `first`, `total` |
| `browser.Page` | its generation, state, path, `up`, `before`, `after`, `stands` and `passed_over`, and its rows a slice of `Row`: at most 32, which the controls' model counts on |

The 64 bytes kept of a name and the 32 rows are `constants.browser`'s.

The scene draws a `Page` and keeps the words and marks. The deck's view holds its rows as an
array of `Row` and hands out a `Page` over itself. `listing.Window.Row` is the view the window
is read by, and the one place a `Row` is made of it is where the page is filled.

A library's page fills the same `Row` with a track's title. Its other columns are added with
the first page that shows them, not before.

Rules:

- The deck's navigator is told each socket's `Standing` and whether the desktop is reached. A
  source may be entered when it is `present` or reached. While the disk thread is stopping, a
  present drive is given as `leaving`, so that it cannot be entered.
- The deck's view keeps `place`, the source its folder is of, which LOAD and REFRESH read.
  LOAD and OPEN are by the row and the generation, as now. A touch on a present drive's sign
  to eject it reads that row's `Standing`.
- On the first page, the generation moves when a source comes to be entered or ejected, or
  stops being either. Any other change of standing changes its row under the same
  generation and is published. Otherwise a drive being checked in one socket would void a
  press on the other's row.
- In a folder, no source's standing moves the generation or is published but the entered
  source's own leaving, which shows the first page. A stick plugged into the other
  socket never voids a LOAD or moves the row chosen.
- What is drawn for `checking`, `refused`, `mounting`, `leaving` and `stuck` stays `EMPTY`, at
  one place in the scene (`scene/browser.zig`, `said`), until the owner has chosen the
  browser's words and signs. Words for those five then change the scene alone. Signs for how a
  present drive takes its settings (write-protected, full, failed) need the deck's `saving` on
  a present drive's row, published by the rule above; it is added with the code that draws
  them.

## The navigator

The deck's navigator (`xz:src/deck/disk/browser.zig`) stays in the deck until a second program
calls it: Core takes [only what a second program
needs](files.md#what-the-rules-ask-and-how-it-meets-them), and Desktop has no use planned for
it: its window scrolls a sorted table, and it looks at a paired deck by `list` and `fetch`. Of
what it uses, the deck's own are its sockets, its sources' names and volumes, and its sizes,
so nothing here makes a later move harder. A page of the library is another maker of the same
`Page`, not a user of the navigator.

It moves when a second program is to walk folders by it. The candidates are the deck's screen
drawn on the Mac and Desktop showing a drive's folders. Neither is designed. That program's
change then moves it, with its tests, and gives it its sources and sizes at compile time.

## Left to others

The order of a folder's rows is the owner's to choose. This changes no order: rows
stand as `listing.Window` gives them, by their bytes. What is proposed is in
[files.md](files.md#the-order-of-a-folders-rows-proposed).

## Tests

| Where | What |
|---|---|
| `src/text.zig` | at the limit and one past it, `of` and `cut`; a cut within a character of two, three and four bytes; two of one text equal by `std.meta.eql`, one of them made over a longer one |
| `src/browser.zig`, the scene's | every `Standing` has a word, and so has each thing a row can be; `opens` for each `What`; the draw lists of the browser's pages |
| the deck's | a version longer than is kept is cut at a character's end; an empty device name is refused; INFO's eight lines; each row's `Standing` on the first page; a drive going from checking to present leaves a press on another row good until it is present, and the row's standing is published; another drive checked, come or ejected while a folder is shown publishes nothing and leaves the generation as it was. All pure; the emulator areas `drive`, `files` and `display` run it whole |

That the disk thread gives its drives as stopping when it is asked to stop is held by a case of
the deck's `drive` area, whose settings write is slow: a drive stays `present` until that write
ends. Not measured: what publishing the view costs a turn on the unit.
