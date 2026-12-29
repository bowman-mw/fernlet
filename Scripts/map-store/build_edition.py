#!/usr/bin/env python3
"""Build one edition of the map store: encrypted, same-size files with meaningless names, plus its edition files.

    Scripts/map-store/build_edition.py --packs PACKS --number 2 --out OUT [--part-bytes 500000]
    Scripts/map-store/build_edition.py --topo --packs PACKS --number 1 --out OUT [--part-bytes 500000]

PACKS holds <layer>/<square>.pack, a layer being trails, world or land, a square being <n|s>LLL<e|w>LLL-SS: its south-west corner and side in half degrees
(n092e014-02 = 46 N 7 E, one degree). Writes:
    OUT/public/<edition folder>/<name>   upload these to Cloudflare. They say nothing about what they are.
    OUT/edition-v1.bin                   the key and the list without the land files, for every app built before it knew them
    OUT/edition-v2.bin                   the same key and the whole list
Both edition files go to phones through Apple, together. NEVER upload them to Cloudflare. There are two because an app
refuses a whole list that names a layer it does not know. They have one key, number and folder, so the files on
Cloudflare serve both, and edition-v2.bin starts with the very rows of edition-v1.bin.
A new key is made each time, so every name and every byte differs from the edition before.

An edition file (little-endian): "FME1" | number u32 | part bytes u32 | folder 16 bytes | key 32 bytes | count u32 |
entries sorted: layer u8, south i16, west i16, side u8, length u32, SHA-256[0:16]. south/west/side in half degrees.
Name  = hex(HMAC-SHA256(key, NAME_PURPOSE "|" id "|" part))[0:32]      id = "layer/south/west/side"
Key   = HMAC-SHA256(key, KEY_PURPOSE "|" id "|" part)
File  = nonce(12) | AES-256-GCM(payload zero-padded to part bytes, extra data = FILE_PURPOSE "|number|id|part|parts") | tag(16)
The reader is FernletKit/Sources/WorldMapStore/MapStoreEdition.swift; MapStoreEditionTests and
edition_selftest.py hold the two together.

--topo builds the watch's topographic edition instead, a run of its own with its own key, number and folder, so neither
map makes the other be uploaded again. It reads only PACKS/topo (groups of squares, FWT1-Format.md, "FWG1") and writes
OUT/public/<edition folder>/<name> and OUT/edition-topo-v1.bin. Without --topo that folder is left alone.
Names, keys and sealed files follow the rules above, with layer 4. The list is another format, for two reasons:
a phone wants one square and fetches only the files it lies in, so each square needs a checksum of its own (one for
the whole group would need every file), and a damaged key has to be refused when the list is opened, not at the first
download.
A topographic edition file (little-endian): "FTE1" | number u32 | part bytes u32 | folder 16 bytes | key 32 bytes |
count of groups u32 | count of squares u32 | groups | squares | HMAC-SHA256(key, EDITION_PURPOSE "|" every byte before).
A group is an entry as above: layer 4, the side 2, 4, 8, 16, 32 or 64. It is a block counted from 90 N 180 W, so
the last column's may run past 180 E. A square: south i16, west i16 in WHOLE degrees, length u32, SHA-256[0:16]. The squares come
group by group, in each group as the group's own list has them, so a square's place in its group is not written: the
first starts after that list (20 + 12 bytes a square), each next one where the one before ends, the last at the
group's length. The reader is MapStoreTopoEdition.swift, beside the other.
Needs the `cryptography` package.
"""
import argparse, hashlib, hmac, os, re, struct, sys
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

LAYERS = {"trails": 1, "world": 2, "land": 3}
FIRST_LAYERS = (1, 2)                   # what edition-v1.bin may list, for good: the apps that read it know no other
TOPO_LAYERS = {"topo": 4}               # listed only by a topographic edition, which lists nothing else
MAX_PARTS = 64
MAX_SQUARES = 100_000
MAX_TOPO_SQUARES = 64_800               # one for each square degree
NAME_PURPOSE = "fernlet.world.map-store.file-name.v1"
KEY_PURPOSE = "fernlet.world.map-store.file-key.v1"
FILE_PURPOSE = "fernlet.world.map-store.file.v1"
EDITION_PURPOSE = "fernlet.world.map-store.topo-edition.v1"
NAME = re.compile(r"^([ns])(\d{3})([ew])(\d{3})-(\d{2})\.pack$")


def mac(key, text):
    return hmac.new(key, text.encode(), hashlib.sha256).digest()


def on_globe(code, south, west, side):
    """Whether a square of layer `code` may be listed. In half degrees."""
    if code in TOPO_LAYERS.values():    # a block of the world count's halving; one starting at 172 E may run past 180
        return (side in (2, 4, 8, 16, 32, 64) and -180 <= south <= 180 - side and -360 <= west < 360
                and (180 - south) % side == 0 and (west + 360) % side == 0)
    return side and -180 <= south <= 180 - side and -360 <= west <= 360 - side


def read_packs(root, layers):
    for layer, code in layers.items():
        folder = os.path.join(root, layer)
        for f in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
            m = NAME.match(f)
            if not m:
                sys.exit(f"bad pack name {layer}/{f}")
            south = int(m[2]) * (1 if m[1] == "n" else -1)
            west = int(m[4]) * (1 if m[3] == "e" else -1)
            side = int(m[5])
            if not on_globe(code, south, west, side):
                sys.exit(f"square off the globe {layer}/{f}")
            with open(os.path.join(folder, f), "rb") as fh:
                yield (code, south, west, side), fh.read()


def edition_file(number, part_bytes, folder, key, entries):
    return b"FME1" + struct.pack("<II", number, part_bytes) + folder + key + struct.pack("<I", len(entries)) + b"".join(entries)


def seal_square(square, data, number, part_bytes, key, public):
    """Writes one square's sealed files into `public`. Its row in the list, and how many files it took."""
    layer, south, west, side = square
    parts = -(-len(data) // part_bytes)
    if not 1 <= parts <= MAX_PARTS:
        sys.exit(f"{layer}/{south}/{west}: {len(data)} bytes does not fit 1 to {MAX_PARTS} parts")
    ident = f"{layer}/{south}/{west}/{side}"
    for p in range(parts):
        body = data[p * part_bytes:(p + 1) * part_bytes].ljust(part_bytes, b"\0")
        nonce = os.urandom(12)
        sealed = nonce + AESGCM(mac(key, f"{KEY_PURPOSE}|{ident}|{p}")).encrypt(
            nonce, body, f"{FILE_PURPOSE}|{number}|{ident}|{p}|{parts}".encode())
        path = os.path.join(public, mac(key, f"{NAME_PURPOSE}|{ident}|{p}").hex()[:32])
        with open(path, "xb") as fh:
            fh.write(sealed)
        os.utime(path, (0, 0))
    return struct.pack("<BhhBI16s", layer, south, west, side, len(data), checksum(data)), parts


def checksum(data):
    return hashlib.sha256(data).digest()[:16]


def topo_rows(square, data):
    """The rows of the squares in one group, which is opened first with every square in it: a bad one ends the run."""
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import read_topo_square as topo
    _, south, west, side = square
    try:
        entries = topo.read_group(data)
        if struct.unpack_from("<Bhh", data, 5) != (side // 2, south // 2, west // 2):
            raise topo.Refused("the group is another one than its name says")
        for entry in entries:
            topo.group_square(data, entry)
    except topo.Refused as why:
        sys.exit(f"topo/{south}/{west}/{side}: {why}")
    return [struct.pack("<hhI16s", s, w, length, checksum(data[at:at + length])) for s, w, at, length in entries]


def topo_edition_file(number, part_bytes, folder, key, groups, squares):
    body = (b"FTE1" + struct.pack("<II", number, part_bytes) + folder + key + struct.pack("<II", len(groups), len(squares))
            + b"".join(groups) + b"".join(squares))
    return body + hmac.new(key, EDITION_PURPOSE.encode() + b"|" + body, hashlib.sha256).digest()


def write_secret(path, data):
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as fh:
        fh.write(data)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--packs", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--number", type=int, required=True); ap.add_argument("--part-bytes", type=int, default=500_000)
    ap.add_argument("--topo", action="store_true", help="build the watch's topographic edition, from PACKS/topo alone")
    a = ap.parse_args()
    if os.path.exists(a.out):
        sys.exit(f"{a.out} already exists; an edition is never overwritten")
    key, folder = os.urandom(32), os.urandom(16)
    public = os.path.join(a.out, "public", folder.hex())
    os.makedirs(public)
    entries, squares, files, raw = [], [], 0, 0
    for square, data in read_packs(a.packs, TOPO_LAYERS if a.topo else LAYERS):
        if a.topo:
            squares += topo_rows(square, data)
        row, parts = seal_square(square, data, a.number, a.part_bytes, key, public)
        entries.append(row)
        files += parts; raw += len(data)
    if a.topo:
        places = {row[:4] for row in squares}
        if not entries or len(places) != len(squares) or len(squares) > MAX_TOPO_SQUARES:
            sys.exit(f"{len(entries)} groups with {len(squares)} squares, {len(places)} of them different")
        write_secret(os.path.join(a.out, "edition-topo-v1.bin"),
                     topo_edition_file(a.number, a.part_bytes, folder, key, entries, squares))
        counts = f"{len(entries)} topographic groups with {len(squares)} squares"
    else:
        if len(entries) > MAX_SQUARES:
            sys.exit(f"{len(entries)} squares; an edition lists at most {MAX_SQUARES}")
        first = [row for row in entries if row[0] in FIRST_LAYERS]
        for name, rows in (("edition-v1.bin", first), ("edition-v2.bin", entries)):
            write_secret(os.path.join(a.out, name), edition_file(a.number, a.part_bytes, folder, key, rows))
        counts = f"{len(entries)} squares ({len(first)} without the land files)"
    stored = files * (a.part_bytes + 28)
    print(f"edition {a.number}: {counts}, {files} files, {raw/1e6:.2f} MB of data, {stored/1e6:.2f} MB stored")


if __name__ == "__main__":
    main()
