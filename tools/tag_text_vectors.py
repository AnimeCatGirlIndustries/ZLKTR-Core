"""Write the vectors of a track's text from a file's tags, from the layouts as
docs/spec/tags.md ("A track's text") and the umbrella's ../docs/specs/audio/text-and-marks.md state
them, apart from the Zig code: a second
implementation of where each field's text lies, how it is encoded, and what a reader gives.

    uv run --no-project python tools/tag_text_vectors.py src/testdata

Writes tag_text.txt there. Every byte is made up: no file from a real program, no name of a
real track. A file's audio is a few made-up bytes, since no reader here reads it. What each
line holds is said in the file's header.
"""
import os
import struct
import sys

FIELDS = ["title", "artist", "album", "genre", "label", "remixer", "comment", "year", "key", "producer"]
NUMBERS = ["tempo", "rating", "plays", "serato_plays"]
TEXT_BYTES = 4096  # constants.tags.text_bytes: the most of one field's text that is read

# ---- the containers


def syncsafe(n: int) -> bytes:
    return bytes([(n >> 21) & 0x7F, (n >> 14) & 0x7F, (n >> 7) & 0x7F, n & 0x7F])


def frame(major: int, fid: bytes, body: bytes, flags: bytes = b"\x00\x00") -> bytes:
    if major == 2:
        return fid + len(body).to_bytes(3, "big") + body
    size = syncsafe(len(body)) if major == 4 else struct.pack(">I", len(body))
    return fid + size + flags + body


def id3(major: int, frames: bytes, flags: int = 0) -> bytes:
    body = frames + bytes(16)
    return b"ID3" + bytes([major, 0, flags]) + syncsafe(len(body)) + body


def unsync(b: bytes) -> bytes:
    """Unsynchronised: a zero after every FF that a zero or a byte of three top bits follows,
    or that ends the bytes."""
    out = bytearray()
    for i, c in enumerate(b):
        out.append(c)
        if c == 0xFF and (i + 1 == len(b) or b[i + 1] == 0 or b[i + 1] >= 0xE0):
            out.append(0)
    return bytes(out)


def id3_unsync(major: int, frames: bytes) -> bytes:
    """2.2's and 2.3's way: the tag whole is unsynchronised, its frames' lengths those before."""
    body = unsync(frames + bytes(16))
    return b"ID3" + bytes([major, 0, 0x80]) + syncsafe(len(body)) + body


def frame_plain_length(fid: bytes, body: bytes) -> bytes:
    """A 2.4 frame whose length is written as 2.3's: eight bits a byte."""
    return fid + struct.pack(">I", len(body)) + bytes(2) + body


def chunk(cid: bytes, body: bytes, order: str) -> bytes:
    return cid + struct.pack(order + "I", len(body)) + body + (b"\x00" if len(body) & 1 else b"")


def wav(tag: bytes | None) -> bytes:
    body = b"WAVE" + chunk(b"fmt ", struct.pack("<HHIIHH", 1, 2, 44100, 176400, 4, 16), "<") + chunk(b"data", bytes(8), "<")
    if tag is not None:
        body += chunk(b"id3 ", tag, "<")
    return b"RIFF" + struct.pack("<I", len(body)) + body


def aiff(tag: bytes) -> bytes:
    rate = struct.pack(">HQ", 16383 + 15, 44100 << 48)
    body = b"AIFF" + chunk(b"COMM", struct.pack(">hIh", 2, 2, 16) + rate, ">") + chunk(b"SSND", bytes(16), ">") + chunk(b"ID3 ", tag, ">")
    return b"FORM" + struct.pack(">I", len(body)) + body


def mp3(tag: bytes) -> bytes:
    return tag + b"\xff\xfb\x90\x00" + bytes(28)


def flac(comments: list[bytes] | None) -> bytes:
    def block(kind: int, body: bytes, last: bool) -> bytes:
        return bytes([kind | (0x80 if last else 0)]) + len(body).to_bytes(3, "big") + body

    out = b"fLaC" + block(0, bytes(34), comments is None)
    if comments is not None:
        vendor = b"made up"
        body = struct.pack("<I", len(vendor)) + vendor + struct.pack("<I", len(comments))
        for c in comments:
            body += struct.pack("<I", len(c)) + c
        out += block(4, body, True)
    return out + bytes(8)


# ---- a text as an ID3v2 frame's body


def latin1(s: str) -> bytes:
    return b"\x00" + s.encode("latin-1")


def utf16(s: str, order: str = "le") -> bytes:
    mark = b"\xff\xfe" if order == "le" else b"\xfe\xff"
    return b"\x01" + mark + s.encode("utf-16-" + order)


def utf16be(s: str) -> bytes:
    return b"\x02" + s.encode("utf-16-be")


def utf8(s: str) -> bytes:
    return b"\x03" + s.encode("utf-8")


def comm(encoding: int, description: bytes, text: bytes, language: bytes = b"eng") -> bytes:
    """A comment frame's body: `description` and `text` already in the encoding's bytes, the
    description with the zero that ends it."""
    return bytes([encoding]) + language + description + text


# ---- what a reader gives


def stars_of_byte(byte: int) -> int | None:
    """A popularity frame's byte as stars, by the ranges ../docs/specs/audio/text-and-marks.md states."""
    for most, stars in ((0, None), (57, 1), (114, 2), (174, 3), (229, 4), (255, 5)):
        if byte <= most:
            return stars
    raise ValueError(byte)


def stars_of_number(n: int) -> int | None:
    """A comment's rating as stars: 1 to 5 as it stands; 6 to 100 a hundredth part."""
    if 1 <= n <= 5:
        return n
    if 6 <= n <= 100:
        return max(1, (2 * n + 20) // 40)  # a star to each twenty, to the nearest, a half upward
    return None


def micro(tempo: str) -> int:
    whole, _, fraction = tempo.partition(".")
    return int(whole) * 1_000_000 + int((fraction + "000000")[:6])


def popm(email: bytes, rating: int, counter: bytes = b"") -> bytes:
    return email + b"\x00" + bytes([rating]) + counter


def txxx(encoding: int, description: str, value: str) -> bytes:
    codec = {0: "latin-1", 1: "utf-16-le", 2: "utf-16-be", 3: "utf-8"}[encoding]
    mark = b"\xff\xfe" if encoding == 1 else b""
    zero = b"\x00\x00" if encoding in (1, 2) else b"\x00"
    return bytes([encoding]) + mark + description.encode(codec) + zero + mark + value.encode(codec)


def people(encoding: int, pairs: list[tuple[str, str]]) -> bytes:
    codec = {0: "latin-1", 1: "utf-16-le", 2: "utf-16-be", 3: "utf-8"}[encoding]
    mark = b"\xff\xfe" if encoding == 1 else b""
    zero = b"\x00\x00" if encoding in (1, 2) else b"\x00"
    return bytes([encoding]) + zero.join(mark + s.encode(codec) for pair in pairs for s in pair)


def given(found: list[tuple[str, str | bytes]], room: int, bad: tuple[str, ...] = (), raw_cut: tuple[str, ...] = (), numbers: dict | None = None, broken: bool = False) -> str:
    """`found`: each field the file has text for, in the file's order, with the text whole.
    The texts are written one after another into `room` bytes; one that does not fit is cut
    at a code point's boundary. `raw_cut`: fields whose text is longer than is read at all."""
    texts: dict[str, bytes] = {}
    cut = set(raw_cut)
    used = 0
    for field, text in found:
        whole = text.encode("utf-8") if isinstance(text, str) else text
        fits = whole
        if used + len(whole) > room:
            fits = whole[: room - used]
            while fits and (fits[-1] & 0xC0) == 0x80:
                fits = fits[:-1]  # the bytes after a character's first
            if fits and fits[-1] >= 0xC0:
                fits = fits[:-1]  # a first byte whose rest did not fit
            # a character whose every byte fitted is kept
            try:
                whole[: room - used].decode("utf-8")
                fits = whole[: room - used]
            except UnicodeDecodeError:
                pass
            cut.add(field)
        texts[field] = fits
        used += len(fits)
    parts = [f"{f}={texts[f].hex()}" for f in FIELDS if f in texts]
    parts += [f"#{n}={numbers[n]}" for n in NUMBERS if numbers and numbers.get(n) is not None]
    parts += [f"cut:{f}" for f in FIELDS if f in cut]
    parts += [f"bad:{f}" for f in FIELDS if f in bad]
    parts += ["broken"] if broken else []
    return ";".join(parts) if parts else "none"


def vectors() -> list[tuple[str, int, bytes, str]]:
    v: list[tuple[str, int, bytes, str]] = []

    def add(name: str, room: int, file: bytes, expected: str) -> None:
        v.append((name, room, file, expected))

    # every field, ISO-8859-1, ID3v2.3 in a WAV's chunk
    every = [("title", "Café del Nada"), ("artist", "Nobody Known"), ("album", "No Such Album"), ("genre", "House"),
             ("label", "Made Up Records"), ("remixer", "Somebody Else"), ("year", "1999"), ("key", "Am"), ("comment", "a comment")]
    ids3 = {"title": b"TIT2", "artist": b"TPE1", "album": b"TALB", "genre": b"TCON", "label": b"TPUB", "remixer": b"TPE4", "year": b"TYER", "key": b"TKEY"}
    frames = b"".join(frame(3, ids3[f], latin1(t)) for f, t in every if f != "comment")
    frames += frame(3, b"COMM", comm(0, b"\x00", b"a comment"))
    add("wav_23_every_field_latin1", 512, wav(id3(3, frames)), given(every, 512))

    # UTF-16 with a mark, either order; a character outside the first plane
    add("wav_23_utf16_marks", 512,
        wav(id3(3, frame(3, b"TIT2", utf16("Zoë 東京 \U0001F3A7")) + frame(3, b"TPE1", utf16("Björk-ish", "be")))),
        given([("title", "Zoë 東京 \U0001F3A7"), ("artist", "Björk-ish")], 512))

    # 2.4 in an AIFF: UTF-8, UTF-16 big endian with no mark, a date for a year
    add("aiff_24_utf8_and_utf16be", 512,
        aiff(id3(4, frame(4, b"TIT2", utf8("Ünïcode ✓")) + frame(4, b"TPE1", utf16be("アーティスト")) + frame(4, b"TDRC", utf8("2019-05-01")))),
        given([("title", "Ünïcode ✓"), ("artist", "アーティスト"), ("year", "2019-05-01")], 512))
    add("aiff_24_first_of_several_values", 512, aiff(id3(4, frame(4, b"TPE1", utf8("First\x00Second")))), given([("artist", "First")], 512))
    add("wav_23_text_ends_at_its_zero", 512, wav(id3(3, frame(3, b"TIT2", latin1("Name\x00junk")))), given([("title", "Name")], 512))

    # 2.2, at a file's first byte: an MP3's
    ids2 = {"title": b"TT2", "artist": b"TP1", "album": b"TAL", "genre": b"TCO", "label": b"TPB", "remixer": b"TP4", "year": b"TYE", "key": b"TKE"}
    frames = b"".join(frame(2, ids2[f], latin1(t)) for f, t in every if f != "comment") + frame(2, b"COM", comm(0, b"\x00", b"a comment"))
    add("mp3_22_every_field", 512, mp3(id3(2, frames)), given(every, 512))
    add("mp3_23_at_the_first_byte", 512, mp3(id3(3, frame(3, b"TIT2", latin1("Front")) + frame(3, b"TYER", latin1("2004")))), given([("title", "Front"), ("year", "2004")], 512))

    # a comment: a description in UTF-16; a player's own comment passed over
    add("wav_23_comment_utf16_description", 512,
        wav(id3(3, frame(3, b"COMM", comm(1, b"\xff\xfe\x00\x00", b"\xff\xfe" + "note ♪".encode("utf-16-le"))))),
        given([("comment", "note ♪")], 512))
    add("wav_23_comment_utf16_description_no_mark", 512,
        wav(id3(3, frame(3, b"COMM", comm(1, b"\x00\x00", b"\xff\xfe" + "bare".encode("utf-16-le"))))),
        given([("comment", "bare")], 512))
    add("wav_23_a_players_comment_passed_over", 512,
        wav(id3(3, frame(3, b"COMM", comm(0, b"iTunNORM\x00", b" 00000000 00000000")) + frame(3, b"COMM", comm(0, b"\x00", b"the real one")))),
        given([("comment", "the real one")], 512))

    # the first that holds text wins
    add("wav_23_the_first_wins", 512, wav(id3(3, frame(3, b"TIT2", latin1("One")) + frame(3, b"TIT2", latin1("Two")))), given([("title", "One")], 512))
    add("wav_23_an_empty_one_passed_over", 512,
        wav(id3(3, frame(3, b"TIT2", b"\x00") + frame(3, b"TPE1", b"\x00\x00") + frame(3, b"TIT2", latin1("Two")))), given([("title", "Two")], 512))

    # text that is not what its encoding says
    add("wav_23_bad_surrogate_alone", 512,
        wav(id3(3, frame(3, b"TIT2", b"\x01\xff\xfe\x00\xd8\x41\x00") + frame(3, b"TPE1", latin1("Fine")))), given([("artist", "Fine")], 512, bad=("title",)))
    add("aiff_24_bad_utf8", 512, aiff(id3(4, frame(4, b"TIT2", b"\x03abc\xc3") + frame(4, b"TPE1", utf8("Fine")))), given([("artist", "Fine")], 512, bad=("title",)))
    add("wav_23_bad_encoding_number", 512, wav(id3(3, frame(3, b"TALB", b"\x07abc"))), given([], 512, bad=("album",)))
    add("wav_23_bad_utf16_no_mark", 512, wav(id3(3, frame(3, b"TKEY", b"\x01A\x00m\x00"))), given([], 512, bad=("key",)))
    add("wav_23_bad_then_good", 512,
        wav(id3(3, frame(3, b"TIT2", b"\x07abc") + frame(3, b"TIT2", latin1("Good")))), given([("title", "Good")], 512, bad=("title",)))

    # a frame stored in a way that is not undone is passed over; one with a data length is read
    add("wav_23_compressed_frame_passed_over", 512,
        wav(id3(3, frame(3, b"TIT2", latin1("Squeezed"), b"\x00\x80") + frame(3, b"TIT2", latin1("Plain")))), given([("title", "Plain")], 512))
    add("aiff_24_data_length_frame", 512,
        aiff(id3(4, frame(4, b"TIT2", syncsafe(8) + utf8("Counted"), b"\x00\x01") + frame(4, b"TIT2", utf8("Plain")))), given([("title", "Counted")], 512))
    add("aiff_24_data_length_cut_short", 512,
        aiff(id3(4, frame(4, b"TIT2", b"\x00A", b"\x00\x01") + frame(4, b"TIT2", utf8("Plain")))), given([("title", "Plain")], 512))
    for name, flag in (("grouped", 0x40), ("compressed", 0x08), ("encrypted", 0x04)):
        add(f"aiff_24_{name}_frame_passed_over", 512,
            aiff(id3(4, frame(4, b"TIT2", utf8("Stored"), bytes([0, flag])) + frame(4, b"TIT2", utf8("Plain")))), given([("title", "Plain")], 512))

    # the caller's buffer: a text cut at a character, the next taking what room is left
    add("wav_23_cut_at_a_character", 5, wav(id3(3, frame(3, b"TIT2", latin1("abcdé f")) + frame(3, b"TPE1", latin1("X")))),
        given([("title", "abcdé f"), ("artist", "X")], 5))
    add("wav_23_no_room", 0, wav(id3(3, frame(3, b"TIT2", latin1("A")))), given([("title", "A")], 0))
    add("wav_23_utf16_cut_inside_a_pair", 3, wav(id3(3, frame(3, b"TIT2", utf16("a\U0001F3A7")))), given([("title", "a\U0001F3A7")], 3))

    # a pair of UTF-16 units lying across two reads of 256 bytes
    long = "a" * 126 + "\U0001F3A7" + "z"
    add("wav_23_utf16_pair_across_reads", 512, wav(id3(3, frame(3, b"TIT2", utf16(long)))), given([("title", long)], 512))

    # more text than is read at all
    add("wav_23_longer_than_is_read", 8192, wav(id3(3, frame(3, b"COMM", comm(0, b"\x00", b"a" * 5000)))),
        given([("comment", "a" * TEXT_BYTES)], 8192, raw_cut=("comment",)))

    # an unsynchronised tag: 2.2's and 2.3's whole, its frames' lengths those before; a length of
    # 255 is itself unsynchronised, and so is a text that ends with an FF
    wide = [("title", "Zoë ÿ"), ("artist", "y" * 126), ("album", "ÿ"), ("genre", "House")]
    for major, ids in ((3, ids3), (2, ids2)):
        add(f"mp3_2{major}_unsynchronised_tag", 512,
            mp3(id3_unsync(major, frame(major, ids["title"], utf16("Zoë ÿ")) + frame(major, ids["artist"], utf16("y" * 126))
                           + frame(major, ids["album"], latin1("ÿ")) + frame(major, ids["genre"], latin1("House")))),
            given(wide, 512))
    add("wav_23_unsynchronised_with_nothing_to_undo", 512, wav(id3(3, frame(3, b"TIT2", latin1("x")), flags=0x80)), given([("title", "x")], 512))
    # 2.2's frame header ends with its length, which an FF may end: the zero after it is put in
    # where the encoding is a zero, and is not the encoding
    for count in (254, 255, 256, 511):
        add(f"wav_22_unsynchronised_body_of_{count}", 1024, wav(id3_unsync(2, frame(2, b"TT2", latin1("a" * (count - 1))) + frame(2, b"TP1", latin1("Next")))),
            given([("title", "a" * (count - 1)), ("artist", "Next")], 1024))
    # one that lies across the 256 bytes read at a time
    long = "ÿ" * 300
    add("wav_23_unsynchronised_across_reads", 1024, wav(id3_unsync(3, frame(3, b"TIT2", latin1(long)) + frame(3, b"TPE1", utf16(long)))),
        given([("title", long), ("artist", long)], 1024))
    # 2.4's: each frame by its own flag, or all by the tag's; its length that of what is stored
    title = unsync(utf16("Zoë ÿ"))
    add("aiff_24_unsynchronised_frame", 512, aiff(id3(4, frame(4, b"TIT2", title, b"\x00\x02") + frame(4, b"TPE1", utf8("Next")))),
        given([("title", "Zoë ÿ"), ("artist", "Next")], 512))
    add("aiff_24_unsynchronised_frame_with_a_data_length", 512,
        aiff(id3(4, frame(4, b"TIT2", syncsafe(len(utf16("Zoë ÿ"))) + title, b"\x00\x03") + frame(4, b"TPE1", utf8("Next")))),
        given([("title", "Zoë ÿ"), ("artist", "Next")], 512))
    add("aiff_24_unsynchronised_by_the_tags_flag", 512, aiff(id3(4, frame(4, b"TIT2", title) + frame(4, b"TPE1", utf8("Next")), flags=0x80)),
        given([("title", "Zoë ÿ"), ("artist", "Next")], 512))

    # 2.4's lengths written as 2.3's: told by where the next frame is
    add("aiff_24_plain_lengths", 1024,
        aiff(id3(4, frame_plain_length(b"TIT2", utf8("t" * 200)) + frame_plain_length(b"TPE1", utf8("a" * 300)) + frame_plain_length(b"TALB", utf8("Album")))),
        given([("title", "t" * 200), ("artist", "a" * 300), ("album", "Album")], 1024))
    last = frame_plain_length(b"TIT2", utf8("t" * 299))
    add("mp3_24_plain_length_to_the_tags_end", 512, mp3(b"ID3\x04\x00\x00" + syncsafe(len(last)) + last), given([("title", "t" * 299)], 512))
    add("aiff_24_syncsafe_length_kept", 1024, aiff(id3(4, frame(4, b"TIT2", utf8("t" * 300)) + frame(4, b"TPE1", utf8("Next")))),
        given([("title", "t" * 300), ("artist", "Next")], 1024))

    add("aiff_24_plain_length_before_padding", 512, aiff(id3(4, frame_plain_length(b"TIT2", utf8("t" * 299)))), given([("title", "t" * 299)], 512))
    # either length leads to a frame or to padding: the format's own; neither does: the same
    add("aiff_24_either_length_leads_on", 1024, aiff(id3(4, frame(4, b"TIT2", utf8("t" * 299)) + frame(4, b"TPE1", utf8("Next")) + bytes(600))),
        given([("title", "t" * 299), ("artist", "Next")], 1024))
    add("aiff_24_neither_length_leads_on", 1024, aiff(id3(4, frame(4, b"TIT2", utf8("t" * 299)) + b"no frame at all")),
        given([("title", "t" * 299)], 1024, broken=True))

    # a zero in a body is no padding: eight bits a byte all the same
    be = utf16be("t" * 168)
    add("aiff_24_plain_length_with_a_zero_where_the_other_leads", 1024,
        aiff(id3(4, frame_plain_length(b"TIT2", be) + frame(4, b"TPE1", utf8("Next")))), given([("title", "t" * 168), ("artist", "Next")], 1024))

    # 2.3 has no flag for it: that bit is nothing of a frame's
    add("wav_23_a_flag_that_is_2_4s", 512, wav(id3(3, frame(3, b"TIT2", utf16("ÿ1"), b"\x00\x02"))), given([("title", "ÿ1")], 512))
    # the last frame ends with an FF, and the zero put in after it is one of ten bytes left
    ended = unsync(frame(3, b"TIT2", latin1("aÿ"))) + bytes(9)
    add("mp3_23_unsynchronised_to_the_tags_end", 512, mp3(b"ID3\x03\x00\x80" + syncsafe(len(ended)) + ended), given([("title", "aÿ")], 512))
    add("wav_23_unsynchronised_frame_past_the_tag", 512,
        wav(id3_unsync(3, frame(3, b"TIT2", latin1("ÿ")) + b"TPE1\x00\x00\x01\x00\x00\x00\x00abc")), given([("title", "ÿ")], 512, broken=True))

    # a tag that does not hold together: what stands before is given, and it is said
    good = frame(3, b"TIT2", latin1("Before"))
    add("wav_23_frame_past_the_tag", 512, wav(id3(3, good + b"TPE1\x00\x01\x00\x00\x00\x00\x00abc")), given([("title", "Before")], 512, broken=True))
    add("wav_23_frame_with_no_name", 512, wav(id3(3, good + b"a b!\x00\x00\x00\x02\x00\x00\x00x" + frame(3, b"TPE1", latin1("After")))),
        given([("title", "Before")], 512, broken=True))
    add("mp3_23_cut_short", 512, id3(3, good + frame(3, b"TPE1", latin1("After")))[:10 + len(good) + 14], given([("title", "Before")], 512, broken=True))
    # the file ends inside the last frame: its text is not given as if it were whole
    for major, name, body, flags in ((3, "23", latin1("A song of some length"), b"\x00\x00"), (4, "24", utf8("A song of some length"), b"\x00\x00"),
                                     (4, "24_unsynchronised", utf8("A song of some length"), b"\x00\x02")):
        tag = frame(major, b"TPE1", latin1("Before")) + frame(major, b"TIT2", body, flags)
        whole = wav(b"ID3" + bytes([major, 0, 0]) + syncsafe(len(tag)) + tag)
        add(f"wav_{name}_cut_short_in_the_last_frame", 512, whole[: len(whole) - len(whole) % 2 - 3], given([("artist", "Before")], 512, broken=True))
    # an extended header that runs past the tag, or in 2.4, whose length counts its own four
    # bytes and a count and a byte of flags, is shorter than those
    for name, major, flags, size in (("23", 3, 0x40, b"\x7f\xff\xff\xff"), ("23_unsynchronised", 3, 0xC0, b"\x7f\xff\xff\xff"),
                                     ("24", 4, 0x40, b"\x00\x00\x7f\x00"), ("24_too_short", 4, 0x40, bytes(4))):
        add(f"wav_{name}_extended_header_that_does_not_hold", 512, wav(id3(major, size + bytes(6) + frame(major, b"TIT2", latin1("After")), flags=flags)), given([], 512, broken=True))
    add("wav_22_compressed_tag", 512, wav(id3(2, frame(2, b"TT2", latin1("x")), flags=0x40)), given([], 512, broken=True))
    add("wav_23_tag_length_not_syncsafe", 512, wav(b"ID3\x03\x00\x00\x00\x00\x00\x90" + good), given([], 512, broken=True))
    add("wav_23_a_counter_of_none_costs_itself", 512, wav(id3(3, frame(3, b"PCNT", b"") + good)), given([("title", "Before")], 512))

    # no tag
    add("wav_no_tag", 512, wav(None), "none")
    add("mp3_no_tag", 512, mp3(b""), "none")

    # a FLAC's comments
    names = {"title": b"TITLE", "artist": b"ARTIST", "album": b"ALBUM", "genre": b"GENRE", "label": b"LABEL", "remixer": b"REMIXER", "comment": b"COMMENT", "year": b"DATE", "key": b"KEY"}
    flac_every = [(f, "2021-03-04" if f == "year" else "8A" if f == "key" else t) for f, t in every]
    add("flac_every_field", 512, flac([names[f] + b"=" + t.encode("utf-8") for f, t in flac_every]), given(flac_every, 512))
    other = [("title", "lower case name"), ("label", "Org"), ("remixer", "Mixer"), ("comment", "described"), ("year", "2001"), ("key", "Fm")]
    other_names = {"title": b"tItLe", "label": b"ORGANIZATION", "remixer": b"MIXARTIST", "comment": b"DESCRIPTION", "year": b"YEAR", "key": b"INITIALKEY"}
    add("flac_other_names_any_case", 512, flac([other_names[f] + b"=" + t.encode("utf-8") for f, t in other]), given(other, 512))
    add("flac_the_first_wins", 512, flac([b"ARTIST=A", b"ARTIST=B", b"LABEL=L", b"PUBLISHER=P"]), given([("artist", "A"), ("label", "L")], 512))
    # of a field's several names, the one first in the file fills it, whichever name it is
    add("flac_the_first_name_in_the_file_wins", 512, flac([b"PUBLISHER=P", b"ORGANIZATION=O", b"LABEL=L", b"YEAR=2001", b"DATE=2002"]), given([("label", "P"), ("year", "2001")], 512))
    add("flac_an_empty_one_passed_over", 512, flac([b"TITLE=", b"TITLE=T"]), given([("title", "T")], 512))
    add("flac_bad_utf8", 512, flac([b"TITLE=\xc3\x28", b"ARTIST=Fine"]), given([("artist", "Fine")], 512, bad=("title",)))
    add("flac_cut_at_a_character", 4, flac(["TITLE=aé✓".encode("utf-8")]), given([("title", "aé✓")], 4))
    add("flac_cut_with_the_room_exact", 3, flac(["TITLE=aé✓".encode("utf-8")]), given([("title", "aé✓")], 3))
    add("flac_no_room", 0, flac([b"TITLE=T"]), given([("title", "T")], 0))
    add("flac_a_zero_is_text", 512, flac([b"TITLE=a\x00b"]), given([("title", b"a\x00b")], 512))
    add("flac_no_comments", 512, flac(None), "none")
    add("flac_unknown_names_only", 512, flac([b"ENCODER=x", b"NOTAFIELD=y", b"=z", b"novalue"]), "none")
    # a producer: a text a tagger names itself, the people involved, a FLAC's comment
    add("wav_23_producer_described", 512,
        wav(id3(3, frame(3, b"TXXX", txxx(0, "CATALOG", "MU-001")) + frame(3, b"TXXX", txxx(0, "PRODUCER", "Some Producer")))),
        given([("producer", "Some Producer")], 512))
    add("wav_23_producer_described_utf16_any_case", 512, wav(id3(3, frame(3, b"TXXX", txxx(1, "Producer", "Pr\u00f6d \u00dcser")))), given([("producer", "Pr\u00f6d \u00dcser")], 512))
    add("aiff_24_producer_among_the_people", 512,
        aiff(id3(4, frame(4, b"TIPL", people(3, [("engineer", "Eng One"), ("producer", "Pro Two"), ("mixer", "Mix Three"), ("producer", "Pro Four")])))),
        given([("producer", "Pro Two")], 512))
    add("wav_23_producer_among_the_people_utf16", 512, wav(id3(3, frame(3, b"IPLS", people(1, [("mixer", "M"), ("PRODUCER", "\u30d7\u30ed")])))), given([("producer", "\u30d7\u30ed")], 512))
    add("mp3_22_producer", 512, mp3(id3(2, frame(2, b"IPL", people(0, [("arranger", "A"), ("producer", "Two Two")])) + frame(2, b"TXX", txxx(0, "PRODUCER", "Later")))),
        given([("producer", "Two Two")], 512))
    add("wav_23_no_producer_among_the_people", 512, wav(id3(3, frame(3, b"IPLS", people(0, [("mixer", "M"), ("engineer", "E")])))), "none")
    add("flac_producer", 512, flac([b"producer=Somebody", b"PRODUCER=Later"]), given([("producer", "Somebody")], 512))

    # a tempo, a rating, a count of plays
    add("mp3_23_tempo_rating_plays", 512,
        mp3(id3(3, frame(3, b"TBPM", latin1("127.98")) + frame(3, b"POPM", popm(b"made@up.invalid", 196, (42).to_bytes(4, "big"))) + frame(3, b"PCNT", (7).to_bytes(4, "big")))),
        given([], 512, numbers={"tempo": micro("127.98"), "rating": stars_of_byte(196), "plays": 42}))
    add("wav_23_counter_before_popularity", 512,
        wav(id3(3, frame(3, b"PCNT", (256).to_bytes(4, "big")) + frame(3, b"POPM", popm(b"", 255, (9).to_bytes(4, "big"))))),
        given([], 512, numbers={"rating": 5, "plays": 256}))
    add("wav_23_popularity_without_a_counter", 512, wav(id3(3, frame(3, b"POPM", popm(b"x", 64)))), given([], 512, numbers={"rating": 2}))
    add("wav_23_unrated_and_a_count_too_large", 512, wav(id3(3, frame(3, b"POPM", popm(b"", 0, (1 << 32).to_bytes(5, "big"))))),
        given([], 512, numbers={"plays": (1 << 32) - 1}))
    add("mp3_22_numbers", 512, mp3(id3(2, frame(2, b"TBP", latin1("128")) + frame(2, b"POP", popm(b"", 128)) + frame(2, b"CNT", (3).to_bytes(4, "big")))),
        given([], 512, numbers={"tempo": micro("128"), "rating": 3, "plays": 3}))
    add("wav_23_tempo_utf16", 512, wav(id3(3, frame(3, b"TBPM", utf16("128.5")))), given([], 512, numbers={"tempo": micro("128.5")}))
    add("wav_23_the_first_tempo_that_is_a_number", 512, wav(id3(3, frame(3, b"TBPM", latin1("fast")) + frame(3, b"TBPM", latin1("120")) + frame(3, b"TBPM", latin1("121")))),
        given([], 512, numbers={"tempo": micro("120")}))
    for byte in (1, 31, 32, 95, 96, 159, 160, 223, 224):
        add(f"wav_23_rating_byte_{byte}", 512, wav(id3(3, frame(3, b"POPM", popm(b"", byte)))), given([], 512, numbers={"rating": stars_of_byte(byte)}))
    # the ranges' ends, and the two scales players write
    for byte in (57, 58, 114, 115, 174, 175, 229, 230, 51, 102, 204):
        add(f"wav_23_rating_byte_{byte}", 512, wav(id3(3, frame(3, b"POPM", popm(b"", byte)))), given([], 512, numbers={"rating": stars_of_byte(byte)}))
    add("flac_numbers", 512, flac([b"BPM=127.98", b"RATING=4", b"PLAYCOUNT=7", b"TITLE=T"]), given([("title", "T")], 512, numbers={"tempo": micro("127.98"), "rating": 4, "plays": 7}))
    for said in (6, 29, 30, 50, 80, 100):
        add(f"flac_rating_{said}_of_a_hundred", 512, flac([f"rating={said}".encode()]), given([], 512, numbers={"rating": stars_of_number(said)}))
    add("flac_ratings_that_are_none", 512, flac([b"RATING=0", b"PLAY_COUNT=x"]), "none")
    add("flac_rating_over_a_hundred", 512, flac([b"RATING=101"]), "none")
    add("flac_rating_not_a_whole_number", 512, flac([b"RATING=0.8"]), "none")
    add("flac_play_count_other_name_too_large", 512, flac([b"PLAY_COUNT=99999999999"]), given([], 512, numbers={"plays": (1 << 32) - 1}))
    # the count Serato keeps, apart from any other; as a library Serato made holds it, beside
    # a popularity frame of another program's whose counter is zero
    add("mp3_23_seratos_count", 512,
        mp3(id3(3, frame(3, b"POPM", popm(b"another@program.invalid", 153, bytes(4))) + frame(3, b"TXXX", txxx(0, "SERATO_PLAYCOUNT", "12")))),
        given([], 512, numbers={"rating": stars_of_byte(153), "plays": 0, "serato_plays": 12}))
    add("aiff_24_seratos_count_and_a_producer", 512,
        aiff(id3(4, frame(4, b"TXXX", txxx(3, "serato_playcount", "7")) + frame(4, b"TXXX", txxx(3, "PRODUCER", "Some One")) + frame(4, b"TXXX", txxx(3, "SERATO_PLAYCOUNT", "8")))),
        given([("producer", "Some One")], 512, numbers={"serato_plays": 7}))
    add("wav_23_seratos_count_utf16", 512, wav(id3(3, frame(3, b"TXXX", txxx(1, "SERATO_PLAYCOUNT", "106")))), given([], 512, numbers={"serato_plays": 106}))
    add("wav_23_seratos_count_of_none", 512, wav(id3(3, frame(3, b"TXXX", txxx(0, "SERATO_PLAYCOUNT", "0")))), given([], 512, numbers={"serato_plays": 0}))
    add("wav_23_seratos_count_not_a_number", 512, wav(id3(3, frame(3, b"TXXX", txxx(0, "SERATO_PLAYCOUNT", "many")))), "none")
    add("mp3_22_seratos_count", 512, mp3(id3(2, frame(2, b"TXX", txxx(0, "SERATO_PLAYCOUNT", "3")))), given([], 512, numbers={"serato_plays": 3}))
    add("flac_seratos_count", 512, flac([b"SERATO_PLAYCOUNT=41", b"PLAYCOUNT=2", b"serato_playcount=5"]), given([], 512, numbers={"plays": 2, "serato_plays": 41}))
    # a comment block that does not hold together, and a FLAC behind an ID3v2 tag: its comments
    short = flac([b"TITLE=Before", b"ARTIST=After"])
    at = short.index(b"\x0c\x00\x00\x00ARTIST")
    add("flac_comment_past_its_block", 512, short[:at] + b"\xff" + short[at + 1 :], given([("title", "Before")], 512, broken=True))
    front = id3(3, frame(3, b"TIT2", latin1("Front")))
    add("flac_behind_a_tag", 512, front + flac([b"ARTIST=Mine", b"BPM=128"]), given([("artist", "Mine")], 512, numbers={"tempo": 128_000_000}))
    footed = b"ID3\x04\x00\x10" + front[6:] + b"3DI\x04\x00\x10" + front[6:10]
    add("flac_behind_a_tag_with_a_footer", 512, footed + flac([b"ARTIST=Mine"]), given([("artist", "Mine")], 512))
    return v


def main() -> None:
    out = os.path.join(sys.argv[1], "tag_text.txt")
    lines = [
        "# A file and the text a track's row takes from its tags. docs/spec/tags.md, A track's text.",
        "# Made by tools/tag_text_vectors.py, from that text and apart from the Zig code; every byte made up.",
        "# name room file(hex) expected",
        "# room: the bytes of the caller's buffer.",
        "# expected: `none`; or, joined by `;`, in the fields' order:",
        "#   field=hex   the field's text as it lies in the buffer, UTF-8",
        "#   #tempo=     the tempo, in millionths of a beat a minute; #rating= stars; #plays= a count;",
        "#               #serato_plays= the count Serato keeps",
        "#   cut:field   only part of it is there",
        "#   bad:field   a frame or comment of it held bytes that are not the text its encoding says",
        "#   broken      the tag does not hold together: what it holds after that is not given",
    ]
    for name, room, file, expected in vectors():
        lines.append(f"{name} {room} {file.hex()} {expected}")
    with open(out, "w", encoding="ascii", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{len(lines) - 11} vectors to {out}")


if __name__ == "__main__":
    main()
