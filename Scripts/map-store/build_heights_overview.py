#!/usr/bin/env python3
"""Build the heights overview the app ships: the land's height every 2 arc-minutes, with three coarser copies.

    Scripts/map-store/build_heights_overview.py --shore App/Fernlet/World/Atlas/WorldShore.pack --out OUT/WorldHeights.pack SOURCES/*.tif

    Scripts/map-store/build_heights_overview.py --check OUT/WorldHeights.pack

Only the build machine does this; the app never fetches any of it. Writes the pack and, beside it, <pack>.report.json
(sizes, counts, the SHA-256 of every input). Then opens the pack again with the reader below and compares every tile of
every copy with what was packed. --check only opens a built pack, decodes every tile and prints the SHA-256 of what
it read; check_maps.swift `heights` prints the same from the app's reader. Standard library and numpy. Its self-test is
heights_selftest.py, beside it.

The source is NOAA's ETOPO 2022, ice surface, as GeoTIFF: 288 tiles of 15 x 15 degrees at 15 arc-seconds, 4.9 GiB in all,
    https://www.ngdc.noaa.gov/mgg/global/relief/ETOPO2022/data/15s/15s_surface_elev_gtif/
named ETOPO_2022_v1_15s_<N|S>LL<E|W>LLL_surface.tif after the tile's north-west corner. NOAA's own 30 and 60 arc-second
copies (one world file each, beside them under 30s/ and 60s/) are read the same way. NOAA dedicates it to the public
domain (CC0-1.0) and asks to be cited:
    NOAA National Centers for Environmental Information. 2022: ETOPO 2022 15 Arc-Second Global Relief Model. NOAA
    National Centers for Environmental Information. https://doi.org/10.25921/fd45-gt74
The sources must cover the whole world, each square degree once; --partial builds from fewer, for a look at a few places,
and says so in the pack.

What is kept: land only. A source cell counts when its centre is land in the shore pack (Docs/World-Shore-Pack.md: the
coast says land and the water does not say water), so the sea and lakes carry no height. Nor does a source cell under
LOWEST metres: no dry land is that low (the Dead Sea's shore is near -440 m), and the ones there are lie on Antarctica's
coast, where the shore pack's ice shelf is land and the source gives the sea bed. A cell of a copy holds one
value that leans toward the top, so a mountain range keeps its height at the wide zooms: MEAN_SHARE of the mean and
TOP_SHARE of the highest of the source cells that count inside it, in units of STEP metres,
floor((MEAN_SHARE * mean + TOP_SHARE * highest) / STEP + 0.5). Every copy is worked out from the source, never from a
finer copy. A cell with no source cell that counts is not land. Other land below the sea (Death Valley, the Dead Sea)
stays below it.

The file (the reader is `Pack` below; all integers little-endian):
    "FWH1" | version u16 = 1 | copies u16 | STEP u16, metres | TILE u16, cells | table length u32 | meta length u32
    table | meta, UTF-8 JSON (source, licence, the shore pack the land came from) | the stored tiles, one after another
    table: per copy, finest first: cell size in arc-seconds u32 | columns u32 | rows u32
           then per copy: a kind u8 per tile: 0 no land, 1 all land, 2 land and sea
           then a u32 length per stored tile (kind 1 or 2), in the order of the kinds
A copy's cells run from 90 N, 180 W: column = floor((lon + 180) * 3600 / size), row = floor((90 - lat) * 3600 / size).
The copies are 120, 480, 1920 and 7200 arc-seconds. 1920 does not divide 180 degrees, so that copy's last row is the
16 arc-minutes at the south pole. A copy is cut into tiles of TILE x TILE cells from the same corner, across then down;
tiles on the east and south edges hold the cells that are left. A tile's bytes start at the sum of the lengths before it.
A reader refuses a wrong magic or version, a kind over 2, and lengths that do not exactly fill the file.

A stored tile is an xz stream (FORMAT_XZ, CHECK_NONE, LZMA2 preset 6 with a 256 KiB dictionary, as the shore pack's, which
Apple's COMPRESSION_LZMA decodes). Unpacked:
    kind 2 only: a bit per cell, row by row from the north-west, least significant bit first, set for land
    then a LEB128 varint per cell, row by row: the zigzag of the cell's height less its guess
The guess is the cell to the west, or for a row's first cell the cell to the north, or 0 for the tile's first. A cell that
is not land holds its guess (a 0 in the file), so the cells after it guess from the last land before it.
"""
import argparse, hashlib, json, lzma, os, struct, sys, zlib

import numpy as np

MAGIC, VERSION, STEP, TILE = b"FWH1", 1, 10, 150
SECONDS = (120, 480, 1920, 7200)
FINE = 3600 // SECONDS[0]       # cells of the finest copy in a degree
MEAN_SHARE, TOP_SHARE = 0.45, 0.55
LOWEST = -450
SIZE_CAP = 12 * 2**20
XZ_FILTERS = [{"id": lzma.FILTER_LZMA2, "preset": 6, "dict_size": 1 << 18}]
META = {"source": "NOAA NCEI ETOPO 2022 15 Arc-Second Global Relief Model, ice surface",
        "doi": "https://doi.org/10.25921/fd45-gt74", "licence": "CC0-1.0",
        "cell": f"{MEAN_SHARE} of the mean and {TOP_SHARE} of the highest source height on land"}


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for piece in iter(lambda: fh.read(1 << 20), b""):
            digest.update(piece)
    return digest.hexdigest()


def shape(seconds):
    """A copy's columns and rows."""
    return 360 * 3600 // seconds, -(-180 * 3600 // seconds)


def tiles(seconds):
    """A copy's tiles across and down."""
    columns, rows = shape(seconds)
    return -(-columns // TILE), -(-rows // TILE)


# ---------------------------------------------------------------------------------------------------------
# The source: a GeoTIFF of one band.


class Tiff:
    """One of NOAA's GeoTIFFs: little-endian, one band, in tiles or strips, unpacked or DEFLATE, on whole degrees."""
    SIZES = {1: 1, 2: 1, 3: 2, 4: 4, 11: 4, 12: 8, 16: 8}
    KINDS = {1: "B", 3: "H", 4: "I", 11: "f", 12: "d", 16: "Q"}

    def __init__(self, path):
        self.path, self.fh, self.kept = path, open(path, "rb"), {}
        head = self.fh.read(8)
        if head[:4] != b"II*\0":
            sys.exit(f"{path}: not a little-endian TIFF")
        tag = self.tags(struct.unpack("<I", head[4:])[0])
        self.width, self.height = tag[256][0], tag[257][0]
        self.packed, self.predictor = tag.get(259, [1])[0], tag.get(317, [1])[0]
        number = {(1, 16): "<u2", (2, 16): "<i2", (2, 32): "<i4", (3, 32): "<f4"}.get((tag.get(339, [1])[0], tag[258][0]))
        if tag.get(277, [1])[0] != 1 or number is None or self.packed not in (1, 8, 32946) or self.predictor not in (1, 2, 3):
            sys.exit(f"{path}: a kind of TIFF this reader does not know")
        self.number = np.dtype(number)
        self.tiled = 322 in tag
        if self.tiled:
            self.across, self.down, self.starts, self.lengths = tag[322][0], tag[323][0], tag[324], tag[325]
        else:
            self.across, self.down, self.starts, self.lengths = self.width, tag.get(278, [self.height])[0], tag[273], tag[279]
        self.empty = float(tag[42113].split("\0")[0]) if 42113 in tag else None
        size, tie = tag[33550], tag[33922]
        self.per = round(1 / size[0])
        west, north = tie[3] - tie[0] * size[0], tie[4] + tie[1] * size[1]
        self.west, self.north = round(west), round(north)
        whole = abs(self.per * size[0] - 1) < 1e-6 and abs(size[0] - size[1]) < 1e-12 and abs(west - self.west) < 1e-6 \
            and abs(north - self.north) < 1e-6 and self.width % self.per == 0 and self.height % self.per == 0
        if not whole or self.per % FINE:
            sys.exit(f"{path}: its cells do not fill the overview's cells")
        self.east, self.south = self.west + self.width // self.per, self.north - self.height // self.per

    def tags(self, at):
        out = {}
        self.fh.seek(at)
        for row in struct.iter_unpack("<HHI4s", self.fh.read(struct.unpack("<H", self.fh.read(2))[0] * 12)):
            name, kind, count, value = row
            if kind not in self.SIZES:
                continue
            if self.SIZES[kind] * count > 4:
                self.fh.seek(struct.unpack("<I", value)[0])
                value = self.fh.read(self.SIZES[kind] * count)
            out[name] = value[:count].decode("latin-1") if kind == 2 else struct.unpack(f"<{count}{self.KINDS[kind]}", value[:self.SIZES[kind] * count])
        return out

    def block(self, index, rows):
        """One tile or strip, `rows` high, as numbers."""
        self.fh.seek(self.starts[index])
        raw = self.fh.read(self.lengths[index])
        if self.packed != 1:
            raw = zlib.decompress(raw)
        wide = self.number.itemsize
        if self.predictor == 3:     # each row: every number's highest bytes, then the next, each byte less the one before
            cells = np.cumsum(np.frombuffer(raw, np.uint8).reshape(rows, wide * self.across), axis=1, dtype=np.uint8)
            return np.ascontiguousarray(cells.reshape(rows, wide, self.across).transpose(0, 2, 1)).view(">f4").reshape(rows, self.across)
        cells = np.frombuffer(raw, self.number).reshape(rows, self.across)
        return np.cumsum(cells, axis=1, dtype=self.number) if self.predictor == 2 else cells

    def band(self, index):
        """Every block of one row of blocks, side by side."""
        if index not in self.kept:
            if len(self.kept) > 1:
                self.kept.pop(next(iter(self.kept)))
            rows = self.down if self.tiled else min(self.down, self.height - index * self.down)
            count = -(-self.width // self.across)
            self.kept[index] = np.hstack([self.block(index * count + i, rows) for i in range(count)])[:, :self.width]
        return self.kept[index]

    def rows(self, start, end):
        """Rows start..<end of the picture, as float32."""
        out = np.empty((end - start, self.width), np.float32)
        for index in range(start // self.down, (end - 1) // self.down + 1):
            a, b = max(start, index * self.down), min(end, (index + 1) * self.down)
            out[a - start:b - start] = self.band(index)[a - index * self.down:b - index * self.down]
        return out


# ---------------------------------------------------------------------------------------------------------
# The land: the app's shore pack (Docs/World-Shore-Pack.md).


class Shore:
    def __init__(self, path):
        with open(path, "rb") as fh:
            self.blob = fh.read()
        magic, version, level, stored, raw, over, meta = struct.unpack("<4sHHIIII", self.blob[:24])
        if magic != b"FWS1" or version != 1 or level != 128:
            sys.exit(f"{path}: not a shore pack this reader knows")
        table = zlib.decompress(self.blob[24:24 + stored], -15)
        self.coast, self.water = np.frombuffer(table, np.uint8, 64800), np.frombuffer(table, np.uint8, 64800, 64800)
        lengths = np.frombuffer(table, "<u4", offset=129600)
        ends = 24 + stored + over + meta + np.cumsum(lengths, dtype=np.int64)
        if len(table) != raw or (ends[-1] if len(ends) else 24 + stored + over + meta) != len(self.blob):
            sys.exit(f"{path}: its lengths do not fill the file")
        keys = [("coast", int(i)) for i in np.flatnonzero(self.coast == 2)] + [("water", int(i)) for i in np.flatnonzero(self.water != 0)]
        self.where = {key: (int(end - length), int(end)) for key, end, length in zip(keys, ends, lengths)}

    def mask(self, key, level):
        """A stored tile as 10 * level rows and columns of true and false, from the north-west."""
        start, end = self.where[key]
        raw = np.frombuffer(lzma.decompress(self.blob[start:end], format=lzma.FORMAT_XZ), np.uint8)
        out, at, size = np.zeros((10 * level, 10 * level), bool), 100, level * level // 8
        for cell in np.flatnonzero(raw[:100]):
            row, column = divmod(int(cell), 10)
            if raw[cell] == 1:
                out[row * level:(row + 1) * level, column * level:(column + 1) * level] = True
            else:
                out[row * level:(row + 1) * level, column * level:(column + 1) * level] = \
                    np.unpackbits(raw[at:at + size], bitorder="little").reshape(level, level)
                at += size
        return out

    def land(self, lat, lon, per):
        """Which of the degree square's per x per cell centres are land, or None when none is. `lat`, `lon`: its south-west corner."""
        index = (89 - lat) * 360 + lon + 180
        if self.coast[index] == 0:
            return None
        centres = (np.arange(per) + 0.5) / per
        out = np.ones((per, per), bool)
        if self.coast[index] == 2:
            at = (centres * 1280).astype(int)
            out = self.mask(("coast", index), 128)[np.ix_(at, at)]
        if self.water[index]:
            level = 32 if self.water[index] == 1 else 64
            at = (centres * 10 * level).astype(int)
            out = out & ~self.mask(("water", index), level)[np.ix_(at, at)]
        return out if out.any() else None


# ---------------------------------------------------------------------------------------------------------
# From the sources to the four copies.


def gather(paths, shore, partial):
    """The sum of the land's heights, the count of land source cells and the highest of them in every cell of the finest copy."""
    columns, rows = shape(SECONDS[0])
    sums, counts, seen, files = np.zeros((rows, columns)), np.zeros((rows, columns), np.int64), np.zeros((180, 360), bool), []
    tops = np.full((rows, columns), -np.inf, np.float32)
    for path in sorted(paths):
        source = Tiff(path)
        files.append({"file": os.path.basename(path), "bytes": os.path.getsize(path), "sha256": sha256(path), "arcSeconds": 3600 // source.per})
        per, share = source.per, source.per // FINE
        for lat in range(source.north - 1, source.south - 1, -1):
            band = None
            for lon in range(source.west, source.east):
                if seen[89 - lat, lon + 180]:
                    sys.exit(f"{path}: {lat} N {lon} E is in an earlier source too")
                seen[89 - lat, lon + 180] = True
                land = shore.land(lat, lon, per)
                if land is None:
                    continue
                if band is None:
                    band = source.rows((source.north - lat - 1) * per, (source.north - lat) * per)
                block = band[:, (lon - source.west) * per:(lon - source.west + 1) * per]
                land = land & np.isfinite(block) & (block >= LOWEST)
                if source.empty is not None:
                    land &= block != source.empty
                at = (slice((89 - lat) * FINE, (90 - lat) * FINE), slice((lon + 180) * FINE, (lon + 181) * FINE))
                sums[at] = np.where(land, block, 0).astype(np.float64).reshape(FINE, share, FINE, share).sum(axis=(1, 3))
                counts[at] = land.reshape(FINE, share, FINE, share).sum(axis=(1, 3))
                tops[at] = np.where(land, block, -np.inf).reshape(FINE, share, FINE, share).max(axis=(1, 3))
        print(f"{os.path.basename(path)}: read", flush=True)
    if not seen.all() and not partial:
        sys.exit(f"the sources leave {int((~seen).sum())} of 64800 square degrees out; --partial builds anyway")
    return sums, counts, tops, files, int(seen.sum())


def copy(sums, counts, tops, seconds):
    """One copy: each cell's height in STEP metres, and whether it is land."""
    columns, rows = shape(seconds)
    by = seconds // SECONDS[0]
    pad = ((0, rows * by - sums.shape[0]), (0, 0))
    total = np.pad(sums, pad).reshape(rows, by, columns, by).sum(axis=(1, 3))
    cells = np.pad(counts, pad).reshape(rows, by, columns, by).sum(axis=(1, 3))
    top = np.pad(tops, pad, constant_values=-np.inf).reshape(rows, by, columns, by).max(axis=(1, 3)).astype(np.float64)
    land = cells > 0
    heights = np.floor((MEAN_SHARE * (total / np.maximum(cells, 1)) + TOP_SHARE * np.where(land, top, 0)) / STEP + 0.5)
    if heights.min() < -32768 or heights.max() > 32767:
        sys.exit("a height does not fit 16 bits")
    return np.where(land, heights, 0).astype(np.int16), land


def varints(values):
    """Each value as a LEB128 varint; all are under 2 ** 21."""
    values = values.astype(np.uint32)
    parts = np.stack([values & 127, values >> 7 & 127, values >> 14], axis=1).astype(np.uint8)
    more = np.stack([values > 127, values > 16383], axis=1)
    parts[:, :2] |= (more * 128).astype(np.uint8)
    keep = np.ones(parts.shape, bool)
    keep[:, 1:] = more
    return parts[keep].tobytes()


def pack_tile(heights, land):
    """A tile's kind and its stored bytes (none for kind 0)."""
    if not land.any():
        return 0, b""
    rows, columns = heights.shape
    flat, ground = heights.astype(np.int64).ravel(), land.ravel()
    # Each cell guesses from the one before it in this order: along its row, a row's first cell from the first above.
    order = np.arange(rows * columns).reshape(rows, columns)
    before = np.concatenate([np.concatenate([[-1], order[:-1, 0]])[:, None], order[:, :-1]], axis=1).ravel()
    # A cell that is not land holds its guess, so each guess is the last land cell back along that order, or the start's 0.
    last = np.append(np.where(ground, order.ravel(), before), -1)
    while True:
        further = last[last]
        if np.array_equal(further, last):
            break
        last = further
    guess = np.append(flat, 0)[last[before]]
    step = np.where(ground, flat - guess, 0)
    body = varints(np.where(step >= 0, step * 2, -step * 2 - 1))
    mixed = not land.all()
    bits = np.packbits(ground, bitorder="little").tobytes() if mixed else b""
    return 2 if mixed else 1, lzma.compress(bits + body, format=lzma.FORMAT_XZ, check=lzma.CHECK_NONE, filters=XZ_FILTERS)


def cut(grid, seconds):
    """A copy's tiles, across then down."""
    across, down = tiles(seconds)
    return [grid[r * TILE:(r + 1) * TILE, c * TILE:(c + 1) * TILE] for r in range(down) for c in range(across)]


def build(copies, meta):
    """The pack's bytes, and what each copy came to."""
    heads, kinds, lengths, bodies, sizes = b"", b"", [], [], []
    for seconds, (heights, land) in zip(SECONDS, copies):
        made = [pack_tile(h, l) for h, l in zip(cut(heights, seconds), cut(land, seconds))]
        heads += struct.pack("<III", seconds, *shape(seconds))
        kinds += bytes(kind for kind, _ in made)
        stored = [body for kind, body in made if kind]
        lengths += [len(body) for body in stored]
        bodies += stored
        sizes.append({"arcSeconds": seconds, "columns": shape(seconds)[0], "rows": shape(seconds)[1], "tiles": len(made),
                      "allLand": sum(kind == 1 for kind, _ in made), "landAndSea": sum(kind == 2 for kind, _ in made),
                      "bytes": sum(len(body) for body in stored), "landCells": int(land.sum()),
                      "lowest": int(heights[land].min()) * STEP if land.any() else None,
                      "highest": int(heights[land].max()) * STEP if land.any() else None})
    table = heads + kinds + np.array(lengths, "<u4").tobytes()
    words = json.dumps(meta, sort_keys=True).encode()
    return MAGIC + struct.pack("<HHHHII", VERSION, len(SECONDS), STEP, TILE, len(table), len(words)) + table + words + b"".join(bodies), sizes


# ---------------------------------------------------------------------------------------------------------
# The reader: what the app's reader must do.


class Pack:
    def __init__(self, blob):
        self.blob = blob
        magic, version, count, self.step, self.tile, table, words = struct.unpack("<4sHHHHII", blob[:20])
        if magic != MAGIC or version != VERSION:
            raise ValueError("not a heights pack this reader knows")
        self.copies = [struct.unpack_from("<III", blob, 20 + 12 * i) for i in range(count)]
        self.kinds, at = [], 20 + 12 * count
        for seconds, columns, rows in self.copies:
            many = -(-columns // self.tile) * -(-rows // self.tile)
            self.kinds.append(blob[at:at + many])
            at += many
        stored = sum(kind != 0 for kinds in self.kinds for kind in kinds)
        if max((kind for kinds in self.kinds for kind in kinds), default=0) > 2 or at + 4 * stored != 20 + table:
            raise ValueError("the table is not what its length says")
        self.meta = json.loads(blob[20 + table:20 + table + words])
        ends = 20 + table + words + np.cumsum(np.frombuffer(blob, "<u4", stored, at), dtype=np.int64)
        if (int(ends[-1]) if stored else 20 + table + words) != len(blob):
            raise ValueError("the lengths do not fill the file")
        self.ends, self.first = [20 + table + words] + [int(end) for end in ends], [0]
        for kinds in self.kinds:
            self.first.append(self.first[-1] + sum(kind != 0 for kind in kinds))

    def size(self, copy, index):
        """A tile's rows and columns."""
        _, columns, rows = self.copies[copy]
        down, across = divmod(index, -(-columns // self.tile))
        return min(self.tile, rows - down * self.tile), min(self.tile, columns - across * self.tile)

    def tile_at(self, copy, index):
        """A tile's heights, in steps, and which cells are land; None for a tile with no land."""
        kind = self.kinds[copy][index]
        if kind == 0:
            return None
        rows, columns = self.size(copy, index)
        slot = self.first[copy] + sum(k != 0 for k in self.kinds[copy][:index])
        raw = lzma.decompress(self.blob[self.ends[slot]:self.ends[slot + 1]], format=lzma.FORMAT_XZ)
        at, land = 0, [True] * (rows * columns)
        if kind == 2:
            at = (rows * columns + 7) // 8
            land = [raw[i >> 3] >> (i & 7) & 1 == 1 for i in range(rows * columns)]
        heights = [0] * (rows * columns)
        for i in range(rows * columns):
            value, shift = 0, 0
            while True:
                byte = raw[at]
                at += 1
                value |= (byte & 127) << shift
                shift += 7
                if byte < 128:
                    break
            guess = heights[i - 1] if i % columns else heights[i - columns] if i else 0
            heights[i] = guess + (value >> 1 if value % 2 == 0 else -(value + 1 >> 1))
            if not land[i] and value:
                raise ValueError("a cell that is not land carries a step")
        if at != len(raw):
            raise ValueError("a tile has bytes left over")
        return np.array(heights, np.int16).reshape(rows, columns), np.array(land).reshape(rows, columns)

    def height(self, copy, lat, lon):
        """The land's height in metres at a place, from one copy; None where that copy has no land."""
        seconds, columns, rows = self.copies[copy]
        column = int((lon + 180) % 360 * 3600 // seconds) % columns
        row = min(int((90 - lat) * 3600 // seconds), rows - 1)
        found = self.tile_at(copy, row // self.tile * -(-columns // self.tile) + column // self.tile)
        if found is None or not found[1][row % self.tile, column % self.tile]:
            return None
        return int(found[0][row % self.tile, column % self.tile]) * self.step


def decoded(pack, every=1):
    """The stored tiles read, and the SHA-256 of everything a reader gets out of a pack: per tile of every copy, in order,
    its kind as a byte, then for a stored tile each cell's height in steps (int16, little-endian) and each cell's land
    (a byte, 1 for land). The app's reader must give the same (check_maps.swift `heights`, WorldHeightOverviewTests).
    `every` over 1 reads only every such tile of the finest copy (tile 0, `every`, ...), and all of the others: what the
    app's unit test has time for."""
    digest, read = hashlib.sha256(), 0
    for copy, kinds in enumerate(pack.kinds):
        for index, kind in enumerate(kinds):
            if copy == 0 and index % every:
                continue
            digest.update(bytes([kind]))
            found = pack.tile_at(copy, index)
            if found is not None:
                read += 1
                digest.update(found[0].astype("<i2").tobytes() + found[1].astype(np.uint8).tobytes())
    return read, digest.hexdigest()


def compare(blob, copies):
    """Stops unless every tile of every copy reads back as it was packed. Returns the tiles read."""
    pack, read = Pack(blob), 0
    for number, (seconds, (heights, land)) in enumerate(zip(SECONDS, copies)):
        for index, (h, l) in enumerate(zip(cut(heights, seconds), cut(land, seconds))):
            found = pack.tile_at(number, index)
            if (found is None) != (not l.any()) or (found is not None and not (np.array_equal(found[1], l) and np.array_equal(found[0][l], h[l]))):
                sys.exit(f"copy {seconds}, tile {index} does not read back as it was packed")
            read += found is not None
    return read


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("sources", nargs="*", help="ETOPO 2022 GeoTIFFs")
    parser.add_argument("--shore", help="WorldShore.pack")
    parser.add_argument("--out", help="the pack to write")
    parser.add_argument("--partial", action="store_true", help="build from sources that leave some of the world out")
    parser.add_argument("--size-cap", type=int, default=SIZE_CAP)
    parser.add_argument("--check", metavar="PACK", help="open a built pack and decode every tile")
    parser.add_argument("--every", type=int, default=1, help="with --check: only every such tile of the finest copy")
    args = parser.parse_args()
    if args.check:
        with open(args.check, "rb") as fh:
            pack = Pack(fh.read())
        read, digest = decoded(pack, args.every)
        print(f"{read} stored tiles decode; {len(pack.blob)} bytes")
        print("decoded sha256", digest)
        return
    if not (args.sources and args.shore and args.out):
        parser.error("give --shore, --out and the sources")
    sums, counts, tops, files, degrees = gather(args.sources, Shore(args.shore), args.partial)
    copies = [copy(sums, counts, tops, seconds) for seconds in SECONDS]
    meta = dict(META, landFrom="WorldShore.pack " + sha256(args.shore), sourceArcSeconds=sorted({f["arcSeconds"] for f in files}))
    if degrees != 64800:
        meta["partial"] = f"{degrees} of 64800 square degrees"
    blob, sizes = build(copies, meta)
    if len(blob) > args.size_cap:
        sys.exit(f"pack would be {len(blob)} bytes, over the {args.size_cap} cap")
    read = compare(blob, copies)
    with open(args.out, "wb") as fh:
        fh.write(blob)
    report = {"pack": os.path.basename(args.out), "bytes": len(blob), "sha256": hashlib.sha256(blob).hexdigest(), "meta": meta,
              "squareDegreesRead": degrees, "copies": sizes, "tilesReadBack": read, "sources": files}
    with open(args.out + ".report.json", "w") as fh:
        json.dump(report, fh, indent=1)
    print(f"pack {len(blob)} bytes ({len(blob) / 2**20:.2f} MiB, {len(blob) / 1e6:.2f} MB), {read} stored tiles read back; "
          + ", ".join(f"{s['arcSeconds']}\": {s['bytes']}" for s in sizes))
    print("sha256", report["sha256"])


if __name__ == "__main__":
    main()
