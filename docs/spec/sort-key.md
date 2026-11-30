# The sort key: text folded so that bytes order it

**Built: version 1**, in `src/sortkey.zig` and `src/sortkey/`; step 13 of
[plan.md](../plan.md). Why a key and not a collation is in
[schema.md](schema.md#sorting-text-a-sort-key). The cases are the desktop's, from the DJ's
side; the limits are the deck's, from xzii's database position. Both reviewed the draft
this was built from: the desktop accepted it for its order, xzii's database position for
the deck's cost.

The key is for finding by eye and by typing, so it errs toward folding together what a DJ
would type the same.

| File | Holds |
|---|---|
| `sortkey.zig` | the map; `version` (`constants.sort_key.version`) |
| `sortkey/table.zig` | step 2: one code point folded, from tables built at compile time; their size, asserted |
| `sortkey/unicode.txt` | the Unicode properties the tables are built from, made by `tools/sortkey_unicode.py` |
| `sortkey/fold.zig` | every step in order: `key`, `prefix` and its `Ranges`, `Articles` |
| `testdata/sortkey.txt` | the vectors, made by `tools/sortkey_vectors.py`, a second fold written apart from the Zig code |

## The call

| Topic | |
|---|---|
| In | text, any valid UTF-8; the articles to drop, as data; the caller's buffer |
| Out | a key of at most 64 bytes in that buffer, cut at a code point's boundary |
| Refused | invalid UTF-8, by name (`error.InvalidUtf8`), wherever in the text it lies, before anything is folded. Nothing is guessed at. This guards text typed or handed in raw: a stored text is always valid (below) |
| Work | a constant amount a code point: a table lookup, never a search. A code point is read at most a few times: once to judge a leading article, once ahead of a run of digits, once to write it |
| Memory | none taken. The tables are constants built at compile time: 9,852 bytes in all, asserted at compile time to be within 32 KiB |
| Version | one number, in the file's `meta`: `constants.sort_key.version`, 1. A device whose number differs sorts by the keys it finds and refuses to fold new text (`unknown_fold`) |
| A key in a database | a BLOB, compared as bytes and never decoded: the empty text's key is not UTF-8. A typed prefix is bound as a BLOB |

Two texts whose keys are equal, or alike in their first 64 bytes, are ordered by `id`.

| Function | Lifetimes |
|---|---|
| `key(text, articles, out: *[64]u8) error{InvalidUtf8}![]u8` | the key is a slice of `out`, valid while `out` is |
| `prefix(typed, articles, out: *[64]u8) error{InvalidUtf8}!Ranges` | `Ranges` is a view of the typed key in `out`; `Ranges.get(i, first, past)` writes range `i`'s two keys into the caller's two 64-byte buffers and borrows them. `past` is null where no key is past the range |
| `Articles.parse(meta) error{InvalidUtf8, UnknownFold}!Articles` | a value of fixed size, about 290 bytes, holding its own bytes. `Articles.english` is "the"; `Articles.none` drops nothing |

## The articles travel with the keys

The list of articles is in the file's `meta`, beside the fold's version: it made the keys,
so it goes where they go, and a deck folds a typed prefix as the writer folded the text.
The list is one text, its articles separated by spaces ("the die der les"), and each is
folded as a text is (steps 2 to 4), so "The" and "the" are one article, and one with a
period or apostrophe loses it ("l'" is `l`, which "L'Amour", folded to `lamour`, never
matches). At most 16 articles and 256 bytes of text in all, so the list is read into a
fixed field at open; a file with more is refused by name (`UnknownFold`, the refusal
`unknown_fold`), as an unknown version is. Two drives made with different lists order
differently. When the DJ changes the list the desktop rewrites a drive's keys, as it does
for a new version of the fold; a deck never does.

## Stored text is always valid

Tags in the wild hold bytes that are not the UTF-8 they claim to be (Latin-1 or Shift-JIS
in an ID3 frame). A row with no key would fall out of every sorted view, so the writer
repairs text **before it stores it**: each invalid byte becomes U+FFFD. That is the
scanner's work, not the fold's. What is in a column is then always valid, and the fold
never refuses a stored text.

## What the key is made from

The writer chooses the text. Where a file carries a sort name (ID3 `TSOT`, `TSOP`, `TSOA`;
Vorbis `TITLESORT`, `ARTISTSORT`), the key is made from that and not from the text shown:
it is the only thing that orders kanji by reading, and it is how "Bowie, David" comes
under B. That choice is the scanner's, not the fold's.

## The fold, in order

| | Step | Rule | Example |
|---|---|---|---|
| 1 | Empty | an empty text is the one byte `FF` | sorts last: a screen of untitled tracks is not the first thing seen |
| 2 | Each code point | folded through the tables below; one outside them is itself | CJK needs no table |
| 3 | Leading punctuation and leading spaces | dropped | "(Don't Fear) The Reaper", "...And Justice for All", "¡Uno!", "#1" |
| 4 | Inside | an apostrophe of any shape and a period are dropped; a hyphen, a dash of any length and a slash are a space; a run of spaces is one; a trailing space is dropped | Don't = dont; N.W.A = nwa; Jay-Z = jay z; AC/DC = ac dc |
| 5 | A leading article | dropped, when a space and more text follow it, judged after step 4. The articles are data: English "the" unless the DJ's list says otherwise; never "a" or "an" | The Prodigy under P; The The under T; A-ha under A; The-Dream under D |
| 6 | A run of digits | written so that it compares as a number (below) | 2 Unlimited before 10cc |
| 7 | Nothing left | a text of nothing but spaces is the empty text: `FF`. Any other text that folds to nothing keeps its own bytes as its key | blanks sort last with the untitled; "!!!" is itself |
| 8 | Cut | at 64 bytes, at a code point's boundary | |

What each class of step 3 and 4 is, judged on a code point as step 2 leaves it:

| Class | Code points |
|---|---|
| A space | Unicode's categories Zs, Zl and Zp, and U+0009 to U+000D (tab, line feed and the rest), in the pages with a table: so U+00A0, U+2000 to U+200A, U+3000 |
| Punctuation | Unicode's P categories (Pc, Pd, Ps, Pe, Pi, Pf, Po), in the pages with a table. Symbols (S) are not punctuation: "$uicideboy$" keeps its first `$` |
| An apostrophe | U+0027 `'`, U+0060 `` ` ``, U+00B4 `´`, U+02BC, U+2018, U+2019, U+201B, U+2032, U+2035; and the full-width U+FF07 and U+FF40, by step 2 |
| A period | U+002E, U+2024, U+2026 `…`; and the full-width U+FF0E |
| A hyphen, dash or slash | U+002D, U+2010 to U+2015, U+002F, U+2044; and the full-width U+FF0D and U+FF0F |

Step 2 alone, with no other step, is also what tells two tag names apart: equal there,
they are one tag ([tables.md](tables.md#the-tables)). The rest of the fold is for ordering,
and would join labels a DJ keeps apart ("The Warmup" and "Warmup", "Set 01" and "Set 1").

Not the key's work, and not attempted: "DJ", "MC", "feat."; "&" against "and"; a symbol
standing for a letter (Ke$ha, P!nk, deadmau5).

## The tables

One table, built at compile time by `sortkey/table.zig` from `sortkey/unicode.txt`: each
code point's general category, its decomposition and its simple lower case, copied from
Unicode 15.1 by `tools/sortkey_unicode.py` for the nine pages (a code point's top byte) the
fold tabulates. The rules are code over that data, not a list of cases written by hand.

| Script | Folds | Pages |
|---|---|---|
| ASCII | upper to lower | U+00xx |
| Latin: A to Z, U+00C0 to U+024F (Latin-1's letters, Latin Extended-A and B), U+1E00 to U+1EFF (Latin Extended Additional) | its canonical decomposition, every part folded again, its combining marks dropped; a letter with no decomposition is its lower case. So é = e, ö = o, Ǿ = o, ǣ = ae, İ = i, Ḉ = c. Beyond decomposition, the named cases: ø = o, ł = l, đ = d; ß and ẞ = ss, æ = ae, œ = oe; without a locale, ı = i. A letter with neither a decomposition nor a named case is its lower case and keeps its shape: þ, ð, ħ, ŋ, ſ, ĳ | U+00xx, U+01xx, U+02xx, U+1Exx |
| Combining marks (U+0300 to U+036F) | dropped, so a letter with a combining accent is its precomposed form's key | U+03xx |
| Greek, U+0370 to U+03FF | as Latin: decomposed, lower case, accents dropped; final ς = σ. Greek Extended (U+1Fxx, the polytonic letters) is not tabulated | U+03xx |
| Cyrillic, U+0400 to U+04FF | lower case only, never decomposed, so й stays й; ё = е | U+04xx |
| Full-width Latin, digits and punctuation, U+FF01 to U+FF5E | to ASCII, then as ASCII | U+FFxx |
| Half-width katakana and CJK punctuation, U+FF61 to U+FF9F | to their full-width forms, then as those; the half-width voiced marks become U+3099 and U+309A, and join | U+FFxx |
| Katakana, U+30A1 to U+30F6, U+30FD, U+30FE | to hiragana (ア = あ), by an offset; voiced letters stay voiced (か before が); the long-vowel mark ー stays. ヷ, ヸ, ヹ and ヺ have no hiragana and stay | U+30xx |
| Kana with a combining voiced mark | a kana followed at once by U+3099 or U+309A becomes the letter whose canonical decomposition is that kana (in either script) and that mark, folded: か + ゛ = が, ワ + ゛ = ヷ. A small table of the kana from U+3041 to U+309F | |
| Hangul | conjoining jamo composed to a syllable, by Unicode's arithmetic: a leading consonant and a vowel, and that syllable with a final consonant; a syllable is itself | none |
| General punctuation, U+2000 to U+20FF | only what the classes above name: spaces, dashes, apostrophes, the leader dots, punctuation | U+20xx |
| Everything else | itself | none |

| What | Bytes |
|---|---|
| Which page a code point's top byte has, if any | 256 |
| Nine pages of 256 four-byte entries: what the code point becomes (a code point, or two ASCII letters) and its class | 9,216 |
| The voiced and semi-voiced kana | 380 |
| All | 9,852, asserted within 32 KiB |

## Order

A key is compared as bytes. Folded text is UTF-8, so the order is: a space, then digits,
then Latin, then every other script by code point (Greek, Cyrillic, kana, kanji, Hangul),
then the empty text.

## Numbers

A run of digits is written as one byte for its length and then its digits, leading zeros
dropped: the length byte is the digit `0` plus the count of digits, held at `9`. A digit is
ASCII's, or a full-width one by step 2; no other script's digits are a number.

| Text | Written | |
|---|---|---|
| `2` | `12` | |
| `10` | `210` | after `12`: 2 before 10 |
| `007` | `17` | the same as `7` |
| `0` | `10` | |

Digits stay before letters, since the length byte is itself a digit. A number of more than
nine digits is compared by its first digits, not its size: its length byte is `9` and every
digit follows, to the cut. A period between digits is dropped by step 4 first, so `1.5` is
one run, `215`.

### What it does to a typed prefix

A typed "80" must find "808 State", whose key begins `3808`, not `280`. So folding what
was **typed** is its own function, `prefix`: where the typed text ends in *d* digits
(leading zeros dropped, as in its key), it gives a range of keys for each length from *d*
to nine, at most nine ranges; typed text that does not end in a digit is one range.

| Rule | |
|---|---|
| A range is a first key and the first key past it, both bytes | the upper bound is the prefix's successor, worked out here, carrying past trailing `FF` bytes; a prefix of nothing but `FF` has none |
| The ranges are disjoint and in the order of their length byte | a screen is the ranges' rows one after another in that order |
| The caller reads each along the index, and may stop at a screenful | on a deck each range is its own bound-and-step; nine make a longer search, not a larger unit of work |
| Where a search continues from is the range, the key and the id | the statement's cursor |
| Typed text whose key reaches 64 bytes is cut as a title's is, and is one range of exactly those bytes, even where the cut falls inside a number | a key cut inside a run of digits has a length byte that claims more digits than follow; bytes are still bytes, and the typed text must give the same ones |
| An article at the front of typed text is dropped by the same rule as in a title: only when a space and more text follow | "the be" finds The Beatles under B; "the" alone is `the`, and finds The The and Theo Parrish, not everything |
| Typed text that folds to the empty text (nothing, or nothing but spaces) is one range from `FF` with no upper bound: the untitled | the same function as a title's; a caller that wants every row does not search |

## Vectors

`src/testdata/sortkey.txt`, made by `tools/sortkey_vectors.py`: the fold written a second
time in Python from this text, with Python's own Unicode functions (NFD, NFC, NFKD, lower
case) where the Zig code reads `unicode.txt`. Each line is a key (`key`, its name, the text
and its key in hexadecimal) or a typed prefix's ranges (`prefix`, its name, the typed text,
and each range's first key and past key); an `articles` line sets the list for the lines
after it. The Zig test embeds the file and checks every line. They are never changed
without a new version. They hold:

| Case |
|---|
| A title cut inside a character at 64 bytes, as it is and after a fold |
| A title whose 64th byte falls inside a run of digits, and the same title typed in full |
| Full-width digits, Latin and punctuation |
| A leading article as text, and the same title from a sort tag; The The, "The", "The ", Theo Parrish, A-ha, An Pierlé, "(The) Beatles"; a DJ's own list, and none |
| A combining accent against the precomposed letter |
| Röyksopp, Björk, Beyoncé, Motörhead, Sigur Rós, Zoë; ß, ẞ, æ, œ, ø, Ǿ, ł, đ; I, İ, ı; þ and ð, which keep their shape |
| N.W.A, R.E.M., Jay-Z, AC/DC, Don't (straight and curly), "'Till I Collapse", "(Don't Fear) The Reaper", "...And Justice for All" (periods and `…`), "¡Uno!", "#1", dashes, runs of spaces |
| 2 Unlimited, 10cc, 50 Cent, 808 State, Track 2, Track 10, 007, 7, 0, 000, a number of ten digits |
| ア and あ; か and が, precomposed, combining and in katakana; half-width katakana, with voiced marks; ー; ワ with a combining mark against ヷ; Hangul jamo against the syllable |
| Greek with accents and a final sigma; ё; й |
| "!!!", "..."; the empty text; a text of nothing but spaces, and of other spaces |
| The-Dream |
| Typed: "80", "8", "Track 1", "the be", "the", "007", ten digits, the title cut inside its digits, nothing, "!!!" |

Beside the vectors, the tests check that keys sort 2 Unlimited before 10cc and the empty
text last, that a typed "80" finds 808 State's key, that every typed prefix's ranges are
at most nine, disjoint and in order, that invalid UTF-8 is refused wherever it lies, that
a list over its caps is refused, and that every tabulated code point, folded, folds to
itself. Every tabulated code point's fold was also compared, once, between the Zig table
and the Python tool: all 2,304 agree.

## Gaps

| Gap |
|---|
| `007` and `7` have one key and so order by `id`. Accepted by the desktop |
| A prefix finds only texts that **begin** with what was typed: "reaper" does not find "(Don't Fear) The Reaper". The desktop has its own full-text index; on a deck the screen must not promise more |
| A typed prefix ending in zeros alone ("0", "00") gives a range for every length from one, though no number of more than one digit begins with 0: eight searches that find nothing. Built as the rule is written |
| Kanji with no sort tag order by code point, which is no order a reader of Japanese or Chinese expects. Only a sort tag fixes it |
| Letters with no canonical decomposition and no named case keep their shape (þ, ð, ħ, ŋ, ſ, ĳ, ǆ); compatibility decompositions are used only for the full-width and half-width forms. Greek Extended, the Latin letters beyond U+1EFF (U+2Cxx, U+A7xx) and Cyrillic Supplement are not tabulated |
| Invisible format characters (a byte order mark, a zero-width space, a soft hyphen) are themselves, not dropped: a title that begins with one sorts after Latin. The scanner should not store them |
| Punctuation and spaces outside the tabulated pages (U+1680, U+FE50 and on, U+2E3A) are letters to the fold |
| Step 2 alone, for telling tag names apart ([tables.md](tables.md#the-tables)), has no function of its own yet |
| The `meta` keys under which the version and the articles are stored are the schema's to name ([schema.md](schema.md)) |
| The cost of a fold on the unit is not measured. On a deck it runs only on typed text, a handful of code points; xzii's database position adds it to its library measure |
