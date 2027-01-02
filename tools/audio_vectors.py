"""Write the audio readers' vectors from the layouts as docs/spec/audio.md states them,
apart from the Zig code: a second implementation of each container's header, its picture's
place, and what a reader gives.

    uv run --no-project python tools/audio_vectors.py src/audio/testdata

Writes headers.txt, regions.txt and pictures.txt there. Every byte is made up: no file from a real
program, no captured sample. A file's audio is absent or a few made-up bytes, since no
reader here reads it. What each line holds is said in its file's header.
"""
import os
import struct
import sys

# ---- shared pieces


def syncsafe(n: int) -> bytes:
    return bytes([(n >> 21) & 0x7F, (n >> 14) & 0x7F, (n >> 7) & 0x7F, n & 0x7F])


def extended(rate: int) -> bytes:
    """A whole rate as an 80-bit IEEE extended number, big endian."""
    top = rate.bit_length() - 1
    return struct.pack(">HQ", 16383 + top, rate << (63 - top))


class File:
    """A file built a piece at a time, knowing where each piece lands."""

    def __init__(self) -> None:
        self.b = bytearray()

    def add(self, data: bytes) -> int:
        at = len(self.b)
        self.b += data
        return at

    def chunk(self, cid: bytes, body: bytes, order: str, said: int | None = None) -> int:
        """A chunk; its body's offset. `said` overrides the length written."""
        n = len(body) if said is None else said
        self.add(cid + struct.pack(order + "I", n))
        at = self.add(body)
        if len(body) % 2:
            self.add(b"\x00")
        return at


def riff(form: bytes = b"WAVE") -> File:
    f = File()
    f.add(b"RIFF\x00\x00\x00\x00" + form)
    return f


def form(kind: bytes = b"AIFF") -> File:
    f = File()
    f.add(b"FORM\x00\x00\x00\x00" + kind)
    return f


# ---- WAV


def fmt(encoding=1, channels=2, rate=44100, bits=16, sub=None) -> bytes:
    block = channels * bits // 8
    body = struct.pack("<HHIIHH", encoding, channels, rate, rate * block, block, bits)
    if sub is not None:
        body += struct.pack("<HHI", 22, bits, 3) + struct.pack("<H", sub) + bytes(14)
    return body


def wav(data_bytes: int, before=b"", **kw) -> tuple[bytes, int]:
    """A WAV up to its data chunk's header, which says `data_bytes`; where the audio is."""
    f = riff()
    f.chunk(b"fmt ", fmt(**kw), "<")
    f.add(before)
    f.add(b"data" + struct.pack("<I", data_bytes))
    return bytes(f.b), len(f.b)


def pcm_line(offset, nbytes, frames, rate, depth, order) -> str:
    return f"pcm:offset={offset},bytes={nbytes},frames={frames},rate={rate},depth={depth},order={order}"


# ---- AIFF


def comm(channels=2, frames=1000, bits=16, rate=44100, compression=None) -> bytes:
    body = struct.pack(">HIH", channels, frames, bits) + extended(rate)
    if compression is not None:
        body += compression
    return body


def aiff(sound_bytes: int, skip=0, between=b"", compression=None, rate_bytes=None, **kw) -> tuple[bytes, int]:
    """An AIFF up to its samples: COMM, any chunks between, SSND's header and offset."""
    f = form(b"AIFF" if compression is None else b"AIFC")
    body = comm(compression=compression, **kw)
    if rate_bytes is not None:
        body = body[:8] + rate_bytes + body[18:]
    f.chunk(b"COMM", body, ">")
    f.add(between)
    f.add(b"SSND" + struct.pack(">III", 8 + skip + sound_bytes, skip, 0) + bytes(skip))
    return bytes(f.b), len(f.b)


# ---- FLAC


def block(kind: int, body: bytes, last=False) -> bytes:
    return bytes([(0x80 if last else 0) | kind]) + struct.pack(">I", len(body))[1:] + body


def streaminfo(min_block=4096, max_block=4096, rate=44100, channels=2, bits=16, total=1000) -> bytes:
    packed = rate << 44 | (channels - 1) << 41 | (bits - 1) << 36 | total
    return struct.pack(">HHII", min_block, max_block, 0, 0)[:10] + struct.pack(">Q", packed) + bytes(16)


def flac_picture(kind: int, mime: bytes, data: bytes, description=b"") -> tuple[bytes, int]:
    """A PICTURE block's body, and where its data begins in it."""
    head = struct.pack(">I", kind) + struct.pack(">I", len(mime)) + mime
    head += struct.pack(">I", len(description)) + description + struct.pack(">IIII", 1, 1, 24, 0)
    head += struct.pack(">I", len(data))
    return head + data, len(head)


def flac_line(offset, frames, rate, depth, lo, hi) -> str:
    return f"flac:offset={offset},frames={frames},rate={rate},depth={depth},min={lo},max={hi}"


# ---- MP3

DECODER_DELAY = 529


def frame_header(mpeg1=True, kbps_index=9, rate_index=0, padding=0, mono=False) -> bytes:
    b1 = 0xFB if mpeg1 else 0xF3
    return bytes([0xFF, b1, kbps_index << 4 | rate_index << 2 | padding << 1, 0xC0 if mono else 0x00])


def frame_facts(mpeg1=True, kbps_index=9, rate_index=0, padding=0, mono=False):
    kbps = ([0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320] if mpeg1 else
            [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160])[kbps_index]
    rate = ([44100, 48000, 32000] if mpeg1 else [22050, 24000, 16000])[rate_index]
    samples = 1152 if mpeg1 else 576
    nbytes = (144000 if mpeg1 else 72000) * kbps // rate + padding
    side = (17 if mono else 32) if mpeg1 else (9 if mono else 17)
    return samples, rate, nbytes, side


def xing_frame(count, word=b"Xing", flags=1, lame=None, **fr) -> bytes:
    """The encoder's frame: a header, zeroed side information, its tag, padded to its length."""
    samples, rate, nbytes, side = frame_facts(**fr)
    body = frame_header(**fr) + bytes(side) + word + struct.pack(">I", flags)
    if flags & 1:
        body += struct.pack(">I", count)
    if flags & 2:
        body += struct.pack(">I", 123456)
    if flags & 4:
        body += bytes(range(100))
    if flags & 8:
        body += struct.pack(">I", 50)
    if lame is not None:
        delay, pad = lame
        body += b"LAME" + bytes(17) + bytes([delay >> 4, (delay & 15) << 4 | pad >> 8, pad & 0xFF])
    assert len(body) <= nbytes
    return body + bytes(nbytes - len(body))


def id3v2(major: int, frames: bytes, padding=16, flags=0, footer=False) -> bytes:
    size = len(frames) + padding
    tag = b"ID3" + bytes([major, 0, flags | (0x10 if footer else 0)]) + syncsafe(size) + frames + bytes(padding)
    if footer:
        tag += b"3DI" + bytes([major, 0, flags | 0x10]) + syncsafe(size)
    return tag


def id3_frame(major: int, fid: bytes, body: bytes, flags: bytes = b"\x00\x00") -> bytes:
    """A frame; `flags` its header's two flag bytes (2.3 and 2.4 only)."""
    if major == 2:
        return fid + struct.pack(">I", len(body))[1:] + body
    size = struct.pack(">I", len(body)) if major == 3 else syncsafe(len(body))
    return fid + size + flags + body


def mp3_line(offset, frames, rate, skip) -> str:
    return f"mp3:offset={offset},frames={frames},rate={rate},skip={skip}"


# ---- headers.txt


def headers() -> list[tuple[str, bytes, str]]:
    v = []

    # WAV
    b, at = wav(4000)
    v.append(("wav_plain_16", b, pcm_line(at, 4000, 1000, 44100, 16, "little")))
    b, at = wav(6000, rate=96000, bits=24)
    v.append(("wav_plain_24", b, pcm_line(at, 6000, 1000, 96000, 24, "little")))
    b, at = wav(4001)
    v.append(("wav_odd_byte_past_the_last_frame", b, pcm_line(at, 4001, 1000, 44100, 16, "little")))
    b, at = wav(400, before=b"LIST\x05\x00\x00\x00abcde\x00", rate=48000)
    v.append(("wav_odd_chunk_before_padded", b, pcm_line(at, 400, 100, 48000, 16, "little")))
    b, at = wav(600, encoding=0xFFFE, bits=24, sub=1)
    v.append(("wav_extensible_pcm", b, pcm_line(at, 600, 100, 44100, 24, "little")))
    v.append(("wav_extensible_float", wav(600, encoding=0xFFFE, bits=24, sub=3)[0], "unsupported_encoding"))
    v.append(("wav_float", wav(400, encoding=3)[0], "unsupported_encoding"))
    v.append(("wav_mono", wav(400, channels=1)[0], "unsupported_channels"))
    v.append(("wav_8_bits", wav(400, bits=8)[0], "unsupported_depth"))
    # a length not known when the head was written: to the file's end, its last whole frame
    b, at = wav(0xFFFFFFFF)
    v.append(("wav_open_ended", b + bytes(403), pcm_line(at, 403, 100, 44100, 16, "little")))
    v.append(("wav_open_ended_with_nothing", b, "empty"))
    # one byte less is a length, which the file does not hold
    b, at = wav(0xFFFFFFFE)
    v.append(("wav_longest_length_said", b, pcm_line(at, 0xFFFFFFFE, 0xFFFFFFFE // 4, 44100, 16, "little")))
    v.append(("wav_less_than_a_frame", wav(3)[0], "empty"))
    v.append(("wav_data_before_fmt", b"RIFF\x00\x00\x00\x00WAVEdata\x10\x00\x00\x00", "incomplete"))
    v.append(("wav_ends_before_data", wav(400)[0][:36], "incomplete"))
    v.append(("wav_fmt_too_short", b"RIFF\x00\x00\x00\x00WAVEfmt \x0e\x00\x00\x00" + bytes(14), "not_wav"))
    v.append(("riff_not_wave", b"RIFF\x00\x00\x00\x00AVI ", "not_wav"))
    v.append(("riff_shorter_than_its_head", b"RIFF\x00\x00", "not_wav"))

    # AIFF
    b, at = aiff(4000)
    v.append(("aiff_plain_16", b, pcm_line(at, 4000, 1000, 44100, 16, "big")))
    b, at = aiff(6000, skip=4, bits=24, rate=96000)
    v.append(("aiff_offset_in_ssnd_24", b, pcm_line(at, 6000, 1000, 96000, 24, "big")))
    b, at = aiff(400, frames=5000, between=b"NAME\x00\x00\x00\x05abcde\x00")
    v.append(("aiff_comm_says_more_than_ssnd_holds", b, pcm_line(at, 400, 100, 44100, 16, "big")))
    b, at = aiff(4001)
    v.append(("aiff_odd_byte_past_the_last_frame", b, pcm_line(at, 4001, 1000, 44100, 16, "big")))
    for c, order in ((b"NONE", "big"), (b"twos", "big"), (b"sowt", "little")):
        b, at = aiff(400, compression=c, frames=100)
        v.append((f"aifc_{c.decode()}", b, pcm_line(at, 400, 100, 44100, 16, order)))
    v.append(("aifc_fl32", aiff(400, compression=b"fl32")[0], "unsupported_encoding"))
    v.append(("aiff_mono", aiff(400, channels=1)[0], "unsupported_channels"))
    v.append(("aiff_8_bits", aiff(400, bits=8)[0], "unsupported_depth"))
    v.append(("aiff_less_than_a_frame", aiff(3)[0], "empty"))
    v.append(("aiff_ends_before_ssnd", aiff(400)[0][:38], "incomplete"))
    half = bytearray(extended(44100))
    half[2:10] = struct.pack(">Q", struct.unpack(">Q", bytes(half[2:10]))[0] | 1 << (63 - 16))
    v.append(("aiff_rate_not_whole", aiff(400, rate_bytes=bytes(half))[0], "unsupported_rate"))
    v.append(("form_8svx", b"FORM\x00\x00\x00\x008SVX", "not_aiff"))
    v.append(("aiff_ssnd_offset_past_its_end", form().b + struct.pack(">4sI", b"COMM", 18) + comm() + b"SSND" + struct.pack(">III", 8, 4, 0), "not_aiff"))

    # FLAC
    def flac(*blocks_) -> tuple[bytes, int]:
        b = b"fLaC" + b"".join(blocks_)
        return b, len(b)

    b, at = flac(block(0, streaminfo()), block(1, bytes(8), last=True))
    v.append(("flac_plain_16", b, flac_line(at, 1000, 44100, 16, 4096, 4096)))
    # behind an ID3v2 tag, as some taggers leave it, with a footer and without
    for name, footer in (("tag", False), ("tag_with_a_footer", True)):
        front = id3v2(4, bytes(300), footer=footer)
        v.append((f"flac_behind_a_{name}", front + b, flac_line(len(front) + at, 1000, 44100, 16, 4096, 4096)))
    v.append(("flac_behind_a_tag_of_a_length_not_syncsafe", b"ID3\x04\x00\x00\x00\x00\x00\x80" + bytes(128) + b, "not_mp3"))
    b, at = flac(block(0, streaminfo(min_block=1152, max_block=4608, rate=96000, bits=24, total=5_000_000_000), last=True))
    v.append(("flac_24_past_32_bits_of_frames", b, flac_line(at, 5_000_000_000, 96000, 24, 1152, 4608)))
    b, at = flac(block(0, streaminfo(max_block=16384)), block(4, b"comments", last=False), block(1, b"", last=True))
    v.append(("flac_largest_block_taken", b, flac_line(at, 1000, 44100, 16, 4096, 16384)))
    v.append(("flac_no_length", flac(block(0, streaminfo(total=0), last=True))[0], "incomplete"))
    v.append(("flac_no_length_no_rate", flac(block(0, streaminfo(total=0, rate=0), last=True))[0], "not_flac"))
    v.append(("flac_block_too_large", flac(block(0, streaminfo(max_block=16385), last=True))[0], "unsupported_block"))
    v.append(("flac_block_too_small", flac(block(0, streaminfo(max_block=15), last=True))[0], "unsupported_block"))
    v.append(("flac_mono", flac(block(0, streaminfo(channels=1), last=True))[0], "unsupported_channels"))
    v.append(("flac_20_bits", flac(block(0, streaminfo(bits=20), last=True))[0], "unsupported_depth"))
    v.append(("flac_block_kind_127", flac(block(0, streaminfo()), block(127, b"", last=True))[0], "not_flac"))
    v.append(("flac_no_streaminfo", flac(block(1, bytes(4), last=True))[0], "not_flac"))
    v.append(("flac_ends_before_its_last_block", flac(block(0, streaminfo()))[0], "not_flac"))

    # MP3
    def mp3(tag: bytes, *frames_) -> tuple[bytes, int]:
        return tag + b"".join(frames_), len(tag)

    audio_frame = frame_header() + bytes(413)
    _, rate, nbytes, _ = frame_facts()
    b, at = mp3(id3v2(3, id3_frame(3, b"TIT2", b"\x00a title")), xing_frame(100, lame=(576, 1000)), audio_frame)
    v.append(("mp3_id3_xing_lame", b, mp3_line(at + nbytes, 100 * 1152 - 576 - 1000, 44100, 576 + DECODER_DELAY)))
    b, at = mp3(id3v2(4, b"", footer=True), xing_frame(10, flags=1 | 2 | 4 | 8, lame=(1105, 288)), audio_frame)
    v.append(("mp3_id3_footer_every_xing_field", b, mp3_line(at + nbytes, 10 * 1152 - 1105 - 288, 44100, 1105 + DECODER_DELAY)))
    b, at = mp3(b"", xing_frame(50, word=b"Info"), audio_frame)
    v.append(("mp3_info_tag_no_lame", b, mp3_line(nbytes, 50 * 1152, 44100, DECODER_DELAY)))
    m2 = dict(mpeg1=False, kbps_index=8, rate_index=0, padding=1, mono=True)
    _, rate2, nbytes2, _ = frame_facts(**m2)
    b, at = mp3(b"", xing_frame(20, lame=(576, 0), **m2))
    v.append(("mp3_mpeg2_mono", b, mp3_line(nbytes2, 20 * 576 - 576, rate2, 576 + DECODER_DELAY)))
    v.append(("mp3_no_encoder_tag", mp3(b"", audio_frame, audio_frame)[0], mp3_line(0, 2 * 1152 - DECODER_DELAY, 44100, DECODER_DELAY)))
    one = frame_header(**m2) + bytes(nbytes2 - 4)
    v.append(("mp3_mpeg2_mono_no_tag", one * 3, mp3_line(0, 3 * 576 - DECODER_DELAY, rate2, DECODER_DELAY)))
    vbri = one[:36] + b"VBRI" + one[40:]
    v.append(("mp3_mpeg2_mono_vbri", vbri + one * 3, mp3_line(nbytes2, 3 * 576 - DECODER_DELAY, rate2, DECODER_DELAY)))
    v.append(("mp3_tag_without_frames", mp3(b"", xing_frame(0, flags=2))[0], "empty"))
    v.append(("mp3_tag_without_frames_counted", mp3(b"", xing_frame(0, flags=2), audio_frame, audio_frame, audio_frame, b"TAG" + bytes(125))[0], mp3_line(nbytes, 3 * 1152 - DECODER_DELAY, 44100, DECODER_DELAY)))
    v.append(("mp3_one_frame_alone", mp3(b"", audio_frame)[0], "not_mp3"))
    v.append(("mp3_no_audio", mp3(b"", xing_frame(1, lame=(1000, 152)))[0], "empty"))
    # what a tagger leaves between its tag and the first frame: zeros, or a stray frame's header
    for name, junk in (("zeros", bytes(700)), ("a_stray_header", b"\x01\x02" + frame_header() + b"\x55" * 600)):
        front = id3v2(3, b"") + junk
        v.append((f"mp3_id3_then_{name}", front + xing_frame(100) + audio_frame, mp3_line(len(front) + nbytes, 100 * 1152, 44100, DECODER_DELAY)))
        v.append((f"mp3_id3_then_{name}_no_tag", front + audio_frame * 2, mp3_line(len(front), 2 * 1152 - DECODER_DELAY, 44100, DECODER_DELAY)))
    v.append(("mp3_id3_then_no_frame", id3v2(3, b"") + b"not a frame", "not_mp3"))
    v.append(("mp3_layer_2", frame_header()[:1] + b"\xfd" + frame_header()[2:] + bytes(500), "not_mp3"))
    v.append(("mp3_tag_length_not_syncsafe", b"ID3\x03\x00\x00\x00\x00\x80\x00" + bytes(20), "not_mp3"))

    # the choice
    v.append(("ogg", b"OggS" + bytes(24), "unknown_format"))
    v.append(("three_bytes", b"ID3", "unknown_format"))
    return v


# ---- regions.txt


def ape(body: bytes, header: bool) -> bytes:
    """An APE tag: its footer says the items and itself, and by a flag that a header of 32
    bytes more stands before them."""
    size = len(body) + 32
    flags = (1 << 31) if header else 0

    def end(is_header: bool) -> bytes:
        return b"APETAGEX" + struct.pack("<IIII", 2000, size, 1, flags | ((1 << 29) if is_header else 0)) + bytes(8)

    return (end(True) if header else b"") + body + end(False)


def regions() -> list[tuple[str, bytes, int, int]]:
    """An MP3's and a FLAC's audio is the same bytes whatever tags stand before and after it."""
    v = []
    frames = b"".join(frame_header() + bytes([7 * i & 0xFF]) * (frame_facts()[2] - 4) for i in range(3))
    audio = frames
    # the encoder's frame is none of it: whoever writes a tag writes that frame anew
    says = xing_frame(3)
    v1 = b"TAG" + b"t" * 125
    apes = {"ape": ape(b"item" * 5, True), "ape_no_header": ape(b"item" * 5, False)}
    v2 = id3v2(4, b"", footer=True)
    fronts = {"": b"", "id3_": id3v2(3, id3_frame(3, b"TIT2", b"\x00a title")), "id3_zeros_": id3v2(3, b"") + bytes(700)}
    backs = {"bare": b"", "v1": v1, "v2": v2, "v2_v1": v2 + v1}
    for name, a in apes.items():
        backs |= {name: a, name + "_v1": a + v1, "v2_" + name: v2 + a, "v2_" + name + "_v1": v2 + a + v1}
    for front, f in fronts.items():
        for back, b in backs.items():
            v.append((f"{front}{back}", f + says + audio + b, len(f) + len(says), len(audio)))
    sound = b"\xff\xf8" + bytes(7 * i & 0xFF for i in range(700))
    for front, f in {"": b"", "id3_": fronts["id3_"]}.items():
        head = f + b"fLaC" + block(0, streaminfo(), last=True)
        for back, b in backs.items():
            v.append((f"flac_{front}{back}", head + sound + b, len(head), len(sound)))
    v.append(("flac_id3_v1_twice", head + sound + v1 + v1, len(head), len(sound) + 128))
    v.append(("no_encoder_frame", audio, 0, len(audio)))
    v.append(("no_encoder_frame_v1", audio + v1, 0, len(audio)))
    for name, other in {"another_count": xing_frame(4), "a_delay": xing_frame(3, b"Info", 15, (576, 1000)), "another_bit_rate": xing_frame(3, kbps_index=11)}.items():
        v.append((f"encoder_frame_with_{name}", other + audio, len(other), len(audio)))
    two = id3v2(4, b"") + id3v2(3, id3_frame(3, b"TIT2", b"\x00a title"))
    v.append(("two_id3_in_front", two + says + audio, len(two) + len(says), len(audio)))
    v.append(("two_id3_in_front_no_encoder_frame", two + audio, len(two), len(audio)))
    # each is taken off once, and only at the end the one before it left
    v.append(("v1_twice", audio + v1 + v1, 0, len(audio) + 128))
    v.append(("ape_after_v1", audio + v1 + apes["ape"], 0, len(audio) + 128))
    v.append(("v2_after_ape", audio + apes["ape"] + v2, 0, len(audio) + len(apes["ape"])))
    # a length that would leave no audio, or that is none, is no tag's
    whole = len(audio) + 32
    far = b"APETAGEX" + struct.pack("<IIII", 2000, whole + 1, 1, 0) + bytes(8)
    v.append(("ape_past_the_first_frame", audio + far, 0, whole))
    v.append(("ape_of_all_there_is", audio + b"APETAGEX" + struct.pack("<IIII", 2000, whole, 1, 0) + bytes(8), 0, whole))
    v.append(("ape_shorter_than_its_footer", audio + b"APETAGEX" + struct.pack("<IIII", 2000, 31, 1, 0) + bytes(8), 0, whole))
    v.append(("ape_header_past_the_first_frame", audio + b"APETAGEX" + struct.pack("<IIII", 2000, whole, 1, 1 << 31) + bytes(8), 0, whole))
    v.append(("v2_past_the_first_frame", audio + b"3DI\x04\x00\x10" + syncsafe(len(audio)), 0, len(audio) + 10))
    v.append(("v2_length_not_syncsafe", audio + b"3DI\x04\x00\x10\x00\x00\x00\x80", 0, len(audio) + 10))
    return v


# ---- pictures.txt


def jpeg(n: int, seed: int) -> bytes:
    return bytes((seed + 7 * i) & 0xFF for i in range(n))


def apic(major: int, kind: int, data: bytes, mime=b"image/jpeg", description=b"") -> tuple[bytes, int]:
    """An APIC (or 2.2 PIC) body and where its picture begins in it."""
    if major == 2:
        head = b"\x00" + (b"JPG" if mime == b"image/jpeg" else b"PNG") + bytes([kind]) + description + b"\x00"
    else:
        head = b"\x00" + mime + b"\x00" + bytes([kind]) + description + b"\x00"
    return head + data, len(head)


def tag_with(major: int, frames: list[tuple], flags=0) -> tuple[bytes, dict]:
    """An ID3v2 tag of frames (id, body, picture's offset in the body or None, and
    optionally the frame's two flag bytes); where each picture lands, from the tag's start."""
    out = b""
    places = {}
    head = 10
    for i, (fid, body, pic, *frame_flags) in enumerate(frames):
        f = id3_frame(major, fid, body, *frame_flags)
        if pic is not None:
            places[i] = head + len(out) + (len(f) - len(body)) + pic
        out += f
    return id3v2(major, out, flags=flags), places


def pictures() -> list[tuple[str, int, int, bytes, str, str]]:
    v = []
    room = 64

    def whole(name, b, expected, room_=room):
        v.append((name, room_, len(b), b, expected, expected))

    # FLAC
    a_body, a_at = flac_picture(0, b"image/jpeg", jpeg(5, 1))
    f_body, f_at = flac_picture(3, b"image/jpeg", jpeg(6, 2), description=b"front")
    head = b"fLaC" + block(0, streaminfo())
    b = head + block(6, a_body) + block(6, f_body) + block(1, b"", last=True)
    front = len(head) + 4 + len(a_body) + 4 + f_at
    whole("flac_front_over_one_before", b, f"jpeg={front}+6")
    k_body, k_at = flac_picture(4, b"image/jpeg", jpeg(7, 3))
    b = head + block(6, k_body, last=True)
    whole("flac_back_cover_alone", b, f"jpeg={len(head) + 4 + k_at}+7")
    behind = id3v2(4, bytes(40))
    whole("flac_behind_a_tag", behind + head + block(6, k_body, last=True), f"jpeg={len(behind) + len(head) + 4 + k_at}+7")
    p_body, _ = flac_picture(3, b"image/png", jpeg(6, 4))
    j_body, j_at = flac_picture(0, b"image/jpeg", jpeg(5, 5))
    b = head + block(6, p_body) + block(6, j_body, last=True)
    whole("flac_png_passed_over", b, f"jpeg={len(head) + 4 + len(p_body) + 4 + j_at}+5")
    big, _ = flac_picture(3, b"image/jpeg", jpeg(10, 6))
    whole("flac_too_large_for_room", head + block(6, big, last=True), "none", room_=9)
    whole("flac_none", head + block(1, b"", last=True), "none")

    # MP3: the tag at the start, then the encoder's frame
    enc = xing_frame(100)
    b0, b0_at = apic(3, 0, jpeg(5, 7))
    b3, b3_at = apic(3, 3, jpeg(6, 8))
    t, places = tag_with(3, [(b"TIT2", b"\x00a title", None), (b"APIC", b0, b0_at), (b"APIC", b3, b3_at)])
    whole("mp3_v23_front_over_one_before", t + enc, f"jpeg={places[2]}+6")
    p, p_at = apic(2, 3, jpeg(9, 9))
    t, places = tag_with(2, [(b"TT2", b"\x00title", None), (b"PIC", p, p_at)])
    whole("mp3_v22_pic", t + enc, f"jpeg={places[1]}+9")
    q, q_at = apic(4, 3, jpeg(200, 10))
    t, places = tag_with(4, [(b"APIC", q, q_at)])
    whole("mp3_v24_syncsafe_frame_size", t + enc, f"jpeg={places[0]}+200", room_=256)
    u, u_at = apic(3, 3, jpeg(6, 11))
    t, _ = tag_with(3, [(b"APIC", u, u_at)], flags=0x80)
    whole("mp3_unsynchronised_tag_passed_over", t + enc, "none")
    # a UTF-16 description: encoding 1, a byte-order mark, its zeros in pairs
    w =b"\x01" + b"image/jpeg\x00" + b"\x03" + b"\xff\xfeA\x00\x00\x00" + jpeg(6, 12)
    t, places = tag_with(3, [(b"APIC", w, 1 + 11 + 1 + 6)])
    whole("mp3_utf16_description", t + enc, f"jpeg={places[0]}+6")
    many = [(b"TXXX", b"\x00", None)] * 256 + [(b"APIC", b3, b3_at)]
    t, _ = tag_with(3, many)
    whole("mp3_picture_past_the_frames_looked_at", t + enc, "none")
    # a frame whose body does not lie as its own bytes (2.4: unsynchronised 0x02 in its
    # second flag byte; 2.3: compressed 0x80) is passed over, and a plain one after it found
    x, x_at = apic(4, 3, jpeg(6, 16))
    t, _ = tag_with(4, [(b"APIC", x, x_at, b"\x00\x02")])
    whole("mp3_v24_unsynchronised_frame_passed_over", t + enc, "none")
    c, c_at = apic(3, 3, jpeg(6, 17))
    o, o_at = apic(3, 0, jpeg(7, 18))
    t, places = tag_with(3, [(b"APIC", c, c_at, b"\x00\x80"), (b"APIC", o, o_at)])
    whole("mp3_v23_compressed_front_passed_over_plain_after_found", t + enc, f"jpeg={places[1]}+7")

    # WAV: the tag in a chunk after the audio
    s, s_at = apic(3, 3, jpeg(6, 13))
    t, places = tag_with(3, [(b"APIC", s, s_at)])
    f = riff()
    f.chunk(b"fmt ", fmt(), "<")
    f.chunk(b"data", jpeg(16, 99), "<")
    held = len(f.b)
    tag_at = f.chunk(b"id3 ", t, "<")
    v.append(("wav_tag_after_the_audio", room, held, bytes(f.b), "wait", f"jpeg={tag_at + places[0]}+6"))
    f = riff()
    f.chunk(b"fmt ", fmt(), "<")
    f.chunk(b"data", jpeg(16, 99), "<")
    whole("wav_none", bytes(f.b), "none")
    # a front cover found while its bytes are not held: it waits, then is copied
    long_, long_at = apic(3, 3, jpeg(300, 14))
    t, places = tag_with(3, [(b"APIC", long_, long_at)])
    f = riff()
    f.chunk(b"fmt ", fmt(), "<")
    f.chunk(b"data", jpeg(16, 98), "<")
    tag_at = f.chunk(b"ID3 ", t, "<")
    body_at = tag_at + 10 + 10
    v.append(("wav_picture_found_before_its_bytes", 512, body_at + 256 + 4, bytes(f.b), "wait", f"jpeg={tag_at + places[0]}+300"))

    # AIFF and AIFF-C
    s, s_at = apic(3, 3, jpeg(6, 15))
    t, places = tag_with(3, [(b"APIC", s, s_at)])
    f = form()
    f.chunk(b"COMM", comm(), ">")
    f.add(b"SSND" + struct.pack(">III", 8 + 16, 0, 0) + jpeg(16, 97))
    tag_at = f.chunk(b"ID3 ", t, ">")
    whole("aiff_tag", bytes(f.b), f"jpeg={tag_at + places[0]}+6")
    f = form(b"AIFC")
    f.chunk(b"COMM", comm(compression=b"sowt"), ">")
    f.add(b"SSND" + struct.pack(">III", 8 + 16, 0, 0) + jpeg(16, 96))
    tag_at = f.chunk(b"ID3 ", t, ">")
    whole("aifc_sowt_tag", bytes(f.b), f"jpeg={tag_at + places[0]}+6")
    return v


def main() -> None:
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "headers.txt"), "w") as f:
        f.write("# A file's first bytes and what its header reader gives. docs/spec/audio.md.\n")
        f.write("# Made by tools/audio_vectors.py, from that text and apart from the Zig code; every byte made up.\n")
        f.write("# name file(hex) expected\n")
        f.write("# expected: a refusal's word, or the header, with no spaces:\n")
        f.write("#   pcm:offset=,bytes=,frames=,rate=,depth=,order=   (a WAV's or an AIFF's)\n")
        f.write("#   flac:offset=,frames=,rate=,depth=,min=,max=\n")
        f.write("#   mp3:offset=,frames=,rate=,skip=\n")
        for name, b, expected in headers():
            f.write(f"{name} {b.hex()} {expected}\n")
    with open(os.path.join(out, "regions.txt"), "w") as f:
        f.write("# An MP3 or a FLAC and where its audio lies: the region its audio key is made of. docs/spec/library.md, 1.\n")
        f.write("# Made by tools/audio_vectors.py, from that text and apart from the Zig code; every byte made up.\n")
        f.write("# name file(hex) offset length\n")
        for name, b, offset, length in regions():
            f.write(f"{name} {b.hex()} {offset} {length}\n")
    with open(os.path.join(out, "pictures.txt"), "w") as f:
        f.write("# A file and the JPEG embedded in it. docs/spec/audio.md.\n")
        f.write("# Made by tools/audio_vectors.py, from that text and apart from the Zig code; every byte made up.\n")
        f.write("# name room held file(hex) at_held whole\n")
        f.write("# The find, given `room` bytes to copy into, is stepped over a source holding the file's\n")
        f.write("# first `held` bytes (a read past them fails), giving `at_held`; a fresh find over the\n")
        f.write("# whole file gives `whole`, and so does the first find stepped on when `at_held` is wait.\n")
        f.write("# jpeg=<offset>+<len> is the bytes at that place in the file; none; wait.\n")
        for name, room, held, b, at_held, whole in pictures():
            f.write(f"{name} {room} {held} {b.hex()} {at_held} {whole}\n")


if __name__ == "__main__":
    main()
