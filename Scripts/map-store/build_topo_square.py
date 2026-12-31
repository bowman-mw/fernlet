#!/usr/bin/env python3
"""Build one square of the watch's offline topographic map (`FWT1`), or lay built squares into a group (`FWG1`).

    python3 -I Scripts/map-store/build_topo_square.py square --south 38 --west -108 --tiers world-tiers.npy \
        --dem DEM_FOLDER --source usgs --features FEATURES.geojsonseq [--routes ROUTES.opl] [--osm-day 2026-12-28] --out OUT

    python3 -I Scripts/map-store/build_topo_square.py group --south 38 --west -108 --side 2 --out PACKS/topo SQUARE.fwt ...

Only the build machine does this; the app never fetches any of the sources. The format's contract is
Scripts/map-store/FWT1-Format.md, the reference reader is read_topo_square.py and the self-test is topo_selftest.py,
all beside this file.

`square` writes OUT/<n|s>LL<e|w>LLL.fwt and, beside it, <name>.report.json: each cell's tier, stored bytes and the
SHA-256 of what it holds. It then opens the square with the reference reader and compares every cell with what was
packed; a difference stops it. A square whose cells all have no tier is not written.
`group` writes <n|s>LLL<e|w>LLL-SS.pack, the name build_edition.py reads (south-west corner and side in half degrees).

Inputs:
    --tiers     the world's tiers from Scripts/topo-pack/tune_world_tiers.py: 1800 x 3600 bytes (0 none, 1 small, 2 full),
                row 0 at 90 N, column 0 at 180 W.
    --dem       a folder of GeoTIFFs covering the square: Copernicus GLO-30 (--source glo30), USGS 3DEP inside the United
                States (--source usgs), or Copernicus GLO-90 for the few squares GLO-30 lacks (--source glo90, small cells
                only). Samples wider apart than an arc-second (GLO-30 above 50 degrees, GLO-90) are brought to the
                arc-second grid by straight lines between neighbours; see tile_into().
    --features  OpenStreetMap as line-delimited GeoJSON, every way whole past the square's edge:
                    osmium tags-filter IN.osm.pbf w/highway w/waterway=stream,river,canal wr/natural=wood,water \
                        wr/landuse=forest,reservoir wr/waterway=riverbank n/natural=peak r/route=hiking,foot \
                        wr/boundary=national_park,protected_area wr/leisure=nature_reserve -o kept.osm.pbf
                    osmium extract -b W,S,E,N -s smart kept.osm.pbf -o box.osm.pbf      (the square and a margin)
                    osmium export box.osm.pbf --add-unique-id=type_id -f geojsonseq -o FEATURES.geojsonseq
                    (osmium leaves out areas it cannot put together, large national forests among them, and only says so with
                    -e; the world build's split_topo_sources.py puts those back, this one-square way does not)
    --routes    the hiking routes of the same box, so a way knows which routes it carries:
                    osmium tags-filter box.osm.pbf r/route=hiking,foot -R -f opl -o ROUTES.opl
The data is OpenStreetMap's, under the ODbL, and Copernicus's or the USGS's. Needs numpy, and rasterio to read --dem.

What is kept, per 0.1-degree cell with a tier (FWT1-Format.md has the bytes):
    heights   to the metre: every arc-second (30 m) in a full cell; in a small cell the mean of each 3 x 3, so every 90 m.
              A sample the source lacks holds the mean of the cell's other samples.
    ways      trails (path, bridleway, steps, via ferrata), tracks, footways and cycleways, main roads, minor roads and
              town streets, with a trail's, track's or footway's name and the hiking routes each carries. Sidewalks and
              crossings count as town streets. A small cell drops town streets, except one that carries a route.
    water     streams, rivers and canals as lines; lakes, reservoirs and wide rivers as areas.
    parks     the edges of national parks and of other protected areas and nature reserves, with the park's name. Protected
              land that is only a landowner's, a utility's or a tribe's holding is left out: not_a_park() has the rule.
    woods     as areas.
    peaks     with name and height (the height OpenStreetMap gives; none is made up).
Lines are simplified to 4 m, areas and park edges to 12 m, areas under 5,000 m2 are dropped, and everything is cut at the
cell's edges, so a cell stands alone.
"""
import argparse, glob, json, lzma, math, os, re, site, struct, sys, time, zlib

sys.path.append(site.getusersitepackages())  # numpy and rasterio live there on this Mac (run with -I)
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import read_topo_square as reader  # noqa: E402

ARC = 3600                      # heights in a degree of the sources
UNITS = 10_000                  # steps of 0.00001 degree across a cell
DEGREE = UNITS * 10
PART, MOST_PARTS = 500_000, 32
LOWEST, HIGHEST = -1000, 9000
XZ = dict(format=lzma.FORMAT_XZ, check=lzma.CHECK_NONE, filters=[{"id": lzma.FILTER_LZMA2, "preset": 6, "dict_size": 1 << 18}])
SOURCES = {"glo30": 1, "usgs": 2, "glo90": 3}
LINE_M, AREA_M, LEAST_M2 = 4.0, 12.0, 5000.0
TRAIL, TRACK, FOOTWAY, MAIN, MINOR, TOWN, STREAM, RIVER, NATIONAL, PARK, WOODS, WATER, PEAK = range(1, 14)
HIGHWAYS = {**dict.fromkeys(("path", "bridleway", "steps", "via_ferrata"), TRAIL), "track": TRACK,
            **dict.fromkeys(("footway", "cycleway"), FOOTWAY),
            **dict.fromkeys(("motorway", "trunk", "primary", "secondary", "motorway_link", "trunk_link", "primary_link",
                             "secondary_link"), MAIN),
            **dict.fromkeys(("tertiary", "tertiary_link", "unclassified"), MINOR),
            **dict.fromkeys(("residential", "service", "living_street", "pedestrian", "road", "busway"), TOWN)}
NAMED = {TRAIL, TRACK, FOOTWAY, NATIONAL, PARK, PEAK}
# What a park's edge is decided by, beside `name`: split_topo_sources.py keeps these tags and those classify() reads.
PARK_TAGS = ("boundary", "leisure", "protect_class", "protection_title", "operator", "owner", "operator:short", "owner:short",
             "ownership", "access", "landuse")
NOT_NATURE = {str(n) for n in range(11, 30)}    # protect_class: water, soil, hazard, heritage, tribal, military ... areas
HOLDING = {"land", "lands", "trust", "tribal", "property", "properties", "holding", "holdings"}
OWNER_FILLER = {"indian", "tribe", "tribes", "nation"}
FILLER = {"the", "of", "and"}
# Names that are only an agency's land or its office's district: "BLM", "State Trust", "BLM - Gunnison Field Office".
OFFICE = re.compile(r"(?:.*\bfield office|blm|bureau of land management|(?:state|federal|public|school)(?: (?:trust|lands?))+)\s*", re.I)
PLACE = re.compile(r"par[ckq]|r[eé]serv|riserva|refuge|sanctuar|garden|arboret|wood|forest|preserve|wild|natur", re.I)
LEFT_OUT = {"a19397337": "Cadman"}          # by hand: a gravel company's name on state land, with tags like any reserve's
NETWORKS = {"lwn": 1, "rwn": 2, "nwn": 3, "iwn": 4}
COLOURS = {"red": 1, "blue": 2, "green": 3, "yellow": 4, "orange": 5, "black": 6, "white": 7, "brown": 8, "purple": 9}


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
    return lzma.compress(bytes(raw), **XZ)


def text(value, out):
    data = value.encode("utf-8")
    varint(len(data), out)
    out += data


def clip_text(value):
    """A name of at most 255 UTF-8 bytes, cut between characters."""
    value = " ".join(str(value).split())
    while len(value.encode("utf-8")) > 255:
        value = value[:-1]
    return value


def residuals(z):
    """What is left of an int32 grid after the median-edge guess (LOCO-I) from the west, north and north-west."""
    a = np.zeros_like(z); b = np.zeros_like(z); c = np.zeros_like(z)
    a[:, 1:] = z[:, :-1]; b[1:, :] = z[:-1, :]; c[1:, 1:] = z[:-1, :-1]
    a[:, 0] = b[:, 0]; b[0, :] = a[0, :]; c[0, :] = a[0, :]; c[:, 0] = b[:, 0]
    guess = np.where(c >= np.maximum(a, b), np.minimum(a, b),
                     np.where(c <= np.minimum(a, b), np.maximum(a, b), a + b - c))
    guess[0, 0] = 0
    return z - guess


def pack_heights(z):
    """A cell's heights as stored: the zigzag of each residual, low bytes then high bytes, as one xz stream."""
    r = residuals(z.astype(np.int32)).ravel()
    zz = ((r << 1) ^ (r >> 31)).astype(np.uint32)
    if zz.max() > 0xFFFF:
        raise ValueError("a height step too large for 16 bits")
    return xz((zz & 0xFF).astype(np.uint8).tobytes() + (zz >> 8).astype(np.uint8).tobytes())


def put_points(points, out):
    varint(len(points), out)
    east, north = points[0]
    varint(east, out); varint(north, out)
    for e, n in points[1:]:
        varint(zig(e - east), out); varint(zig(n - north), out)
        east, north = e, n


def pack_lines(features):
    """A cell's map lines before xz: its names, then a section per kind."""
    names, out = {}, bytearray()
    for items in features.values():
        for item in items:
            if item[0]:
                names.setdefault(item[0], len(names) + 1)
    varint(len(names), out)
    for name in names:
        text(name, out)
    for kind in sorted(features, key=int):
        items = features[kind]
        out.append(int(kind))
        varint(len(items), out)
        for item in items:
            varint(names.get(item[0], 0), out)
            if int(kind) in reader.WAYS:
                varint(len(item[1]), out)
                last = -1
                for mark in item[1]:
                    varint(mark - last - 1, out)
                    last = mark
                put_points(item[2], out)
            elif int(kind) in reader.LINES:
                put_points(item[1], out)
            elif int(kind) in reader.AREAS:
                varint(len(item[1]), out)
                for ring in item[1]:
                    put_points(ring, out)
            else:
                varint(0 if item[1] is None else item[1] - LOWEST + 1, out)
                varint(item[2], out); varint(item[3], out)
    return out


def pack_routes(routes):
    out = bytearray()
    varint(len(routes), out)
    for name, ref, network, colour in routes:
        text(name, out); text(ref, out)
        out += bytes((network, colour))
    return out


def assemble(south, west, source, osm_day, tiers, routes_raw, blobs):
    """The square's bytes. `blobs[k]` is (heights as stored, map lines before xz) for each cell with a tier."""
    cells = [k for k in range(100) if tiers[k]]
    tier_bytes = bytearray(25)
    for k in cells:
        tier_bytes[k // 4] |= tiers[k] << (k % 4 * 2)
    routes = xz(routes_raw) if routes_raw else b""
    table, body = bytearray(), bytearray(routes)
    for k in cells:
        heights, lines_raw = blobs[k]
        lines = xz(lines_raw) if lines_raw else b""
        table += struct.pack("<III", len(heights), len(lines), len(lines_raw))
        body += heights + lines
    rest = bytes(tier_bytes) + struct.pack("<II", len(routes), len(routes_raw)) + bytes(table) + bytes(body)
    head = reader.MAGIC + struct.pack("<BBhhHI", reader.VERSION, source, south, west, osm_day, 20 + len(rest))
    return head + struct.pack("<I", zlib.crc32(head + rest)) + rest


# ---------------------------------------------------------------------------------------------------------
# Geometry, in whole steps of 0.00001 degree.


def simplify(points, tolerance, k_east):
    """Douglas-Peucker; `points` in steps, the tolerance in metres. A spur out and back along one line is kept."""
    if len(points) < 3:
        return points
    m = np.asarray(points, float) * (1.1132 * k_east, 1.1054)
    keep = np.zeros(len(m), bool)
    keep[0] = keep[-1] = True
    stack = [(0, len(m) - 1)]
    while stack:
        a, b = stack.pop()
        if b <= a + 1:
            continue
        d = m[b] - m[a]
        length = math.hypot(*d)
        seg = m[a + 1:b] - m[a]
        along = np.clip((seg[:, 0] * d[0] + seg[:, 1] * d[1]) / (length * length), 0, 1) if length else np.zeros(len(seg))
        dist = np.hypot(seg[:, 0] - along * d[0], seg[:, 1] - along * d[1])       # to the piece a-b, not the endless line
        k = int(np.argmax(dist))
        if dist[k] > tolerance:
            stack += [(a, a + 1 + k), (a + 1 + k, b)]
            keep[a + 1 + k] = True
    return [p for p, kept in zip(points, keep) if kept]


def no_repeats(points):
    out = points[:1]
    for p in points[1:]:
        if p != out[-1]:
            out.append(p)
    return out


def clip_line(points, x0, y0, x1, y1):
    """The pieces of a line inside a box, edges included. A crossing lands exactly on the edge, and at the same place for
    the box on the other side: both work it out from the same two points."""
    pieces, piece = [], []
    for (ax, ay), (bx, by) in zip(points, points[1:]):
        dx, dy, t0, t1 = bx - ax, by - ay, 0.0, 1.0
        for p, q in ((-dx, ax - x0), (dx, x1 - ax), (-dy, ay - y0), (dy, y1 - ay)):
            if p == 0:
                if q < 0:
                    t0 = 2.0
            elif p < 0:
                t0 = max(t0, q / p)
            else:
                t1 = min(t1, q / p)
        if t0 > t1:
            if piece:
                pieces.append(piece)
            piece = []
            continue
        start = (ax, ay) if t0 == 0 else (min(max(round(ax + t0 * dx), x0), x1), min(max(round(ay + t0 * dy), y0), y1))
        end = (bx, by) if t1 == 1 else (min(max(round(ax + t1 * dx), x0), x1), min(max(round(ay + t1 * dy), y0), y1))
        if piece and piece[-1] == start:
            piece.append(end)
        else:
            if piece:
                pieces.append(piece)
            piece = [start, end]
        if t1 < 1:
            pieces.append(piece)
            piece = []
    if piece:
        pieces.append(piece)
    return [p for p in map(no_repeats, pieces) if len(p) > 1]


def clip_ring(ring, axis, bound, above):
    """The part of a ring (its last point joins its first) on one side of a line, by Sutherland and Hodgman."""
    out = []
    for i, b in enumerate(ring):
        a = ring[i - 1]
        a_in = a[axis] >= bound if above else a[axis] <= bound
        b_in = b[axis] >= bound if above else b[axis] <= bound
        if a_in != b_in:
            other = round(a[1 - axis] + (bound - a[axis]) * (b[1 - axis] - a[1 - axis]) / (b[axis] - a[axis]))
            out.append((bound, other) if axis == 0 else (other, bound))
        if b_in:
            out.append(b)
    return out


def ring_area2(ring):
    """Twice a ring's area in square steps, signed."""
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1]))


def tidy_ring(ring):
    ring = no_repeats(ring)
    if len(ring) > 1 and ring[0] == ring[-1]:
        ring = ring[:-1]
    return ring if len(ring) >= 3 and ring_area2(ring) != 0 else None


# ---------------------------------------------------------------------------------------------------------
# OpenStreetMap.


def names_its_owner(props):
    """Whether a protected area's name is only its owner's: "Tacoma Water", "DNR Trust Land", "Muckleshoot tribal land"."""
    name = [w for w in re.findall(r"\w+", str(props.get("name") or "")) if w.casefold() not in FILLER]
    mine = [w.casefold() for w in name if w.casefold() not in HOLDING]
    drop = FILLER | (HOLDING | OWNER_FILLER if len(mine) < len(name) else set())
    for key in ("operator", "owner", "operator:short", "owner:short"):
        for owner in str(props.get(key) or "").split(";"):
            words = [w for w in re.findall(r"\w+", owner.casefold()) if w not in drop]
            if not mine or not words:
                continue
            initials = "".join(w[0] for w in words)
            short = [w for w in name if w.casefold() not in HOLDING]
            if mine == words or (len(short) == 1 and len(short[0]) > 2 and short[0].isupper() and short[0].casefold() in initials):
                return True
    return False


def not_a_park(props, ident=""):
    """Why a protected area is no park (the owner's pick of 2026-12-29: protected land that is not a park is left out), or
    None for a park. OpenStreetMap has no one tag for it, so in this order:
        a boundary=national_park always stays;
        "class"    protect_class 11 to 29 (water, wildlife quiet zones, heritage, tribal, military), unless a reserve or park too;
        "utility"  a drinking-water catchment, or a utility's land without a protection title, unless people may enter;
        "owner"    its name is only an agency's land or office district (OFFICE), or only its owner's, with no protection title and no word such as park, reserve or forest;
        "nameless" no name, no title, no nature class (1 to 4) and neither a reserve nor a park.
    It leans to keeping: a landowner whose land is tagged and named like a reserve stays, but for LEFT_OUT."""
    if ident in LEFT_OUT:
        return "by hand"
    if props.get("boundary") == "national_park":
        return None
    reserve, title = props.get("leisure") in ("nature_reserve", "park"), props.get("protection_title")
    if not reserve and str(props.get("protect_class")) in NOT_NATURE:
        return "class"
    if props.get("access") not in ("yes", "permissive") and (
            props.get("landuse") == "reservoir_watershed" or (not title and "utility" in str(props.get("ownership")))):
        return "utility"
    if OFFICE.fullmatch(str(props.get("name") or "")) or not title and not PLACE.search(str(props.get("name") or "")) and names_its_owner(props):
        return "owner"
    if not (props.get("name") or title or reserve) and str(props.get("protect_class"))[:1] not in ("1", "2", "3", "4"):
        return "nameless"
    return None


def classify(props, shape, ident=""):
    """A feature's kind, or None when it is not kept."""
    if shape == "Point":
        return PEAK if props.get("natural") == "peak" else None
    if shape in ("Polygon", "MultiPolygon"):
        national = props.get("boundary") == "national_park" or str(props.get("protect_class")) == "2"
        if national or props.get("boundary") == "protected_area" or props.get("leisure") == "nature_reserve":
            if not not_a_park(props, ident):
                return NATIONAL if national else PARK       # else it may still be woods or water
        if props.get("natural") == "wood" or props.get("landuse") == "forest":
            return WOODS
        if props.get("natural") == "water" or props.get("waterway") == "riverbank" or props.get("landuse") == "reservoir":
            return WATER
        return None
    kind = HIGHWAYS.get(props.get("highway"))
    if kind is not None:
        return TOWN if props.get("footway") in ("sidewalk", "crossing") else kind
    waterway = props.get("waterway")
    return STREAM if waterway == "stream" else RIVER if waterway in ("river", "canal") else None


def peak_height(value):
    """OpenStreetMap's `ele` in whole metres, or None when it is missing or not a plain number in range."""
    match = re.fullmatch(r"\s*(-?\d+(?:\.\d+)?)\s*m?\s*", str(value or ""))
    if not match:
        return None
    metres = int(math.floor(float(match[1]) + 0.5))
    return metres if LOWEST <= metres <= HIGHEST else None


def unescape(value):
    return re.sub(r"%([0-9a-fA-F]+)%", lambda m: chr(int(m[1], 16)), value)


def read_routes(path, by_relation=False):
    """Hiking routes from osmium's OPL: [name, ref, network, colour] each, and {way id: [route numbers]}. A route made of
    other routes (a long trail in stages) marks the ways of its stages too, to three levels. With `by_relation` a route's
    number is its relation's in OpenStreetMap (as text) instead of its place in the file, and the routes are a dict."""
    routes, ways, own, stages = [], {}, {}, {}
    if not path:
        return routes, ways
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            if not line.startswith("r"):
                continue
            ident = line.split(" ", 1)[0][1:]
            fields = {f[0]: f[1:] for f in line.rstrip("\n").split(" ")[1:] if f}
            tags = dict(pair.split("=", 1) for pair in fields.get("T", "").split(",") if "=" in pair)
            tags = {unescape(k): unescape(v) for k, v in tags.items()}
            if tags.get("route") not in ("hiking", "foot"):
                continue
            members = [m.split("@")[0] for m in fields.get("M", "").split(",")]
            own[ident] = [m[1:] for m in members if m.startswith("w")]
            stages[ident] = [m[1:] for m in members if m.startswith("r")]
            colour = COLOURS.get(tags.get("osmc:symbol", "").split(":")[0], COLOURS.get(tags.get("colour", ""), 0))
            routes.append([clip_text(tags.get("name", "")), clip_text(tags.get("ref", "")),
                           NETWORKS.get(tags.get("network", ""), 0), colour])
    for number, ident in enumerate(own):
        level, seen = [ident], {ident}
        for _ in range(4):
            for relation in level:
                for way in own.get(relation, []):
                    marks = ways.setdefault(way, [])
                    if number not in marks:
                        marks.append(number)
            level = [r for relation in level for r in stages.get(relation, []) if r in own and r not in seen]
            seen.update(level)
    if by_relation:
        idents = list(own)
        return dict(zip(idents, routes)), {way: [idents[m] for m in marks] for way, marks in ways.items()}
    return routes, ways


def read_features(path):
    """Each line of a .geojsonseq file as (id, properties, geometry)."""
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            line = line.strip().lstrip("\x1e")
            if line:
                f = json.loads(line)
                yield str(f.get("id", "")), f.get("properties") or {}, f["geometry"]


# ---------------------------------------------------------------------------------------------------------
# The square.


def in_steps(coordinates):
    """Longitudes and latitudes as whole steps, a point twice in a row kept once."""
    return no_repeats([(round(c[0] * DEGREE), round(c[1] * DEGREE)) for c in coordinates])


def prepare(ident, props, geometry, way_routes):
    """A feature as the square holds it, still whole: (kind, name, a peak's height, the routes it carries, shapes), or None
    when it is not kept. The shapes are in steps: a peak's point; the lines of a way, a stream or a park's edge; or
    an area's polygons, each its outline and then its holes."""
    shape, coordinates = geometry["type"], geometry["coordinates"]
    kind = classify(props, shape, ident)
    if kind is None:
        return None
    name = clip_text(props.get("name") or "") if kind in NAMED else ""
    if kind == PEAK:
        return kind, name, peak_height(props.get("ele")), [], [in_steps([coordinates])[0]]
    if shape == "LineString":
        marks = way_routes.get(ident[1:], []) if kind in reader.WAYS and ident[:1] == "w" else []
        return kind, name, None, marks, [in_steps(coordinates)]
    polygons = [[in_steps(ring) for ring in polygon] for polygon in ([coordinates] if shape == "Polygon" else coordinates)]
    return kind, name, None, [], [ring for rings in polygons for ring in rings] if kind in (NATIONAL, PARK) else polygons


class Builder:
    """Gathers one square's cells. `tiers` is its 100 tiers from the north-west, row by row."""

    def __init__(self, south, west, tiers):
        self.south, self.west, self.tiers = south, west, [int(t) for t in tiers]
        self.x0, self.y0 = west * DEGREE, south * DEGREE
        self.k_east = math.cos(math.radians(south + 0.5))
        self.features = {k: {} for k in range(100) if self.tiers[k]}
        self.used = {}              # route number in the source -> number in the square

    def cells(self, points):
        """The cells with a tier that a shape's box touches: (k, the cell's west, south, east and north edges)."""
        xs, ys = [p[0] for p in points], [p[1] for p in points]
        c0, c1 = (min(xs) - self.x0) // UNITS, (max(xs) - self.x0) // UNITS
        r0, r1 = (min(ys) - self.y0) // UNITS, (max(ys) - self.y0) // UNITS
        for r in range(max(r0, 0), min(r1, 9) + 1):
            for c in range(max(c0, 0), min(c1, 9) + 1):
                k = (9 - r) * 10 + c
                if self.tiers[k]:
                    x, y = self.x0 + c * UNITS, self.y0 + r * UNITS
                    yield k, x, y, x + UNITS, y + UNITS

    steps = staticmethod(in_steps)

    def add_line(self, kind, name, marks, coordinates, tolerance=LINE_M):
        self.put_line(kind, name, marks, self.steps(coordinates), tolerance)

    def put_line(self, kind, name, marks, points, tolerance=LINE_M):
        """As add_line, with the points already in steps."""
        points = simplify(points, tolerance, self.k_east)
        if len(points) < 2:
            return
        for k, x0, y0, x1, y1 in self.cells(points):
            if kind == TOWN and self.tiers[k] == 1 and not marks:
                continue
            for piece in clip_line(points, x0, y0, x1, y1):
                local = [[x - x0, y - y0] for x, y in piece]
                numbers = sorted({self.used.setdefault(m, len(self.used)) for m in marks})
                item = [name, numbers, local] if kind in reader.WAYS else [name, local]
                self.features[k].setdefault(str(kind), []).append(item)

    def add_area(self, kind, name, rings):
        """One polygon: its outline, then its holes."""
        self.put_area(kind, name, [self.steps(ring) for ring in rings])

    def put_area(self, kind, name, rings):
        """As add_area, with the rings already in steps."""
        metres2 = 1.1132 * self.k_east * 1.1054 / 2
        kept = []
        for index, ring in enumerate(rings):
            ring = tidy_ring(ring)
            if ring is None or abs(ring_area2(ring)) * metres2 < LEAST_M2:
                if index == 0:
                    return
                continue
            ring = tidy_ring(simplify(ring + ring[:1], AREA_M, self.k_east))
            if ring is None and index == 0:
                return
            if ring is not None:
                kept.append(ring)
        boxes = [(min(p[0] for p in r), min(p[1] for p in r), max(p[0] for p in r), max(p[1] for p in r)) for r in kept]
        for k, x0, y0, x1, y1 in self.cells(kept[0]):
            cut = []
            for index, ring in enumerate(kept):
                if index and (boxes[index][0] > x1 or boxes[index][1] > y1 or boxes[index][2] < x0 or boxes[index][3] < y0):
                    continue
                for axis, bound, above in ((1, y0, True), (1, y1, False), (0, x0, True), (0, x1, False)):
                    ring = clip_ring(ring, axis, bound, above) if ring else ring
                ring = tidy_ring(ring) if ring else None
                if ring is None and index == 0:
                    break
                if ring is not None:
                    cut.append([[x - x0, y - y0] for x, y in ring])
            if cut:
                self.features[k].setdefault(str(kind), []).append([name, cut])

    def add_peak(self, name, height, coordinates):
        self.put_peak(name, height, (round(coordinates[0] * DEGREE), round(coordinates[1] * DEGREE)))

    def put_peak(self, name, height, point):
        x, y = point
        c, r = (x - self.x0) // UNITS, (y - self.y0) // UNITS
        if 0 <= c <= 9 and 0 <= r <= 9 and self.tiers[(9 - r) * 10 + c]:
            k = (9 - r) * 10 + c
            self.features[k].setdefault(str(PEAK), []).append([name, height, x - self.x0 - c * UNITS, y - self.y0 - r * UNITS])

    def add(self, ident, props, geometry, way_routes):
        """One OpenStreetMap feature, as osmium exports it."""
        kept = prepare(ident, props, geometry, way_routes)
        if kept:
            self.put(*kept)

    def put(self, kind, name, height, marks, shapes):
        """One feature as prepare() gives it."""
        if kind == PEAK:
            self.put_peak(name, height, shapes[0])
        elif kind in reader.AREAS:
            for rings in shapes:
                self.put_area(kind, name, rings)
        else:
            for points in shapes:
                self.put_line(kind, name, marks, points, AREA_M if kind in (NATIONAL, PARK) else LINE_M)

    def finish(self, heights, source, osm_day, routes):
        """The square's bytes and what was packed: {"routes": [...], "cells": {k: cell}}, the reader's own shapes.
        `heights[k]` is cell k's int grid, north to south."""
        order = sorted(self.used, key=self.used.get)
        kept_routes = [routes[m] for m in order]
        blobs, cells = {}, {}
        for k, features in self.features.items():
            z = np.asarray(heights[k], np.int32)
            if z.shape != (reader.SIDES[self.tiers[k]],) * 2 or z.min() < LOWEST or z.max() > HIGHEST:
                raise ValueError(f"cell {k}: heights of the wrong shape or out of range")
            blobs[k] = (pack_heights(z), pack_lines(features) if features else b"")
            if len(blobs[k][1]) > reader.MOST_LINES:
                raise ValueError(f"cell {k}: more map lines than a cell may hold")
            cells[k] = {"tier": self.tiers[k], "side": z.shape[0], "heights": z.ravel().tolist(), "features": features}
        data = assemble(self.south, self.west, source, osm_day, self.tiers, pack_routes(kept_routes) if kept_routes else b"", blobs)
        return data, {"routes": kept_routes, "cells": cells}


def cell_heights(dem, tiers):
    """Each cell's heights from a 3600 x 3600 grid of the square (north to south, NaN where the source has none)."""
    out = {}
    for k in range(100):
        if not tiers[k]:
            continue
        r, c = divmod(k, 10)
        block = dem[r * 360:(r + 1) * 360, c * 360:(c + 1) * 360].astype(np.float64)
        if tiers[k] == 1:
            block = block.reshape(120, 3, 120, 3)
            known = ~np.isnan(block)
            total, count = np.where(known, block, 0).sum(axis=(1, 3)), known.sum(axis=(1, 3))
            block = np.where(count > 0, total / np.maximum(count, 1), np.nan)
        known = ~np.isnan(block)
        fill = block[known].mean() if known.any() else 0.0
        out[k] = np.floor(np.where(known, block, fill) + 0.5).astype(np.int32)
    return out


STEPS = (1, 1.5, 2, 3, 5, 10)    # arc-seconds between a source's samples: Copernicus widens its columns towards the poles


def sample_places(first, step, count):
    """Where 3600 arc-second samples fall in a row of `count` samples `step` arc-seconds apart, the first of ours `first`
    arc-seconds after its first: (the sample before, the sample after, the share of the one after, whether it is there)."""
    if step == 1:
        before = np.arange(ARC) + round(first)
        return np.clip(before, 0, count - 1), np.clip(before, 0, count - 1), np.zeros(ARC, np.float32), (before >= 0) & (before < count)
    at = (np.arange(ARC) + round(first * 2) / 2) / step
    before = np.floor(at + 1e-9).astype(int)
    share = np.clip(at - before, 0, 1)
    share[share < 1e-9] = 0
    # Past a tile's last sample the next one is in the next tile; the last is held for those few arc-seconds.
    return np.clip(before, 0, count - 1), np.clip(before + 1, 0, count - 1), share.astype(np.float32), (at > -1e-9) & (before < count)


def tile_into(out, src, south, west, cells=None):
    """Puts one open GeoTIFF's heights into the square's 3600 x 3600 grid `out`, only for `cells` when given, reading only
    the blocks those lie in. A sample's place is its pixel's centre; every source puts one on each whole degree, so where
    samples are an arc-second apart they are copied as they are. Where they are wider, a height between two samples lies on
    the straight line between them: Copernicus's columns above 50 degrees, and both ways in GLO-90."""
    t = src.transform
    steps = []
    for wide in (abs(t.e) * ARC, abs(t.a) * ARC):
        step = min(STEPS, key=lambda s: abs(s - wide))
        if abs(step - wide) > 1e-6:
            raise ValueError(f"{src.name}: samples {wide:.4f} arc-seconds apart, a spacing this script does not know")
        steps.append(step)
    r0, r1, r_share, r_there = sample_places((t.f + t.e / 2 - (south + 1)) * ARC, steps[0], src.height)
    c0, c1, c_share, c_there = sample_places((west - (t.c + t.a / 2)) * ARC, steps[1], src.width)
    for k in range(100) if cells is None else cells:
        rows, cols = slice(k // 10 * 360, k // 10 * 360 + 360), slice(k % 10 * 360, k % 10 * 360 + 360)
        rs, cs = r_there[rows], c_there[cols]
        if not rs.any() or not cs.any():
            continue
        top, left = r0[rows][rs].min(), c0[cols][cs].min()
        band = src.read(1, window=((top, r1[rows][rs].max() + 1), (left, c1[cols][cs].max() + 1))).astype(np.float32)
        if src.nodata is not None:
            band[band == src.nodata] = np.nan
        band[band < LOWEST] = np.nan
        across = c_share[cols][cs]
        west_of, east_of = band[:, c0[cols][cs] - left], band[:, c1[cols][cs] - left]
        band = np.where(across == 0, west_of, west_of + (east_of - west_of) * across)
        down = r_share[rows][rs][:, None]
        north_of, south_of = band[r0[rows][rs] - top], band[r1[rows][rs] - top]
        piece = np.where(down == 0, north_of, north_of + (south_of - north_of) * down)
        into = out[rows, cols]
        there = np.ix_(rs, cs)
        into[there] = np.where(np.isnan(piece), into[there], piece)


def load_dem(folder, south, west):
    """The square's 3600 x 3600 heights from GeoTIFFs: row 0 on its north edge, column 0 on its west edge."""
    import rasterio
    out = np.full((ARC, ARC), np.nan, np.float32)
    for path in sorted(glob.glob(os.path.join(folder, "*.tif"))):
        with rasterio.open(path) as src:
            tile_into(out, src, south, west)
    return out


def square_name(south, west):
    return f"{'n' if south >= 0 else 's'}{abs(south):02d}{'e' if west >= 0 else 'w'}{abs(west):03d}"


def square_tiers(world, south, west):
    """A square's 100 tiers out of the world's."""
    return world[(89 - south) * 10:(90 - south) * 10, (west + 180) * 10:(west + 181) * 10].ravel().tolist()


def day_number(day):
    return int((np.datetime64(day) - np.datetime64("2020-01-01")).astype(int)) if day else 0


def write_square(builder, heights, source, day, routes, out, **more):
    """Packs a gathered square, opens it with the reference reader, compares every cell, and writes it with its report,
    which it returns. `more` goes into the report. A difference raises RuntimeError and nothing is written."""
    data, packed = builder.finish(heights, SOURCES[source], day_number(day), routes)
    square, tiers = reader.Square(data), builder.tiers
    if square.routes() != packed["routes"]:
        raise RuntimeError("the routes do not read back as packed")
    report = {"south": builder.south, "west": builder.west, "source": source, "bytes": len(data), **more,
              "small": tiers.count(1), "full": tiers.count(2), "routes": len(packed["routes"]), "cells": {}}
    digests = {}
    for k, cell in packed["cells"].items():
        back = square.cell(k)
        if back != cell:
            raise RuntimeError(f"cell {k} does not read back as packed")
        stored, digests[k] = square.stored(k), reader.digest(back)
        report["cells"][str(k)] = {"tier": cell["tier"], "heights": stored[0], "lines": stored[1], "sha256": digests[k]}
    report["heights_bytes"] = sum(c["heights"] for c in report["cells"].values())
    report["lines_bytes"] = sum(c["lines"] for c in report["cells"].values())
    report["decoded"] = reader.square_digest(square, digests.values())
    os.makedirs(out, exist_ok=True)
    path = os.path.join(out, square_name(builder.south, builder.west) + ".fwt")
    with open(path[:-4] + ".report.json", "w") as fh:
        json.dump(report, fh, indent=1)
    with open(path + ".partial", "wb") as fh:
        fh.write(data)
    os.replace(path + ".partial", path)
    return report


def build_square(a):
    world = np.load(a.tiers)
    if world.shape != (1800, 3600):
        sys.exit("--tiers is not the world's 1800 x 3600 tiers")
    tiers = square_tiers(world, a.south, a.west)
    if not any(tiers):
        sys.exit("no cell of this square has a tier; nothing is written")
    started = time.time()
    dem = load_dem(a.dem, a.south, a.west)
    routes, way_routes = read_routes(a.routes)
    builder = Builder(a.south, a.west, tiers)
    for ident, props, geometry in read_features(a.features):
        builder.add(ident, props, geometry, way_routes)
    try:
        report = write_square(builder, cell_heights(dem, tiers), a.source, a.osm_day, routes, a.out,
                              heights_missing=round(float(np.isnan(dem).mean()), 5))
    except RuntimeError as why:
        sys.exit(str(why))
    print(f"{os.path.join(a.out, square_name(a.south, a.west))}.fwt: {report['bytes']:,} bytes ({report['heights_bytes']:,} heights, "
          f"{report['lines_bytes']:,} map lines), {report['small']} small and {report['full']} full cells, every cell read back, "
          f"{time.time() - started:.0f} s")


# ---------------------------------------------------------------------------------------------------------
# Groups.


def pack_group(south, west, side, squares):
    """A group's bytes: its list, then the squares end to end. `squares` is [(south, west, bytes)]."""
    squares = sorted(squares)
    if side not in (1, 2, 4, 8, 16, 32) or not squares:
        raise ValueError("a group is 1, 2, 4, 8, 16 or 32 degrees across and holds a square")
    at = reader.GROUP_HEAD + reader.GROUP_ENTRY * len(squares)
    table = bytearray()
    for s, w, data in squares:
        if not (south <= s < south + side and west <= w < west + side):
            raise ValueError(f"square {s} {w} is outside the group")
        table += struct.pack("<hhII", s, w, at, len(data))
        at += len(data)
    if at > PART * MOST_PARTS:
        raise ValueError(f"{at:,} bytes: over {MOST_PARTS} files; halve the group")
    head = reader.GROUP_MAGIC + struct.pack("<BBhhHI", reader.VERSION, side, south, west, len(squares), at)
    return head + struct.pack("<I", zlib.crc32(head + table)) + bytes(table) + b"".join(data for _, _, data in squares)


def plan_groups(sizes, most_files=MOST_PARTS):
    """Groups for built squares, by the world count's rule: blocks of 32 degrees from 90 N 180 W, a block that would fill
    more than `most_files` files halved, down to one square. `sizes` is {(south, west): bytes}; gives [(south, west, side)]."""
    out, todo = [], [(90 - r - 32, c - 180, 32) for r in range(0, 192, 32) for c in range(0, 384, 32)]
    while todo:
        south, west, side = todo.pop()
        inside = [n for (s, w), n in sizes.items() if south <= s < south + side and west <= w < west + side]
        if not inside:
            continue
        total = reader.GROUP_HEAD + reader.GROUP_ENTRY * len(inside) + sum(inside)
        if total <= most_files * PART or side == 1:
            out.append((south, west, side))
        else:
            half = side // 2
            todo += [(south + ds, west + dw, half) for ds in (0, half) for dw in (0, half)]
    return sorted(out)


def build_group(a):
    squares = []
    for path in a.squares:
        with open(path, "rb") as fh:
            data = fh.read()
        square = reader.Square(data)
        squares.append((square.south, square.west, data))
    data = pack_group(a.south, a.west, a.side, squares)
    for entry in reader.read_group(data):
        reader.group_square(data, entry)
    s, w = a.south * 2, a.west * 2
    name = f"{'n' if s >= 0 else 's'}{abs(s):03d}{'e' if w >= 0 else 'w'}{abs(w):03d}-{a.side * 2:02d}.pack"
    os.makedirs(a.out, exist_ok=True)
    with open(os.path.join(a.out, name), "wb") as fh:
        fh.write(data)
    files = -(-len(data) // PART)
    print(f"{name}: {len(squares)} squares, {len(data):,} bytes, {files} files of {PART:,}")


def main():
    ap = argparse.ArgumentParser(description="Build a topographic square, or a group of them.")
    sub = ap.add_subparsers(dest="what", required=True)
    sq = sub.add_parser("square")
    sq.add_argument("--south", type=int, required=True); sq.add_argument("--west", type=int, required=True)
    sq.add_argument("--tiers", required=True); sq.add_argument("--dem", required=True)
    sq.add_argument("--source", choices=sorted(SOURCES), required=True)
    sq.add_argument("--features", required=True); sq.add_argument("--routes")
    sq.add_argument("--osm-day", help="the day of the OpenStreetMap data, YYYY-MM-DD")
    sq.add_argument("--out", required=True)
    gr = sub.add_parser("group")
    gr.add_argument("--south", type=int, required=True); gr.add_argument("--west", type=int, required=True)
    gr.add_argument("--side", type=int, required=True); gr.add_argument("--out", required=True)
    gr.add_argument("squares", nargs="+")
    a = ap.parse_args()
    if a.what == "square":
        if not (-90 <= a.south <= 89 and -180 <= a.west <= 179):
            sys.exit("the corner is off the globe")
        build_square(a)
    else:
        build_group(a)


if __name__ == "__main__":
    main()
