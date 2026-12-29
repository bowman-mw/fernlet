#!/usr/bin/env python3
"""Self-test for build_edition.py: the two edition files of one run, and the files they list.

    python3 Scripts/map-store/edition_selftest.py                  exit 0 when every check passes
    python3 Scripts/map-store/edition_selftest.py --write DIR      writes the made-up edition and its packs, for check_maps.swift

Builds an edition from made-up packs with a made-up key: `os.urandom` hands out a fixed row of bytes here, so every run
writes the same files, and nothing here is or ever was a real key. The first file is held to what build_edition.py wrote
before there was a second one (V1_SHA256, FILES_SHA256: made by the script as it was on 2026-12-28), because every app
built before the land files reads it. Needs the `cryptography` package.
"""
import contextlib, hashlib, io, os, struct, sys, tempfile
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_edition as builder  # noqa: E402

PART = 1000
WORLD = {"n080w250-10": bytes(range(256)) * 9, "n090e010-10": b"Fernlet" * 100, "s040w360-10": b"\1" * PART}
LAND = {"n080w250-10": b"land" * 700, "n070w200-10": b"no World region here" * 3}
V1_SHA256 = "e7f070145632bb23585700082d0f6a618b4030df9b66639ed0dc2ea00687528e"
FILES_SHA256 = "fdb005f9809c881ee1e5d6ade142debc259e32ffbb04bdbe94143e4010453d75"
FAILURES, PASSES = [], [0]


def check(condition, label):
    if condition:
        PASSES[0] += 1
    else:
        FAILURES.append(label)
        print("FAIL: " + label)


def made_up(seed=b"a made-up row of bytes"):
    """What stands in for `os.urandom`: the same bytes on every run."""
    turn = [0]

    def give(count):
        turn[0] += 1
        return hashlib.shake_256(seed + struct.pack("<I", turn[0])).digest(count)
    return give


def run(work, packs, name="out", number=7):
    """Runs the script on `packs` ({layer: {square: bytes}}); the folder it wrote."""
    root, out = os.path.join(work, name + "-packs"), os.path.join(work, name)
    for layer, squares in packs.items():
        os.makedirs(os.path.join(root, layer))
        for square, data in squares.items():
            with open(os.path.join(root, layer, square + ".pack"), "wb") as fh:
                fh.write(data)
    was, random = sys.argv, os.urandom
    sys.argv = ["build_edition.py", "--packs", root, "--number", str(number), "--out", out, "--part-bytes", str(PART)]
    os.urandom = made_up()
    try:
        with contextlib.redirect_stdout(io.StringIO()):
            builder.main()
    finally:
        sys.argv, os.urandom = was, random
    return out


def read(path):
    with open(path, "rb") as fh:
        return fh.read()


def rows(data):
    """An edition file's head and its rows, by the layout in build_edition.py's docstring."""
    count = struct.unpack_from("<I", data, 60)[0]
    check(data[:4] == b"FME1" and len(data) == 64 + 26 * count, "an edition file is as long as its count says")
    return data[:60], [data[64 + 26 * i:90 + 26 * i] for i in range(count)]


def hosted(out):
    """The files for the host, by name."""
    (folder,) = os.listdir(os.path.join(out, "public"))
    root = os.path.join(out, "public", folder)
    return {name: read(os.path.join(root, name)) for name in os.listdir(root)}


def digest_of(files):
    whole = hashlib.sha256()
    for name in sorted(files):
        whole.update(name.encode() + files[name])
    return whole.hexdigest()


def open_square(head, row, files):
    """A row's square, put together from the host's files as a phone does it; None when a file is missing."""
    number, size, key = *struct.unpack_from("<II", head, 4), head[28:60]
    layer, south, west, side, length, checksum = struct.unpack("<BhhBI16s", row)
    ident, parts, whole = f"{layer}/{south}/{west}/{side}", -(-length // size), b""
    for part in range(parts):
        sealed = files.get(builder.mac(key, f"{builder.NAME_PURPOSE}|{ident}|{part}").hex()[:32])
        if sealed is None:
            return None
        bound = f"{builder.FILE_PURPOSE}|{number}|{ident}|{part}|{parts}".encode()
        whole += AESGCM(builder.mac(key, f"{builder.KEY_PURPOSE}|{ident}|{part}")).decrypt(sealed[:12], sealed[12:], bound)
    whole = whole[:length]
    return whole if hashlib.sha256(whole).digest()[:16] == checksum else None


def main(work):
    alone = run(work, {"world": WORLD}, "alone")
    both = run(work, {"world": WORLD, "land": LAND}, "both")
    first, second = read(os.path.join(both, "edition-v1.bin")), read(os.path.join(both, "edition-v2.bin"))
    check(sorted(os.listdir(both)) == ["edition-v1.bin", "edition-v2.bin", "public"], "one run writes two edition files and the host's folder")
    check(hashlib.sha256(first).hexdigest() == V1_SHA256, "edition-v1.bin is byte for byte what the script wrote before there were land files")
    check(read(os.path.join(alone, "edition-v1.bin")) == first, "land files beside the World change nothing in edition-v1.bin")
    check(digest_of(hosted(alone)) == FILES_SHA256, "the World's files are byte for byte what the script wrote before")
    (head, old), (other, new) = rows(first), rows(second)
    check(head == other, "both have one number, part size, folder and key")
    check({row[0] for row in old} == {2} and len(old) == len(WORLD), "edition-v1.bin lists the World alone")
    check(new[:len(old)] == old and [row[0] for row in new[len(old):]] == [3] * len(LAND), "edition-v2.bin lists the same World rows, then the land")
    check(read(os.path.join(alone, "edition-v2.bin")) == first, "with no land files the two are the same")
    files = hosted(both)
    check([open_square(head, row, files) for row in new] == [WORLD[k] for k in sorted(WORLD)] + [LAND[k] for k in sorted(LAND)], "every square of edition-v2.bin opens from the files")
    check(len(files) == sum(-(-struct.unpack_from("<I", row, 6)[0] // PART) for row in new), "and there is no other file")
    check({len(data) for data in files.values()} == {PART + 28}, "every file is the same size, whatever it holds")
    check(all(os.stat(os.path.join(both, name)).st_mode & 0o077 == 0 for name in ("edition-v1.bin", "edition-v2.bin")), "nobody else can read the files that hold the key")
    print("edition self-test: %d passed, %d failed" % (PASSES[0], len(FAILURES)))
    return 1 if FAILURES else 0


if __name__ == "__main__":
    if sys.argv[1:2] == ["--write"]:
        run(sys.argv[2], {"world": WORLD, "land": LAND}, "both")
        sys.exit(0)
    with tempfile.TemporaryDirectory(prefix="edition-selftest-") as folder:
        sys.exit(main(folder))
