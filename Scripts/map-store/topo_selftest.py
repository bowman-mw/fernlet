#!/usr/bin/env python3
"""Self-test for build_topo_square.py and read_topo_square.py: the watch's topographic squares and their groups.

    python3 -I Scripts/map-store/topo_selftest.py
    python3 -I Scripts/map-store/topo_selftest.py --square SQUARE.fwt [...]
    python3 -I Scripts/map-store/topo_selftest.py --write-sample

The first form builds a square from made-up heights and made-up map lines, opens it with the reference reader and checks
that every cell decodes back exactly: against the builder's own copy, against heights worked out here the slow way, and
against shapes whose cut pieces are known by hand. Then it damages squares and groups, by rule and at random, and
checks that the reader refuses every time and raises nothing but `Refused`.
The second form opens built squares, decodes every cell and compares it with the SHA-256 the builder wrote beside
each (<name>.report.json), so a square can be checked after its sources are gone.
The third writes Tests/TestData/Topo-Sample-Group.pack again, the small made-up group the app's own reader is tested on
(Tests/FernletTests/WorldTopoSquareTests.swift), and prints the digests that test pins.
Everything here is made up for the test. Exit 0 when every check passes. Needs numpy.
"""
import json, lzma, math, os, random, site, struct, sys, zlib

sys.path.append(site.getusersitepackages())
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_topo_square as builder  # noqa: E402
import read_topo_square as reader  # noqa: E402

FAILURES, PASSES = [], [0]
SOUTH, WEST = 10, 20
U = reader.UNITS


def check(condition, label):
    if condition:
        PASSES[0] += 1
    else:
        FAILURES.append(label)
        print("FAIL: " + label)


def refused(action, label):
    """True when `action` raises Refused. Anything else it raises is a failure of its own."""
    try:
        action()
    except reader.Refused:
        PASSES[0] += 1
        return True
    except Exception as other:      # noqa: BLE001 - the point of the test: nothing else may come out
        FAILURES.append(f"{label}: raised {type(other).__name__}, not Refused")
        print("FAIL: " + FAILURES[-1])
        return False
    FAILURES.append(f"{label}: was not refused")
    print("FAIL: " + FAILURES[-1])
    return False


def reseal(data):
    """The same square with its checksum made right again, so damage reaches the checks behind it."""
    data = bytes(data)
    return data[:16] + struct.pack("<I", zlib.crc32(data[:16] + data[20:])) + data[20:]


def read_all(data):
    square = reader.Square(data)
    square.routes()
    return [square.cell(k) for k in range(100)]


# ---------------------------------------------------------------------------------------------------------
# A made-up square.


def made_up_heights():
    """3600 x 3600 heights: hills, a cliff, a hole in the source, the lowest and highest ground on Earth."""
    rng = np.random.default_rng(7)
    y, x = np.mgrid[0:3600, 0:3600]
    z = 1500 + 900 * np.sin(x / 211.0) * np.cos(y / 173.0) + 40 * np.sin(x / 9.0 + y / 13.0) + rng.normal(0, 1.5, (3600, 3600))
    z[1500:1700, 1500:1700] += 2500            # a cliff on every side
    z[1460:1500, 1440:1520] = np.nan           # the source has nothing here (in cells 44 and 45)
    z[1800:2160, 1440:1800] = np.nan           # a whole cell with nothing (cell 54)
    z[0:360, 0:360] = -430.4                   # the Dead Sea's shore (cell 0)
    z[10, 10], z[11, 11] = 8848.5, -999.6
    return z.astype(np.float32)


def made_up_tiers():
    tiers = [(r + c) % 3 for r in range(10) for c in range(10)]
    for k, tier in ((0, 2), (44, 2), (45, 1), (46, 0), (54, 1), (55, 2)):
        tiers[k] = tier
    return tiers


def expected_heights(dem, k, tier):
    """One cell's heights, worked out sample by sample."""
    r, c = divmod(k, 10)
    step, side = (1, 360) if tier == 2 else (3, 120)
    values = []
    for i in range(side):
        for j in range(side):
            block = [float(dem[r * 360 + i * step + di, c * 360 + j * step + dj]) for di in range(step) for dj in range(step)]
            known = [v for v in block if not math.isnan(v)]
            values.append(sum(known) / len(known) if known else None)
    known = [v for v in values if v is not None]
    fill = sum(known) / len(known) if known else 0.0
    return [math.floor((fill if v is None else v) + 0.5) for v in values]


LONG_NAME = "Sendero de la Montaña Ñandú " * 12
ROUTES = [["Unused Way", "U1", 1, 0], ["Camino Largo", "GR 11", 4, 1], ["", "7", 2, 4], ["Ridge Route", "", 3, 2]]
WAY_ROUTES = {"1": [3, 1], "5": [2], "9": [0]}


def made_up_features():
    def line(ident, props, *points):
        return ident, props, {"type": "LineString", "coordinates": [list(p) for p in points]}

    def box(w, s, e, n):
        return [[w, s], [e, s], [e, n], [w, n], [w, s]]

    return [
        line("w1", {"highway": "path", "name": "Crossing Trail"}, (20.45, 10.55), (20.55, 10.55)),
        line("w2", {"highway": "residential", "name": "No Name Kept"}, (20.46, 10.52), (20.54, 10.52)),
        line("w5", {"highway": "service"}, (20.46, 10.53), (20.54, 10.53)),
        line("w6", {"highway": "footway", "footway": "sidewalk"}, (20.51, 10.51), (20.52, 10.51)),
        line("w7", {"highway": "track", "name": LONG_NAME}, (20.41, 10.59), (20.43, 10.57), (20.47, 10.58)),
        line("w8", {"waterway": "stream"}, (20.44, 10.56), (20.48, 10.44)),
        line("w9", {"highway": "path"}, (20.61, 10.55), (20.69, 10.55)),
        line("w10", {"highway": "primary"}, (19.9, 10.95), (21.1, 10.95)),
        line("w11", {"highway": "tertiary"}, (20.05, 10.0), (20.05, 11.0)),
        line("w12", {"waterway": "river"}, (20.5, 10.5), (20.5, 10.6)),
        ("a20", {"natural": "wood"}, {"type": "Polygon", "coordinates": [box(20.42, 10.42, 20.58, 10.58), box(20.44, 10.54, 20.46, 10.56)]}),
        ("a22", {"natural": "water", "name": "Tiny Pond"}, {"type": "Polygon", "coordinates": [box(20.47, 10.57, 20.4704, 10.5704)]}),
        ("a24", {"boundary": "national_park", "name": "Made-Up Park"}, {"type": "Polygon", "coordinates": [box(20.43, 10.51, 20.57, 10.59)]}),
        ("a26", {"leisure": "nature_reserve", "name": "Reserve"}, {"type": "MultiPolygon", "coordinates": [[box(20.51, 10.41, 20.53, 10.43)], [box(20.55, 10.41, 20.57, 10.43)]]}),
        ("a28", {"landuse": "reservoir"}, {"type": "Polygon", "coordinates": [box(20.52, 10.46, 20.56, 10.48)]}),
        ("n30", {"natural": "peak", "name": "Pico Alto", "ele": "4321.6 m"}, {"type": "Point", "coordinates": [20.44, 10.57]}),
        ("n31", {"natural": "peak", "name": "No Height", "ele": "high"}, {"type": "Point", "coordinates": [20.55, 10.45]}),
        ("n32", {"natural": "peak", "ele": "-28"}, {"type": "Point", "coordinates": [20.51, 10.59]}),
        ("n33", {"natural": "peak", "name": "In No Cell"}, {"type": "Point", "coordinates": [20.65, 10.55]}),
        ("n34", {"amenity": "cafe", "name": "Not Kept"}, {"type": "Point", "coordinates": [20.44, 10.57]}),
    ]


def build_made_up():
    tiers, dem = made_up_tiers(), made_up_heights()
    b = builder.Builder(SOUTH, WEST, tiers)
    for ident, props, geometry in made_up_features():
        b.add(ident, props, geometry, WAY_ROUTES)
    data, packed = b.finish(builder.cell_heights(dem, tiers), 1, 2553, ROUTES)
    return tiers, dem, data, packed


def area(ring):
    return abs(builder.ring_area2([tuple(p) for p in ring])) / 2


def test_round_trip():
    tiers, dem, data, packed = build_made_up()
    square = reader.Square(data)
    check((square.south, square.west, square.source, square.osm_day) == (SOUTH, WEST, 1, 2553), "the head reads back")
    check(square.tiers == tiers, "the tiers read back")
    check(square.routes() == packed["routes"] == [ROUTES[3], ROUTES[1], ROUTES[2]], "only the routes a kept way carries, in the order first met")
    cells = {k: square.cell(k) for k in range(100)}
    check(all((cells[k] is None) == (tiers[k] == 0) for k in range(100)), "a cell with no tier holds nothing")
    check(all(cells[k] == packed["cells"][k] for k in packed["cells"]), "every cell decodes back to what was packed")
    check(all(reader.digest(cells[k]) == reader.digest(packed["cells"][k]) for k in packed["cells"]), "the digests agree")
    for k in (0, 44, 45, 54, 55, 1, 99):
        if tiers[k]:
            check(cells[k]["heights"] == expected_heights(dem, k, tiers[k]), f"cell {k}: heights as worked out by hand")
    check(cells[0]["heights"][0] == -430 and cells[0]["heights"][10 * 360 + 10] == 8849 and cells[0]["heights"][11 * 360 + 11] == -1000,
          "the lowest and highest ground keep their heights")
    check(len(set(cells[54]["heights"])) == 1 and cells[54]["heights"][0] == 0, "a cell the source lacks is level at 0")

    full, small, south_small, south_full = cells[44]["features"], cells[45]["features"], cells[54]["features"], cells[55]["features"]
    check(["Crossing Trail", [0, 1], [[5000, 5000], [U, 5000]]] in full["1"], "the trail ends on the full cell's east edge")
    check(["Crossing Trail", [0, 1], [[0, 5000], [5000, 5000]]] in small["1"], "and starts again on the small cell's west edge")
    check(full["6"] == [["", [], [[6000, 2000], [U, 2000]]], ["", [2], [[6000, 3000], [U, 3000]]]], "a full cell keeps town streets, without names")
    check(small["6"] == [["", [2], [[0, 3000], [4000, 3000]]]], "a small cell keeps only the town street a route follows; the sidewalk goes")
    track = full["2"][0]
    check(len(track[0].encode()) <= 255 and LONG_NAME.startswith(track[0]) and len(track[2]) == 3, "a long name is cut between characters")
    check(cells[46] is None and not any("1" in cells[k]["features"] for k in (47, 48) if cells[k]) or tiers[47] or tiers[48],
          "a trail in a cell with no tier is not kept")
    check(full["7"] == [["", [[4000, 6000], [6000, 0]]]] and south_small["7"] == [["", [[6000, U], [8000, 4000]]]], "the stream is cut at the edge, at one place for both cells")
    check("8" not in full and small["8"] == [["", [[0, 0], [0, U]]]], "a river along an edge is in one cell, the one to its east")
    check(sorted(area(r) for r in full["11"][0][1]) == [2000 * 2000, 8000 * 8000] and len(full["11"][0][1]) == 2, "the woods' part in the cell, with its hole")
    check([area(r) for r in south_full["11"][0][1]] == [8000 * 8000], "the woods' part in another cell, without the hole")
    check("12" not in full, "a pond under 5,000 m2 is dropped")
    check(south_full["12"][0][0] == "" and [area(r) for r in south_full["12"][0][1]] == [4000 * 2000], "the reservoir is water")
    edges = full["9"]
    check(all(e[0] == "Made-Up Park" for e in edges) and not any(a[0] == b[0] == U for e in edges for a, b in zip(e[1], e[1][1:])),
          "a park's edge is a line: none of it runs along the cell's edge")
    check(sum(math.dist(a, b) for e in edges for a, b in zip(e[1], e[1][1:])) == 7000 + 8000 + 7000, "the park's edge inside the cell, all of it")
    check(len(south_full["10"]) == 2 and all(e[0] == "Reserve" for e in south_full["10"]), "both parts of a reserve")
    check(sorted(full["13"]) == [["Pico Alto", 4322, 4000, 7000]], "a peak's name, height and place")
    check(["", -28, 1000, 9000] in small["13"], "a peak below the sea, in a small cell too")
    check(south_full["13"] == [["No Height", None, 5000, 5000]], "a peak with no usable height has none")
    main_road = [e for c in cells.values() if c for e in c["features"].get("4", [])]
    check(all(len(e[2]) == 2 and e[2][0][1] == e[2][1][1] == 5000 for e in main_road) and len(main_road) == sum(1 for k in range(10) if tiers[k]),
          "a road that starts and ends outside the square is cut to it")
    return data, packed


def test_cuts_meet():
    """Lines cut at cell edges lose nothing and meet: every cell has a tier here, so the pieces add up to the line."""
    rng = random.Random(3)
    b = builder.Builder(SOUTH, WEST, [1] * 100)
    total = 0.0
    for _ in range(200):
        points = [(rng.uniform(WEST + 0.01, WEST + 0.99), rng.uniform(SOUTH + 0.01, SOUTH + 0.99))]
        for _ in range(rng.randint(1, 6)):
            points.append((min(max(points[-1][0] + rng.uniform(-0.3, 0.3), WEST + 0.001), WEST + 0.999),
                           min(max(points[-1][1] + rng.uniform(-0.3, 0.3), SOUTH + 0.001), SOUTH + 0.999)))
        steps = b.steps(points)
        total += sum(math.dist(p, q) for p, q in zip(steps, steps[1:]))
        b.add_line(builder.STREAM, "", [], points, tolerance=0.0)
    pieces, ends = 0.0, {}
    for k, features in b.features.items():
        r, c = divmod(k, 10)
        for _, points in features.get("7", []):
            pieces += sum(math.dist(p, q) for p, q in zip(points, points[1:]))
            for e, n in (points[0], points[-1]):
                if e in (0, U) or n in (0, U):
                    place = (c * U + e, (9 - r) * U + n)
                    ends[place] = ends.get(place, 0) + 1
    check(abs(pieces - total) < total * 1e-4, f"cut pieces add up to the lines ({pieces:.0f} of {total:.0f} steps)")
    check(ends and all(count % 2 == 0 for count in ends.values()), "every cut end meets another piece at the same place")
    rng = random.Random(4)
    b = builder.Builder(SOUTH, WEST, [2] * 100)
    whole = 0.0
    for _ in range(40):
        cx, cy, radius = rng.uniform(WEST + 0.2, WEST + 0.8), rng.uniform(SOUTH + 0.2, SOUTH + 0.8), rng.uniform(0.02, 0.15)
        ring = [[cx + radius * math.cos(t / 20 * math.tau) * rng.uniform(0.6, 1), cy + radius * math.sin(t / 20 * math.tau) * rng.uniform(0.6, 1)] for t in range(20)]
        ring.append(ring[0])
        kept = builder.tidy_ring(b.steps(ring))
        whole += abs(builder.ring_area2(kept)) / 2
        b.add_area(builder.WOODS, "", [ring])
    cut = sum(area(ring) for f in b.features.values() for _, rings in f.get("11", []) for ring in rings)
    check(abs(cut - whole) < whole * 2e-3, f"cut areas add up to the areas ({cut:.3e} of {whole:.3e})")


# ---------------------------------------------------------------------------------------------------------
# Damage.


def tiny_square(south=SOUTH, west=WEST, seed=1):
    """A square of a small and a full cell with a little of everything, for damage and for groups."""
    rng = np.random.default_rng(seed)
    tiers = [0] * 100
    tiers[12], tiers[13] = 1, 2
    b = builder.Builder(south, west, tiers)
    b.add("w1", {"highway": "path", "name": "Short"}, {"type": "LineString", "coordinates": [[west + 0.21, south + 0.81], [west + 0.38, south + 0.88]]}, WAY_ROUTES)
    b.add("a2", {"natural": "wood"}, {"type": "Polygon", "coordinates": [[[west + 0.22, south + 0.82], [west + 0.36, south + 0.82], [west + 0.3, south + 0.89], [west + 0.22, south + 0.82]]]}, {})
    b.add("n3", {"natural": "peak", "name": "Top", "ele": "1234"}, {"type": "Point", "coordinates": [west + 0.25, south + 0.85]}, {})
    heights = {12: rng.integers(100, 140, (120, 120)), 13: rng.integers(100, 140, (360, 360))}
    return b.finish(heights, 2, 0, ROUTES)[0]


def flat(side):
    return builder.pack_heights(np.full((side, side), 5, np.int32))


def with_lines(raw, routes=b""):
    """A one-cell square whose small cell holds these map-line bytes."""
    tiers = [0] * 100
    tiers[0] = 1
    return builder.assemble(SOUTH, WEST, 1, 0, tiers, routes, {0: (flat(120), bytes(raw))})


def test_refusals(data):
    opening = {
        "the magic": b"FWT2" + data[4:], "the version": data[:4] + b"\x02" + data[5:], "the source": data[:5] + b"\x00" + data[6:],
        "a source not known": data[:5] + b"\x09" + data[6:], "south of the pole": data[:6] + struct.pack("<h", -91) + data[8:],
        "east of the date line": data[:8] + struct.pack("<h", 180) + data[10:], "a tier of 3": data[:20] + b"\x03" + data[21:],
        "one byte more": data + b"\x00", "one byte less": data[:-1], "nothing": b"", "the head alone": data[:reader.HEAD],
        "a length that lies": data[:12] + struct.pack("<I", len(data) + 1) + data[16:],
        "routes with one length": data[:45] + struct.pack("<II", 0, 5) + data[53:],
        "a cell with no heights": data[:53] + struct.pack("<I", 0) + data[57:],
        "a cell longer than the square": data[:53] + struct.pack("<I", len(data)) + data[57:],
        "map lines over the limit": data[:61] + struct.pack("<I", reader.MOST_LINES + 1) + data[65:],
        "no cell with a tier": data[:20] + bytes(25) + data[45:53],
    }
    for label, bad in opening.items():
        refused(lambda bad=bad: reader.Square(reseal(bad)), f"opening refuses {label}")
    refused(lambda: reader.Square(data[:30] + bytes([data[30] ^ 1]) + data[31:]), "opening refuses a changed byte (the checksum)")
    refused(lambda: reader.Square(data[:10] + bytes([data[10] ^ 1]) + data[11:]), "opening refuses a changed head (the checksum)")
    check(all(refused(lambda n=n: reader.Square(data[:n]), f"cut to {n} bytes") for n in range(0, len(data), 97)), "every cut-short square is refused")

    good = builder.pack_lines({"1": [["A", [], [[1, 1], [2, 2]]]]})
    check(read_all(with_lines(good))[0]["features"] == {"1": [["A", [], [[1, 1], [2, 2]]]]}, "a hand-made cell reads")
    v = lambda *numbers: bytes(numbers)     # noqa: E731 - every number here is under 128, so one byte each
    cells = {
        "a point outside the cell": v(0, 7, 1, 0, 2, 0x91, 0x4E, 0, 0, 0),                # east 10,001
        "a step that leaves the cell": v(0, 7, 1, 0, 2, 5, 5, 11, 0),                     # 5 - 6
        "a line of one point": v(0, 7, 1, 0, 1, 5, 5),
        "a ring of two points": v(0, 11, 1, 0, 1, 2, 5, 5, 2, 2),
        "an area with no ring": v(0, 11, 1, 0, 0),
        "a name not in the list": v(0, 7, 1, 1, 2, 5, 5, 2, 2),
        "a name of no bytes": v(1, 0, 7, 1, 1, 2, 5, 5, 2, 2),
        "a name that is not UTF-8": v(1, 2, 0xC3, 0x28, 7, 1, 1, 2, 5, 5, 2, 2),
        "a kind that is not known": v(0, 14, 1, 0, 0, 5, 5),
        "kind 0": v(0, 0, 1, 0, 2, 5, 5, 2, 2),
        "kinds out of order": v(0, 8, 1, 0, 2, 5, 5, 2, 2, 7, 1, 0, 2, 5, 5, 2, 2),
        "a kind twice": v(0, 7, 1, 0, 2, 5, 5, 2, 2, 7, 1, 0, 2, 5, 5, 2, 2),
        "an empty section": v(0, 7, 0),
        "a count the bytes cannot hold": v(0, 7, 100, 0, 2, 5, 5, 2, 2),
        "a number of six bytes": v(0, 7, 1, 0, 2, 0x80, 0x80, 0x80, 0x80, 0x80, 1, 5, 2, 2),
        "a number over 32 bits": v(0, 7, 1, 0, 2, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F, 5, 2, 2),
        "a route not in the square's list": v(0, 1, 1, 0, 1, 0, 2, 5, 5, 2, 2),
        "a peak above the range": v(0, 13, 1, 0, 0x92, 0x4E, 5, 5),                        # 10,002
        "a peak outside the cell": v(0, 13, 1, 0, 0, 0x91, 0x4E, 5),
        "bytes that end mid-line": v(0, 7, 1, 0, 3, 5, 5, 2, 2),
        "names and no bytes for them": v(9),
    }
    for label, raw in cells.items():
        square = reader.Square(with_lines(raw))
        refused(lambda square=square: square.cell(0), f"a cell refuses {label}")
    check(read_all(with_lines(v(0, 1, 1, 0, 1, 0, 2, 5, 5, 2, 2), routes=builder.pack_routes(ROUTES[:1])))[0] is not None, "the same route mark reads when the square lists the route")

    tiers = [0] * 100
    tiers[0], tiers[1] = 1, 2
    def one(heights, lines=b"", lines_raw=None, routes=b""):
        out = builder.assemble(SOUTH, WEST, 1, 0, tiers, routes, {0: (heights, b""), 1: (flat(360), b"")})
        if lines:
            out = out[:57] + struct.pack("<II", len(lines), lines_raw) + out[65:65 + 12] + out[77:77 + len(heights)] + lines + out[77 + len(heights):]
            out = out[:12] + struct.pack("<I", len(out)) + out[16:]
        return reseal(out)
    xz = builder.xz
    plane = lambda first: struct.pack("<B", first & 255) + bytes(14399) + struct.pack("<B", first >> 8) + bytes(14399)     # noqa: E731
    heights = {
        "heights one sample short": xz(bytes(120 * 120 * 2 - 1)), "heights one sample long": xz(bytes(120 * 120 * 2 + 1)),
        "a full cell's heights in a small cell": flat(360), "heights that are not xz": b"\x00" * 40,
        "an xz stream cut short": flat(120)[:-9], "bytes after the xz stream": flat(120) + b"\x00",
        "a height above the range": xz(plane(builder.zig(9001))), "a height below the range": xz(plane(builder.zig(-1001))),
    }
    for label, bad in heights.items():
        square = reader.Square(one(bad))
        refused(lambda square=square: square.cell(0), f"a cell refuses {label}")
        check(square.cell(1)["heights"] == [5] * 129600, f"and the next cell still reads ({label})")
    check(reader.Square(one(xz(plane(builder.zig(9000))))).cell(0)["heights"][:2] == [9000, 9000], "the highest height allowed reads")
    square = reader.Square(one(flat(120), xz(good), len(good) + 1))
    refused(lambda: square.cell(0), "a cell refuses map lines shorter than the square says")
    square = reader.Square(one(flat(120), xz(good), len(good) - 1))
    refused(lambda: square.cell(0), "a cell refuses map lines longer than the square says")
    for label, raw in {"a route's network": v(1, 1, 65, 0, 5, 0), "a route's colour": v(1, 1, 65, 0, 0, 10), "bytes after the routes": v(1, 1, 65, 0, 0, 0, 0),
                       "more routes than bytes": v(3, 1, 65, 0, 0, 0)}.items():
        square = reader.Square(builder.assemble(SOUTH, WEST, 1, 0, tiers, raw, {0: (flat(120), b""), 1: (flat(360), b"")}))
        refused(square.routes, f"the routes refuse {label}")


def test_random_damage():
    """Thousands of damaged squares: each is refused or reads, and nothing but Refused is ever raised."""
    rng = random.Random(11)
    data = tiny_square()
    outcomes = {"refused": 0, "read": 0}
    for _ in range(3000):
        bad = bytearray(data)
        for _ in range(rng.randint(1, 3)):
            bad[rng.randrange(len(bad))] = rng.randrange(256)
        if rng.random() < 0.2:
            bad = bad[:rng.randrange(len(bad))] + bad[rng.randrange(len(bad)):]
        try:
            read_all(reseal(bad) if len(bad) >= 20 else bytes(bad))
            outcomes["read"] += 1
        except reader.Refused:
            outcomes["refused"] += 1
        except Exception as other:      # noqa: BLE001
            check(False, f"random damage raised {type(other).__name__}: {other}")
            return
    # Damage under the xz: the unpacked map lines and routes themselves, which a changed stored byte rarely reaches.
    lines = bytes(builder.pack_lines({"1": [["Ridge", [0, 2], [[1, 1], [200, 300], [9000, U]]]], "8": [["", [[0, 0], [5, 5]]]],
                                      "11": [["Lake", [[[1, 1], [50, 1], [50, 50]], [[10, 5], [20, 5], [20, 15]]]]], "13": [["Top", 1234, 7, 8], ["", None, 9, 9]]}))
    routes = bytes(builder.pack_routes(ROUTES))
    for _ in range(6000):
        bad_lines, bad_routes = bytearray(lines), bytearray(routes)
        target = bad_lines if rng.random() < 0.85 else bad_routes
        for _ in range(rng.randint(1, 3)):
            target[rng.randrange(len(target))] = rng.randrange(256)
        if rng.random() < 0.15:
            del target[rng.randrange(len(target)):]
        try:
            read_all(with_lines(bad_lines, bytes(bad_routes)))
            outcomes["read"] += 1
        except reader.Refused:
            outcomes["refused"] += 1
        except Exception as other:      # noqa: BLE001
            check(False, f"random damage under the xz raised {type(other).__name__}: {other}")
            return
    check(outcomes["refused"] > 4000 and outcomes["read"] > 100, f"random damage: {outcomes['refused']} refused, {outcomes['read']} still read, nothing else raised")


def test_groups():
    squares = [(s, w, tiny_square(s, w, seed=s * 7 + w)) for s, w in ((11, 21), (10, 20), (10, 21))]
    data = builder.pack_group(10, 20, 2, squares)
    entries = reader.read_group(data)
    check([e[:2] for e in entries] == [(10, 20), (10, 21), (11, 21)], "a group lists its squares south to north, then west to east")
    check(entries[0][2] == reader.GROUP_HEAD + 3 * reader.GROUP_ENTRY and all(a[2] + a[3] == b[2] for a, b in zip(entries, entries[1:]))
          and entries[-1][2] + entries[-1][3] == len(data), "the squares lie end to end and fill the group")
    by_corner = {(s, w): d for s, w, d in squares}
    check(all(reader.group_square(data, e).data == by_corner[e[:2]] for e in entries), "each square comes out of the group as it went in")
    check(list(reader.parts(499_999, 2)) == [0, 1] and list(reader.parts(500_000, 500_000)) == [1] and list(reader.parts(0, 1)) == [0], "which stored files hold a square")

    def regroup(bad):
        bad = bytes(bad)
        end = reader.GROUP_HEAD + reader.GROUP_ENTRY * struct.unpack_from("<H", bad, 10)[0]
        return bad[:16] + struct.pack("<I", zlib.crc32(bad[:16] + bad[20:end])) + bad[20:]
    first = reader.GROUP_HEAD
    damage = {
        "the magic": b"FWG2" + data[4:], "a side of 3": data[:5] + b"\x03" + data[6:], "a count of none": data[:10] + b"\x00\x00" + data[12:],
        "a length that lies": data[:12] + struct.pack("<I", len(data) - 1) + data[16:], "one byte more": data + b"\x00",
        "a square outside the group": data[:first] + struct.pack("<h", 12) + data[first + 2:],
        "a gap before a square": data[:first + 4] + struct.pack("<I", entries[0][2] + 1) + data[first + 8:],
        "squares out of order": data[:first] + data[first + 12:first + 24] + data[first:first + 12] + data[first + 24:],
        "a square too short to be one": data[:first + 8] + struct.pack("<I", 10) + data[first + 12:],
        "the head alone": data[:reader.GROUP_HEAD], "nothing": b"",
    }
    for label, bad in damage.items():
        refused(lambda bad=bad: reader.read_group(regroup(bad) if len(bad) > 20 else bad), f"a group refuses {label}")
    refused(lambda: reader.read_group(data[:first + 1] + bytes([data[first + 1] ^ 1]) + data[first + 2:]), "a group refuses a changed list (the checksum)")
    swapped = builder.pack_group(10, 20, 2, [(10, 20, by_corner[(10, 21)]), (10, 21, by_corner[(10, 20)])])
    refused(lambda: reader.group_square(swapped, reader.read_group(swapped)[0]), "a square that is not the one the list names is refused")
    try:
        builder.pack_group(10, 20, 2, [(10, 20, bytes(builder.PART * builder.MOST_PARTS))])
        check(False, "the builder refuses a group over 32 files")
    except ValueError:
        check(True, "the builder refuses a group over 32 files")
    rng = random.Random(5)
    sizes = {(s, w): rng.choice((40_000, 900_000, 6_000_000)) for s in range(-10, 60) for w in range(-30, 40) if rng.random() < 0.5}
    groups = builder.plan_groups(sizes)
    held = {key: [g for g in groups if g[0] <= key[0] < g[0] + g[2] and g[1] <= key[1] < g[1] + g[2]] for key in sizes}
    check(all(len(g) == 1 for g in held.values()), "every square falls in exactly one planned group")
    totals = {g: reader.GROUP_HEAD + sum(reader.GROUP_ENTRY + n for key, n in sizes.items() if held[key] == [g]) for g in groups}
    check(all(total <= builder.PART * builder.MOST_PARTS for total in totals.values()) and len({g[2] for g in groups}) > 2,
          "no planned group is over 32 files, and the groups are of uneven size")


# ---------------------------------------------------------------------------------------------------------
# The sample the app's tests read.

SAMPLE = os.path.join(HERE, "..", "..", "Tests", "TestData", "Topo-Sample-Group.pack")


def sample_group():
    """Two small made-up squares in one group: every kind of feature, both tiers, awkward names, the ends of every range."""
    def ground(side, base):
        z = np.array([[base + i // 7 - j // 11 for j in range(side)] for i in range(side)], np.int32)
        z[2, 3], z[2, 4], z[side - 1, side - 1] = reader.LOWEST, reader.HIGHEST, -28
        return builder.pack_heights(z)
    tricky = 'Senda "Bél" \\ 山道 \U0001f3d4 e\u0301\t/\x01\x7f'
    line = [[0, 0], [U, U], [1, 9999]]
    ring, hole = [[0, 0], [U, 0], [U, U], [0, U]], [[4000, 4000], [5000, 4000], [5000, 5000]]
    everything = {str(kind): [["", [], line], [f"Way {kind}", [0, 2], line[::-1]]] for kind in reader.WAYS}
    everything.update({str(kind): [["", line], [tricky, line[:2]]] for kind in reader.LINES})
    everything.update({"11": [["", [ring, hole]]], "12": [["Lake", [ring]], ["", [hole]]]})
    everything["13"] = [["Top", reader.HIGHEST, 0, U], [tricky, reader.LOWEST, U, 0], ["", None, 5, 6], ["Sea", 0, 7, 8]]
    routes = [["Camino Largo", "GR 11", 4, 1], [tricky, "", 0, 0], ["", "7", 2, 9]]
    tiers = [0] * 100
    tiers[0], tiers[57], tiers[99] = 1, 2, 1
    first = builder.assemble(-3, -72, 2, 2553, tiers, builder.pack_routes(routes),
                             {0: (ground(120, 300), builder.pack_lines(everything)), 57: (ground(360, 1200), builder.pack_lines({"1": [["Way 1", [1], line]]})),
                              99: (ground(120, 0), b"")})
    tiers = [0] * 100
    tiers[42] = 1
    second = builder.assemble(-3, -71, 1, 0, tiers, b"", {42: (ground(120, 40), builder.pack_lines({"7": [["", line]]}))})
    return builder.pack_group(-4, -72, 2, [(-3, -72, first), (-3, -71, second)])


def group_digests(data):
    return [reader.square_digest(reader.group_square(data, entry)) for entry in reader.read_group(data)]


def test_sample():
    """The committed sample is what sample_group() makes. By digest: another xz library may pack it to other bytes."""
    with open(SAMPLE, "rb") as fh:
        check(group_digests(fh.read()) == group_digests(sample_group()), "the app tests' sample decodes to what is built here")


def check_built(path):
    with open(path, "rb") as fh:
        data = fh.read()
    with open(path[:-4] + ".report.json") as fh:
        report = json.load(fh)
    try:
        square = reader.Square(data)
        cells = {k: square.cell(k) for k in range(100)}
    except reader.Refused as why:
        check(False, f"{path}: refused: {why}")
        return
    found = {str(k): reader.digest(c) for k, c in cells.items() if c}
    check(found == {k: c["sha256"] for k, c in report["cells"].items()}, f"{path}: all {len(found)} cells decode to what the builder packed")
    check(len(data) == report["bytes"] and len(square.routes()) == report["routes"], f"{path}: length and routes as the builder wrote")


def main(args):
    if args and args[0] == "--square":
        for path in args[1:]:
            check_built(path)
    elif args == ["--write-sample"]:
        data = sample_group()
        with open(SAMPLE, "wb") as fh:
            fh.write(data)
        print(f"{len(data):,} bytes", *group_digests(data), sep="\n")
        return
    else:
        data, _ = test_round_trip()
        test_cuts_meet()
        test_refusals(tiny_square())
        test_random_damage()
        test_groups()
        test_sample()
    print(f"{PASSES[0]} checks passed, {len(FAILURES)} failed")
    sys.exit(1 if FAILURES else 0)


if __name__ == "__main__":
    main(sys.argv[1:])
