#!/usr/bin/env python3
"""Self-test for the watch map's world build: the park rule, heights at every spacing, the sorting into squares and the driver.

    python3 -I Scripts/map-store/topo_world_selftest.py

topo_selftest.py holds the square's format; this holds what decides what goes into one, in build_topo_square.py,
split_topo_sources.py and build_topo_world.py. Everything is made up but the tags in PARKS, which are OpenStreetMap's own
(ODbL) for places around Seattle and elsewhere on 2026-12-29. No network. Exit 0 when every check passes. Needs numpy.
"""
import argparse, glob, gzip, json, os, site, stat, struct, subprocess, sys, tempfile

sys.path.append(site.getusersitepackages())
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_topo_square as topo  # noqa: E402
import build_topo_world as world  # noqa: E402
import read_topo_square as reader  # noqa: E402
import split_topo_sources as split  # noqa: E402
import topo_selftest as squares  # noqa: E402

FAILURES, PASSES = [], [0]
DNR, STATE = "Washington State Department of Natural Resources", "Washington State Parks and Recreation Commission"
AREA, RESERVE = {"boundary": "protected_area"}, {"leisure": "nature_reserve"}
PARKS = [       # (why it is left out, or None; its tags)
    ("owner", {**AREA, "name": "DNR", "protect_class": "6", "operator": DNR, "landuse": "forest"}),
    ("owner", {**AREA, "name": "DNR Trust Land", "protect_class": "6", "operator": DNR}),
    ("owner", {**AREA, "name": "Seattle Public Utilities", "protect_class": "6", "operator": "Seattle Public Utilities", "ownership": "municipal"}),
    ("owner", {**AREA, "name": "Seattle City Light", "protect_class": "6", "operator": "Seattle City Light"}),
    ("owner", {**AREA, "name": "Muckleshoot tribal land", "protect_class": "6", "owner": "Muckleshoot indian tribe"}),
    ("owner", {**RESERVE, "name": "Forterra", "operator": "Forterra"}),
    ("utility", {**AREA, **RESERVE, "name": "Tacoma Water", "protect_class": "6", "operator": "Tacoma Water", "access": "no", "landuse": "reservoir_watershed"}),
    ("utility", {**AREA, "name": "Cedar River Municipal Watershed", "protect_class": "6", "operator": "Seattle Public Utilities", "access": "no", "landuse": "reservoir_watershed"}),
    ("utility", {**AREA, **RESERVE, "name": "Henry M. Jackson Hydroelectric Project", "protect_class": "6", "ownership": "public utility"}),
    ("nameless", {**AREA, "operator": "Washington State Schools", "protect_class": "6"}),
    ("class", {**AREA, "name": "Wasserschutzgebiet", "protect_class": "12"}),
    ("class", {**AREA, "name": "Aiplspitz Nord", "protect_class": "14", "protection_title": "Schongebiet"}),
    (None, {**AREA, "name": "Forks of the Sky State Park", "protect_class": "2", "protection_title": "State Park", "operator": STATE}),
    (None, {**AREA, "name": "Mount Pilchuck State Park", "protect_class": "5", "protection_title": "State Park", "operator": "Washington State Parks"}),
    (None, {**AREA, "name": "Alpine Lakes Wilderness", "protect_class": "1b", "protection_title": "Wilderness Area", "operator": "United States Forest Service"}),
    (None, {**AREA, "name": "Tiger Mountain State Forest", "protect_class": "6", "protection_title": "State Forest", "operator": DNR, "landuse": "forest"}),
    (None, {**AREA, **RESERVE, "name": "Mossyrock Wildlife Area", "protect_class": "2", "protection_title": "Wildlife Area", "ownership": "public utility"}),
    (None, {**AREA, "name": "Griffin Creek Natural Area", "protect_class": "6"}),
    (None, {**RESERVE, "name": "The Howe", "operator": "The Howe Trust"}),
    (None, {**RESERVE, "name": "Dyck Arboretum of the Plains", "operator": "Dyck Arboretum of the Plains"}),
    (None, {**RESERVE}),
    (None, {"boundary": "national_park", "name": "Nationalpark", "operator": "Nationalpark", "protect_class": "12"}),
]


def check(condition, label):
    if condition:
        PASSES[0] += 1
    else:
        FAILURES.append(label)
        print("FAIL: " + label)


def test_parks():
    for why, tags in PARKS:
        check(topo.not_a_park(tags) == why, f"{tags.get('name', 'a nameless one')}: {topo.not_a_park(tags)}, not {why}")
        kind = topo.classify(tags, "Polygon")
        check((kind in (topo.NATIONAL, topo.PARK)) == (why is None), f"{tags.get('name')}: kind {kind}")
    for name, why in (("BLM - Gunnison Field Office", "owner"), ("BLM", "owner"), ("State Trust", "owner"), ("BLM - Animas City Mountain", None), ("State Forest", None)):
        check(topo.not_a_park({"boundary": "protected_area", "protection_title": "Public Land", "name": name}) == why, f"{name}: not {why}")
    check(topo.classify(PARKS[0][1], "Polygon") == topo.WOODS, "a landowner's forest is still woods")
    ident = next(iter(topo.LEFT_OUT))
    cadman = {**RESERVE, "name": "Cadman", "operator": "Washington Department of Natural Resources"}
    check(topo.classify(cadman, "MultiPolygon", ident) is None and topo.classify(cadman, "MultiPolygon", "a1") == topo.PARK, "the one left out by hand goes by its number")
    check(set(topo.PARK_TAGS) <= set(split.EXPORT["include_tags"]), "the sorting keeps every tag the rule reads")


# ---------------------------------------------------------------------------------------------------------
# Heights at every spacing.


class Tile:
    """A made-up GeoTIFF: `ground` (a function of longitude and latitude) sampled every `down` and `across` arc-seconds."""
    nodata, name = None, "made up"

    def __init__(self, south, west, across, down, ground, edge=0):
        from collections import namedtuple
        self.height, self.width = round(3600 / down) + 2 * edge, round(3600 / across) + 2 * edge
        a, e = across / 3600, -down / 3600
        self.transform = namedtuple("T", "a b c d e f")(a, 0, west - edge * a - a / 2, 0, e, south + 1 - edge * e - e / 2)
        lon, lat = west + (np.arange(self.width) - edge) * a, south + 1 + (np.arange(self.height) - edge) * e
        self.data = ground(lon[None, :], lat[:, None]).astype(np.float32)

    def read(self, band, window):
        (r0, r1), (c0, c1) = window
        return self.data[r0:r1, c0:c1].copy()


def test_heights():
    plane = lambda lon, lat: 500 + 3000 * (lon - 20) + 1000 * (lat - 60)        # noqa: E731
    lon, lat = 20 + np.arange(3600) / 3600, 61 - np.arange(3600) / 3600
    true = plane(lon[None, :], lat[:, None])
    for across, down, edge in ((1, 1, 0), (1, 1, 6), (1.5, 1, 0), (2, 1, 0), (3, 1, 0), (5, 1, 0), (10, 1, 0), (3, 3, 0)):
        out = np.full((3600, 3600), np.nan, np.float32)
        topo.tile_into(out, Tile(60, 20, across, down, plane, edge), 60, 20)
        c, r = 3600 - round(across), 3600 - round(down)
        check(np.abs(out[:r + 1, :c + 1] - true[:r + 1, :c + 1]).max() < 0.01, f"{across} by {down} arc-seconds: a slope comes back as it is")
        check(not np.isnan(out).any() and np.abs(out - true).max() < 3000 / 3600 * across + 0.4 * down, f"{across} by {down}: past the last sample it is held")
        some = np.full((3600, 3600), np.nan, np.float32)
        topo.tile_into(some, Tile(60, 20, across, down, plane, edge), 60, 20, cells=[0, 57, 99])
        mask = np.zeros((3600, 3600), bool)
        for k in (0, 57, 99):
            mask[k // 10 * 360:k // 10 * 360 + 360, k % 10 * 360:k % 10 * 360 + 360] = True
        check(np.array_equal(some[mask], out[mask]) and np.isnan(some[~mask]).all(), f"{across} by {down}: a cell read alone is the same, and the others stay empty")
    rough = np.random.default_rng(2).uniform(0, 900, (3600, 2400))
    tile = Tile(60, 20, 1.5, 1, lambda lon, lat: rough)
    out = np.full((3600, 3600), np.nan, np.float32)
    topo.tile_into(out, tile, 60, 20)
    check(np.array_equal(out[:, ::3], tile.data[:, ::2]), "a sample that lies on the arc-second is kept as it is")
    tile.data[100, 200] = np.nan
    out[:] = np.nan
    topo.tile_into(out, tile, 60, 20)
    check(np.isnan(out[100, 300]) and int(np.isnan(out).sum()) == 3, "a hole spreads no further than the samples that need it")
    try:
        topo.tile_into(out, Tile(60, 20, 4, 1, plane), 60, 20)
        check(False, "a spacing that is not known is refused")
    except ValueError:
        check(True, "a spacing that is not known is refused")
    west = np.full((3600, 3600), np.nan, np.float32)
    topo.tile_into(west, Tile(60, 19, 2, 1, plane), 60, 20)
    check(np.isnan(west).all(), "a neighbour's file gives nothing")


# ---------------------------------------------------------------------------------------------------------
# Sorting.


def test_sorting():
    tiers = np.zeros((1800, 3600), np.uint8)
    own = squares.made_up_tiers()
    tiers[(89 - 10) * 10:(90 - 10) * 10, 2000:2010] = np.array(own, np.uint8).reshape(10, 10)
    tiers[(89 - 10) * 10 + 5, 1999] = 1
    split.SHARED.update(tiers=tiers, routes={str(n): r for n, r in enumerate(squares.ROUTES)}, ways={w: [str(m) for m in marks] for w, marks in squares.WAY_ROUTES.items()})
    lines = b"".join(b"\x1e" + json.dumps({"id": i, "properties": p, "geometry": g}).encode() + b"\n" for i, p, g in squares.made_up_features())
    out, read, kept, _ = split.sort_block(lines)
    check(set(out) == {"n10e020", "n10e019"} or set(out) == {"n10e020"}, f"only squares with a tier: {sorted(out)}")
    check(read == len(squares.made_up_features()) and kept < read, "what no cell keeps is left out")
    held = [json.loads(line) for line in out["n10e020"].splitlines()]
    check({"a22", "n34"}.isdisjoint({h[0] for h in held}), "a tiny pond and a cafe go")
    with tempfile.TemporaryDirectory() as folder:
        def store(name, rows):
            with gzip.open(os.path.join(folder, name), "wt", encoding="utf-8") as fh:
                fh.write("".join(json.dumps(r) + "\n" for r in rows))
            return os.path.join(folder, name)
        whole = store("a.gz", held)
        part = [json.loads(json.dumps(h)) for h in held if h[0] in ("w1", "a20")]
        for h in part:
            h[4 + 1] = [s[:2] for s in h[5]]
            if h[0] == "w1":
                h[4] = [[7, "From the other file", "", 0, 0]]
        both = split.read_square([store("b.gz", part), whole])
        alone = split.read_square([whole])
        check(len(both) == len(alone) == len(held), "a feature two files hold is there once")
        check([b[4] for b in both] == [a[4] for a in alone], "the fuller of the two is kept")
        trail = next(b for b in both if b[1] == "Crossing Trail")
        check([m[0] for m in trail[3]] == [1, 3, 7], "with the routes of both")
        # The square built from the sorted file is the one built from OpenStreetMap directly.
        dem = squares.made_up_heights()
        direct, sorted_one = topo.Builder(10, 20, own), topo.Builder(10, 20, own)
        found = {i: (p, g) for i, p, g in squares.made_up_features()}
        for ident in sorted(found, key=lambda i: (i[0], int(i[1:]))):
            direct.add(ident, *found[ident], {w: sorted(m) for w, m in squares.WAY_ROUTES.items()})
        routes = put_all(sorted_one, alone)
        heights = topo.cell_heights(dem, own)
        first = direct.finish(heights, 1, 5, squares.ROUTES)[0]
        check(first == sorted_one.finish(heights, 1, 5, routes)[0], "a square from the sorted file is byte for byte the one from the source")
    split.SHARED.clear()


def put_all(builder, features):
    routes = {}
    for feature in features:
        world.put_sorted(builder, routes, feature)
    return routes


# ---------------------------------------------------------------------------------------------------------
# The driver.


def tiff(wide, tall, side, blocks):
    """The head of a tiled little-endian TIFF with these (offset, length) blocks."""
    tags = {256: (4, [wide]), 257: (4, [tall]), 322: (3, [side]), 323: (3, [side]), 324: (4, [b[0] for b in blocks]), 325: (4, [b[1] for b in blocks])}
    out, extra = b"II*\0" + struct.pack("<IH", 8, len(tags)), b""
    behind = 8 + 2 + 12 * len(tags) + 4
    for tag, (kind, values) in tags.items():
        raw = struct.pack(f"<{len(values)}{'H' if kind == 3 else 'I'}", *values)
        if len(raw) > 4:
            out += struct.pack("<HHII", tag, kind, len(values), behind + len(extra)); extra += raw
        else:
            out += struct.pack("<HHI", tag, kind, len(values)) + raw.ljust(4, b"\0")
    return out + bytes(4) + extra


def test_blocks():
    blocks = [(100_000 + 1000 * n, 900) for n in range(16)]
    head = tiff(3600, 3600, 1024, blocks)
    check(world.first_directory(head)[324] == [b[0] for b in blocks] and world.first_directory(head[:-1]) is None, "a TIFF's list of blocks reads, and one cut short asks for more")
    real, asked = world.ask, []
    try:
        world.ask = lambda url, first, last, mark=None: (asked.append(url), ((head + bytes(last + 1))[first:last + 1], "tag"))[1]
        one = lambda *cells: [2 if k in cells else 0 for k in range(100)]       # noqa: E731
        got = lambda *cells: [(b[0] - 100_000) // 1000 for b in world.stored_blocks("glo30", (38, -108), one(*cells))[3]]       # noqa: E731
        check(got(0) == [0] and got(99) == [15], "the corner cells lie in the corner blocks")
        check(got(22) == [0, 1, 4, 5], "a cell across two edges needs four blocks")
        check(got(*range(100)) == list(range(16)), "a whole square needs all of them")
        check("N38_00_W108_00" in asked[0] and world.height_url("usgs", 38, -108).endswith("/n39w108/USGS_1_n39w108.tif")
              and "S18_00_E179_00" in world.height_url("glo30", -18, 179), "each host's own way to name a square")
    finally:
        world.ask = real


CHECKER = """#!{python}
import sys
sys.path.insert(0, {here!r})
import read_topo_square as r
data = open(sys.argv[2], "rb").read()
found = [r.group_square(data, e) for e in r.read_group(data)] if data[:4] == b"FWG1" else [r.Square(data)]
for square in found: print("decoded sha256", r.square_digest(square))
"""


def test_run():
    """The driver from built squares on: groups, a group too large, a stop and a second start."""
    with tempfile.TemporaryDirectory() as work:
        at = lambda *p: os.path.join(work, *p)      # noqa: E731
        with open(at("check"), "w") as fh:
            fh.write(CHECKER.format(python=sys.executable, here=HERE))
        os.chmod(at("check"), os.stat(at("check")).st_mode | stat.S_IXUSR)
        places = [(10, 20), (10, 21), (11, 21), (12, 178), (12, 179)]
        tiers = np.zeros((1800, 3600), np.uint8)
        for s, w in places:
            tiers[(89 - s) * 10 + 1, (w + 180) * 10 + 2:(w + 180) * 10 + 4] = 1, 2
        w = argparse.Namespace(work=work, day="261227", tiers=tiers, tiers_path=at("tiers.npy"), names=["here"], squares=set(places),
                               groups={"n020e040-04": (10, 20, 2, 1), "n020e344-32": (10, 172, 16, 1)},
                               home={q: "n020e040-04" if q[1] < 100 else "n020e344-32" for q in places}, covered={q: ["here"] for q in places})
        w.cells = lambda q: (topo.square_tiers(tiers, *q), 0, ["glo30"])
        a = argparse.Namespace(work=work, check=at("check"), land=False)
        run = world.Run(a, w)
        check(run.fetch == ["here"] and len(run.todo) == 5, "a new run wants its file and every square")
        run.sources.add(dict(dict.fromkeys(world.SOURCE_COLUMNS, 0), source="here"))
        os.makedirs(at("split", "here"))
        for q in places:
            name = topo.square_name(*q)
            with gzip.open(at("split", "here", name + ".gz"), "wt") as fh:
                x, y = q[1] * topo.DEGREE, q[0] * topo.DEGREE
                fh.write(json.dumps(["w1", 1, f"Trail {name}", None, [[5, "R", "", 0, 0]], [[[x + 21000, y + 81000], [x + 38000, y + 88000]]]]) + "\n")
            grids = {f"c{k}": np.full((side, side), 7 + q[0], np.int16) for k, side in ((12, 120), (13, 360))}
            np.savez(at("heights", name + ".npz"), source="glo30", missing=0.0, fetched=9, tiers=np.array(topo.square_tiers(tiers, *q), np.uint8), **grids)
        run = world.Run(a, w)
        check(run.fetch == [] and len(run.ready()) == 5, "with the file sorted and the heights there, every square is ready")
        run.build_batch(["n10e020", "n10e021", "n12e178"])
        check(len(run.todo) == 2 and not run.bad and not os.path.exists(at("split", "here", "n10e020.gz")) and not os.path.exists(at("heights", "n10e020.npz")),
              f"three are built, and what they were built from is deleted {run.bad}")
        run.pack_groups()
        check(not run.packed.rows and len(os.listdir(at("squares"))) == 3, "no group is laid before its last square")
        run = world.Run(a, w)                       # stopped, and started again
        check(set(run.todo) == {"n11e021", "n12e179"}, "a second start wants only the two that are left")
        os.remove(at("squares", "n12e178.fwt"))
        run = world.Run(a, w)
        check("n12e178" in run.todo, "a square whose file is gone before its group is laid is built again")
        with gzip.open(at("split", "here", "n12e178.gz"), "wt") as fh:
            fh.write("")
        np.savez(at("heights", "n12e178.npz"), source="glo30", missing=0.0, fetched=9, tiers=np.zeros(100, np.uint8))
        run.heights.add("n12e178")
        run.build_batch(["n12e178", "n12e179", "n11e021"])
        check(set(run.bad) == {"n12e178"} and set(run.todo) == {"n12e178"}, "a square that cannot be built is named, and the others are not held up")
        most = topo.MOST_PARTS
        try:
            size = max(os.path.getsize(at("squares", f)) for f in os.listdir(at("squares")))
            topo.PART, topo.MOST_PARTS = size + 100, 1
            run.pack_groups()
        finally:
            topo.PART, topo.MOST_PARTS = reader.PART, most
        packs = sorted(os.listdir(at("packs", "topo")))
        check(packs == ["n020e040-02.pack", "n020e042-02.pack", "n022e042-02.pack"], f"a group over its files is halved: {packs}")
        found = []
        for name in packs:
            with open(at("packs", "topo", name), "rb") as fh:
                data = fh.read()
            found += [reader.group_square(data, e).cell(12)["features"]["1"][0][0] for e in reader.read_group(data)]
        check(sorted(found) == ["Trail n10e020", "Trail n10e021", "Trail n11e021"], "and every square is in one of the halves")
        again = world.Run(a, w)
        check(set(again.todo) == {"n12e178"} and os.listdir(at("squares")) == ["n12e179.fwt"], "a laid group is not built again")


OSM = """<osm version="0.6"><node id="1" lat="10.51" lon="20.71"/><node id="2" lat="10.51" lon="21.29"/><node id="3" lat="10.59" lon="21.29"/>
<node id="4" lat="10.59" lon="20.71"/>{way}<relation id="9"><member type="way" ref="1" role="outer"/><member type="way" ref="2" role="outer"/>
<tag k="type" v="multipolygon"/><tag k="natural" v="water"/><tag k="name" v="Border Lake"/></relation></osm>"""
HALVES = {"west": '<way id="1"><nd ref="3"/><nd ref="4"/><nd ref="1"/></way>', "east": '<way id="2"><nd ref="1"/><nd ref="2"/><nd ref="3"/></way>'}


def test_border():
    """A lake across a border, of which each country's file has one shore: whole on both sides, once both files are sorted."""
    with tempfile.TemporaryDirectory() as work:
        at = lambda *p: os.path.join(work, *p)      # noqa: E731
        tiers = np.zeros((1800, 3600), np.uint8)
        places = [(10, 20), (10, 21), (10, 25)]
        for s, w in places:
            tiers[(89 - s) * 10 + 4, (w + 180) * 10:(w + 180) * 10 + 10] = 1
        np.save(at("tiers.npy"), tiers)
        w = argparse.Namespace(work=work, day="261227", tiers=tiers, tiers_path=at("tiers.npy"), names=["x/west", "x/east"], squares=set(places),
                               groups={}, home={}, covered={(10, 20): ["x/west"], (10, 21): ["x/east"], (10, 25): ["x/east"]})
        run = world.Run(argparse.Namespace(work=work, check="", land=False), w)
        run.heights = {topo.square_name(*q) for q in places}

        def sort(name):
            with open(at("raw", name + ".osm"), "w") as fh:
                fh.write(OSM.format(way=HALVES[name]))
            subprocess.run(["osmium", "sort", at("raw", name + ".osm"), "-o", at("raw", name + ".osm.pbf")], check=True)
            run.sort("x/" + name, at("raw", name + ".osm.pbf"), 1, "", 0)
        sort("west")
        check(run.cuts["r9"]["missing"] == {"w2"} and run.ready() == [] and run.waiting >= {"n10e020"}, "one shore is not a lake: its square waits")
        sort("east")
        check(run.joined == {"r9"} and not run.waiting and len(run.ready()) == 3, "with the other shore nothing waits")
        for name in ("n10e020", "n10e021"):
            held = split.read_square(sorted(glob.glob(at("split", "*", name + ".gz"))))
            check([h[:2] for h in held] == [[topo.WATER, ""]] and len(held[0][4][0][0]) >= 4, f"{name} has the whole lake")
        check(not glob.glob(at("split", "*", "n10e025.gz")), "a square elsewhere has none of it")
        again = world.Run(run.a, w)
        check(again.joined == {"r9"} and again.fetch == [] and not again.waiting, "a second start knows it")
        # A neighbour that has nothing of the lake: nobody waits for ever.
        again.joined, again.cuts["r9"]["missing"] = set(), {"w2"}
        again.join_cuts()
        check(not again.waiting and not again.joined, "when no more files are to come, an area still in parts is let go")


def osm_file(path, lines, relations):
    """An OpenStreetMap file of made-up ways, each a list of places, and relations: (tags, the ways it is made of)."""
    nodes, text = {}, []
    for number, line in enumerate(lines, 1):
        refs = "".join(f'<nd ref="{nodes.setdefault(p, len(nodes) + 1)}"/>' for p in line)
        text.append(f'<way id="{number}">{refs}</way>')
    for number, (tags, members) in enumerate(relations, 1):
        text.append(f'<relation id="{number}">' + "".join(f'<member type="way" ref="{w}" role="outer"/>' for w in members)
                    + "".join(f'<tag k="{k}" v="{v}"/>' for k, v in {"type": "multipolygon", **tags}.items()) + "</relation>")
    places = "".join(f'<node id="{i}" lat="{y:.5f}" lon="{x:.5f}"/>' for (x, y), i in nodes.items())
    with open(path, "w") as fh:
        fh.write(f'<osm version="0.6">{places}{"".join(text)}</osm>')


def test_refused():
    """The areas that osmium leaves out without a word: a forest of parcels that touch in over 100 places, a reserve whose
    edge does not close, one whose edge crosses itself, and the same for a lake."""
    def box(x, y, side=0.002):
        x, y, u, v = (round(n, 5) for n in (x, y, x + side, y + side))
        return [(x, y), (u, y), (u, v), (x, v), (x, y)]
    stairs = lambda count, x, y: [box(x + n * 0.002, y + n * 0.002) for n in range(count)]      # each touches the next at a corner
    few, many = stairs(40, 20.01, 10.41), stairs(110, 20.11, 10.31)
    open_edge = [[(20.41, 10.45), (20.45, 10.45), (20.45, 10.48)], [(20.45, 10.48), (20.41, 10.48)]]
    crossed = [[(20.51, 10.41), (20.55, 10.45), (20.55, 10.41), (20.51, 10.45), (20.51, 10.41)]]
    lake = [*stairs(110, 20.61, 10.31)[:109], box(20.60, 10.30, 0.25), box(20.75, 10.33, 0.05)]
    lines, relations = [], []
    for tags, some in (({**RESERVE, "name": "Few"}, few), ({**RESERVE, "name": "Many"}, many), ({**RESERVE, "name": "Open"}, open_edge),
                       ({**RESERVE, "name": "Crossed"}, crossed), ({"natural": "water"}, lake), ({"natural": "water"}, open_edge),
                       ({**AREA, "name": "Blackwater", "protect_class": "12"}, open_edge)):
        relations.append((tags, range(len(lines) + 1, len(lines) + len(some) + 1)))
        lines += some
    with tempfile.TemporaryDirectory() as work:
        at = lambda *p: os.path.join(work, *p)      # noqa: E731
        osm_file(at("in.osm"), lines, relations)
        subprocess.run(["osmium", "sort", at("in.osm"), "-o", at("in.osm.pbf")], check=True)
        tiers = np.zeros((1800, 3600), np.uint8)
        tiers[(89 - 10) * 10:(90 - 10) * 10, 2000:2010] = 1
        np.save(at("tiers.npy"), tiers)
        ran = subprocess.run([sys.executable, "-I", os.path.join(HERE, "split_topo_sources.py"), "--source", at("in.osm.pbf"), "--name", "here",
                              "--tiers", at("tiers.npy"), "--out", work], capture_output=True, text=True)
        check(ran.returncode == 0, f"the sorting ends well: {ran.stderr[-300:]}")
        held = split.read_square([at("here", "n10e020.gz")])
    named = {h[1]: h for h in held if h[0] == topo.PARK}
    stretches = lambda shapes: sum(len(s) - 1 for s in shapes)
    check("Few" in named and stretches(named["Few"][-1]) == 160, "osmium makes the one with few parcels")
    check("Many" in named and stretches(named["Many"][-1]) == 440, "a forest that touches itself in over 100 places has its whole edge")
    check("Open" in named and stretches(named["Open"][-1]) == 3, "an edge that does not close is drawn as far as it goes")
    check("Crossed" in named and stretches(named["Crossed"][-1]) == 4, "an edge that crosses itself is drawn")
    water = [h for h in held if h[0] == topo.WATER]
    check(len(water) == 1 and len(water[0][-1]) >= 1 and max(map(len, water[0][-1])) == 111, "a lake has its islands, and one that does not close is left out")
    check("nothing to draw of r6" in ran.stdout and "4 that osmium refused" in ran.stdout, f"the log counts them: {ran.stdout}")
    check(len(held) == 5, "land that is not a park stays out")
    rings, chains = split.rings_of([[1, 2, 3, 1], [1, 3, 4, 1], [5, 6]])
    check([sorted(set(r)) for r in rings] == [[1, 2, 3, 4]] and chains == [[5, 6]], "the seam between two parts goes")


def test_crashes():
    """The driver starts its children without PROJ in memory, and does not take a crashed one for a finished one."""
    code = f"import sys; sys.path.insert(0, {HERE!r}); import build_topo_world as w; print('rasterio' in sys.modules)"
    check(subprocess.run([sys.executable, "-I", "-c", code], capture_output=True, text=True).stdout.strip() == "False", "the driver comes up without rasterio")
    with tempfile.TemporaryDirectory() as work:
        w = argparse.Namespace(work=work, day="261227", tiers=np.zeros((1800, 3600), np.uint8), tiers_path="", names=[], squares=set(), groups={}, home={}, covered={})
        run, real = world.Run(argparse.Namespace(work=work, check="", land=False), w), subprocess.run
        subprocess.run = lambda *_, **__: real(["/bin/sh", "-c", "kill -SEGV $$"], capture_output=True, text=True)
        try:
            run.build_batch(["n10e020"]); run.build_batch(["n10e021"])
            check(set(run.bad) == {"n10e020", "n10e021"} and not run.built.rows and not world.stop.is_set(), "a crashed build is a failed square")
            run.build_batch(["n11e021"])
            check(world.stop.is_set(), "the third crash stops the run")
        finally:
            subprocess.run = real
            world.stop.clear()


def main():
    for test in (test_parks, test_heights, test_sorting, test_border, test_refused, test_blocks, test_run, test_crashes):
        test()
    print(f"{PASSES[0]} checks passed, {len(FAILURES)} failed")
    sys.exit(1 if FAILURES else 0)


if __name__ == "__main__":
    main()
