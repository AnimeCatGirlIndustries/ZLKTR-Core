"""Write the vectors of a track's text from a file's tags, from the layouts as
docs/spec/tags.md states them ("A track's text"), apart from the Zig code: a second
implementation of where each field's text lies, how it is encoded, and what a reader gives.

    uv run --no-project python tools/tag_text_vectors.py src/testdata

Writes tag_text.txt there. Every byte is made up: no file from a real program, no name of a
real track. A file's audio is a few made-up bytes, since no reader here reads it. What each
line holds is said in the file's header.
"""
import os
import struct
import sys

FIELDS = ["title", "artist", "album", "genre", "label", "remixer", "comment", "year", "key"]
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


def given(found: list[tuple[str, str | bytes]], room: int, bad: tuple[str, ...] = (), raw_cut: tuple[str, ...] = ()) -> str:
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
    parts += [f"cut:{f}" for f in FIELDS if f in cut]
    parts += [f"bad:{f}" for f in FIELDS if f in bad]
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

    # a frame stored in a way that is not undone is passed over
    add("wav_23_compressed_frame_passed_over", 512,
        wav(id3(3, frame(3, b"TIT2", latin1("Squeezed"), b"\x00\x80") + frame(3, b"TIT2", latin1("Plain")))), given([("title", "Plain")], 512))
    add("aiff_24_data_length_frame_passed_over", 512,
        aiff(id3(4, frame(4, b"TIT2", utf8("Counted"), b"\x00\x01") + frame(4, b"TIT2", utf8("Plain")))), given([("title", "Plain")], 512))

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

    # a tag that does not hold together
    add("wav_23_unsynchronised_tag", 512, wav(id3(3, frame(3, b"TIT2", latin1("x")), flags=0x80)), "error:malformed")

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
    return v


def main() -> None:
    out = os.path.join(sys.argv[1], "tag_text.txt")
    lines = [
        "# A file and the text a track's row takes from its tags. docs/spec/tags.md, A track's text.",
        "# Made by tools/tag_text_vectors.py, from that text and apart from the Zig code; every byte made up.",
        "# name room file(hex) expected",
        "# room: the bytes of the caller's buffer.",
        "# expected: `none`; `error:malformed`; or, joined by `;`, in the fields' order:",
        "#   field=hex   the field's text as it lies in the buffer, UTF-8",
        "#   cut:field   only part of it is there",
        "#   bad:field   a frame or comment of it held bytes that are not the text its encoding says",
    ]
    for name, room, file, expected in vectors():
        lines.append(f"{name} {room} {file.hex()} {expected}")
    with open(out, "w", encoding="ascii", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"{len(lines) - 8} vectors to {out}")


if __name__ == "__main__":
    main()
