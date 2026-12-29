#!/usr/bin/env python3
"""The reference reader for the watch's topographic squares (`FWT1`) and the groups they are stored in (`FWG1`).

    python3 Scripts/map-store/read_topo_square.py SQUARE.fwt          a summary, and a SHA-256 of what each cell and the whole decode to
    python3 Scripts/map-store/read_topo_square.py --group GROUP.pack  the group's list, then each square's summary

The format's contract is Scripts/map-store/FWT1-Format.md; this file follows it and nothing else. It imports nothing
from the builder, so the two are held together only by the bytes. Standard library only.

A reader of this format never traps on bad bytes: everything it cannot accept raises `Refused`, and nothing else is
raised for any input (topo_selftest.py damages squares at random to hold it to that). Opening a square checks its head,
its checksum and its list of cells without unpacking anything. A cell is unpacked only when asked for, and a bad cell
is refused alone: the square's other cells still read.
"""
import hashlib, json, lzma, struct, sys, zlib

MAGIC, GROUP_MAGIC, VERSION = b"FWT1", b"FWG1", 1
HEAD, ENTRY = 53, 12                    # a square's fixed head; a line of its list of cells
GROUP_HEAD, GROUP_ENTRY = 20, 12
PART = 500_000                          # a stored file
MOST_PARTS = 32                         # the most files one group fills
MOST_GROUP = PART * MOST_PARTS
UNITS = 10_000                          # steps of 0.00001 degree across a cell
SIDES = {1: 120, 2: 360}                # heights across a cell, by tier
LOWEST, HIGHEST = -1000, 9000           # metres; a height outside is refused
MOST_LINES, MOST_ROUTES = 4 << 20, 1 << 20      # unpacked bytes of a cell's map lines, of a square's routes
SOURCES = {1: "Copernicus GLO-30", 2: "USGS 3DEP 1 arc-second", 3: "Copernicus GLO-90"}
WAYS, LINES, AREAS, PEAK = range(1, 7), range(7, 11), range(11, 13), 13
KINDS = {1: "trail", 2: "track", 3: "footway", 4: "main road", 5: "minor road", 6: "town street", 7: "stream",
         8: "river", 9: "national park edge", 10: "park edge", 11: "woods", 12: "water", 13: "peak"}
NETWORKS, COLOURS = 4, 9                # the highest network and colour codes of a route


class Refused(ValueError):
    """The bytes are not a square, a group or a cell this format allows."""


class Cursor:
    """Reads forward through bytes; running off the end is refused."""

    def __init__(self, data):
        self.data, self.at = data, 0

    def left(self):
        return len(self.data) - self.at

    def u8(self):
        if self.at >= len(self.data):
            raise Refused("the bytes end early")
        self.at += 1
        return self.data[self.at - 1]

    def take(self, count):
        if count > self.left():
            raise Refused("the bytes end early")
        self.at += count
        return self.data[self.at - count:self.at]

    def varint(self):
        value = 0
        for shift in (0, 7, 14, 21, 28):
            byte = self.u8()
            value |= (byte & 127) << shift
            if byte < 128:
                if value > 0xFFFFFFFF:
                    raise Refused("a number over 32 bits")
                return value
        raise Refused("a number of more than five bytes")

    def count(self, least_bytes_each):
        """A count of things that each take at least that many bytes: more than the bytes left can hold is refused."""
        value = self.varint()
        if value * least_bytes_each > self.left():
            raise Refused("a count the bytes cannot hold")
        return value

    def text(self, least=0):
        length = self.varint()
        if not least <= length <= 255:
            raise Refused("a name's length")
        try:
            return bytes(self.take(length)).decode("utf-8")
        except UnicodeDecodeError:
            raise Refused("a name that is not UTF-8") from None


def unzig(value):
    return (value >> 1) ^ -(value & 1)


def unpack(stored, exactly=None, at_most=None):
    """An xz stream's bytes. Refused: not xz, cut short, bytes after its end, or not the length the square says."""
    limit = exactly if exactly is not None else at_most
    try:
        engine = lzma.LZMADecompressor(format=lzma.FORMAT_XZ)
        raw = engine.decompress(bytes(stored), max_length=limit + 1)
        done, extra = engine.eof, engine.unused_data
    except (lzma.LZMAError, EOFError, MemoryError):
        raise Refused("not an xz stream") from None
    if not done or extra or len(raw) > limit or (exactly is not None and len(raw) != exactly):
        raise Refused("an xz stream of the wrong length")
    return raw


def read_heights(stored, side):
    """A cell's heights in metres, row by row from its north-west corner."""
    raw = unpack(stored, exactly=side * side * 2)
    low, high, out = raw[:side * side], raw[side * side:], [0] * (side * side)
    for i in range(side):
        row = i * side
        for j in range(side):
            k = row + j
            if i == 0:
                guess = out[k - 1] if j else 0
            elif j == 0:
                guess = out[k - side]
            else:
                west, north, corner = out[k - 1], out[k - side], out[k - side - 1]
                if corner >= max(west, north):
                    guess = min(west, north)
                elif corner <= min(west, north):
                    guess = max(west, north)
                else:
                    guess = west + north - corner
            value = guess + unzig(low[k] | high[k] << 8)
            if not LOWEST <= value <= HIGHEST:
                raise Refused("a height outside the range")
            out[k] = value
    return out


def read_points(cursor, least):
    count = cursor.count(2)
    if count < least:
        raise Refused("too few points")
    east, north = cursor.varint(), cursor.varint()
    points = []
    for index in range(count):
        if index:
            east, north = east + unzig(cursor.varint()), north + unzig(cursor.varint())
        if not (0 <= east <= UNITS and 0 <= north <= UNITS):
            raise Refused("a point outside its cell")
        points.append([east, north])
    return points


def read_name(cursor, names):
    ref = cursor.varint()
    if ref > len(names):
        raise Refused("a name that is not in the cell's list")
    return names[ref - 1] if ref else ""


def read_marks(cursor, route_count):
    """The routes a way carries: numbers in the square's list, ascending."""
    marks, last = [], -1
    for _ in range(cursor.count(1)):
        step = cursor.varint()
        last = last + step + 1
        if last >= route_count:
            raise Refused("a route that is not in the square's list")
        marks.append(last)
    return marks


def read_lines(stored, raw_length, route_count):
    """A cell's map lines, as {kind: [feature, ...]}; the shapes are in FWT1-Format.md."""
    cursor = Cursor(unpack(stored, exactly=raw_length))
    names = [cursor.text(least=1) for _ in range(cursor.count(2))]
    out, last_kind = {}, 0
    while cursor.left():
        kind = cursor.u8()
        if kind <= last_kind or kind not in KINDS:
            raise Refused("a kind out of order or unknown")
        last_kind, items = kind, []
        count = cursor.count(3)
        if count == 0:
            raise Refused("an empty section")
        for _ in range(count):
            name = read_name(cursor, names)
            if kind in WAYS:
                marks = read_marks(cursor, route_count)
                items.append([name, marks, read_points(cursor, 2)])
            elif kind in LINES:
                items.append([name, read_points(cursor, 2)])
            elif kind in AREAS:
                rings = cursor.count(7)
                if rings == 0:
                    raise Refused("an area with no ring")
                items.append([name, [read_points(cursor, 3) for _ in range(rings)]])
            else:
                height, east, north = cursor.varint(), cursor.varint(), cursor.varint()
                if height > HIGHEST - LOWEST + 1 or east > UNITS or north > UNITS:
                    raise Refused("a peak outside its cell or the height range")
                items.append([name, height + LOWEST - 1 if height else None, east, north])
        out[str(kind)] = items
    return out


def read_routes(stored, raw_length):
    cursor = Cursor(unpack(stored, exactly=raw_length))
    routes = []
    for _ in range(cursor.count(4)):
        name, ref, network, colour = cursor.text(), cursor.text(), cursor.u8(), cursor.u8()
        if network > NETWORKS or colour > COLOURS:
            raise Refused("a route's network or colour")
        routes.append([name, ref, network, colour])
    if cursor.left():
        raise Refused("bytes after the routes")
    return routes


class Square:
    """One opened square. `tiers[k]` is cell k's tier (0 none, 1 small, 2 full); k = row * 10 + column, from the north-west."""

    def __init__(self, data):
        data = bytes(data)
        if len(data) < HEAD:
            raise Refused("shorter than a square's head")
        magic, version, source, south, west, self.osm_day, length, crc = struct.unpack_from("<4sBBhhHII", data, 0)
        if magic != MAGIC or version != VERSION:
            raise Refused("not an FWT1 square of version 1")
        if source not in SOURCES or not (-90 <= south <= 89 and -180 <= west <= 179):
            raise Refused("the heights' source or the corner")
        if length != len(data) or length > MOST_GROUP:
            raise Refused("the length")
        if zlib.crc32(data[:16] + data[20:]) != crc:
            raise Refused("the checksum")
        self.data, self.source, self.south, self.west = data, source, south, west
        self.tiers = [data[20 + k // 4] >> (k % 4 * 2) & 3 for k in range(100)]
        if 3 in self.tiers or not any(self.tiers):
            raise Refused("the tiers")
        packed, raw = struct.unpack_from("<II", data, 45)
        if raw > MOST_ROUTES or (packed == 0) != (raw == 0):
            raise Refused("the routes' lengths")
        cells = [k for k in range(100) if self.tiers[k]]
        at = HEAD + ENTRY * len(cells)
        if at > length:
            raise Refused("the list of cells")
        self._routes, self._route_list = (at, packed, raw), None
        at += packed
        self._cells = {}
        for slot, k in enumerate(cells):
            heights, lines, lines_raw = struct.unpack_from("<III", data, HEAD + ENTRY * slot)
            if heights == 0 or lines_raw > MOST_LINES or (lines == 0) != (lines_raw == 0):
                raise Refused("a cell's lengths")
            self._cells[k] = (at, heights, lines, lines_raw)
            at += heights + lines
            if at > length:
                raise Refused("the cells run past the end")
        if at != length:
            raise Refused("bytes after the last cell")

    def routes(self):
        """The square's hiking routes: [name, ref, network, colour]. A way's marks are numbers in this list."""
        if self._route_list is None:
            at, packed, raw = self._routes
            self._route_list = read_routes(self.data[at:at + packed], raw) if packed else []
        return self._route_list

    def stored(self, k):
        """A cell's stored bytes: (heights, map lines), or None for a cell with no tier."""
        if k not in self._cells:
            return None
        at, heights, lines, _ = self._cells[k]
        return heights, lines

    def cell(self, k):
        """Cell k unpacked: {"tier", "side", "heights", "features"}, or None when its tier is none."""
        if k not in self._cells:
            return None
        at, heights, lines, lines_raw = self._cells[k]
        side = SIDES[self.tiers[k]]
        features = read_lines(self.data[at + heights:at + heights + lines], lines_raw, len(self.routes())) if lines else {}
        return {"tier": self.tiers[k], "side": side, "heights": read_heights(self.data[at:at + heights], side),
                "features": features}


def digest(cell):
    """A SHA-256 of everything a cell holds, the same from the builder's own copy and from this reader's."""
    body = struct.pack(f"<B{len(cell['heights'])}h", cell["tier"], *cell["heights"])
    text = json.dumps(cell["features"], ensure_ascii=False, separators=(",", ":"), sort_keys=True)
    return hashlib.sha256(body + text.encode("utf-8")).hexdigest()


def square_digest(square, digests=None):
    """A SHA-256 of everything a square holds: its head, tiers and routes, then every cell's own digest. The app's reader
    gives the same (`check_maps.swift topo`, and WorldTopoSquareTests over Tests/TestData/Topo-Sample-Group.pack).
    `digests` is the cells' own in order, when the caller has them already."""
    head = [square.south, square.west, square.source, square.osm_day, square.tiers, square.routes()]
    whole = hashlib.sha256(json.dumps(head, ensure_ascii=False, separators=(",", ":")).encode("utf-8"))
    for one in digests if digests is not None else [digest(square.cell(k)) for k in range(100) if square.tiers[k]]:
        whole.update(one.encode("ascii"))
    return whole.hexdigest()


def read_group(data):
    """A group's list: [(south, west, offset, length)]. Checks the list, not the squares."""
    data = bytes(data)
    if len(data) < GROUP_HEAD:
        raise Refused("shorter than a group's head")
    magic, version, side, south, west, count, length, crc = struct.unpack_from("<4sBBhhHII", data, 0)
    if magic != GROUP_MAGIC or version != VERSION or side not in (1, 2, 4, 8, 16, 32):
        raise Refused("not an FWG1 group of version 1")
    if length != len(data) or length > MOST_GROUP or not 1 <= count <= side * side:
        raise Refused("the group's length or count")
    end = GROUP_HEAD + GROUP_ENTRY * count
    if end > length or zlib.crc32(data[:16] + data[GROUP_HEAD:end]) != crc:
        raise Refused("the group's list")
    entries, at, last = [], end, None
    for index in range(count):
        s, w, offset, size = struct.unpack_from("<hhII", data, GROUP_HEAD + GROUP_ENTRY * index)
        inside = south <= s < south + side and west <= w < west + side
        if not inside or offset != at or size < HEAD or (last is not None and (s, w) <= last):
            raise Refused("a square out of place in the group")
        at, last = at + size, (s, w)
        if at > length:
            raise Refused("a square past the group's end")
        entries.append((s, w, offset, size))
    if at != length:
        raise Refused("bytes after the group's last square")
    return entries


def parts(offset, length):
    """The stored files, numbered from 0, that hold `length` bytes from `offset` of a group."""
    return range(offset // PART, (offset + length - 1) // PART + 1)


def group_square(data, entry):
    """The square a group's list points at, opened; refused if it is not the square the list names."""
    south, west, offset, length = entry
    square = Square(bytes(data)[offset:offset + length])
    if (square.south, square.west) != (south, west):
        raise Refused("the group's list names another square")
    return square


def summary(square):
    lines = [f"{square.south:+d} {square.west:+d}  heights: {SOURCES[square.source]}  "
             f"cells: {square.tiers.count(1)} small, {square.tiers.count(2)} full  "
             f"routes: {len(square.routes())}  {len(square.data):,} bytes"]
    digests = []
    for k in range(100):
        cell = square.cell(k)
        if cell:
            count = sum(len(v) for v in cell["features"].values())
            digests.append(digest(cell))
            lines.append(f"  cell {k:2d} tier {cell['tier']} {count:6d} features  {digests[-1]}")
    lines.append(f"decoded sha256 {square_digest(square, digests)}")
    return "\n".join(lines)


def main(args):
    if len(args) == 2 and args[0] == "--group":
        with open(args[1], "rb") as fh:
            data = fh.read()
        for entry in read_group(data):
            print(f"{entry[0]:+d} {entry[1]:+d} at {entry[2]:,}, {entry[3]:,} bytes, files {list(parts(entry[2], entry[3]))}")
            print(summary(group_square(data, entry)))
    elif len(args) == 1:
        with open(args[0], "rb") as fh:
            print(summary(Square(fh.read())))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except Refused as why:
        sys.exit(f"refused: {why}")
