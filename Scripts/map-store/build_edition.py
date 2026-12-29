#!/usr/bin/env python3
"""Build one edition of the map store: encrypted, same-size files with meaningless names, plus the two edition files.

    Scripts/map-store/build_edition.py --packs PACKS --number 2 --out OUT [--part-bytes 500000]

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
Needs the `cryptography` package.
"""
import argparse, hashlib, hmac, os, re, struct, sys
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

LAYERS = {"trails": 1, "world": 2, "land": 3}
FIRST_LAYERS = (1, 2)                   # what edition-v1.bin may list, for good: the apps that read it know no other
MAX_PARTS = 64
MAX_SQUARES = 100_000
NAME_PURPOSE = "fernlet.world.map-store.file-name.v1"
KEY_PURPOSE = "fernlet.world.map-store.file-key.v1"
FILE_PURPOSE = "fernlet.world.map-store.file.v1"
NAME = re.compile(r"^([ns])(\d{3})([ew])(\d{3})-(\d{2})\.pack$")


def mac(key, text):
    return hmac.new(key, text.encode(), hashlib.sha256).digest()


def read_packs(root):
    for layer, code in LAYERS.items():
        folder = os.path.join(root, layer)
        for f in sorted(os.listdir(folder)) if os.path.isdir(folder) else []:
            m = NAME.match(f)
            if not m:
                sys.exit(f"bad pack name {layer}/{f}")
            south = int(m[2]) * (1 if m[1] == "n" else -1)
            west = int(m[4]) * (1 if m[3] == "e" else -1)
            side = int(m[5])
            if not (side and -180 <= south <= 180 - side and -360 <= west <= 360 - side):
                sys.exit(f"square off the globe {layer}/{f}")
            with open(os.path.join(folder, f), "rb") as fh:
                yield (code, south, west, side), fh.read()


def edition_file(number, part_bytes, folder, key, entries):
    return b"FME1" + struct.pack("<II", number, part_bytes) + folder + key + struct.pack("<I", len(entries)) + b"".join(entries)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--packs", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--number", type=int, required=True); ap.add_argument("--part-bytes", type=int, default=500_000)
    a = ap.parse_args()
    if os.path.exists(a.out):
        sys.exit(f"{a.out} already exists; an edition is never overwritten")
    key, folder = os.urandom(32), os.urandom(16)
    public = os.path.join(a.out, "public", folder.hex())
    os.makedirs(public)
    entries, files, raw = [], 0, 0
    for (layer, south, west, side), data in read_packs(a.packs):
        parts = -(-len(data) // a.part_bytes)
        if not 1 <= parts <= MAX_PARTS:
            sys.exit(f"{layer}/{south}/{west}: {len(data)} bytes does not fit 1 to {MAX_PARTS} parts")
        ident = f"{layer}/{south}/{west}/{side}"
        for p in range(parts):
            body = data[p * a.part_bytes:(p + 1) * a.part_bytes].ljust(a.part_bytes, b"\0")
            nonce = os.urandom(12)
            sealed = nonce + AESGCM(mac(key, f"{KEY_PURPOSE}|{ident}|{p}")).encrypt(
                nonce, body, f"{FILE_PURPOSE}|{a.number}|{ident}|{p}|{parts}".encode())
            path = os.path.join(public, mac(key, f"{NAME_PURPOSE}|{ident}|{p}").hex()[:32])
            with open(path, "xb") as fh:
                fh.write(sealed)
            os.utime(path, (0, 0))
        entries.append(struct.pack("<BhhBI16s", layer, south, west, side, len(data), hashlib.sha256(data).digest()[:16]))
        files += parts; raw += len(data)
    if len(entries) > MAX_SQUARES:
        sys.exit(f"{len(entries)} squares; an edition lists at most {MAX_SQUARES}")
    first = [row for row in entries if row[0] in FIRST_LAYERS]
    for name, rows in (("edition-v1.bin", first), ("edition-v2.bin", entries)):
        fd = os.open(os.path.join(a.out, name), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as fh:
            fh.write(edition_file(a.number, a.part_bytes, folder, key, rows))
    stored = files * (a.part_bytes + 28)
    print(f"edition {a.number}: {len(entries)} squares ({len(first)} without the land files), {files} files, {raw/1e6:.2f} MB of data, {stored/1e6:.2f} MB stored")


if __name__ == "__main__":
    main()
