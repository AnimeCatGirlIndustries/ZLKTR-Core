# The sort key: text folded so that bytes order it

**Draft 1, accepted; nothing here is in code.** Step 13 of [plan.md](../plan.md). Why a
key and not a collation is in [schema.md](schema.md#sorting-text-a-sort-key). The cases
are the desktop's, from the DJ's side; the limits are the deck's, from xzii's database
position. Both have reviewed it: the desktop accepts it for its order, xzii's database position for the deck's cost.

The key is for finding by eye and by typing, so it errs toward folding together what a DJ
would type the same.

## The call

| Topic | |
|---|---|
| In | text, any valid UTF-8; the articles to drop, as data; the caller's buffer |
| Out | a key of at most 64 bytes in that buffer, cut at a code point's boundary |
| Refused | invalid UTF-8, by name. Nothing is guessed at. This guards text typed or handed in raw: a stored text is always valid (below) |
| Work | one pass; a constant amount a code point: a table lookup, never a search |
| Memory | none taken. Tables are constants built at compile time, at most 32 KiB in all |
| Version | one number, in the file's `meta`. A device whose number differs sorts by the keys it finds and refuses to fold new text (`unknown_fold`) |
| A key in a database | a BLOB, compared as bytes and never decoded: the empty text's key is not UTF-8. A typed prefix is bound as a BLOB |

Two texts whose keys are equal, or alike in their first 64 bytes, are ordered by `id`.

## The articles travel with the keys

The list of articles is in the file's `meta`, beside the fold's version: it made the keys,
so it goes where they go, and a deck folds a typed prefix as the writer folded the text.
At most 16 articles and 256 bytes of them in all, so the list is read into a fixed field at
open; a file with more is refused by name (`unknown_fold`), as an unknown version is.
Two drives made with different lists order differently. When the DJ changes the list the
desktop rewrites a drive's keys, as it does for a new version of the fold; a deck never
does.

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

Step 2 alone, with no other step, is also what tells two tag names apart: equal there,
they are one tag ([tables.md](tables.md#the-tables)). The rest of the fold is for ordering,
and would join labels a DJ keeps apart ("The Warmup" and "Warmup", "Set 01" and "Set 1").

Not the key's work, and not attempted: "DJ", "MC", "feat."; "&" against "and"; a symbol
standing for a letter (Ke$ha, P!nk, deadmau5).

## The tables

| Script | Folds | Costs |
|---|---|---|
| ASCII | upper to lower | none |
| Latin-1, Latin Extended-A and B, Latin Extended Additional | to its base letters in ASCII, without accents: é = e, ö = o, ø = o, ł = l, đ = d; ß = ss, æ = ae, œ = oe. Without a locale: I, İ and ı are i | about 1,700 bytes |
| Combining marks (U+0300 to U+036F) | dropped, so a letter with a combining accent is its precomposed form's key | none |
| Greek | lower case, accents dropped, final ς = σ | under 300 bytes |
| Cyrillic | lower case; ё = е | under 300 bytes |
| Full-width Latin and digits | to ASCII, then as ASCII | none: an offset |
| Half-width katakana | to full-width, a following voiced mark joined to it | about 200 bytes |
| Katakana | to hiragana (ア = あ); voiced letters stay voiced (か before が); the long-vowel mark stays | none: an offset |
| Kana with a combining voiced mark | joined to the voiced letter | a small table |
| Hangul | conjoining jamo composed to a syllable, by arithmetic; a syllable is itself | none |
| Everything else | itself | none |

Well under the 32 KiB allowed.

## Order

A key is compared as bytes. Folded text is UTF-8, so the order is: a space, then digits,
then Latin, then every other script by code point (Greek, Cyrillic, kana, kanji, Hangul),
then the empty text.

## Numbers

A run of digits is written as one byte for its length and then its digits, leading zeros
dropped: the length byte is the digit `0` plus the count of digits, held at `9`.

| Text | Written | |
|---|---|---|
| `2` | `12` | |
| `10` | `210` | after `12`: 2 before 10 |
| `007` | `17` | the same as `7` |
| `0` | `10` | |

Digits stay before letters, since the length byte is itself a digit. A number of more than
nine digits is compared by its first digits, not its size.

### What it does to a typed prefix

A typed "80" must find "808 State", whose key begins `3808`, not `280`. So folding what
was **typed** is its own function: where the typed text ends in *d* digits, it gives a
range of keys for each length from *d* to nine, at most nine ranges; typed text that does
not end in a digit is one range.

| Rule | |
|---|---|
| A range is a first key and the first key past it, both bytes | the upper bound is the prefix's successor, worked out here, carrying past trailing `FF` bytes |
| The ranges are disjoint and in the order of their length byte | a screen is the ranges' rows one after another in that order |
| The caller reads each along the index, and may stop at a screenful | on a deck each range is its own bound-and-step; nine make a longer search, not a larger unit of work |
| Where a search continues from is the range, the key and the id | the statement's cursor |
| Typed text whose key reaches 64 bytes is cut as a title's is, and is one range of exactly those bytes, even where the cut falls inside a number | a key cut inside a run of digits has a length byte that claims more digits than follow; bytes are still bytes, and the typed text must give the same ones |
| An article at the front of typed text is dropped by the same rule as in a title: only when a space and more text follow | "the be" finds The Beatles under B; "the" alone is `the`, and finds The The and Theo Parrish, not everything |

## Vectors

To be written with the code, and never changed without a new version. At least:

| Case |
|---|
| A title cut inside a character at 64 bytes |
| A title whose 64th byte falls inside a run of digits, and the same title typed in full |
| A full-width digit; full-width Latin |
| A leading article as text, and the same title from a sort tag |
| A combining accent against the precomposed letter |
| Röyksopp, Björk, Beyoncé, Motörhead, Sigur Rós, Zoë; ß, æ, œ, ø, ł, đ; I, İ, ı |
| N.W.A, R.E.M., Jay-Z, AC/DC, Don't, "'Till I Collapse" |
| 2 Unlimited, 10cc, 50 Cent, 808 State, Track 2, Track 10, 007 |
| ア and あ; か and が; half-width katakana; ー |
| Greek with accents and a final sigma; ё |
| "!!!"; the empty text; a text of nothing but spaces |
| The-Dream |

## Gaps

| Gap |
|---|
| `007` and `7` have one key and so order by `id`. Accepted by the desktop |
| A prefix finds only texts that **begin** with what was typed: "reaper" does not find "(Don't Fear) The Reaper". The desktop has its own full-text index; on a deck the screen must not promise more |
| Which Latin letters beyond those named fold to which base letters is fixed by the table, which is not written |
| Kanji with no sort tag order by code point, which is no order a reader of Japanese or Chinese expects. Only a sort tag fixes it |
| The cost of a fold on the unit is not measured. On a deck it runs only on typed text, a handful of code points; xzii's database position adds it to its library measure when the code exists |
