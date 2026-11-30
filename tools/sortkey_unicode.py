"""Write the Unicode properties the sort key's tables are built from at compile time.
docs/spec/sort-key.md, The tables.

    uv run --no-project python tools/sortkey_unicode.py src/sortkey/unicode.txt

Only data, copied from Python's unicodedata (its Unicode version is in the file's header):
for every code point of the pages the fold tabulates, its general category, its
decomposition (canonical, or the <wide> and <narrow> forms) and its simple lower case,
where any of them is of use to the fold. The rules that turn these into a table are in
src/sortkey/table.zig, not here.
"""
import sys
import unicodedata

# The pages (code point >> 8) the fold has a table for: ASCII and Latin-1, Latin
# Extended-A and B (and the modifier apostrophe), combining marks and Greek, Cyrillic,
# Latin Extended Additional, general punctuation, kana, the full-width and half-width forms.
PAGES = [0x00, 0x01, 0x02, 0x03, 0x04, 0x1E, 0x20, 0x30, 0xFF]


def lower(c):
    # the simple lower case: one code point, as UnicodeData.txt's field 13 gives it
    s = c.lower()
    return s if len(s) == 1 else c


def main():
    lines = [
        "# The Unicode properties the sort key's tables are built from (src/sortkey/table.zig).",
        f"# Unicode {unicodedata.unidata_version}, from Python's unicodedata, by tools/sortkey_unicode.py.",
        "# code category decomposition lower: hexadecimal; a decomposition is code points joined",
        "# by +, after <wide> or <narrow> where it is one of those; - is none, or the code itself.",
        "# A code point of these pages that is not here has no decomposition or lower case of",
        "# use and is not punctuation or a space.",
    ]
    for page in PAGES:
        for cp in range(page << 8, (page + 1) << 8):
            c = chr(cp)
            cat = unicodedata.category(c)
            if cat == "Cn":
                continue
            raw = unicodedata.decomposition(c)
            decomp = "-"
            if raw:
                parts = raw.split()
                tag = ""
                if parts[0].startswith("<"):
                    tag, parts = parts[0], parts[1:]
                if tag in ("", "<wide>", "<narrow>"):
                    decomp = tag + "+".join(parts)
            low = lower(c)
            low_text = "-" if low == c else f"{ord(low):04X}"
            if decomp == "-" and low_text == "-" and cat[0] not in "PZ":
                continue
            lines.append(f"{cp:04X} {cat} {decomp} {low_text}")
    with open(sys.argv[1], "w") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
