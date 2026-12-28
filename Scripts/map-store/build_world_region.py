#!/usr/bin/env python3
"""Build one World region: the rivers, small lakes, major roads, land and water of a 5 x 5 degree square.

    Scripts/map-store/build_world_region.py --south 80 --west -250 --shore App/Fernlet/World/Atlas/WorldShore.pack --atlas App/Fernlet/World/Atlas/WorldAtlas.pack --out OUT/world EXTRACT.geojsonseq ...

    Scripts/map-store/build_world_region.py --measure-rivers SIZES.tsv EXTRACT.geojsonseq ...

--south and --west are the square's south-west corner in half degrees, multiples of 10. The extracts are OpenStreetMap
water and major roads as line-delimited GeoJSON (`osmium export -f geojsonseq`), each way whole, past the square's edge. Writes <n|s>LLL<e|w>LLL-10.pack, the name
build_edition.py reads. Standard library only. The data is OpenStreetMap's, under the ODbL.

A river is the pieces of one name that come within about a kilometre of each other, so two River Avons stay two. Its length
and width are measured over the extracts given, which for one square end near its edge. So for a world of squares, export
with `--add-unique-id=type_id`, measure once over whole continents with --measure-rivers (a line per way: its id, km, width),
and pass the result to every square as --rivers: then a river has one size on both sides of an edge.

What is kept: `waterway=river` lines above ground that are not intermittent, joined where one river's pieces meet, cut
at the square's edge and simplified to 40 m; and lakes, ponds and reservoirs of 1.5 hectares up to 150 square kilometres,
as a centre and an area. Rivers mapped as areas are left out as lakes: their centre line is there, and the areas give
its width. The roads, and how they are matched to the atlas's: region_roads.py.

The file (the reader is FernletKit/Sources/WorldMapStore/WorldMapRegion.swift):
    "FWR4" | body length u32 | length of the DEFLATE u32 | body as raw DEFLATE | shore       (u32 little-endian)
    shore: 25 coast kinds | 25 water codes | a u32 length per stored tile | the tiles, coast then water. The square's own
           1 degree tiles, copied unchanged from the shore pack (Docs/World-Shore-Pack.md), north to south, west to east.
    body: rivers, then per river: km, width, points, then per point: east, north
          lakes, then per lake: east, north, area in 1,000 m2
          roads, then per road: kind, mark, atlas numbers, each number, lines, then per line: points, then per point:
          east, north
Every number is a LEB128 varint. east and north are zigzag steps of 0.0001 degree from the river's point before; a
river's first point, and the first lake, step from the square's south-west corner, a later lake from the lake before.
km is the whole river's length, past the square's edge too when --rivers or the extract holds it.
A road's kind is 1 for a highway (motorway, trunk) and 2 for a main road (primary), whichever most of it is. Its mark is
the CRC-32 of its ref or name, 0 with neither: a road with the same mark that ends at the same place on the edge of the
next square is the same road. Its atlas numbers are the roads of WorldAtlas.pack ("ne:road:N") it replaces, ascending, each
as the step from the one before. Its east and north are zigzag steps of 0.00002 degree from the point before, over every
line of every road in turn; the very first steps from the square's south-west corner.
width is its typical width in whole metres, the size mark far zooms choose by: half of its length lies in water mapped
at least this wide. 0 when less than half of it is mapped as an area.
"""
import argparse, json, math, os, struct, sys, zlib
from collections import defaultdict

import region_roads

SIDE, STEP, TOLERANCE_M, ROW = 10, 1e-4, 40.0, 0.002
LAKE_M2 = (15_000, 150_000_000)
NOT_LAKES = {"river", "canal", "stream", "ditch", "drain", "lock", "wastewater", "fishpond_basin"}


def varint(v):
    out = bytearray()
    while v > 127:
        out.append(v & 127 | 128); v >>= 7
    out.append(v)
    return bytes(out)


def signed(v):
    return varint(v * 2 if v >= 0 else -v * 2 - 1)


def metres(a, b):
    k = math.cos(math.radians((a[1] + b[1]) / 2))
    return math.hypot((a[0] - b[0]) * 111_320 * k, (a[1] - b[1]) * 111_320)


def ring_area(ring):
    k = math.cos(math.radians(ring[0][1])) * 111_320 * 111_320
    x0, y0 = ring[0]
    s = cx = cy = 0.0
    for (ax, ay), (bx, by) in zip(ring, ring[1:]):
        ax, ay, bx, by = ax - x0, ay - y0, bx - x0, by - y0
        c = ax * by - bx * ay
        s += c; cx += (ax + bx) * c; cy += (ay + by) * c
    if abs(s) < 1e-15:
        return 0.0, ring[0]
    return abs(s) / 2 * k, (x0 + cx / (3 * s), y0 + cy / (3 * s))


def read(paths):
    """Rivers by name (unnamed ones each alone) as (id, points), lakes, the areas of rivers, and major roads, each feature once."""
    ways, lakes, areas, roads, seen = defaultdict(list), [], [], [], set()
    for path in paths:
        with open(path) as fh:
            for line in fh:
                f = json.loads(line.strip().lstrip("\x1e"))
                g, p = f["geometry"], f["properties"]
                road = region_roads.major(p, g)
                if road is None and (p.get("intermittent") == "yes" or p.get("tunnel") not in (None, "no")):
                    continue
                key = hash(json.dumps(g["coordinates"]))
                if key in seen:
                    continue
                seen.add(key)
                if road is not None:
                    roads.append((*road, [tuple(c[:2]) for c in g["coordinates"]]))
                    continue
                if g["type"] == "LineString" and p.get("waterway") == "river":
                    ways[p.get("name") or f"?{len(ways)}"].append((f.get("id"), [tuple(c[:2]) for c in g["coordinates"]]))
                elif g["type"] in ("Polygon", "MultiPolygon") and (p.get("water") == "river" or p.get("waterway") == "riverbank"):
                    areas += [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
                elif g["type"] in ("Polygon", "MultiPolygon") and p.get("water") not in NOT_LAKES and p.get("waterway") is None:
                    for poly in [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]:
                        area, centre = ring_area([c[:2] for c in poly[0]])
                        area -= sum(ring_area([c[:2] for c in hole])[0] for hole in poly[1:])
                        if LAKE_M2[0] <= area <= LAKE_M2[1]:
                            lakes.append((centre, area))
    return ways, lakes, areas, roads


def widths(ways, areas):
    """Each river's typical width in metres. An area's width is its size over the length of river lines inside it."""
    rows, sizes = defaultdict(lambda: defaultdict(list)), []
    for i, poly in enumerate(areas):
        rings = [[c[:2] for c in ring] for ring in poly]
        sizes.append(ring_area(rings[0])[0] - sum(ring_area(hole)[0] for hole in rings[1:]))
        for (x0, y0), (x1, y1) in (pair for ring in rings for pair in zip(ring, ring[1:])):
            for row in range(math.floor(min(y0, y1) / ROW), math.floor(max(y0, y1) / ROW) + 1):
                rows[row][i].append((x0, y0, x1, y1))

    def area_at(x, y):
        for i, edges in rows.get(math.floor(y / ROW), {}).items():
            if sum((y0 > y) != (y1 > y) and x < (x1 - x0) * (y - y0) / (y1 - y0) + x0 for x0, y0, x1, y1 in edges) % 2:
                return i
        return None

    inside, held, total = defaultdict(lambda: defaultdict(float)), defaultdict(float), defaultdict(float)
    for name, pieces in ways.items():
        for p, q in (pair for w in pieces for pair in zip(w, w[1:])):
            length, i = metres(p, q), area_at((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)
            total[name] += length
            if i is not None:
                inside[name][i] += length; held[i] += length
    out = {}
    for name in ways:
        left, out[name] = total[name] / 2, 0
        for width, length in sorted(((sizes[i] / held[i], n) for i, n in inside[name].items() if held[i]), reverse=True):
            left -= length
            if left <= 0:
                out[name] = max(0, round(width))
                break
    return out


def rivers(named, areas, sizes):
    """Each river as (name, km, width, pieces with their ids): pieces of one name near each other. `sizes` (way id to km and
    width) says how long and wide it is; one with no way in it is measured here."""
    groups = {}
    for name, pieces in sorted(named.items()):
        for n, group in enumerate(region_roads.near_groups([line for _, line in pieces])):
            groups[name, n] = [pieces[i] for i in group]
    wide, out = widths({key: [line for _, line in g] for key, g in groups.items()}, areas), []
    for key, group in groups.items():
        known = [sizes[i] for i, _ in group if i in sizes]
        km = round(sum(metres(p, q) for _, w in group for p, q in zip(w, w[1:])) / 1000)
        out.append((key[0], *(max(known) if known else (km, wide[key])), group))
    return out


def join(ways):
    """One river's pieces as few lines: ends that meet exactly two pieces are joined."""
    lines = [w for w in ways if len(w) > 1]
    ends = defaultdict(list)
    for i, w in enumerate(lines):
        ends[w[0]].append(i); ends[w[-1]].append(i)
    used, out = set(), []
    for i in range(len(lines)):
        if i in used:
            continue
        used.add(i)
        line = list(lines[i])
        for _ in range(2):
            for _ in range(len(lines)):
                nxt = [j for j in ends[line[-1]] if j not in used]
                if len(ends[line[-1]]) != 2 or not nxt:
                    break
                w = lines[nxt[0]]
                used.add(nxt[0])
                line += (w if w[0] == line[-1] else w[::-1])[1:]
            line.reverse()
        out.append(line)
    return out


def clip(line, box):
    """The pieces of `line` inside `box` (west, south, east, north), ending exactly on its edge."""
    pieces, now = [], []
    for a, b in zip(line, line[1:]):
        t0, t1, d = 0.0, 1.0, (b[0] - a[0], b[1] - a[1])
        for axis in (0, 1):
            for bound, sign in ((box[axis], -1), (box[axis + 2], 1)):
                den, num = sign * d[axis], sign * (bound - a[axis])
                if den == 0:
                    if num < 0:
                        t0, t1 = 1.0, 0.0
                elif den > 0:
                    t1 = min(t1, num / den)
                else:
                    t0 = max(t0, num / den)
        if t0 >= t1:
            if len(now) > 1:
                pieces.append(now)
            now = []
            continue
        p, q = ((a[0] + d[0] * t, a[1] + d[1] * t) for t in (t0, t1))
        if not now or t0 > 0:
            if len(now) > 1:
                pieces.append(now)
            now = [p]
        now.append(q)
        if t1 < 1:
            pieces.append(now); now = []
    if len(now) > 1:
        pieces.append(now)
    return pieces


def simplify(line, tolerance=TOLERANCE_M):
    """Douglas-Peucker at `tolerance` metres."""
    k = math.cos(math.radians(line[0][1])) * 111_320
    pts = [(x * k, y * 111_320) for x, y in line]
    keep, stack = {0, len(pts) - 1}, [(0, len(pts) - 1)]
    while stack:
        i, j = stack.pop()
        (ax, ay), (bx, by) = pts[i], pts[j]
        n, far, at = math.hypot(bx - ax, by - ay), tolerance, None
        for m in range(i + 1, j):
            x, y = pts[m]
            off = abs((x - ax) * (by - ay) - (y - ay) * (bx - ax)) / n if n else math.hypot(x - ax, y - ay)
            if off > far:
                far, at = off, m
        if at is not None:
            keep.add(at); stack += [(i, at), (at, j)]
    return [line[i] for i in sorted(keep)]


def shore(path, south, west):
    """The square's land and water, cut from the shore pack at `path`."""
    with open(path, "rb") as fh:
        pack = fh.read()
    table_len, _, over_len, meta_len = struct.unpack("<4I", pack[8:24])
    table, world = zlib.decompress(pack[24:24 + table_len], -15), 180 * 360
    kinds, codes = table[:world], table[world:2 * world]
    lengths = struct.unpack(f"<{(len(table) - 2 * world) // 4}I", table[2 * world:])
    starts = [24 + table_len + over_len + meta_len]
    for n in lengths:
        starts.append(starts[-1] + n)
    coast = [i for i in range(world) if kinds[i] == 2]
    slot = {("c", i): n for n, i in enumerate(coast)}
    slot.update({("w", i): len(coast) + n for n, i in enumerate(i for i in range(world) if codes[i])})
    square = [(89 - (south + 4 - r)) * 360 + west + c + 180 for r in range(5) for c in range(5)]
    kept = [slot["c", i] for i in square if kinds[i] == 2] + [slot["w", i] for i in square if codes[i]]
    return (bytes(kinds[i] for i in square) + bytes(codes[i] for i in square)
            + b"".join(struct.pack("<I", lengths[k]) for k in kept) + b"".join(pack[starts[k]:starts[k + 1]] for k in kept))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--south", type=int); ap.add_argument("--west", type=int)
    ap.add_argument("--shore"); ap.add_argument("--atlas"); ap.add_argument("--out"); ap.add_argument("--rivers")
    ap.add_argument("--measure-rivers", metavar="SIZES"); ap.add_argument("extracts", nargs="+")
    a = ap.parse_args()
    if a.measure_rivers:
        ways, _, areas, _ = read(a.extracts)
        with open(a.measure_rivers, "w") as fh:
            for _, km, wide, group in rivers(ways, areas, {}):
                fh.writelines(f"{i}\t{km}\t{wide}\n" for i, _ in group if i is not None)
        return
    if None in (a.south, a.west, a.shore, a.atlas, a.out):
        ap.error("a square needs --south, --west, --shore, --atlas and --out")
    if a.south % SIDE or a.west % SIDE or not (-180 <= a.south <= 170 and -360 <= a.west <= 350):
        sys.exit("--south and --west are half degrees, multiples of 10, on the globe")
    west, south = a.west / 2, a.south / 2
    box = (west, south, west + SIDE / 2, south + SIDE / 2)
    grid = lambda p: (round((p[0] - west) / STEP), round((p[1] - south) / STEP))
    ways, lakes, areas, highways = read(a.extracts)
    sizes = {}
    if a.rivers:
        with open(a.rivers) as fh:
            sizes = {i: (int(km), int(wide)) for i, km, wide in (line.split("\t") for line in fh)}
    courses, points = [], 0
    for _, km, wide, group in rivers(ways, areas, sizes):
        for piece in (c for line in join([w for _, w in group]) for c in clip(line, box)):
            steps, last = [], (0, 0)
            for p in map(grid, simplify(piece)):
                if not steps or p != last:
                    steps.append(signed(p[0] - last[0]) + signed(p[1] - last[1])); last = p
            if len(steps) > 1:
                courses.append(varint(km) + varint(wide) + varint(len(steps)) + b"".join(steps)); points += len(steps)
    inside = sorted((grid(c), area) for c, area in lakes if box[0] <= c[0] < box[2] and box[1] <= c[1] < box[3])
    body, last = varint(len(courses)) + b"".join(courses) + varint(len(inside)), (0, 0)
    for p, area in inside:
        body += signed(p[0] - last[0]) + signed(p[1] - last[1]) + varint(round(area / 1000)); last = p
    roads = region_roads.gather(highways, join, simplify, clip, box)
    matched = region_roads.match(roads, region_roads.atlas_roads(a.atlas), clip, box)
    lines, road_points = region_roads.section(roads, matched, varint, signed, (west, south))
    body += lines
    packer = zlib.compressobj(9, zlib.DEFLATED, -15)
    packed = packer.compress(body) + packer.flush()
    ground = shore(a.shore, a.south // 2, a.west // 2)
    data = b"FWR4" + struct.pack("<II", len(body), len(packed)) + packed + ground
    os.makedirs(a.out, exist_ok=True)
    name = f"{'n' if a.south >= 0 else 's'}{abs(a.south):03d}{'e' if a.west >= 0 else 'w'}{abs(a.west):03d}-{SIDE:02d}.pack"
    with open(os.path.join(a.out, name), "wb") as fh:
        fh.write(data)
    print(f"{name}: {len(courses)} river lines, {points} points, {len(inside)} lakes, {len(roads)} roads ({sum(map(len, matched))} of the atlas's matched), {road_points} road points, {len(ground)} bytes of land and water, {len(data)} bytes")


if __name__ == "__main__":
    main()
