# minimp3

The MP3 frame decoder ([docs/spec/decoders.md](../../docs/spec/decoders.md)), a small C
decoder its author dedicates to the public domain. Compiled into the `zlktr_mp3` module by
`build.zig`, freestanding, MPEG Layer III alone with float samples (`minimp3.c`); called
from `src/mp3.zig` alone.

| | |
|---|---|
| From | `https://github.com/lieff/minimp3`, commit `48e3a085f0e1a99446b34614e1e7f17f09dc2e82` |
| `minimp3.h` | that commit's file as it is, SHA-256 `eb4b44812cfe77a358aa1820462cc877473a8d97206009ebecd18b60a123875a` |
| `LICENSE` | that commit's, CC0 1.0 Universal, SHA-256 `6a1ee543e5282cd9061881edf462e6fdab181f328da71fc2c9a6950a80e94d01` |
| Ours | `minimp3.c`, the unit that compiles it; `include/string.h` and `include/stdlib.h`, which stand in for the C library's: it is compiled freestanding, and what it takes of one (`memcpy`, `memmove`, `memset`, `memcmp`) is the Zig compiler's runtime's |
| Came here from | `zlktr-xz`'s `vendor/minimp3/`, the same files |

To take a later commit: replace `minimp3.h` and `LICENSE` with that commit's, and write its
hash and theirs here.
