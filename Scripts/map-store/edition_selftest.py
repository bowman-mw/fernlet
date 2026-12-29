#!/usr/bin/env python3
"""Self-test for build_edition.py: the edition files of a run, the World's and the topographic one, and the files they list.

    python3 Scripts/map-store/edition_selftest.py                  exit 0 when every check passes
    python3 Scripts/map-store/edition_selftest.py --write DIR      writes the made-up editions and their packs, for check_maps.swift
    python3 Scripts/map-store/edition_selftest.py --write-sample   writes Tests/TestData/Topo-Sample-Edition.json again

Builds an edition from made-up packs with a made-up key: `os.urandom` hands out a fixed row of bytes here, so every run
writes the same files, and nothing here is or ever was a real key. The first file is held to what build_edition.py wrote
before there was a second one (V1_SHA256, FILES_SHA256: made by the script as it was on 2026-12-28), because every app
built before the land files reads it. The second and the land files are held to the script as it was before topographic
editions (V2_SHA256, ALL_FILES_SHA256: commit 387f26cbc). The sample is a whole topographic edition with a made-up key,
which MapStoreTopoEditionTests opens with the app's reader. Needs the `cryptography` package.
"""
import base64, contextlib, hashlib, hmac, io, json, os, struct, sys, tempfile, zlib
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_edition as builder  # noqa: E402
import read_topo_square as topo  # noqa: E402

PART = 1000
WORLD = {"n080w250-10": bytes(range(256)) * 9, "n090e010-10": b"Fernlet" * 100, "s040w360-10": b"\1" * PART}
LAND = {"n080w250-10": b"land" * 700, "n070w200-10": b"no World region here" * 3}
V1_SHA256 = "e7f070145632bb23585700082d0f6a618b4030df9b66639ed0dc2ea00687528e"
FILES_SHA256 = "fdb005f9809c881ee1e5d6ade142debc259e32ffbb04bdbe94143e4010453d75"
V2_SHA256 = "7c7db61071dfb19a2fe57a6b17cef2dc078a052a31f2f4041827dce5cb700e3b"
ALL_FILES_SHA256 = "3c4bba68b4ab885189a6cc3cff943a550ee77516c2dd783ffc9acb28d1a75d5e"
TEST_DATA = os.path.join(HERE, "..", "..", "Tests", "TestData")
SAMPLE = os.path.join(TEST_DATA, "Topo-Sample-Edition.json")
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


def run(work, packs, name="out", number=7, flags=(), seed=b"a made-up row of bytes"):
    """Runs the script on `packs` ({layer: {square: bytes}}); the folder it wrote. `seed` makes the made-up key."""
    root, out = os.path.join(work, name + "-packs"), os.path.join(work, name)
    for layer, squares in packs.items():
        os.makedirs(os.path.join(root, layer))
        for square, data in squares.items():
            with open(os.path.join(root, layer, square + ".pack"), "wb") as fh:
                fh.write(data)
    was, random = sys.argv, os.urandom
    sys.argv = ["build_edition.py", "--packs", root, "--number", str(number), "--out", out, "--part-bytes", str(PART), *flags]
    os.urandom = made_up(seed)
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


def topo_packs():
    """Made-up groups: the reader tests' own sample, one that starts at 172 E and runs past 180, and a single square."""
    with open(os.path.join(TEST_DATA, "Topo-Sample-Group.pack"), "rb") as fh:
        sample = fh.read()
    _, _, start, length = topo.read_group(sample)[0]
    square = sample[start:start + length]
    return {"s008w144-04": sample, "n116e344-64": group(58, 172, 32, [moved(square, *at) for at in ((58, 179), (60, 172), (60, 174))]),
            "n076w216-02": group(38, -108, 1, [moved(square, 38, -108)])}


def moved(square, south, west):
    """The same square with another corner."""
    head = square[:6] + struct.pack("<hh", south, west) + square[10:16]
    return head + struct.pack("<I", zlib.crc32(head + square[20:])) + square[20:]


def group(south, west, side, squares):
    """Squares, already in order, laid into a group (FWT1-Format.md, "FWG1")."""
    at, table = topo.GROUP_HEAD + topo.GROUP_ENTRY * len(squares), b""
    for square in squares:
        table += square[6:10] + struct.pack("<II", at, len(square))
        at += len(square)
    head = topo.GROUP_MAGIC + struct.pack("<BBhhHI", topo.VERSION, side, south, west, len(squares), at)
    return head + struct.pack("<I", zlib.crc32(head + table)) + table + b"".join(squares)


def topo_run(work, name="topo", packs=None, seed=b"another made-up row"):
    return run(work, {"topo": packs or topo_packs()}, name, 3, ("--topo",), seed)


def topo_rows(data):
    """A topographic edition's head, groups and squares, by the layout in build_edition.py's docstring."""
    groups, squares = struct.unpack_from("<II", data, 60)
    end = 68 + 26 * groups + 24 * squares
    check(data[:4] == b"FTE1" and len(data) == end + 32, "a topographic edition is as long as its counts say")
    code = hmac.new(data[28:60], b"fernlet.world.map-store.topo-edition.v1|" + data[:end], hashlib.sha256).digest()
    check(data[end:] == code, "it ends with the keyed code of all before it")
    rows_end = 68 + 26 * groups
    return data[:60], [data[68 + 26 * i:94 + 26 * i] for i in range(groups)], [data[rows_end + 24 * i:rows_end + 24 + 24 * i] for i in range(squares)]


def refused(work, name, packs, why, label):
    """Whether --topo stops at `packs`, saying `why`, and leaves no edition file."""
    try:
        topo_run(work, name, packs)
        check(False, label)
    except SystemExit as stop:
        check(why in str(stop) and not os.path.exists(os.path.join(work, name, "edition-topo-v1.bin")), label)


def test_topo(work, world):
    packs = topo_packs()
    out = topo_run(work)
    check(sorted(os.listdir(out)) == ["edition-topo-v1.bin", "public"], "a topographic run writes one edition file and the host's folder")
    check(os.stat(os.path.join(out, "edition-topo-v1.bin")).st_mode & 0o077 == 0, "nobody else can read the topographic edition file")
    (head, groups, squares), files = topo_rows(read(os.path.join(out, "edition-topo-v1.bin"))), hosted(out)
    first = read(os.path.join(world, "edition-v1.bin"))
    check(head[28:60] != first[28:60] and head[12:28] != first[12:28], "it has its own key and folder")
    check({row[0] for row in groups} == {4} and len(groups) == len(packs), "it lists the topographic layer alone")
    check([open_square(head, row, files) for row in groups] == [packs[k] for k in sorted(packs)], "every group opens from the files")
    check(len(files) == sum(-(-len(data) // PART) for data in packs.values()) and {len(f) for f in files.values()} == {PART + 28},
          "and there is no other file, all of one size")
    waiting = list(squares)
    for name in sorted(packs):
        data, entries = packs[name], topo.read_group(packs[name])
        at = topo.GROUP_HEAD + topo.GROUP_ENTRY * len(entries)
        for south, west, start, length in entries:
            row = struct.unpack("<hhI16s", waiting.pop(0))
            check(row == (south, west, length, hashlib.sha256(data[start:start + length]).digest()[:16]) and at == start,
                  f"{name}: the list gives square {south} {west} its place and its checksum")
            at += length
        check(at == len(data), f"{name}: its squares fill it")
    check(not waiting, "no square is listed outside the groups")
    everything = run(work, {"world": WORLD, "land": LAND, "topo": packs}, "all")
    same = all(read(os.path.join(everything, n)) == read(os.path.join(world, n)) for n in ("edition-v1.bin", "edition-v2.bin"))
    check(same and hosted(everything) == hosted(world), "topographic groups beside them change nothing in a World run")
    try:
        with open(SAMPLE, encoding="utf-8") as fh:
            check(json.load(fh) == sample(out), "the app tests' sample edition is what is built here")
    except OSError:
        check(False, "the app tests' sample edition is there")
    whole = packs["s008w144-04"]
    for name, bad, why, label in (
            ("n000e001-02", whole, "off the globe", "a group off the grid of blocks"), ("n116e344-06", whole, "off the globe", "a side that is no block"),
            ("s204w360-64", whole, "off the globe", "a group past the south pole"), ("s012w144-04", whole, "another one than its name", "a group under another's name"),
            ("s008w144-04", whole[:-1], "length or count", "a group cut short"), ("s008w144-04", whole[:-1] + bytes([whole[-1] ^ 1]), "topo/-8/-144/4", "a group with a damaged square")):
        refused(work, f"bad {label}", {name: bad}, why, f"--topo refuses {label}")
    refused(work, "twice", {**packs, "n076w216-04": group(38, -108, 2, [moved(whole[44:44 + topo.read_group(whole)[0][3]], 38, -108)])},
            "of them different", "--topo refuses a square in two groups")
    refused(work, "nothing", {"topo-is-empty": b""}, "bad pack name", "--topo refuses a name that is no square")


def sample(out):
    """A run's edition file and host files, as the app's tests read them."""
    text = lambda data: base64.b64encode(data).decode("ascii")  # noqa: E731
    return {"note": "Made up by edition_selftest.py --write-sample. The key in it was never a real one.",
            "edition": text(read(os.path.join(out, "edition-topo-v1.bin"))),
            "files": {name: text(data) for name, data in sorted(hosted(out).items())}}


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
    check(hashlib.sha256(second).hexdigest() == V2_SHA256, "edition-v2.bin is byte for byte what the script wrote before topographic editions")
    check(digest_of(files) == ALL_FILES_SHA256, "and so are the World's and the land's files")
    test_topo(work, both)
    print("edition self-test: %d passed, %d failed" % (PASSES[0], len(FAILURES)))
    return 1 if FAILURES else 0


if __name__ == "__main__":
    if sys.argv[1:2] == ["--write"]:
        run(sys.argv[2], {"world": WORLD, "land": LAND}, "both")
        topo_run(sys.argv[2])
        sys.exit(0)
    if sys.argv[1:] == ["--write-sample"]:
        with tempfile.TemporaryDirectory(prefix="edition-sample-") as folder, open(SAMPLE, "w", encoding="utf-8") as fh:
            json.dump(sample(topo_run(folder)), fh, indent=1)
            fh.write("\n")
        sys.exit(0)
    with tempfile.TemporaryDirectory(prefix="edition-selftest-") as folder:
        sys.exit(main(folder))
