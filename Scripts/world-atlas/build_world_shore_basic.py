#!/usr/bin/env python3
"""Make the basic shore pack, the small land-and-water file that stays in the app (Docs/World-Shore-Pack.md, "The basic pack").

It reads the full `WorldShore.pack` and writes the same layout at a quarter of the detail: coast 32 x 32 and water
16 x 16 bits per 0.1-degree cell. A coarse bit is set when half or more of the fine bits under it are. A tile whose
cells all come out empty (or, for coast, all full) stops being stored. The half-degree overview is copied unchanged, so
the far-out views draw the same from either file.

No source data is read: the full pack is the only input, so the result depends on it alone.

Usage: python3 Scripts/world-atlas/build_world_shore_basic.py [--full PATH] [--out PATH] [--workers N]
Needs numpy.
"""

import argparse
import hashlib
import json
import lzma
import os
import struct
import sys
import zlib
from concurrent.futures import ProcessPoolExecutor

import numpy as np

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FULL_DEFAULT = os.path.join(REPO_ROOT, "ShorePack", "Shore", "WorldShore.pack")
OUT_DEFAULT = os.path.join(REPO_ROOT, "App", "Fernlet", "World", "Atlas", "WorldShoreBasic.pack")

TILES = 64800
HEADER_BYTES = 24
FULL_COAST_LEVEL = 128
BASIC_COAST_LEVEL = 32
# A water code's level is the coast level over 4 (code 1) or over 2 (code 2), in both packs.
BASIC_WATER_LEVEL = BASIC_COAST_LEVEL // 2
BASIC_WATER_CODE = 2
XZ_FILTERS = [{"id": lzma.FILTER_LZMA2, "preset": 6, "dict_size": 1 << 18}]
MAX_PACK_BYTES = 30 * 1_048_576

_FULL = None


def sha256_of(data):
    return hashlib.sha256(data).hexdigest()


def raw_deflate(raw):
    packer = zlib.compressobj(9, zlib.DEFLATED, -15)
    return packer.compress(raw) + packer.flush()


class FullPack:
    """The full pack's fixed parts, and where each stored tile lies."""

    def __init__(self, data):
        if data[:4] != b"FWS1":
            sys.exit("error: the full pack does not start with FWS1.")
        version, coast_level = struct.unpack("<2H", data[4:8])
        if version != 1 or coast_level != FULL_COAST_LEVEL:
            sys.exit(f"error: the full pack is version {version}, coast level {coast_level}; expected 1 and {FULL_COAST_LEVEL}.")
        table_stored, table_raw, over_stored, meta_length = struct.unpack("<4I", data[8:HEADER_BYTES])
        table = zlib.decompress(data[HEADER_BYTES:HEADER_BYTES + table_stored], -15)
        if len(table) != table_raw:
            sys.exit("error: the full pack's table has the wrong length.")
        over_start = HEADER_BYTES + table_stored
        meta_start = over_start + over_stored
        self.data = data
        self.overview_stored = data[over_start:meta_start]
        self.meta = json.loads(data[meta_start:meta_start + meta_length])
        self.coast_kinds = table[:TILES]
        self.water_codes = table[TILES:2 * TILES]
        lengths = np.frombuffer(table[2 * TILES:], "<u4").astype(np.int64)
        bodies = meta_start + meta_length
        self.offsets = bodies + np.concatenate([[0], np.cumsum(lengths)])
        if int(self.offsets[-1]) != len(data):
            sys.exit("error: the full pack's tiles do not fill the file.")
        self.coast_tiles = [i for i in range(TILES) if self.coast_kinds[i] == 2]
        self.water_tiles = [i for i in range(TILES) if self.water_codes[i] != 0]

    def tile(self, slot, level):
        """Stored tile `slot` as a 100 x level x level array of bits."""
        raw = np.frombuffer(lzma.decompress(self.data[self.offsets[slot]:self.offsets[slot + 1]]), np.uint8)
        states = raw[:100]
        mask = np.zeros((100, level, level), np.uint8)
        mask[states == 1] = 1
        mixed = int((states == 2).sum())
        if mixed:
            mask[states == 2] = np.unpackbits(raw[100:], bitorder="little").reshape(mixed, level, level)
        return mask


def shrink(mask, level):
    """`mask` at `level` bits a side: a bit is set when half or more of the bits under it are."""
    fine = mask.shape[1]
    factor = fine // level
    sums = mask.reshape(100, level, factor, level, factor).sum((2, 4))
    return (sums * 2 >= factor * factor).astype(np.uint8)


def encode(mask):
    """A tile's xz stream, and its kind: 0 every cell empty, 1 every cell full, 2 stored."""
    bits = mask.shape[1] * mask.shape[2]
    sums = mask.reshape(100, -1).sum(1)
    states = np.where(sums == 0, 0, np.where(sums == bits, 1, 2)).astype(np.uint8)
    if not states.any():
        return 0, b""
    if (states == 1).all():
        return 1, b""
    packed = np.packbits(mask[states == 2].reshape(-1, bits), axis=1, bitorder="little").tobytes()
    return 2, lzma.compress(states.tobytes() + packed, format=lzma.FORMAT_XZ, check=lzma.CHECK_NONE, filters=XZ_FILTERS)


def init_worker(path):
    global _FULL
    with open(path, "rb") as file:
        _FULL = FullPack(file.read())


def work(job):
    is_water, slot, index, level = job
    target = BASIC_WATER_LEVEL if is_water else BASIC_COAST_LEVEL
    kind, body = encode(shrink(_FULL.tile(slot, level), target))
    return is_water, index, kind, body


def build(full_path, out_path, workers):
    with open(full_path, "rb") as file:
        data = file.read()
    full = FullPack(data)
    jobs = [(False, slot, index, FULL_COAST_LEVEL) for slot, index in enumerate(full.coast_tiles)]
    first_water = len(full.coast_tiles)
    for slot, index in enumerate(full.water_tiles):
        level = FULL_COAST_LEVEL // 4 if full.water_codes[index] == 1 else FULL_COAST_LEVEL // 2
        jobs.append((True, first_water + slot, index, level))

    coast_kinds = bytearray(full.coast_kinds)
    water_codes = bytearray(TILES)
    coast_bodies, water_bodies = {}, {}
    with ProcessPoolExecutor(workers, initializer=init_worker, initargs=(full_path,)) as pool:
        for is_water, index, kind, body in pool.map(work, jobs, chunksize=64):
            if is_water:
                # A full water tile (kind 1) is stored like any other: the table has no code for it.
                if kind == 1:
                    kind, body = 2, encode_full_water()
                if kind == 2:
                    water_codes[index] = BASIC_WATER_CODE
                    water_bodies[index] = body
            else:
                coast_kinds[index] = kind
                if kind == 2:
                    coast_bodies[index] = body

    bodies = [coast_bodies[i] for i in sorted(coast_bodies)] + [water_bodies[i] for i in sorted(water_bodies)]
    table = bytes(coast_kinds) + bytes(water_codes) + b"".join(struct.pack("<I", len(body)) for body in bodies)
    table_stored = raw_deflate(table)
    meta = {
        "licence": full.meta.get("licence", "ODbL-1.0"),
        "madeFrom": {"file": "WorldShore.pack", "sha256": sha256_of(data)},
        "change": "coast 128 to 32 and water 64 or 32 to 16 bits per 0.1 degree cell; a bit is set when half or more of the "
                  "bits under it are; overview copied",
        "generator": "Scripts/world-atlas/build_world_shore_basic.py",
        "full": full.meta,
    }
    meta_bytes = json.dumps(meta, indent=1, sort_keys=True).encode()
    header = b"FWS1" + struct.pack("<2H4I", 1, BASIC_COAST_LEVEL, len(table_stored), len(table),
                                   len(full.overview_stored), len(meta_bytes))
    pack = header + table_stored + full.overview_stored + meta_bytes + b"".join(bodies)
    if len(pack) > MAX_PACK_BYTES:
        sys.exit("error: the basic pack is over the reader's cap.")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path + ".part", "wb") as file:
        file.write(pack)
    os.replace(out_path + ".part", out_path)
    coast_sum = sum(len(coast_bodies[i]) for i in coast_bodies)
    water_sum = sum(len(water_bodies[i]) for i in water_bodies)
    print(f"basic shore pack: {len(pack):,} bytes; coast {len(coast_bodies):,} tiles {coast_sum / 1e6:.2f} MB, "
          f"water {len(water_bodies):,} tiles {water_sum / 1e6:.2f} MB")
    print(f"sha256 {sha256_of(pack)}")


def encode_full_water():
    """A water tile whose every cell is water, stored."""
    return lzma.compress(bytes([1]) * 100, format=lzma.FORMAT_XZ, check=lzma.CHECK_NONE, filters=XZ_FILTERS)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--full", default=FULL_DEFAULT)
    parser.add_argument("--out", default=OUT_DEFAULT)
    parser.add_argument("--workers", type=int, default=6)
    args = parser.parse_args()
    build(args.full, args.out, args.workers)


if __name__ == "__main__":
    main()
