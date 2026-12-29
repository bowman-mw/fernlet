#!/usr/bin/env python3
"""Self-test for build_heights_overview.py: builds a pack from small made-up sources and a made-up shore pack, then decodes
it with its own minimal reader (nothing imported from the builder) and checks every cell of every copy against heights
worked out here, the slow way, from the rules in the builder's docstring.

    python3 Scripts/map-store/heights_selftest.py
    python3 Scripts/map-store/heights_selftest.py --pack WorldHeights.pack [LAT LON ...]

The second form only decodes a built pack, every tile, and prints the height of each place in each copy.
Every height here is made up for the test. Exit 0 when every check passes. Standard library and numpy.
"""
import json, lzma, math, os, shutil, struct, subprocess, sys, tempfile, zlib

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BUILDER = os.path.join(HERE, "build_heights_overview.py")
FAILURES, PASSES = [], [0]
XZ = dict(format=lzma.FORMAT_XZ, check=lzma.CHECK_NONE, filters=[{"id": lzma.FILTER_LZMA2, "preset": 6, "dict_size": 1 << 18}])
EMPTY = -99999


def check(condition, label):
    if condition:
        PASSES[0] += 1
    else:
        FAILURES.append(label)
        print("FAIL: " + label)


# ---------------------------------------------------------------------------------------------------------
# The reader, from the docstring's layout alone.


def read_pack(blob):
    """The pack as {"copies": [(seconds, columns, rows, {tile index: (heights, land)})], "meta": ..., "step": ..., "tile": ...}."""
    magic, version, count, step, side, table, words = struct.unpack("<4sHHHHII", blob[:20])
    if magic != b"FWH1" or version != 1:
        raise ValueError("magic or version")
    heads = [struct.unpack_from("<III", blob, 20 + 12 * i) for i in range(count)]
    at, kinds = 20 + 12 * count, []
    for _, columns, rows in heads:
        many = math.ceil(columns / side) * math.ceil(rows / side)
        kinds.append(list(blob[at:at + many]))
        at += many
    if any(kind > 2 for copy in kinds for kind in copy):
        raise ValueError("an unknown kind")
    stored = sum(kind != 0 for copy in kinds for kind in copy)
    if at + 4 * stored != 20 + table:
        raise ValueError("the table's length")
    lengths = struct.unpack_from(f"<{stored}I", blob, at)
    meta = json.loads(blob[20 + table:20 + table + words])
    start = 20 + table + words
    if start + sum(lengths) != len(blob):
        raise ValueError("the lengths do not fill the file")
    copies, slot = [], 0
    for (seconds, columns, rows), copy in zip(heads, kinds):
        across, found = math.ceil(columns / side), {}
        for index, kind in enumerate(copy):
            if kind == 0:
                continue
            raw = lzma.decompress(blob[start:start + lengths[slot]], format=lzma.FORMAT_XZ)
            start, slot = start + lengths[slot], slot + 1
            high, wide = min(side, rows - index // across * side), min(side, columns - index % across * side)
            cells, at = high * wide, 0
            land = [True] * cells
            if kind == 2:
                at = (cells + 7) // 8
                land = [bool(raw[i // 8] >> i % 8 & 1) for i in range(cells)]
                if all(land) or not any(land):
                    raise ValueError("kind 2 without both land and sea")
            heights = []
            for i in range(cells):
                value = shift = 0
                while True:
                    byte = raw[at]
                    at += 1
                    value |= (byte & 127) << shift
                    shift += 7
                    if byte < 128:
                        break
                if value and not land[i]:
                    raise ValueError("a step on a cell that is not land")
                guess = heights[i - 1] if i % wide else heights[i - wide] if i else 0
                heights.append(guess + (value // 2 if value % 2 == 0 else -(value + 1) // 2))
            if at != len(raw):
                raise ValueError("bytes left over in a tile")
            found[index] = (heights, land, wide)
        copies.append((seconds, columns, rows, found))
    return {"copies": copies, "meta": meta, "step": step, "tile": side}


def height(pack, copy, lat, lon):
    """Metres at a place in one copy, or None where it has no land."""
    seconds, columns, rows, found = pack["copies"][copy]
    column = int((lon + 180) % 360 * 3600 // seconds) % columns
    row = min(int((90 - lat) * 3600 // seconds), rows - 1)
    tile = found.get(row // pack["tile"] * math.ceil(columns / pack["tile"]) + column // pack["tile"])
    if tile is None:
        return None
    at = row % pack["tile"] * tile[2] + column % pack["tile"]
    return tile[0][at] * pack["step"] if tile[1][at] else None


# ---------------------------------------------------------------------------------------------------------
# Fixtures: a shore pack and three GeoTIFFs, each written the way one of NOAA's kinds is.


def coast_bit(sy, sx):
    return sx < 64 or (sx + sy) % 3 == 0


def coast_state(row, column):
    return 1 if column < 4 else 2 if column < 7 else 0


def lake_state(row, column):
    return 2 if (row, column) == (3, 3) else 1 if (row, column) == (3, 4) else 0


def lake_bit(sy, sx, level):
    return sy < level // 2


SQUARES = {     # south-west corner: (coast, water level); coast "land", "sea" or "cut"
    (40, -107): ("land", 0), (40, -106): ("cut", 0), (39, -107): ("land", 64), (39, -106): ("sea", 0),
    (-90, 178): ("land", 0), (-90, 179): ("land", 0), (0, 0): ("cut", 32),
}


def is_land(square, north, east):
    """The docstring's rule at a point of a square, `north` and `east` as shares of a degree from its north-west corner."""
    coast, level = SQUARES[square]
    row, column = int(north * 10), int(east * 10)
    if coast == "sea":
        return False
    if coast == "cut":
        state = coast_state(row, column)
        if state == 0 or (state == 2 and not coast_bit(int((north * 10 - row) * 128), int((east * 10 - column) * 128))):
            return False
    if level:
        state = lake_state(row, column)
        if state == 1 or (state == 2 and lake_bit(int((north * 10 - row) * level), int((east * 10 - column) * level), level)):
            return False
    return True


def shore_tile(state, bit, level):
    states = bytes(state(r, c) for r in range(10) for c in range(10))
    masks = b""
    for cell in range(100):
        if states[cell] == 2:
            bits = np.array([bit(sy, sx) for sy in range(level) for sx in range(level)], bool)
            masks += np.packbits(bits, bitorder="little").tobytes()
    return lzma.compress(states + masks, **XZ)


def deflate(raw):
    packer = zlib.compressobj(9, zlib.DEFLATED, -15)
    return packer.compress(raw) + packer.flush()


def write_shore(path):
    coast, water, tiles = bytearray(64800), bytearray(64800), {}
    for (lat, lon), (kind, level) in SQUARES.items():
        index = (89 - lat) * 360 + lon + 180
        coast[index] = {"sea": 0, "land": 1, "cut": 2}[kind]
        if kind == "cut":
            tiles[("coast", index)] = shore_tile(coast_state, coast_bit, 128)
        if level:
            water[index] = 1 if level == 32 else 2
            tiles[("water", index)] = shore_tile(lake_state, lambda sy, sx: lake_bit(sy, sx, level), level)
    bodies = [tiles[key] for key in sorted(tiles)]      # coast before water, each in index order
    table = bytes(coast) + bytes(water) + struct.pack(f"<{len(bodies)}I", *map(len, bodies))
    packed, over, meta = deflate(table), deflate(bytes(259200)), b"{}"
    with open(path, "wb") as fh:
        fh.write(b"FWS1" + struct.pack("<HHIIII", 1, 128, len(packed), len(table), len(over), len(meta)) + packed + over + meta + b"".join(bodies))


def write_tiff(path, cells, west, north, per, tiled, packed, predictor):
    """`cells` (float32 or int16, rows x columns) as a GeoTIFF: 256 x 256 tiles or strips of 100 rows."""
    rows, columns = cells.shape
    blocks = []
    if tiled:
        full = np.zeros((math.ceil(rows / 256) * 256, math.ceil(columns / 256) * 256), cells.dtype)
        full[:rows, :columns] = cells
        blocks = [full[r:r + 256, c:c + 256] for r in range(0, rows, 256) for c in range(0, columns, 256)]
    else:
        blocks = [cells[r:r + 100] for r in range(0, rows, 100)]
    stored = []
    for block in blocks:
        if predictor == 3:
            planes = np.ascontiguousarray(block.astype(">f4")).view(np.uint8).reshape(block.shape[0], block.shape[1], 4)
            line = planes.transpose(0, 2, 1).reshape(block.shape[0], -1)
            raw = np.diff(line, axis=1, prepend=np.uint8(0)).astype(np.uint8).tobytes()
        elif predictor == 2:
            raw = np.diff(block, axis=1, prepend=block.dtype.type(0)).astype(block.dtype).tobytes()
        else:
            raw = block.tobytes()
        stored.append(zlib.compress(raw) if packed else raw)
    floats = cells.dtype == np.float32
    tags = [(256, "H", [columns]), (257, "H", [rows]), (258, "H", [32 if floats else 16]), (259, "H", [8 if packed else 1]),
            (262, "H", [1]), (277, "H", [1]), (317, "H", [predictor]), (339, "H", [3 if floats else 2]),
            (33550, "d", [1 / per, 1 / per, 0]), (33922, "d", [0, 0, 0, west, north, 0]), (42113, "s", f"{EMPTY}\0".encode())]
    tags += [(322, "H", [256]), (323, "H", [256]), (324, "I", None), (325, "I", [len(s) for s in stored])] if tiled else \
        [(273, "I", None), (278, "H", [100]), (279, "I", [len(s) for s in stored])]
    tags.sort()
    kinds, extra = {"H": 3, "I": 4, "d": 12, "s": 2}, b""
    after = 8 + 2 + 12 * len(tags) + 4
    sizes = [len(v) if k == "s" else struct.calcsize(f"<{len(stored if v is None else v)}{k}") for _, k, v in tags]
    data_at = after + sum(size for size in sizes if size > 4)
    starts, at = [], data_at
    for s in stored:
        starts.append(at)
        at += len(s)
    entries = b""
    for name, kind, values in tags:
        values = starts if values is None else values
        raw = values if kind == "s" else struct.pack(f"<{len(values)}{kind}", *values)
        if len(raw) > 4:
            entries += struct.pack("<HHII", name, kinds[kind], len(values), after + len(extra))
            extra += raw
        else:
            entries += struct.pack("<HHI", name, kinds[kind], len(values)) + raw.ljust(4, b"\0")
    assert after + len(extra) == data_at
    with open(path, "wb") as fh:
        fh.write(b"II*\0" + struct.pack("<I", 8) + struct.pack("<H", len(tags)) + entries + bytes(4) + extra + b"".join(stored))


def made_up(rows, columns, base, seed):
    """Whole heights that climb to the south-east with a little noise, the same on every run."""
    noise = np.random.RandomState(seed).randint(-40, 41, (rows, columns))
    return base + 7 * np.arange(rows)[:, None] + 3 * np.arange(columns)[None, :] + noise


def sources(folder):
    """Writes the three sources; returns [(path, west, north, per, heights)]."""
    a = made_up(480, 480, 1500, 1).astype(np.float32)                 # 15 arc-seconds: tiles, DEFLATE, float predictor
    b = made_up(60, 120, -900, 2).astype(np.int16)                    # 60: strips, DEFLATE, whole-number predictor
    c = made_up(120, 120, 20, 3).astype(np.float32)                   # 30: strips, unpacked, with cells that hold nothing
    c[8:12, :] = EMPTY
    made = [("a.tif", a, -107, 41, 240, True, True, 3), ("b.tif", b, 178, -89, 60, False, True, 2), ("c.tif", c, 0, 1, 120, False, False, 1)]
    out = []
    for name, cells, west, north, per, tiled, packed, predictor in made:
        write_tiff(os.path.join(folder, name), cells, west, north, per, tiled, packed, predictor)
        out.append((os.path.join(folder, name), west, north, per, cells))
    return out


def expected(made):
    """Per copy, {(row, column): value in steps} for every land cell, worked out one source cell at a time: 45 % of the
    mean and 55 % of the highest."""
    totals = {}
    for _, west, north, per, cells in made:
        for r in range(cells.shape[0]):
            for c in range(cells.shape[1]):
                square = (north - 1 - r // per, west + c // per)
                if cells[r, c] == EMPTY or cells[r, c] < -450 or not is_land(square, (r % per + 0.5) / per, (c % per + 0.5) / per):
                    continue
                # in 1/3600 degree from the north-west corner of the world, so every copy's cell is a whole division
                y, x = (90 - north) * 3600 + r * 3600 // per, (west + 180) * 3600 + c * 3600 // per
                for seconds in (120, 480, 1920, 7200):
                    held = totals.setdefault(seconds, {}).setdefault((y // seconds, x // seconds), [0, 0, EMPTY])
                    held[0] += int(cells[r, c])
                    held[1] += 1
                    held[2] = max(held[2], int(cells[r, c]))
    return {seconds: {cell: math.floor((0.45 * (total / count) + 0.55 * top) / 10 + 0.5) for cell, (total, count, top) in cells.items()}
            for seconds, cells in totals.items()}


def run(*args):
    return subprocess.run([sys.executable, BUILDER, *args], capture_output=True, text=True)


# ---------------------------------------------------------------------------------------------------------


def look(path, places):
    with open(path, "rb") as fh:
        pack = read_pack(fh.read())
    for seconds, columns, rows, found in pack["copies"]:
        print(f"{seconds} arc-seconds: {columns} x {rows}, {len(found)} stored tiles decode")
    for lat, lon in zip(places[::2], places[1::2]):
        print(lat, lon, [height(pack, copy, float(lat), float(lon)) for copy in range(len(pack["copies"]))])
    return 0


def main():
    if len(sys.argv) > 2 and sys.argv[1] == "--pack":
        return look(sys.argv[2], sys.argv[3:])
    work = tempfile.mkdtemp(prefix="heights-selftest-")
    try:
        shore, out = os.path.join(work, "shore.pack"), os.path.join(work, "heights.pack")
        write_shore(shore)
        made = sources(work)
        paths = [path for path, *_ in made]
        result = run("--partial", "--shore", shore, "--out", out, *paths)
        check(result.returncode == 0, "the builder runs: " + result.stderr[-300:])
        if result.returncode:
            return 1
        with open(out, "rb") as fh:
            blob = fh.read()
        pack = read_pack(blob)
        want = expected(made)
        check([c[:3] for c in pack["copies"]] == [(120, 10800, 5400), (480, 2700, 1350), (1920, 675, 338), (7200, 180, 90)], "the four copies' sizes")
        check((pack["step"], pack["tile"]) == (10, 150), "10 m steps, tiles of 150")
        for seconds, columns, rows, found in pack["copies"]:
            got, across = {}, math.ceil(columns / 150)
            for index, (heights, land, wide) in found.items():
                for i, value in enumerate(heights):
                    if land[i]:
                        got[(index // across * 150 + i // wide, index % across * 150 + i % wide)] = value
            check(set(got) == set(want[seconds]), f"{seconds}: the land cells are the expected {len(want[seconds])}")
            check(got == want[seconds], f"{seconds}: every land cell has the expected height")
            kinds = {index: len(set(land)) for index, (_, land, _) in found.items()}
            check(all(kind == 2 for kind in kinds.values()), f"{seconds}: every stored tile here is land and sea")
        check(min(want[120].values()) < 0, "the test has land below the sea")
        check(height(pack, 0, 40.5, -105.5) is not None and height(pack, 0, 40.5, -105.05) is None, "a place on land and a place at sea, by latitude and longitude")
        check(height(pack, 0, 39.5, -105.5) is None and height(pack, 0, 10, 10) is None, "sea squares and squares with no source have no land")
        check(height(pack, 0, 39.675, -106.65) is None and height(pack, 0, 39.75, -106.65) is not None, "a lake carries no height")
        check(height(pack, 0, 0.92, 0.05) is None and height(pack, 0, 0.88, 0.05) is not None, "source cells that hold nothing are left out")
        check(height(pack, 0, -89.01, 178.01) is None and height(pack, 0, -89.99, 179.9) is not None, "source cells under -450 m are left out")
        check(height(pack, 2, -89.9, 179.5) is not None and height(pack, 2, -90, 179.999) is not None, "the short last row at the south pole")
        check(height(pack, 3, -89.5, 179.5) == want[7200][(89, 179)] * 10, "the last tile of the coarsest copy")
        check(pack["meta"].get("licence") == "CC0-1.0" and "partial" in pack["meta"] and "0.55 of the highest" in pack["meta"].get("cell", "") and "doi.org/10.25921/fd45-gt74" in pack["meta"].get("doi", ""),
              "the meta names the licence, the DOI, the leaning value and that the pack is partial")
        with open(out + ".report.json") as fh:
            report = json.load(fh)
        check(report["bytes"] == len(blob) and len(report["sources"]) == 3 and report["tilesReadBack"] == sum(len(c[3]) for c in pack["copies"]),
              "the report gives the size, the sources and the tiles read back")
        result = run("--check", out)
        check(result.returncode == 0, "--check opens the pack")
        for label, bad in (("a cut-off pack", blob[:-1]), ("a pack with an extra byte", blob + b"\0"), ("another magic", b"FWH2" + blob[4:])):
            with open(os.path.join(work, "bad.pack"), "wb") as fh:
                fh.write(bad)
            check(run("--check", os.path.join(work, "bad.pack")).returncode != 0, f"--check refuses {label}")
        again = os.path.join(work, "again.pack")
        run("--partial", "--shore", shore, "--out", again, *reversed(paths))
        with open(again, "rb") as fh:
            check(fh.read() == blob, "the same sources give the same bytes")
        capped = os.path.join(work, "capped.pack")
        result = run("--partial", "--shore", shore, "--out", capped, "--size-cap", "100", *paths)
        check(result.returncode != 0 and not os.path.exists(capped), "a pack over the cap is refused, nothing written")
        result = run("--shore", shore, "--out", capped, *paths)
        check(result.returncode != 0 and not os.path.exists(capped), "sources that leave the world unfinished are refused without --partial")
        shutil.copy(paths[2], os.path.join(work, "c2.tif"))
        result = run("--partial", "--shore", shore, "--out", capped, *paths, os.path.join(work, "c2.tif"))
        check(result.returncode != 0 and not os.path.exists(capped), "two sources for one square are refused")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("heights self-test: %d passed, %d failed" % (PASSES[0], len(FAILURES)))
    return 1 if FAILURES else 0


if __name__ == "__main__":
    sys.exit(main())
