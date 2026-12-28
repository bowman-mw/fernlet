"""Every river's length and width over the whole world, for build_world_region.py --rivers, without holding the world.

The answer is that of `build_world_region.py --measure-rivers` over all the data at once, which would need far more memory
than the build machine has. A river is the pieces of one name within about a kilometre of each other; its width is that of
the mapped water half its length lies in. Here each region is measured alone (partial), and the parts are added up (whole).
Nothing is lost at an edge: a stretch of river is counted by the region its middle lies in, and split_sources.py puts every
river and every area of water into each region its box touches.
"""
import gzip, json, math, os
from array import array
from collections import defaultdict

import build_world_region as region
import region_roads

ROW = region.ROW
SPAN = 1 << 20      # packs a cell's two numbers into one


def cell(x, y):
    half = region.SIDE / 2
    return min(max(math.floor(y / half), -18), 17), min(max(math.floor(x / half), -36), 35)


def partial(job):
    """One region's part: its ways (id, name, metres, cells), the metres of each way inside each area, the areas' sizes."""
    here, paths = job
    ways, areas = {}, {}
    for path in paths:
        with gzip.open(path, "rt", encoding="utf-8") as fh:
            for line in fh:
                if '"waterway":"river' not in line and '"water":"river"' not in line:
                    continue
                f = json.loads(line)
                g, p = f["geometry"], f["properties"]
                if region_roads.major(p, g) is not None:
                    continue
                if g["type"] == "LineString":
                    if p.get("waterway") == "river":
                        ways[f["id"]] = (p.get("name"), g["coordinates"])
                elif p.get("water") == "river" or p.get("waterway") == "riverbank":
                    for n, rings in enumerate([g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]):
                        areas[f"{f['id']}/{n}"] = rings
    rows, sizes = defaultdict(lambda: defaultdict(list)), {}
    for key, rings in areas.items():
        sizes[key] = region.ring_area(rings[0])[0] - sum(region.ring_area(hole)[0] for hole in rings[1:])
        for (x0, y0), (x1, y1) in (pair for ring in rings for pair in zip(ring, ring[1:])):
            for row in range(math.floor(min(y0, y1) / ROW), math.floor(max(y0, y1) / ROW) + 1):
                rows[row][key].append((x0, y0, x1, y1))

    def area_at(x, y):
        for key, edges in rows.get(math.floor(y / ROW), {}).items():
            if sum((y0 > y) != (y1 > y) and x < (x1 - x0) * (y - y0) / (y1 - y0) + x0 for x0, y0, x1, y1 in edges) % 2:
                return key
        return None

    owned, inside = [], defaultdict(float)
    for way, (name, pts) in ways.items():
        total = 0.0
        for p, q in zip(pts, pts[1:]):
            metres, x, y = region.metres(p, q), (p[0] + q[0]) / 2, (p[1] + q[1]) / 2
            total += metres
            key = area_at(x, y) if cell(x, y) == here else None
            if key is not None:
                inside[way, key] += metres
        if cell(*pts[0]) == here:
            near = {(math.floor(x / region_roads.NEAR_CELL) + SPAN // 2) * SPAN + math.floor(y / region_roads.NEAR_CELL) + SPAN // 2
                    for x, y in pts}
            owned.append((way, name, total, array("q", sorted(near)).tobytes()))
    used = {key for _, key in inside}
    return owned, [(w, k, m) for (w, k), m in inside.items()], {k: sizes[k] for k in used}


def points(cells):
    """A point in the middle of each packed cell, for region_roads.near_groups, which only looks at cells."""
    a = array("q"); a.frombytes(cells)
    return [((c // SPAN - SPAN // 2 + 0.5) * region_roads.NEAR_CELL, (c % SPAN - SPAN // 2 + 0.5) * region_roads.NEAR_CELL) for c in a]


def whole(parts):
    """Way id to (km, width), from every region's part."""
    named, alone, inside, held, sizes = defaultdict(list), [], defaultdict(list), defaultdict(float), {}
    for owned, within, areas in parts:
        for way, name, total, cells in owned:
            if name:
                named[name].append((way, total, cells))
            else:
                alone.append([(way, total)])
        for way, key, metres in within:
            inside[way].append((key, metres)); held[key] += metres
        sizes.update(areas)
    out = {}

    def measure(group):
        total, wide, by_area = sum(t for _, t in group), 0, defaultdict(float)
        for way, _ in group:
            for key, metres in inside.get(way, ()):
                by_area[key] += metres
        left = total / 2
        for width, metres in sorted(((sizes[k] / held[k], m) for k, m in by_area.items() if held[k]), reverse=True):
            left -= metres
            if left <= 0:
                wide = max(0, round(width))
                break
        for way, _ in group:
            out[way] = (round(total / 1000), wide)

    for group in alone:
        measure(group)
    for pieces in named.values():
        for near in region_roads.near_groups([points(c) for _, _, c in pieces]) if len(pieces) > 1 else [[0]]:
            measure([pieces[i][:2] for i in near])
    return out


def write(sizes, path):
    with open(path + ".partial", "w") as fh:
        fh.writelines(f"{way}\t{km}\t{wide}\n" for way, (km, wide) in sorted(sizes.items()))
    os.replace(path + ".partial", path)
