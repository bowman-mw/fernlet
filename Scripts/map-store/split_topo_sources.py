#!/usr/bin/env python3
"""Sort one OpenStreetMap file into the 1 x 1 degree squares of the watch's topographic map.

    python3 -I Scripts/map-store/split_topo_sources.py --source norway.topo.osm.pbf --name norway --tiers world-tiers.npy --out WORK/split

--source is a Geofabrik file filtered with TAGS (build_topo_world.py does that). Writes WORK/split/<name>/<square>.gz, one
feature a line, as build_topo_square.prepare() gives it: ["w123", kind, name, height, routes, shapes], a route being [its
relation's number, name, ref, network, colour]. Every feature is whole, past the square's edge too, and is written to each
square in which it touches a cell with a tier; what no cell would keep is left out here (most of a country: town streets
outside full cells, ponds, and everything where the map has no tier), which is what makes a world build fit on a disk.
Works in <name>.partial and renames it at the end, so a folder without that ending is complete. Needs osmium-tool, numpy.

A park, wood or lake across a border is whole in neither country's file: Geofabrik keeps the relation, but only the member
ways with a point inside. --border B writes those relations with the ways that are there to B/<name>.osm.pbf, and what each
lacks and where it lies to B/<name>.json. Once the neighbours are sorted as well,
    split_topo_sources.py --join "r123 r456" --source B/norway.osm.pbf B/sweden.osm.pbf --name joined-1 --tiers T --out WORK/split
puts the ways of several such files together and sorts what they make up, as if it were one more file.

`osmium export` leaves out, without failing, an area relation whose lines touch each other in over 100 places (national forests
of many parcels), cross each other or do not close. refused_areas() finds those that are whole in the file and puts them
together from their ways: a park's edge as far as it is mapped, woods and water from the rings that close.
"""
import argparse, gzip, json, multiprocessing, os, shutil, site, subprocess, sys, tempfile
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor

sys.path.append(site.getusersitepackages())
import numpy as np  # noqa: E402

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_topo_square as topo  # noqa: E402

TAGS = ["w/highway", "w/waterway=stream,river,canal", "wr/natural=wood,water", "wr/landuse=forest,reservoir", "wr/waterway=riverbank",
        "n/natural=peak", "r/route=hiking,foot", "wr/boundary=national_park,protected_area", "wr/leisure=nature_reserve"]
# What classify() would drop anyway is not exported: a closed way is an area only for these tags.
EXPORT = {"linear_tags": ["highway", "waterway=stream,river,canal"],
          "area_tags": ["natural=wood,water", "landuse=forest,reservoir", "waterway=riverbank", "boundary=national_park,protected_area",
                        "leisure=nature_reserve"],
          "include_tags": sorted({"name", "highway", "footway", "waterway", "natural", "ele", *topo.PARK_TAGS})}
AREA_RELATIONS = ["r/natural=wood,water", "r/landuse=forest,reservoir", "r/waterway=riverbank", "r/boundary=national_park,protected_area",
                  "r/leisure=nature_reserve"]
BLOCK, FLUSH, WORKERS = 4 << 20, 256 << 20, 6
SHARED = {}                     # the tiers and the routes; a worker forks with them


def squares_of(shapes, full_only):
    """The squares in which a feature's box touches a cell with a tier (or, for a town street, a full cell)."""
    tiers, found = SHARED["tiers"], set()
    for points in shapes:
        xs, ys = [p[0] for p in points], [p[1] for p in points]
        # One step wide of the box on each side: a point on a cell's edge belongs to both.
        c0, c1 = (min(xs) - 1) // topo.UNITS + 1800, (max(xs) + 1) // topo.UNITS + 1800
        r0, r1 = 899 - (max(ys) + 1) // topo.UNITS, 899 - (min(ys) - 1) // topo.UNITS
        r0, r1, c0, c1 = max(r0, 0), min(r1, 1799), max(c0, 0), min(c1, 3599)
        if r0 == r1 and c0 == c1:
            if tiers[r0, c0] > full_only:
                found.add((r0 // 10, c0 // 10))
            continue
        rows, cols = np.nonzero(tiers[r0:r1 + 1, c0:c1 + 1] > full_only)
        found.update(zip(((rows + r0) // 10).tolist(), ((cols + c0) // 10).tolist()))
    return [(89 - r, c - 180) for r, c in found]


def big_enough(rings):
    """Whether the builder would keep a polygon; a little under its limit, which it works out for the square's latitude."""
    if len(rings[0]) < 3:
        return False
    k_east = np.cos(np.radians(max(min(abs(p[1]) for p in rings[0]) / topo.DEGREE - 1, 0)))
    return abs(topo.ring_area2(rings[0])) * 1.1132 * k_east * 1.1054 / 2 >= topo.LEAST_M2


def sort_block(block):
    """One block of lines, as the bytes to add to each square, how many features were read and kept, and the relations among them."""
    out, read, kept, relations = defaultdict(list), 0, 0, []
    for line in block.split(b"\n"):
        line = line.lstrip(b"\x1e")
        if not line:
            continue
        read += 1
        f = json.loads(line)
        ident = str(f["id"])
        if ident[:1] == "a" and int(ident[1:]) % 2:         # osmium's number for the area of relation n is 2n + 1
            relations.append("r%d" % (int(ident[1:]) // 2))
        made = topo.prepare(ident, f["properties"], f["geometry"], SHARED["ways"])
        if made is None:
            continue
        kind, name, height, marks, shapes = made
        if kind in topo.reader.AREAS:
            shapes = [rings for rings in shapes if big_enough(rings)]
        lines = [shapes] if kind == topo.PEAK else [rings[0] for rings in shapes] if kind in topo.reader.AREAS else shapes
        squares = squares_of(lines, 1 if kind == topo.TOWN and not marks else 0)
        if squares:
            kept += 1
            routes = [[int(m), *SHARED["routes"][m]] for m in marks]
            text = json.dumps([ident, kind, name, height, routes, shapes], ensure_ascii=False, separators=(",", ":")).encode()
            for south, west in squares:
                out[topo.square_name(south, west)].append(text)
    return {name: b"\n".join(lines) + b"\n" for name, lines in out.items()}, read, kept, relations


def blocks(stream):
    """Whole lines, BLOCK bytes or so at a time."""
    rest = b""
    while True:
        data = stream.read(BLOCK)
        if not data:
            break
        cut = data.rfind(b"\n") + 1
        if cut:
            yield rest + data[:cut]
            rest = data[cut:]
        else:
            rest += data
    if rest:
        yield rest


def flush(held, folder, pool):
    def pack(item):             # gzip files written one after another read as one
        with open(os.path.join(folder, item[0] + ".gz"), "ab") as fh:
            fh.write(gzip.compress(b"".join(item[1]), 3))
    list(pool.map(pack, held.items()))
    held.clear()


def read_square(paths):
    """The features of one square from the files that hold it, each once, in order of its number. Files of one day hold
    the same object, but at a border one may have only part of a park or a lake: the fuller one is kept, and the routes of
    both."""
    found = {}
    for path in paths:
        with gzip.open(path, "rt", encoding="utf-8") as fh:
            for line in fh:
                ident, *rest = json.loads(line)
                old = found.get(ident)
                marks = {m[0]: m for m in (old[3] if old else []) + rest[3]}
                if old:
                    points = lambda shapes: len(json.dumps(shapes))
                    rest = rest if points(rest[4]) > points(old[4]) else old
                rest[3] = [marks[m] for m in sorted(marks)]     # always in one order, so one file or two give the same square
                found[ident] = rest
    return [found[ident] for ident in sorted(found, key=lambda i: (i[0], int(i[1:])))]


def osmium(*args):
    ran = subprocess.run(["osmium", *args], capture_output=True)
    if ran.returncode and not (args[0] == "getid" and ran.returncode == 1 and not ran.stderr):    # 1 is getid's word for: some are not there
        raise RuntimeError(f"osmium {args[0]}: {ran.stderr.decode()[-2000:]}")
    return ran.stdout.decode()


def field(line, mark):
    return next((f[1:] for f in line.split(" ") if f[:1] == mark), "")


def area_relations(source, at):
    """The area relations of a file, {"r1": (tags, its member ways)}, and the ways of them that are there, {"w1": its nodes}."""
    osmium("tags-filter", source, *AREA_RELATIONS, "-f", "pbf,add_metadata=false", "-O", "-o", at("areas.osm.pbf"), "--no-progress")
    relations, ways = {}, {}
    for line in osmium("cat", at("areas.osm.pbf"), "-t", "relation", "-f", "opl", "--no-progress").splitlines():
        tags = dict(map(topo.unescape, pair.split("=", 1)) for pair in field(line, "T").split(",") if "=" in pair)
        if tags.get("type") in ("multipolygon", "boundary"):
            relations[line.split(" ", 1)[0]] = tags, [m.split("@")[0] for m in field(line, "M").split(",") if m[:1] == "w"]
    for line in osmium("cat", at("areas.osm.pbf"), "-t", "way", "-f", "opl", "--no-progress").splitlines():
        ways[line.split(" ", 1)[0]] = field(line, "N").split(",")
    return relations, ways


def node_places(path):
    """Every node of a file as OpenStreetMap's own text for its longitude and latitude."""
    return {line.split(" ", 1)[0]: (field(line, "x"), field(line, "y"))
            for line in osmium("cat", path, "-t", "node", "-f", "opl", "--no-progress").splitlines()}


def cut_areas(relations, ways, base, at):
    """Writes the area relations of which the file lacks ways: base.osm.pbf, then base.json with, for each, the ways it
    lacks and the box of those it has, in steps."""
    cut = {r: m for r, (_, m) in relations.items() if any(w in ways for w in m) and any(w not in ways for w in m)}
    out = {}
    if cut:
        osmium("getid", "-r", at("areas.osm.pbf"), *cut, "-f", "pbf,add_metadata=false", "-O", "-o", base + ".osm.pbf")
        places = {n: (round(float(x) * topo.DEGREE), round(float(y) * topo.DEGREE)) for n, (x, y) in node_places(base + ".osm.pbf").items()}
        for r, m in cut.items():
            xs, ys = zip(*(places[n] for w in m if w in ways for n in ways[w]))
            out[r] = {"missing": sorted({w for w in m if w not in ways}), "box": [min(xs), min(ys), max(xs), max(ys)]}
    with open(base + ".json.partial", "w") as fh:
        json.dump(out, fh)
    os.replace(base + ".json.partial", base + ".json")
    return len(out)


def rings_of(lines):
    """Lines of nodes put together: the rings they close, each cut where it touches itself, and the open lines left over. A
    stretch that is there twice is the seam between two parts and goes, as osmium has it."""
    beside = {}                 # dicts and not sets, so one file gives the same rings every time
    for line in lines:
        for a, b in zip(line, line[1:]):
            if a == b:
                continue
            if b in beside.setdefault(a, {}):
                del beside[a][b], beside[b][a]
            else:
                beside[a][b] = beside.setdefault(b, {})[a] = None
    rings, chains = [], []
    for start in [n for n, near in beside.items() if len(near) % 2] + list(beside):     # open ends first: what is left then closes
        path, place = [start], {start: 0}
        while beside[path[-1]]:
            last, node = path[-1], next(iter(beside[path[-1]]))
            del beside[last][node], beside[node][last]
            if node in place:
                first = place[node]
                rings.append(path[first:] + [node])
                for gone in path[first + 1:]:
                    del place[gone]
                del path[first + 1:]
            else:
                place[node] = len(path)
                path.append(node)
        if len(path) > 1:
            chains.append(path)
    return rings, chains


def inside(point, ring):
    x, y = point
    return sum((a[1] > y) != (b[1] > y) and x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0] for a, b in zip(ring, ring[1:])) % 2 == 1


def polygons_of(rings):
    """Rings of places as polygons, each an outline and its holes: a ring in an odd number of others is a hole of the smallest."""
    boxes = [(min(p[0] for p in r), min(p[1] for p in r), max(p[0] for p in r), max(p[1] for p in r)) for r in rings]
    size, around = [abs(topo.ring_area2(r)) for r in rings], []
    for i, ring in enumerate(rings):
        at = (ring[0][0] + ring[1][0]) / 2, (ring[0][1] + ring[1][1]) / 2      # no corner: those are where rings touch
        around.append([j for j, b in enumerate(boxes) if size[j] > size[i] and b[0] <= at[0] <= b[2] and b[1] <= at[1] <= b[3] and inside(at, rings[j])])
    out = {i: [rings[i]] for i, outer in enumerate(around) if len(outer) % 2 == 0}
    for i, outer in enumerate(around):
        if len(outer) % 2:
            within = min((j for j in outer if j in out), key=lambda j: size[j], default=None)
            if within is not None:
                out[within].append(rings[i])
    return list(out.values())


def refused_areas(relations, ways, made, at):
    """The area relations that are whole in the file and that osmium did not make, as lines like its own, and the numbers of
    those of which nothing can be drawn. A park needs no closed ring, for only its edge is drawn; woods and water do."""
    lost = {}
    for r, (tags, members) in relations.items():
        if r not in made and members and all(w in ways for w in members):
            ident = "a%d" % (int(r[1:]) * 2 + 1)
            kind = topo.classify(tags, "MultiPolygon", ident)
            if kind:
                lost[r] = ident, kind, tags, list(dict.fromkeys(members))
    if not lost:
        return [], []
    osmium("getid", "-r", at("areas.osm.pbf"), *lost, "-f", "pbf,add_metadata=false", "-O", "-o", at("refused.osm.pbf"))
    places = {n: (float(x), float(y)) for n, (x, y) in node_places(at("refused.osm.pbf")).items() if x and y}
    lines, nothing = [], []
    for r, (ident, kind, tags, members) in lost.items():
        rings, chains = ([[places[n] for n in line] for line in some] for some in rings_of([[n for n in ways[w] if n in places] for w in members]))
        shapes = polygons_of(rings) if kind in topo.reader.AREAS else [[line] for line in rings + chains]
        if shapes:
            lines.append(json.dumps({"id": ident, "properties": tags, "geometry": {"type": "MultiPolygon", "coordinates": shapes}}).encode() + b"\n")
        else:
            nothing.append(r)
    return lines, nothing


def join(sources, idents, at):
    """One file of the named relations with the ways all of `sources` have of them."""
    osmium("merge", *sources, "-f", "pbf,add_metadata=false", "-O", "-o", at("all.osm.pbf"), "--no-progress")
    osmium("getid", "-r", at("all.osm.pbf"), *idents, "-f", "pbf,add_metadata=false", "-O", "-o", at("joined.osm.pbf"))
    return at("joined.osm.pbf")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", required=True, nargs="+"); ap.add_argument("--name", required=True)
    ap.add_argument("--tiers", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--border"); ap.add_argument("--join", default="")
    a = ap.parse_args()
    if len(a.source) > 1 and not a.join:
        ap.error("one file at a time, but for --join")
    final = os.path.join(a.out, a.name)
    if os.path.isdir(final):
        print(f"{a.name}: already sorted"); return
    partial, cut = final + ".partial", 0
    shutil.rmtree(partial, ignore_errors=True)      # only ever this script's own unfinished work
    os.makedirs(partial)
    SHARED["tiers"] = np.load(a.tiers)
    with tempfile.TemporaryDirectory(dir=a.out) as scratch:
        at = lambda name: os.path.join(scratch, name)
        source = join(a.source, a.join.split(), at) if a.join else a.source[0]
        relations, ways = area_relations(source, at)
        if a.border:
            cut = cut_areas(relations, ways, os.path.join(a.border, a.name), at)
        subprocess.run(["osmium", "tags-filter", source, "r/route=hiking,foot", "-R", "-f", "opl", "-o", at("routes.opl"), "--no-progress"], check=True)
        SHARED["routes"], SHARED["ways"] = topo.read_routes(at("routes.opl"), by_relation=True)
        with open(at("export.json"), "w") as fh:
            json.dump(EXPORT, fh)
        with open(at("export.err"), "wb") as err:
            export = subprocess.Popen(["osmium", "export", source, "-c", at("export.json"), "-f", "geojsonseq", "--add-unique-id=type_id",
                                       "--no-progress", "-i", f"sparse_file_array,{at('nodes')}"], stdout=subprocess.PIPE, stderr=err)
            held, size, read, kept, made = defaultdict(list), 0, 0, 0, set()
            with multiprocessing.get_context("fork").Pool(WORKERS) as pool, ThreadPoolExecutor(4) as packers:
                def sorted_blocks():
                    yield from pool.imap(sort_block, blocks(export.stdout), 1)
                    if not export.wait():                   # every area osmium made is known now
                        lines, nothing[:] = refused_areas(relations, ways, made, at)
                        refused.extend(lines)
                        yield from pool.imap(sort_block, lines, 1)
                nothing, refused = [], []
                for out, r, k, areas in sorted_blocks():
                    read += r; kept += k; made.update(areas)
                    for name, data in out.items():
                        held[name].append(data); size += len(data)
                    if size > FLUSH:
                        flush(held, partial, packers); size = 0
                flush(held, partial, packers)
        if export.wait():
            with open(at("export.err")) as fh:
                sys.exit(f"osmium export failed: {fh.read()[-2000:]}")
    os.rename(partial, final)
    print(f"{a.name}: {read} features, {kept} kept, {len(SHARED['routes'])} routes, {len(os.listdir(final))} squares, {cut} areas cut by its border, "
          f"{len(refused)} that osmium refused put together from their ways"
          + (f", nothing to draw of {' '.join(nothing)}" if nothing else ""))


if __name__ == "__main__":
    main()
