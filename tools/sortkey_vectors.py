"""Write the sort key's vectors from sort-key.md's text, apart from the Zig code.
docs/spec/sort-key.md.

    uv run --no-project python tools/sortkey_vectors.py src/testdata/sortkey.txt

The fold is written here a second time, step by step as the spec states it, with Python's
own Unicode functions (NFD, NFC, lower) where the Zig code reads src/sortkey/unicode.txt.
"""
import sys
import unicodedata

MAX_BYTES = 64

# The pages the fold tabulates (sort-key.md, The tables): outside them a code point is
# itself, and is not punctuation or a space.
PAGES = {0x00, 0x01, 0x02, 0x03, 0x04, 0x1E, 0x20, 0x30, 0xFF}

APOSTROPHES = {0x27, 0x60, 0xB4, 0x2BC, 0x2018, 0x2019, 0x201B, 0x2032, 0x2035}
PERIODS = {0x2E, 0x2024, 0x2026}
SEPARATORS = {0x2D, 0x2F, 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2015, 0x2044}
SPECIAL = {  # after decomposition and lower case, Latin and Greek
    "ß": "ss", "æ": "ae", "œ": "oe", "ø": "o", "ł": "l", "đ": "d", "ı": "i", "ς": "σ",
}


def tabulated(c):
    return (ord(c) >> 8) in PAGES


def is_space(c):
    o = ord(c)
    return tabulated(c) and (0x09 <= o <= 0x0D or unicodedata.category(c) in ("Zs", "Zl", "Zp"))


def simple_lower(c):
    s = c.lower()
    return s if len(s) == 1 else c


def latin_or_greek(o):
    return 0x41 <= o <= 0x5A or 0xC0 <= o <= 0x24F or 0x1E00 <= o <= 0x1EFF or 0x370 <= o <= 0x3FF


def fold_cp(c):
    """Step 2 for one code point: a string of zero or more code points."""
    o = ord(c)
    if 0x300 <= o <= 0x36F:
        return ""
    if c in "ẞ":
        return "ss"
    if latin_or_greek(o):
        out = ""
        for d in unicodedata.normalize("NFD", c):
            if 0x300 <= ord(d) <= 0x36F:
                continue
            d = simple_lower(d)
            out += SPECIAL.get(d, d)
        return out
    if 0x400 <= o <= 0x4FF:
        d = simple_lower(c)
        return "е" if d == "ё" else d
    if 0xFF01 <= o <= 0xFF5E:
        return fold_cp(chr(o - 0xFEE0))
    if 0xFF61 <= o <= 0xFF9F:
        return "".join(fold_cp(d) for d in unicodedata.normalize("NFKD", c))
    if 0x30A1 <= o <= 0x30F6 or 0x30FD <= o <= 0x30FE:
        return chr(o - 0x60)
    return c


def join(prev, mark):
    """A kana and a following voiced mark as one letter, or None."""
    if not (0x3041 <= ord(prev) <= 0x309F):
        return None
    for base in (prev, chr(ord(prev) + 0x60)):
        joined = unicodedata.normalize("NFC", base + mark)
        if len(joined) == 1:
            return fold_cp(joined)
    return None


def hangul(prev, cur):
    p, c = ord(prev), ord(cur)
    lv = 0x1100 <= p <= 0x1112 and 0x1161 <= c <= 0x1175
    lvt = 0xAC00 <= p <= 0xD7A3 and (p - 0xAC00) % 28 == 0 and 0x11A8 <= c <= 0x11C2
    return unicodedata.normalize("NFC", prev + cur) if lv or lvt else None


def folded(text):
    """Step 2 over a text: its folded code points, with the joins."""
    out = []  # code points
    last_whole = False  # whether out[-1] is the whole fold of the code point before
    for c in text:
        f = fold_cp(c)
        if last_whole and len(f) == 1:
            j = join(out[-1], f) if f in "゙゚" else hangul(out[-1], f)
            if j is not None:
                out[-1] = j
                continue
        out.extend(f)
        last_whole = len(f) == 1
    return out


def kind(u):
    o = ord(u)
    if o in APOSTROPHES or o in PERIODS:
        return "drop"
    if o in SEPARATORS:
        return "separator"
    if is_space(u):
        return "space"
    if tabulated(u) and unicodedata.category(u)[0] == "P":
        return "punct"
    return "letter"


def clean(text):
    """Steps 2 to 4: folded, leading punctuation and spaces dropped, inside rules applied."""
    out = ""
    started = space = False
    for u in folded(text):
        k = kind(u)
        if k == "drop":
            continue
        if k in ("space", "separator"):
            space = started
            continue
        if k == "punct" and not started:
            continue
        if space:
            out += " "
            space = False
        out += u
        started = True
    return out


def articles_of(meta):
    words = clean(meta).split(" ")
    return [w for w in words if w]


def numbers(s):
    """Step 6: each run of digits as a length byte and its digits. The run's place in the
    result and its significant digits, where s ends in one, are returned too."""
    out, i, last = "", 0, None
    while i < len(s):
        if s[i].isascii() and s[i].isdigit():
            j = i
            while j < len(s) and s[j].isascii() and s[j].isdigit():
                j += 1
            sig = s[i:j].lstrip("0") or "0"
            last = (len(out), sig) if j == len(s) else None
            out += chr(ord("0") + min(len(sig), 9)) + sig
            i = j
        else:
            out += s[i]
            i += 1
    return out, last


def cut(s):
    out = b""
    for c in s:
        b = c.encode()
        if len(out) + len(b) > MAX_BYTES:
            break
        out += b
    return out


def fold(text, articles):
    """The key's bytes before the cut, and the place of a final run of digits."""
    if text == "":
        return "\xff", None, True
    s = clean(text)
    if s == "":
        if all(is_space(c) for c in text):
            return "\xff", None, True
        return text, None, False
    first = s.find(" ")
    if first > 0 and s[:first] in articles:
        s = s[first + 1:]
    out, last = numbers(s)
    return out, last, False


def key(text, articles):
    out, _, empty = fold(text, articles)
    return b"\xff" if empty else cut(out)


def successor(b):
    b = bytearray(b)
    while b and b[-1] == 0xFF:
        b.pop()
    if not b:
        return None
    b[-1] += 1
    return bytes(b)


def prefix(typed, articles):
    out, last, empty = fold(typed, articles)
    if empty:
        return [(b"\xff", None)]
    whole = out.encode()
    k = cut(out)
    if len(whole) >= MAX_BYTES or last is None:
        return [(k, successor(k))]
    at, sig = last
    head = out[:at].encode()
    return [
        (head + bytes([0x30 + n]) + sig.encode(), successor(head + bytes([0x30 + n]) + sig.encode()))
        for n in range(min(len(sig), 9), 10)
    ]



KEYS = [  # (name, text)
    ("empty", ""),
    ("only-spaces", "   "),
    ("only-whitespace", "\t 　 "),
    ("bangs", "!!!"),
    ("dots", "..."),
    ("ascii-case", "Daft Punk"),
    ("cut-in-a-character", "a" * 63 + "日本"),
    ("cut-in-a-character-folded", "Ü" * 63 + "ア"),
    ("cut-in-digits", "x" * 59 + " 123456789"),
    ("full-width-digits", "１２３"),
    ("full-width-latin", "Ａｂｃ ＤＥ"),
    ("full-width-punctuation", "（Ａ）－Ｂ"),
    ("article-text", "The Prodigy"),
    ("article-sort-tag", "Prodigy, The"),
    ("article-twice", "The The"),
    ("article-alone", "The"),
    ("article-trailing-space", "The "),
    ("article-word", "Theo Parrish"),
    ("not-an-article", "A-ha"),
    ("not-an-article-an", "An Pierlé"),
    ("the-dream", "The-Dream"),
    ("article-after-punctuation", "(The) Beatles"),
    ("precomposed", "Beyoncé"),
    ("combining", "Beyoncé"),
    ("royksopp", "Röyksopp"),
    ("bjork", "Björk"),
    ("motorhead", "Motörhead"),
    ("sigur-ros", "Sigur Rós"),
    ("zoe", "Zoë"),
    ("sharp-s", "Straße"),
    ("capital-sharp-s", "STRAẞE"),
    ("ae", "Æon æ"),
    ("oe", "Œuvre œ"),
    ("o-stroke", "Øresund ø"),
    ("o-stroke-acute", "Ǿǿ"),
    ("l-stroke", "Łódź ł"),
    ("d-stroke", "Đorđe đ"),
    ("dotted-dotless-i", "I İ ı i"),
    ("latin-extended-additional", "Ạệẛ"),
    ("thorn-eth", "Þór Ðað"),
    ("nwa", "N.W.A"),
    ("rem", "R.E.M."),
    ("jay-z", "Jay-Z"),
    ("ac-dc", "AC/DC"),
    ("dont", "Don't"),
    ("dont-curly", "Don’t"),
    ("till-i-collapse", "'Till I Collapse"),
    ("dont-fear", "(Don't Fear) The Reaper"),
    ("justice", "...And Justice for All"),
    ("justice-ellipsis", "…And Justice for All"),
    ("uno", "¡Uno!"),
    ("hash-one", "#1"),
    ("dashes", "Left – Right — Up"),
    ("space-runs", "  Many   Spaces  Here  "),
    ("two-unlimited", "2 Unlimited"),
    ("ten-cc", "10cc"),
    ("fifty-cent", "50 Cent"),
    ("808-state", "808 State"),
    ("track-2", "Track 2"),
    ("track-10", "Track 10"),
    ("007", "007"),
    ("7", "7"),
    ("zero", "0"),
    ("zeros", "000"),
    ("ten-digits", "1234567890"),
    ("katakana-a", "ア"),
    ("hiragana-a", "あ"),
    ("ka", "か"),
    ("ga", "が"),
    ("ka-combining", "が"),
    ("katakana-ga", "ガ"),
    ("half-width", "ｱｲｳ"),
    ("half-width-voiced", "ｶﾞｷﾞ ﾊﾟ"),
    ("long-vowel", "ラーメン"),
    ("katakana-wa-voiced", "ヷ ヷ"),
    ("hangul-jamo", "각 각"),
    ("greek", "Ελλάδα"),
    ("greek-final-sigma", "Άλφας ΣΟΦΟΣ"),
    ("greek-dialytika-tonos", "ΐ ϊ"),
    ("cyrillic-yo", "Ёлка ёж"),
    ("cyrillic-short-i", "Йод"),
    ("kanji", "日本"),
    ("cjk-punctuation", "「東京」"),
    ("symbol-leading", "$uicideboy$"),
    ("micro", "µ-Ziq"),
]

PREFIXES = [  # (name, typed)
    ("typed-80", "80"),
    ("typed-8", "8"),
    ("typed-track-1", "Track 1"),
    ("typed-letters", "Daft"),
    ("typed-the-be", "the be"),
    ("typed-the", "the"),
    ("typed-007", "007"),
    ("typed-ten-digits", "1234567890"),
    ("typed-cut-in-digits", "x" * 59 + " 123456789"),
    ("typed-empty", ""),
    ("typed-bangs", "!!!"),
]

CUSTOM = "Die die DER les"  # a DJ's own list
CUSTOM_KEYS = [
    ("custom-die", "Die Toten Hosen"),
    ("custom-les", "Les Rita Mitsouko"),
    ("custom-the-kept", "The Prodigy"),
]


def hexs(b):
    return b.hex() if b else "-"


def main():
    english = articles_of("the")
    lines = [
        "# The sort key's vectors (docs/spec/sort-key.md). Made by tools/sortkey_vectors.py,",
        "# apart from the Zig code. Hexadecimal; - is no bytes.",
        "#   articles <meta text>              the articles for the lines after it; at first, the",
        "#   key <name> <text> <key>",
        "#   prefix <name> <typed> <first>:<past> ...   a past of - is no upper bound",
        "articles " + "the".encode().hex(),
    ]
    for name, text in KEYS:
        lines.append(f"key {name} {hexs(text.encode())} {hexs(key(text, english))}")
    for name, typed in PREFIXES:
        ranges = " ".join(f"{hexs(a)}:{hexs(b)}" for a, b in prefix(typed, english))
        lines.append(f"prefix {name} {hexs(typed.encode())} {ranges}")
    custom = articles_of(CUSTOM)
    lines.append("articles " + CUSTOM.encode().hex())
    for name, text in CUSTOM_KEYS:
        lines.append(f"key {name} {hexs(text.encode())} {hexs(key(text, custom))}")
    lines.append("articles -")
    lines.append(f"key no-articles {hexs('The Prodigy'.encode())} {hexs(key('The Prodigy', []))}")
    with open(sys.argv[1], "w") as f:
        f.write("\n".join(lines) + "\n")
    # a reader's check, not part of the file
    for name, text in KEYS:
        print(f"{name:28} {text[:40]!r:44} {key(text, english)!r}", file=sys.stderr)
    for name, typed in PREFIXES:
        print(f"{name:28} {prefix(typed, english)!r}", file=sys.stderr)


if __name__ == "__main__":
    main()
