# SQLite

The library's database engine ([docs/spec/schema.md](../../docs/spec/schema.md)), as its
authors distribute it for building into a program: one C source file and its header,
unchanged. Compiled into the `zlktr_library` module by `build.zig` with the options listed
there; nothing else in it is used.

| | |
|---|---|
| Version | 3.54.1 |
| From | `https://sqlite.org/2026/sqlite-amalgamation-3540100.zip` |
| The archive's SHA3-256, as sqlite.org publishes it | `92281c86e2957f9b9305890f9ac04204caa7b677cc868dc326d942689df28e30`; checked on 2026-11-29 against the archive downloaded then, whose two files are byte for byte these |
| Files kept | `sqlite3.c`, `sqlite3.h` (the archive's `shell.c` and `sqlite3ext.h` are not used) |
| Licence | public domain, by its authors' dedication |
| Came here from | the deck project's `third_party/sqlite` (its final commit before it became `zlktr-xz`), the same two files |

To take a later release: replace the two files from that release's amalgamation archive,
checked against the hash on sqlite.org's download page, and change this table and
`version` in `src/library/sqlite.zig`, whose test compares the two.
