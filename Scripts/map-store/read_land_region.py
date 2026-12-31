#!/usr/bin/env python3
"""The reference reader for a map region's land file (`FWL1`): heights, named peaks and park outlines.

    python3 -I Scripts/map-store/read_land_region.py FILE.pack ...     a summary and the "decoded sha256" of each

The format's contract is Scripts/map-store/FWL1-Format.md; this file follows it and nothing else. It imports nothing
from the builder, so the two are held together only by the bytes. Standard library only.

A reader of this format never traps on bad bytes: everything it cannot accept raises `Refused`, and nothing else is
raised for any input (land_selftest.py damages files at random to hold it to that). Opening a file checks its head, its
checksum and every length without unpacking anything; a tile, the peaks and the parks are unpacked when asked for.
"""
import hashlib, lzma, struct, sys, zlib
from collections import namedtuple

MAGIC, VERSION, STEP = b"FWL1", 1, 10
HEAD, TILES, ACROSS = 269, 25, 5
SIDE = 240
CELLS = SIDE * SIDE
MASK = CELLS // 8
UNITS = 250_000                         # steps of 0.00002 degree across a region
LOWEST, HIGHEST = -45, 900              # a tile's numbers, in steps of 10 m
LOWEST_PEAK, HIGHEST_PEAK = -1000, 9000
MOST_BYTES = 16_000_000
MOST_TILE = 2 * MASK + 5 + 3 * CELLS    # a cell's step fits three bytes
MOST_PIECE = 8 << 20
MOST_PEAKS, MOST_PARKS, MOST_POINTS = 60_000, 40_000, 1_000_000
KINDS = {1: "national park", 2: "protected area", 3: "other park"}
SEA, LAND, WATER = 0, 1, 2

Peak = namedtuple("Peak", "height worked_out east north names")
Park = namedtuple("Park", "kind label_here area east north names rings")


class Refused(ValueError):
    """The bytes are not a land file, or a piece of one, that this format allows."""


class Cursor:
    """Reads forward through bytes; running off the end is refused."""

    def __init__(self, data):
        self.data, self.at = data, 0

    def left(self):
        return len(self.data) - self.at

    def take(self, count):
        if count > self.left():
            raise Refused("the bytes end early")
        self.at += count
        return self.data[self.at - count:self.at]

    def varint(self):
        value = 0
        for shift in (0, 7, 14, 21, 28):
            byte = self.take(1)[0]
            value |= (byte & 127) << shift
            if byte < 128:
                if value > 0xFFFFFFFF:
                    raise Refused("a number over 32 bits")
                return value
        raise Refused("a number of more than five bytes")

    def signed(self):
        value = self.varint()
        return (value >> 1) ^ -(value & 1)

    def count(self, least, bytes_each):
        value = self.varint()
        if value < least or value * bytes_each > self.left():
            raise Refused("a count the bytes cannot hold")
        return value

    def names(self, least):
        out = []
        for index in range(3):
            length = self.varint()
            if length > 255 or (index == 0 and length < least):
                raise Refused("a name's length")
            try:
                out.append(bytes(self.take(length)).decode("utf-8"))
            except UnicodeDecodeError:
                raise Refused("a name that is not UTF-8") from None
        return tuple(out)

    def end(self):
        if self.left():
            raise Refused("bytes left over")


def place(east, north):
    if not (0 <= east <= UNITS and 0 <= north <= UNITS):
        raise Refused("a place outside the region")
    return east, north


def unpack(stored, length):
    """An xz stream's bytes. Refused: not xz, cut short, bytes after its end, or not `length` long."""
    try:
        engine = lzma.LZMADecompressor(format=lzma.FORMAT_XZ)
        raw = engine.decompress(bytes(stored), max_length=length + 1)
        done, extra = engine.eof, engine.unused_data
    except (lzma.LZMAError, EOFError, MemoryError):
        raise Refused("not an xz stream") from None
    if not done or extra or len(raw) != length:
        raise Refused("an xz stream of the wrong length")
    return raw


def read_tile(raw, kind):
    """A tile's numbers (in steps of 10 m, held ones too) and what each cell is, row by row from the north-west."""
    cursor, state = Cursor(raw), [LAND] * CELLS
    if kind == 2:
        land, water = cursor.take(MASK), cursor.take(MASK)
        if any(a & b for a, b in zip(land, water)):
            raise Refused("a cell both land and water")
        state = [(land[i >> 3] >> (i & 7) & 1) or (water[i >> 3] >> (i & 7) & 1) * WATER for i in range(CELLS)]
        if LAND not in state or state.count(LAND) == CELLS:
            raise Refused("a mixed tile that is not mixed")
    base, out = cursor.signed(), [0] * CELLS
    for i in range(CELLS):
        if i % SIDE == 0:
            guess = out[i - SIDE] if i else base
        elif i < SIDE:
            guess = out[i - 1]
        else:
            west, north, corner = out[i - 1], out[i - SIDE], out[i - SIDE - 1]
            low, high = (west, north) if west < north else (north, west)
            guess = low if corner >= high else high if corner <= low else west + north - corner
        step = cursor.signed()
        if step and state[i] != LAND:
            raise Refused("a step on a cell that is not land")
        if not LOWEST <= guess + step <= HIGHEST:
            raise Refused("a height outside the range")
        out[i] = guess + step
    cursor.end()
    return out, state


def read_peaks(raw, count):
    cursor, out, height = Cursor(raw), [], None
    for _ in range(count):
        number = cursor.varint()
        height = (number >> 1) + LOWEST_PEAK if height is None else height - (number >> 1)
        if not LOWEST_PEAK <= height <= HIGHEST_PEAK:
            raise Refused("a peak's height")
        out.append(Peak(height, bool(number & 1), *place(cursor.varint(), cursor.varint()), cursor.names(1)))
    cursor.end()
    return out


def read_parks(raw, count):
    cursor, out, area, points = Cursor(raw), [], None, 0
    for _ in range(count):
        mark = cursor.take(1)[0]
        kind = mark & 3
        if kind == 0 or mark > 7:
            raise Refused("a park's kind")
        number = cursor.varint()
        area = number if area is None else area - number
        if area < 0:
            raise Refused("a park's area")
        label = place(cursor.varint(), cursor.varint())
        names, rings = cursor.names(0), []
        for _ in range(cursor.count(1, 7)):
            many, (east, north), ring = cursor.count(3, 2), label, []
            points += many
            if points > MOST_POINTS:
                raise Refused("too many points")
            for _ in range(many):
                east, north = place(east + cursor.signed(), north + cursor.signed())
                ring.append((east, north))
            rings.append(ring)
        out.append(Park(kind, bool(mark & 4), area, *label, names, rings))
    cursor.end()
    return out


class Region:
    """One opened land file."""

    def __init__(self, data):
        data = bytes(data)
        if len(data) < HEAD:
            raise Refused("shorter than the head")
        magic, version, step, self.south, self.west, self.day, length, crc = struct.unpack_from("<4sBBhhHII", data)
        if magic != MAGIC or version != VERSION or step != STEP:
            raise Refused("not an FWL1 file of version 1")
        if self.south % 10 or self.west % 10 or not (-180 <= self.south <= 170 and -360 <= self.west <= 350):
            raise Refused("the corner")
        if length != len(data) or length > MOST_BYTES:
            raise Refused("the length")
        if zlib.crc32(data[20:], zlib.crc32(data[:16])) != crc:
            raise Refused("the checksum")
        peaks, parks = struct.unpack_from("<III", data, 20), struct.unpack_from("<III", data, 32)
        self.kinds = data[44:69]
        if max(self.kinds) > 2 or not any(self.kinds):
            raise Refused("the tiles' kinds")
        sizes = list(struct.iter_unpack("<II", data[69:HEAD]))
        for kind, (stored, raw) in zip(self.kinds, sizes):
            if (stored == 0) != (kind == 0) or (raw == 0) != (kind == 0) or raw > MOST_TILE:
                raise Refused("a tile's lengths")
        for (count, stored, raw), most in ((peaks, MOST_PEAKS), (parks, MOST_PARKS)):
            if (count == 0) != (stored == 0) or (count == 0) != (raw == 0) or count > most or raw > MOST_PIECE:
                raise Refused("the peaks' or the parks' numbers")
        self.data, self.places, at = data, [], HEAD
        for stored, raw in sizes + [peaks[1:], parks[1:]]:
            self.places.append((at, stored, raw))
            at += stored
        if at != length:
            raise Refused("the lengths do not fill the file")
        self.peak_count, self.park_count = peaks[0], parks[0]

    def raw(self, index):
        at, stored, length = self.places[index]
        return unpack(self.data[at:at + stored], length)

    def tile(self, index):
        """(numbers, states) of a tile, or None when it has no land."""
        return read_tile(self.raw(index), self.kinds[index]) if self.kinds[index] else None

    def peaks(self):
        return read_peaks(self.raw(TILES), self.peak_count) if self.peak_count else []

    def parks(self):
        return read_parks(self.raw(TILES + 1), self.park_count) if self.park_count else []

    def sizes(self):
        """Stored bytes of the heights, the peaks and the parks."""
        stored = [size for _, size, _ in self.places]
        return sum(stored[:TILES]), stored[TILES], stored[TILES + 1]


def inside(rings, east, north):
    """Whether a place is inside a park: even-odd over all its rings."""
    odd = False
    for ring in rings:
        for (ax, ay), (bx, by) in zip(ring, ring[1:] + ring[:1]):
            if (ay > north) != (by > north):
                side = (bx - ax) * (north - ay) - (east - ax) * (by - ay)       # over 0: the crossing is east of the place
                odd ^= side > 0 if by > ay else side < 0
    return odd


def digest(south, west, day, tiles, peaks, parks):
    """The "decoded sha256" of FWL1-Format.md. `tiles` is 25 of (kind, numbers, states), with None twice for kind 0."""
    whole = hashlib.sha256(struct.pack("<hhH", south, west, day))

    def names(three):
        packed = [name.encode("utf-8") for name in three]
        return b"".join(struct.pack("<H", len(name)) + name for name in packed)

    for kind, numbers, states in tiles:
        whole.update(bytes([kind]))
        if kind:
            whole.update(struct.pack(f"<{CELLS}h", *numbers) + bytes(states))
    whole.update(struct.pack("<I", len(peaks)))
    for p in peaks:
        whole.update(struct.pack("<iBII", p.height, p.worked_out, p.east, p.north) + names(p.names))
    whole.update(struct.pack("<I", len(parks)))
    for p in parks:
        whole.update(struct.pack("<BBIII", p.kind, p.label_here, p.area, p.east, p.north) + names(p.names) + struct.pack("<I", len(p.rings)))
        for ring in p.rings:
            whole.update(struct.pack(f"<{1 + 2 * len(ring)}I", len(ring), *(v for point in ring for v in point)))
    return whole.hexdigest()


def read_all(data):
    """Everything a file holds: the region, its 25 tiles, its peaks and its parks."""
    region = Region(data)
    tiles = [(kind, *(region.tile(index) or (None, None))) for index, kind in enumerate(region.kinds)]
    return region, tiles, region.peaks(), region.parks()


def check(paths):
    """Decodes every file and prints what it holds. Returns the exit code."""
    bad = 0
    for path in paths:
        try:
            with open(path, "rb") as fh:
                region, tiles, peaks, parks = read_all(fh.read())
        except (Refused, OSError) as why:
            print(f"{path}: refused: {why}")
            bad += 1
            continue
        heights, peak_bytes, park_bytes = region.sizes()
        print(f"{path}: {region.south / 2:g} N {region.west / 2:g} E, {len(region.data)} bytes: {sum(k > 0 for k in region.kinds)} tiles "
              f"{heights}, {len(peaks)} peaks {peak_bytes}, {len(parks)} parks {park_bytes}")
        print("decoded sha256", digest(region.south, region.west, region.day, tiles, peaks, parks))
    return 1 if bad else 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sys.exit(check(sys.argv[1:]))
