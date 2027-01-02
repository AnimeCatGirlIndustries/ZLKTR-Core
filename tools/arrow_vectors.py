"""Vectors for src/arrow.zig, and its own files shown to other readers.

    uv run --with pyarrow --with polars python tools/arrow_vectors.py make > src/testdata/arrow.txt
    uv run --with pyarrow --with polars python tools/arrow_vectors.py check src/testdata/arrow_written.txt

`make` writes files with pyarrow: the samples that src/arrow.zig's tests expect, and files that
are not of docs/spec/store.md's profile. `check` reads the files that src/arrow.zig wrote, with
pyarrow's whole validation and with Polars, and compares every value.
"""
import io
import sys

import pyarrow as pa

TITLES = ["Straße", "", None, "音楽", "a longer title, of more than eight bytes"]
PATHS = [b"/a.wav", b"/H\xffuse/b.mp3", b""]
FIELDS = [("uid", pa.uint64(), False), ("small", pa.uint8(), True), ("middle", pa.uint16(), False),
          ("large", pa.uint32(), True), ("title", pa.string(), True), ("path", pa.binary(), False)]


def values(rows):
    return {
        "uid": [(0xFEDCBA9876543210 - n * 0x010101010101) % 2**64 for n in range(rows)],
        "small": [None if n % 3 == 1 else n * 37 % 256 for n in range(rows)],
        "middle": [65535 - n for n in range(rows)],
        "large": [None if n % 9 == 8 else n * 100003 for n in range(rows)],
        "title": [TITLES[n % len(TITLES)] for n in range(rows)],
        "path": [PATHS[n % len(PATHS)] for n in range(rows)],
    }


def file(rows, form="sample 1", fields=FIELDS, batches=1, compression=None, **change):
    have = values(rows) | {"more": ["x"] * rows}
    schema = pa.schema([pa.field(n, t, nullable=a) for n, t, a in fields], metadata=None if form is None else {"zlktr": form, "else": "1"})
    arrays = []
    for name, kind, _ in fields:
        if pa.types.is_dictionary(kind):
            arrays.append(pa.array(have[name], kind.value_type).dictionary_encode())
        elif pa.types.is_list(kind):
            arrays.append(pa.array([[1]] * rows, kind))
        else:
            arrays.append(pa.array(have[name], kind))
    out = io.BytesIO()
    with pa.ipc.new_file(out, schema, options=pa.ipc.IpcWriteOptions(compression=compression)) as w:
        for _ in range(batches):
            w.write_batch(pa.record_batch(arrays, schema=schema))
    return out.getvalue()


def swap(name, kind):
    return [(n, kind if n == name else t, a) for n, t, a in FIELDS]


def make():
    print("# Arrow files made by pyarrow: tools/arrow_vectors.py make. `another...` is not of the")
    print("# profile, and refused. The others hold the samples of src/arrow.zig's tests.")
    print("# name rows hex")
    have = {
        "none 0": file(0), "one 1": file(1), "nine 9": file(9), "many 70": file(70),
        "reordered 9": file(9, fields=[("more", pa.string(), False)] + list(reversed(FIELDS))),
        "another_form 3": file(3, form="sample 2"), "another_no_form 3": file(3, form=None),
        "another_column_missing 3": file(3, fields=FIELDS[1:]),
        "another_width 3": file(3, fields=swap("middle", pa.uint32())),
        "another_signed 3": file(3, fields=swap("large", pa.int32())),
        "another_dictionary 3": file(3, fields=swap("title", pa.dictionary(pa.int32(), pa.string()))),
        "another_nested 3": file(3, fields=swap("small", pa.list_(pa.uint8()))),
        "another_two_batches 3": file(3, batches=2),
        "another_compressed 200": file(200, compression="zstd"),
    }
    for name, data in have.items():
        print(name, data.hex())


def check(path):
    import polars as pl

    for line in open(path):
        if line.startswith("#"):
            continue
        rows, data = line.split()
        data = bytes.fromhex(data)
        with pa.ipc.open_file(io.BytesIO(data)) as r:
            assert r.num_record_batches == 1 and r.schema.metadata == {b"zlktr": b"sample 1"}
            assert r.schema.remove_metadata() == pa.schema([pa.field(n, t, nullable=a) for n, t, a in FIELDS])
            table = r.read_all()
        table.validate(full=True)
        assert table.to_pydict() == values(int(rows))
        with pa.ipc.open_stream(io.BytesIO(data[8:])) as r:
            assert r.read_all().equals(table)
        assert pl.read_ipc(io.BytesIO(data)).to_dict(as_series=False) == values(int(rows))
        print(rows, "rows:", len(data), "bytes, read alike")


if sys.argv[1] == "make":
    make()
else:
    check(sys.argv[2])
