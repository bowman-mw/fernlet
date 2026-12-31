#!/usr/bin/env python3
"""Build one region's land file (`FWL1`): the heights, named peaks and park outlines of a 5 x 5 degree square.

    python3 -I Scripts/map-store/build_land_region.py --south 80 --west -220 --heights SOURCES15 \
        --shore App/Fernlet/World/Atlas/WorldShore.pack --osm-day 2026-12-28 --out PACKS/land EXTRACT.geojsonseq[.gz] ...

    python3 -I Scripts/map-store/build_land_region.py --check FILE.pack ...

Only the build machine does this; the app never fetches any of the sources. The format's contract is
Scripts/map-store/FWL1-Format.md, the reference reader is read_land_region.py and the self-test is land_selftest.py,
all beside this file. build_world.py --land runs this for the world.

--south and --west are the square's south-west corner in half degrees, multiples of 10. Writes <n|s>LLL<e|w>LLL-10.pack,
the name build_edition.py reads. Before it writes, it opens the file with the reference reader and compares every tile,
peak and park with what was packed; a difference stops it. A square with no land is not written. --check decodes built
files and prints a "decoded sha256" for each, which the app's reader has to match. Needs numpy.

Inputs:
    --heights  the folder of NOAA's 288 ETOPO 2022 tiles at 15 arc-seconds (build_heights_overview.py has the address).
               One of them holds a whole region.
    --shore    the shore pack: which cells are land, inland water and sea.
    extracts   OpenStreetMap parks and peaks as line-delimited GeoJSON, every park whole past the square's edge. The
               filter is KEEP_LAND in fetch_map_sources.py; split_land_sources.py makes the extracts.

What is kept:
    peaks   `natural=peak` or `natural=volcano` with a name, highest first, at most 60,000. The height is OpenStreetMap's
            `ele`. Where that is missing, not a plain number, or more than ELE_OFF metres from the ground there (most
            often feet), the highest of the nine height cells round the peak ranks it instead and is marked worked out.
    parks   national parks (`boundary=national_park` or protect_class 2), protected areas and nature reserves
            (`boundary=protected_area`, `leisure=nature_reserve`), and other parks (`leisure=park`) of PARK_KM2 or more.
            Anything under LEAST_M2 is dropped, a park's small pieces and holes too. Outlines are thinned to PARK_M.
"""
import argparse, gzip, json, math, os, re, site, struct, sys, zlib, lzma

sys.path.append(site.getusersitepackages())     # numpy may live there (run with -I)
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_heights_overview as overview  # noqa: E402
import read_land_region as reader  # noqa: E402

SIDE = 10                       # half degrees
PER_DEGREE = 50_000             # steps of a place in a degree
CELLS = reader.SIDE             # height cells across a degree
LOWEST = overview.LOWEST
ELE_OFF = 600                   # metres
PARK_KM2, LEAST_M2, PARK_M = 0.2, 5_000.0, 15.0
EARTH_M = 6_371_008.8
NATIONAL, PROTECTED, OTHER = 1, 2, 3


# ---------------------------------------------------------------------------------------------------------
# Bytes.


def varint(value, out):
    while value > 127:
        out.append(value & 127 | 128)
        value >>= 7
    out.append(value)


def zig(value):
    return value * 2 if value >= 0 else -value * 2 - 1


def xz(raw):
    return lzma.compress(bytes(raw), format=lzma.FORMAT_XZ, check=lzma.CHECK_NONE, filters=overview.XZ_FILTERS)


def put_names(names, out):
    for name in names:
        data = name.encode("utf-8")
        varint(len(data), out)
        out += data


def names_of(tags):
    """The local, English and Spanish names; the last two empty when missing or the same as the first."""
    out = []
    for key in ("name", "name:en", "name:es"):
        text = " ".join(str(tags.get(key) or "").split())
        while len(text.encode("utf-8")) > 255:
            text = text[:-1]
        out.append(text)
    return (out[0], *("" if other == out[0] else other for other in out[1:]))


# ---------------------------------------------------------------------------------------------------------
# Heights.


def source_path(folder, south, west):
    """The 15 x 15 degree source tile that holds the region whose south-west corner is given in whole degrees."""
    north, left = -(-(south + 5) // 15) * 15, west // 15 * 15
    return os.path.join(folder, f"ETOPO_2022_v1_15s_{'N' if north >= 0 else 'S'}{abs(north):02d}{'E' if left >= 0 else 'W'}{abs(left):03d}_surface.tif")


def states(shore, lat, lon):
    """What each cell of a square degree is, by the shore pack at the cell's centre."""
    index, centres = (89 - lat) * 360 + lon + 180, (np.arange(CELLS) + 0.5) / CELLS
    if shore.coast[index] == 0:
        return np.full((CELLS, CELLS), reader.SEA, np.uint8)
    out = np.full((CELLS, CELLS), reader.LAND, np.uint8)
    if shore.water[index]:
        level = 32 if shore.water[index] == 1 else 64
        at = (centres * 10 * level).astype(int)
        out[shore.mask(("water", index), level)[np.ix_(at, at)]] = reader.WATER
    if shore.coast[index] == 2:
        at = (centres * 1280).astype(int)
        out[~shore.mask(("coast", index), 128)[np.ix_(at, at)]] = reader.SEA
    return out


def ground(folder, shore, south, west):
    """The region's heights in metres, 1200 x 1200 from the north-west, and what each cell is."""
    path = source_path(folder, south, west)
    source = overview.Tiff(path)
    if source.per != CELLS or not (source.west <= west and west + 5 <= source.east and source.south <= south and south + 5 <= source.north):
        sys.exit(f"{path}: not the 15 arc-second tile its name says")
    metres = source.rows((source.north - south - 5) * CELLS, (source.north - south) * CELLS)[:, (west - source.west) * CELLS:(west + 5 - source.west) * CELLS]
    what = np.block([[states(shore, south + 4 - r, west + c) for c in range(5)] for r in range(5)])
    known = np.isfinite(metres) & (metres >= LOWEST)
    if source.empty is not None:
        known &= metres != source.empty
    what[(what == reader.LAND) & ~known] = reader.SEA
    return np.where(known, metres, np.nan), what


def pack_tile(heights, what):
    """A tile's kind, its bytes before xz, and its numbers with the held ones filled in. `heights` in steps."""
    land = what == reader.LAND
    if not land.any():
        return 0, b"", None
    base = int(heights[land][0])
    rows, ground_, out = heights.tolist(), land.tolist(), bytearray()
    varint(zig(base), out)
    held = np.empty(heights.shape, np.int16)
    above = None
    for r, row in enumerate(rows):
        now = []
        for c, value in enumerate(row):
            if c == 0:
                guess = above[0] if r else base
            elif r == 0:
                guess = now[-1]
            else:
                w, n, corner = now[-1], above[c], above[c - 1]
                low, high = (w, n) if w < n else (n, w)
                guess = low if corner >= high else high if corner <= low else w + n - corner
            if ground_[r][c]:
                varint(zig(value - guess), out)
            else:
                value = guess
                out.append(0)
            now.append(value)
        held[r], above = now, now
    if land.all():
        return 1, bytes(out), held
    masks = [np.packbits((what == kind).ravel(), bitorder="little").tobytes() for kind in (reader.LAND, reader.WATER)]
    return 2, b"".join(masks) + bytes(out), held


# ---------------------------------------------------------------------------------------------------------
# OpenStreetMap.


def read_features(paths):
    """Every feature of the extracts once, as (id, tags, geometry)."""
    seen = set()
    for path in paths:
        with (gzip.open if path.endswith(".gz") else open)(path, "rt", encoding="utf-8") as fh:
            for line in fh:
                line = line.strip().lstrip("\x1e")
                if not line:
                    continue
                f = json.loads(line)
                key = f.get("id") or hash(line)
                if key not in seen:
                    seen.add(key)
                    yield key, f.get("properties") or {}, f["geometry"]


def park_kind(tags, shape):
    """Which kind of park a feature is, or None."""
    if shape not in ("Polygon", "MultiPolygon"):
        return None
    if tags.get("boundary") == "national_park" or str(tags.get("protect_class")) == "2":
        return NATIONAL
    if tags.get("boundary") == "protected_area" or tags.get("leisure") == "nature_reserve":
        return PROTECTED
    return OTHER if tags.get("leisure") == "park" else None


def is_peak(tags, shape):
    return shape == "Point" and tags.get("natural") in ("peak", "volcano") and names_of(tags)[0] != ""


def ele(value):
    """OpenStreetMap's `ele` in whole metres, or None when it is missing, not a plain number or out of range."""
    match = re.fullmatch(r"\s*(-?\d+(?:\.\d+)?)\s*m?\s*", str(value or ""))
    metres = math.floor(float(match[1]) + 0.5) if match else None
    return metres if metres is not None and reader.LOWEST_PEAK <= metres <= reader.HIGHEST_PEAK else None


def make_peak(tags, point, metres, corner):
    """A peak in this region, or None when it lies in another. `metres` is the region's heights, `corner` its own in steps."""
    east, north = round(point[0] * PER_DEGREE) - corner[0], round(point[1] * PER_DEGREE) - corner[1]
    if not (0 <= east < reader.UNITS and 0 <= north < reader.UNITS):
        return None
    share = reader.UNITS / metres.shape[1]
    row, column = min(int((reader.UNITS - north) / share), metres.shape[0] - 1), int(east / share)
    near = metres[max(row - 1, 0):row + 2, max(column - 1, 0):column + 2]
    near = near[np.isfinite(near)]
    given, top = ele(tags.get("ele")), int(math.floor(near.max() + 0.5)) if len(near) else None
    good = given is not None and (top is None or near.min() - ELE_OFF <= given <= near.max() + ELE_OFF)
    height = given if good else min(max(top if top is not None else 0, reader.LOWEST_PEAK), reader.HIGHEST_PEAK)
    return reader.Peak(height, not good, east, north, names_of(tags))


def ring_m2(ring):
    """A closed ring's area on the globe, in square metres."""
    at = np.radians(np.asarray([p[:2] for p in ring], float))
    turn, high = np.diff(at[:, 0]), np.sin(at[:, 1])
    return abs(float((turn * (high[1:] + high[:-1])).sum())) / 2 * EARTH_M * EARTH_M


def simplify(ring, tolerance, k_east):
    """A closed ring (first point again at the end) thinned by Douglas and Peucker. Points in steps, the tolerance in metres."""
    m = np.asarray(ring, float) * (111_320 / PER_DEGREE) * (k_east, 1)
    keep = np.zeros(len(m), bool)
    keep[0] = keep[-1] = True
    stack = [(0, len(m) - 1)]
    while stack:
        a, b = stack.pop()
        if b <= a + 1:
            continue
        way, off = m[b] - m[a], m[a + 1:b] - m[a]
        length = float((way * way).sum())
        along = np.clip((off * way).sum(axis=1) / length, 0, 1)[:, None] * way if length else 0
        far = np.hypot(*(off - along).T)
        k = int(np.argmax(far))
        if far[k] > tolerance:
            stack += [(a, a + 1 + k), (a + 1 + k, b)]
            keep[a + 1 + k] = True
    return [p for p, kept in zip(ring, keep) if kept]


def tidy(ring):
    """A ring without repeats and without its first point again at the end, or None when nothing is left."""
    ring = [p for i, p in enumerate(ring) if p != ring[i - 1]]
    turn = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1]))
    return ring if len(ring) >= 3 and turn else None


def clip(ring):
    """The part of a ring inside the region, by Sutherland and Hodgman; it runs along the edge where it was cut."""
    for axis, bound, sign in ((0, 0, 1), (0, reader.UNITS, -1), (1, 0, 1), (1, reader.UNITS, -1)):
        out = []
        for i, b in enumerate(ring):
            a = ring[i - 1]
            a_in, b_in = (a[axis] - bound) * sign >= 0, (b[axis] - bound) * sign >= 0
            if a_in != b_in:
                other = round(a[1 - axis] + (bound - a[axis]) * (b[1 - axis] - a[1 - axis]) / (b[axis] - a[axis]))
                out.append((bound, other) if axis == 0 else (other, bound))
            if b_in:
                out.append(b)
        ring = out
    return tidy(ring) if ring else None


def label(rings):
    """A place well inside a park: of the widest stretches along some lines across it, the one farthest from any edge,
    then moved while that takes it farther. None when no whole step lies inside (a sliver)."""
    a = np.concatenate([np.asarray(r, float) for r in rings])
    b = np.concatenate([np.asarray(r[1:] + r[:1], float) for r in rings])
    (ax, ay), (bx, by) = a.T, b.T
    wx, wy = bx - ax, by - ay
    size, slope = np.maximum(wx * wx + wy * wy, 1e-9), wx / np.where(wy == 0, 1, wy)

    def best_of(places):
        """The place farthest inside, as (how far, x, y); how far is negative outside."""
        out = []
        for start in range(0, len(places), max(1_000_000 // len(ax), 1)):       # at most a million pairs at a time
            x, y = np.array(places[start:start + max(1_000_000 // len(ax), 1)], float).T[:, :, None]
            t = np.clip(((x - ax) * wx + (y - ay) * wy) / size, 0, 1)
            off = np.sqrt(((ax + t * wx - x) ** 2 + (ay + t * wy - y) ** 2).min(axis=1))
            odd = (((ay > y) != (by > y)) & (ax + (y - ay) * slope > x)).sum(axis=1) % 2
            out += np.where(odd == 1, off, -off).tolist()
        return max((far, *place) for far, place in zip(out, places))

    low, high, places = ay.min(), ay.max(), []
    for y in sorted({int(low + (high - low) * (i + 0.5) / 48) for i in range(48)}):
        cross = (ay > y) != (by > y)
        at = np.sort(ax[cross] + (y - ay[cross]) * slope[cross])
        if len(at) > 1:
            k = int(np.argmax(at[1::2] - at[::2]))
            places.append((int(round((at[2 * k] + at[2 * k + 1]) / 2)), y))
    best = best_of(places) if places else (0.0, 0, 0)
    if best[0] <= 0:
        return None
    step = max(int(best[0]), 1)
    while step:
        nxt = best_of([(best[1] + i * step, best[2] + j * step) for i in (-1, 0, 1) for j in (-1, 0, 1)])
        if nxt[0] > best[0] + 1e-6:
            best = nxt
        else:
            step //= 2
    return best[1], best[2]


def make_park(kind, tags, geometry, corner, smallest_m2, tolerance, left_out=None):
    """A park's part in this region, or None: too small, none of it here, or a sliver with no whole step inside. `left_out`
    counts the small ones and the slivers."""
    left_out = {} if left_out is None else left_out
    polygons = [geometry["coordinates"]] if geometry["type"] == "Polygon" else geometry["coordinates"]
    sizes = [[ring_m2(ring) for ring in polygon] for polygon in polygons]
    area = sum(s[0] - sum(s[1:]) for s in sizes)
    if area < smallest_m2:
        left_out["parks_small"] = left_out.get("parks_small", 0) + 1
        return None
    whole = []
    for polygon, size in zip(polygons, sizes):
        if size[0] < LEAST_M2:
            continue
        for ring, m2 in zip(polygon, size):
            if m2 < LEAST_M2:
                continue
            steps = [(round(p[0] * PER_DEGREE) - corner[0], round(p[1] * PER_DEGREE) - corner[1]) for p in ring]
            middle = (min(p[1] for p in ring) + max(p[1] for p in ring)) / 2
            thin = tidy(simplify(steps, tolerance, math.cos(math.radians(middle))))
            if thin:
                whole.append(thin)
    here = [cut for cut in map(clip, whole) if cut]
    if not here:
        return None
    at = label(whole)
    mine = at is not None and all(0 <= v < reader.UNITS for v in at) and reader.inside(here, *at)
    if not mine:
        at = label(here)
        if at is None or not reader.inside(here, *at):
            left_out["parks_slivers"] = left_out.get("parks_slivers", 0) + 1
            return None
    return reader.Park(kind, mine, max(round(area / 1000), 1), *at, names_of(tags), here)


# ---------------------------------------------------------------------------------------------------------
# The file.


def pack_peaks(peaks):
    out, last = bytearray(), None
    for p in peaks:
        varint((p.height - reader.LOWEST_PEAK if last is None else last - p.height) * 2 + p.worked_out, out)
        varint(p.east, out); varint(p.north, out)
        put_names(p.names, out)
        last = p.height
    return out


def pack_parks(parks):
    out, last = bytearray(), None
    for p in parks:
        out.append(p.kind + 4 * p.label_here)
        varint(p.area if last is None else last - p.area, out)
        varint(p.east, out); varint(p.north, out)
        put_names(p.names, out)
        varint(len(p.rings), out)
        for ring in p.rings:
            varint(len(ring), out)
            x, y = p.east, p.north
            for east, north in ring:
                varint(zig(east - x), out); varint(zig(north - y), out)
                x, y = east, north
        last = p.area
    return out


def assemble(south, west, day, tiles, peaks_raw, peak_count, parks_raw, park_count):
    """The file's bytes. `tiles` is 25 of (kind, bytes before xz); `south` and `west` in half degrees."""
    raws = [raw for _, raw in tiles] + [peaks_raw, parks_raw]
    stored = [xz(raw) if raw else b"" for raw in raws]
    sizes = [struct.pack("<II", len(s), len(raw)) for s, raw in zip(stored, raws)]
    rest = (struct.pack("<I", peak_count) + sizes[25] + struct.pack("<I", park_count) + sizes[26]
            + bytes(kind for kind, _ in tiles) + b"".join(sizes[:25]) + b"".join(stored))
    head = struct.pack("<4sBBhhHI", reader.MAGIC, reader.VERSION, reader.STEP, south, west, day, 20 + len(rest))
    return head + struct.pack("<I", zlib.crc32(rest, zlib.crc32(head))) + rest


def cap_parks(parks, most_parks=reader.MOST_PARKS, most_points=reader.MOST_POINTS):
    """The parks that fit the format's limits: the largest, in order, up to the first that does not fit."""
    points = 0
    for index, park in enumerate(parks):
        points += sum(map(len, park.rings))
        if index == most_parks or points > most_points:
            return parks[:index]
    return parks


def build(south, west, metres, what, features, day=0, park_km2=PARK_KM2, tolerance=PARK_M):
    """The file's bytes (None for a region with no land) and what is in it. `south`, `west` in half degrees."""
    corner = (west * PER_DEGREE // 2, south * PER_DEGREE // 2)
    steps = np.floor(np.where(what == reader.LAND, metres, 0) / reader.STEP + 0.5).astype(np.int64)
    tiles, packed = [], []
    for t in range(reader.TILES):
        r, c = divmod(t, reader.ACROSS)
        at = (slice(r * CELLS, (r + 1) * CELLS), slice(c * CELLS, (c + 1) * CELLS))
        kind, raw, held = pack_tile(steps[at], what[at])
        tiles.append((kind, raw))
        packed.append((kind, held.ravel().tolist(), what[at].ravel().tolist()) if kind else (0, None, None))
    if not any(kind for kind, _ in tiles):
        return None, {}
    peaks, parks, counts = [], [], {"peaks_english": 0, "peaks_spanish": 0, "parks_small": 0, "parks_slivers": 0}
    for _, tags, geometry in features:
        if is_peak(tags, geometry["type"]):
            peak = make_peak(tags, geometry["coordinates"], metres, corner)
            if peak:
                peaks.append(peak)
                counts["peaks_english"] += "name:en" in tags
                counts["peaks_spanish"] += "name:es" in tags
            continue
        kind = park_kind(tags, geometry["type"])
        if kind:
            park = make_park(kind, tags, geometry, corner, park_km2 * 1e6 if kind == OTHER else LEAST_M2, tolerance, counts)
            if park:
                parks.append(park)
    peaks.sort(key=lambda p: (-p.height, p.east, p.north, p.names, p.worked_out))
    parks.sort(key=lambda p: (-p.area, p.east, p.north, p.kind, p.names, p.rings))
    counts.update(peaks_found=len(peaks), peaks_worked_out=sum(p.worked_out for p in peaks), parks_found=len(parks))
    peaks, parks = peaks[:reader.MOST_PEAKS], cap_parks(parks)
    data = assemble(south, west, day, tiles, pack_peaks(peaks), len(peaks), pack_parks(parks), len(parks))
    region, got_tiles, got_peaks, got_parks = reader.read_all(data)
    if (region.south, region.west, region.day) != (south, west, day) or got_tiles != packed or got_peaks != peaks or got_parks != parks:
        raise ValueError("the file does not read back as it was packed")
    heights, peak_bytes, park_bytes = region.sizes()
    counts.update(bytes=len(data), height_bytes=heights, peak_bytes=peak_bytes, park_bytes=park_bytes, tiles=sum(k > 0 for k, _ in tiles),
                  peaks=len(peaks), parks=len(parks), national=sum(p.kind == NATIONAL for p in parks),
                  protected=sum(p.kind == PROTECTED for p in parks), other=sum(p.kind == OTHER for p in parks),
                  nameless_parks=sum(not p.names[0] for p in parks), park_points=sum(len(r) for p in parks for r in p.rings),
                  parks_cut=sum(any(v in (0, reader.UNITS) for r in p.rings for q in r for v in q) for p in parks),
                  parks_label_elsewhere=sum(not p.label_here for p in parks),
                  decoded=reader.digest(south, west, day, got_tiles, got_peaks, got_parks))
    return data, counts


def file_name(south, west):
    return f"{'n' if south >= 0 else 's'}{abs(south):03d}{'e' if west >= 0 else 'w'}{abs(west):03d}-{SIDE:02d}.pack"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--south", type=int); ap.add_argument("--west", type=int)
    ap.add_argument("--heights"); ap.add_argument("--shore"); ap.add_argument("--out")
    ap.add_argument("--osm-day", help="the day of the OpenStreetMap data, as 2026-12-28")
    ap.add_argument("--park-km2", type=float, default=PARK_KM2, help="the smallest other park kept; for measuring")
    ap.add_argument("--report", help="write the counts here as JSON")
    ap.add_argument("--check", nargs="+", metavar="FILE"); ap.add_argument("extracts", nargs="*")
    a = ap.parse_args()
    if a.check:
        sys.exit(reader.check(a.check))
    if None in (a.south, a.west, a.heights, a.shore, a.out):
        ap.error("a region needs --south, --west, --heights, --shore and --out")
    if a.south % SIDE or a.west % SIDE or not (-180 <= a.south <= 170 and -360 <= a.west <= 350):
        sys.exit("--south and --west are half degrees, multiples of 10, on the globe")
    metres, what = ground(a.heights, overview.Shore(a.shore), a.south // 2, a.west // 2)
    day = int((np.datetime64(a.osm_day) - np.datetime64("2020-01-01")).astype(int)) if a.osm_day else 0
    data, counts = build(a.south, a.west, metres, what, read_features(a.extracts), day, a.park_km2)
    name = file_name(a.south, a.west)
    if data is not None:
        os.makedirs(a.out, exist_ok=True)
        with open(os.path.join(a.out, name), "wb") as fh:
            fh.write(data)
    if a.report:
        with open(a.report, "w") as fh:
            json.dump(counts, fh, indent=1)
    print(f"{name}: " + (json.dumps(counts) if data is not None else "no land; nothing is written"))


if __name__ == "__main__":
    main()
