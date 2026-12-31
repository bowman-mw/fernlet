#!/usr/bin/env python3
"""Self-test for build_land_region.py and read_land_region.py: the land file (`FWL1`) of a map region.

    python3 -I Scripts/map-store/land_selftest.py
    python3 -I Scripts/map-store/land_selftest.py --write-sample

The second writes Tests/TestData/Land-Sample-Region.pack again, the small made-up region the app's own reader is tested on
(WorldLandRegionTests), and prints its digest. The first checks that the committed one still decodes to what is built here.

Builds a region from a made-up height tile, a made-up shore pack and made-up parks and peaks, opens it with the reference
reader and checks every cell of every tile against heights worked out here from the format page, and every peak and park
against shapes known by hand. Then it damages files, by rule and at random, and checks that the reader refuses every
time and raises nothing but `Refused`. Everything here is made up for the test. Exit 0 when every check passes. Needs numpy.
"""
import gzip, json, lzma, math, os, random, shutil, site, struct, subprocess, sys, tempfile, zlib

sys.path.append(site.getusersitepackages())
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import area_rings  # noqa: E402
import build_land_region as builder  # noqa: E402
import heights_selftest as fixtures  # noqa: E402 - its made-up GeoTIFFs and shore packs
import read_land_region as reader  # noqa: E402

BUILDER = os.path.join(HERE, "build_land_region.py")
FAILURES, PASSES = [], [0]
SOUTH, WEST = 40, -110                  # the made-up region's corner in degrees
U, SIDE = reader.UNITS, reader.SIDE
SEA, LAND, WATER = reader.SEA, reader.LAND, reader.WATER

# South-west corner of a square degree: (coast "land", "sea" or "cut", water level). Every other square is sea.
SQUARES = {(44, -110): ("land", 0), (44, -109): ("cut", 0), (43, -110): ("land", 64), (43, -109): ("cut", 32), (40, -106): ("land", 0),
           (42, -108): ("sea", 0), (41, -107): ("land", 0)}


def check(condition, label):
    if condition:
        PASSES[0] += 1
    else:
        FAILURES.append(label)
        print("FAIL: " + label)


def refused(action, label):
    """Counts a pass when `action` raises Refused; anything else it does is a failure."""
    try:
        action()
    except reader.Refused:
        PASSES[0] += 1
        return
    except Exception as other:      # noqa: BLE001 - the point of the test: nothing else may come out
        return check(False, f"{label}: raised {type(other).__name__}, not Refused")
    check(False, f"{label}: was not refused")


# ---------------------------------------------------------------------------------------------------------
# A made-up region, built by the command line.


def made_up_source():
    """The 15 x 15 degree tile 45 N to 30 N, 120 W to 105 W: hills, noise, a cliff, a hole and a sea bed."""
    y, x = np.mgrid[0:3600, 0:3600]
    z = 1800 + 1400 * np.sin(x / 170.0) * np.cos(y / 130.0) + np.random.RandomState(5).randint(-30, 31, (3600, 3600))
    top, left = 0, 10 * SIDE                                    # the region's north-west corner in the tile
    z[top + 40:top + 90, left + 40:left + 90] += 4000           # a cliff on every side, up to 7,230 m
    z[top + 100, left + 100:left + 104] = [-449.6, -451, 8848.5, 4.9]
    z[top + 120:top + 124, left:left + 5] = fixtures.EMPTY
    return z.astype(np.float32)


def state(square, i, j):
    """What a cell is by the format page: the shore pack at the cell's centre."""
    coast, level = SQUARES.get(square, ("sea", 0))
    y, x = (i + 0.5) / SIDE * 10, (j + 0.5) / SIDE * 10         # in tenths of a degree from the north-west
    row, column = int(y), int(x)
    if coast == "sea":
        return SEA
    if coast == "cut":
        kind = fixtures.coast_state(row, column)
        if kind == 0 or (kind == 2 and not fixtures.coast_bit(int((y - row) * 128), int((x - column) * 128))):
            return SEA
    if level:
        kind = fixtures.lake_state(row, column)
        if kind == 1 or (kind == 2 and fixtures.lake_bit(int((y - row) * level), int((x - column) * level), level)):
            return WATER
    return LAND


def box(w, s, e, n):
    return [[w, s], [e, s], [e, n], [w, n], [w, s]]


def polygon(*rings):
    return {"type": "Polygon", "coordinates": list(rings)}


def peak(ident, lon, lat, **tags):
    return {"type": "Feature", "id": ident, "properties": dict({"natural": "peak"}, **{k.replace("_", ":"): v for k, v in tags.items()}),
            "geometry": {"type": "Point", "coordinates": [lon, lat]}}


def area(ident, geometry, **tags):
    return {"type": "Feature", "id": ident, "properties": tags, "geometry": geometry}


FEATURES = [
    peak("n1", -109.5, 44.5, name="Alto", name_en="High One", name_es="Alto", ele="3211.5 m"),
    peak("n2", -109.4, 44.5, name="富士山", name_en="Mount Fuji", name_es="Monte Fuji", ele="3000", natural="volcano"),
    peak("n3", -109.3, 44.5, name="No Height"),
    peak("n4", -109.2, 44.5, name="In Feet", ele="8900"),
    peak("n5", -109.1, 44.5, name="Odd Height", ele="12,345 ft"),
    peak("n6", -109.1, 44.6, ele="4000"),                                   # no name
    peak("n7", -104.9, 44.5, name="Next Region", ele="4000"),
    peak("n8", -109.0, 44.6, name="A Saddle", ele="4000", natural="saddle"),
    peak("n9", -110.0, 40.0, name="On The Corner", ele="1500"),
    peak("n10", -105.0, 42.0, name="On The East Edge", ele="1500"),
    area("a20", polygon(box(-109.9, 44.1, -109.7, 44.3), box(-109.85, 44.15, -109.75, 44.25)), boundary="national_park", name="Ring Park", **{"name:es": "Parque Anillo"}),
    area("a22", polygon(box(-109.60, 44.10, -109.59, 44.11)), leisure="park", name="Big City Park"),        # 0.89 km2
    area("a24", polygon(box(-109.50, 44.10, -109.495, 44.1035)), leisure="park", name="Small City Park"),    # 0.15 km2
    area("a26", polygon(box(-109.50, 44.20, -109.499, 44.201)), leisure="nature_reserve"),                   # 0.009 km2, no name
    area("a28", polygon(box(-109.50, 44.30, -109.4995, 44.3005)), leisure="nature_reserve", name="Tiny"),    # 0.002 km2
    area("a30", {"type": "MultiPolygon", "coordinates": [[box(-109.2, 44.1, -109.1, 44.2)], [box(-109.0, 44.1, -108.9, 44.2)], [box(-108.8, 44.1, -108.7998, 44.1002)]]},
         boundary="protected_area", protect_class="5", name="Two Parts"),
    area("a32", polygon(box(-105.3, 41.0, -104.9, 41.2)), boundary="protected_area", protect_class="2", name="Over The Edge"),
    area("a34", polygon(box(-104.9, 41.0, -104.5, 41.2)), boundary="national_park", name="Next Door"),
    area("a36", polygon(box(-109.6, 44.3, -109.5, 44.4)), natural="water", name="Not A Park"),
    area("a38", {"type": "LineString", "coordinates": [[-109.6, 44.3], [-109.5, 44.4]]}, boundary="national_park", name="A Line"),
]


def run(*args):
    return subprocess.run([sys.executable, "-I", BUILDER, *args], capture_output=True, text=True)


def shoelace(ring):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:] + ring[:1]))) / 2


def test_region(work):
    folder, shore = os.path.join(work, "heights"), os.path.join(work, "shore.pack")
    os.makedirs(folder)
    source = made_up_source()
    fixtures.write_tiff(os.path.join(folder, "ETOPO_2022_v1_15s_N45W120_surface.tif"), source, -120, 45, SIDE, True, True, 3)
    fixtures.SQUARES = SQUARES
    fixtures.write_shore(shore)
    plain, packed = os.path.join(work, "a.geojsonseq"), os.path.join(work, "b.geojsonseq.gz")
    with open(plain, "w", encoding="utf-8") as fh:
        fh.writelines("\x1e" + json.dumps(f, ensure_ascii=False) + "\n" for f in FEATURES[:12])
    with gzip.open(packed, "wt", encoding="utf-8") as fh:
        fh.writelines(json.dumps(f) + "\n" for f in FEATURES[10:])          # two features are in both
    base = ["--heights", folder, "--shore", shore, "--osm-day", "2026-12-28"]
    here = ["--south", str(SOUTH * 2), "--west", str(WEST * 2), *base]
    out, again, report = os.path.join(work, "out"), os.path.join(work, "again"), os.path.join(work, "report.json")
    jobs = [subprocess.Popen([sys.executable, "-I", BUILDER, *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True) for args in (
        [*here, "--out", out, "--report", report, plain, packed], [*here, "--out", again, packed, plain],
        ["--south", "60", "--west", "-240", *base, "--out", out, plain])]
    said = [job.communicate() for job in jobs]
    check(all(job.returncode == 0 for job in jobs), "the builder runs: " + "".join(err for _, err in said)[-600:])
    if FAILURES:
        return None
    path = os.path.join(out, "n080w220-10.pack")
    with open(path, "rb") as fh:
        data = fh.read()
    with open(os.path.join(again, "n080w220-10.pack"), "rb") as fh:
        check(fh.read() == data, "the same sources in another order give the same bytes")
    check(os.listdir(out) == ["n080w220-10.pack"], "a region with no land is not written")
    region, tiles, peaks, parks = reader.read_all(data)
    check((region.south, region.west, region.day) == (80, -220, 2553), "the head reads back")
    test_tiles(tiles, source)
    test_peaks(peaks, source)
    test_parks(parks)
    with open(report) as fh:
        counts = json.load(fh)
    check(counts["bytes"] == len(data) and counts["peaks_found"] == len(peaks) and counts["height_bytes"] + counts["peak_bytes"] + counts["park_bytes"] + reader.HEAD == len(data),
          "the report's sizes add up")
    good = run("--check", path)
    check(good.returncode == 0 and f"decoded sha256 {counts['decoded']}" in good.stdout, "--check decodes the file and prints the builder's digest")
    bad = os.path.join(work, "bad.pack")
    with open(bad, "wb") as fh:
        fh.write(data[:-1])
    check(run("--check", path, bad).returncode != 0, "--check fails when one of its files is cut short")
    check(run("--south", "81", "--west", "-220", *base, "--out", out).returncode != 0, "a corner that is not a multiple of 10 is refused")
    check(run("--south", "0", "--west", "0", *base, "--out", out).returncode != 0, "a region whose height tile is missing is refused")
    return data


def test_tiles(tiles, source):
    kinds, wrong, held_wrong, below = [], 0, 0, False
    for t, (kind, numbers, states) in enumerate(tiles):
        square = (SOUTH + 4 - t // 5, WEST + t % 5)
        kinds.append(kind)
        if kind == 0:
            check(SQUARES.get(square, ("sea", 0))[0] == "sea", f"tile {t}: only a sea square has no tile")
            continue
        top, left = (45 - 1 - square[0]) * SIDE, (square[1] + 120) * SIDE
        land = []
        for i in range(SIDE):
            for j in range(SIDE):
                metres, want = float(source[top + i, left + j]), state(square, i, j)
                if want == LAND and (metres == fixtures.EMPTY or metres < -450):
                    want = SEA
                k = i * SIDE + j
                if want == LAND:
                    land.append(numbers[k])
                    wrong += numbers[k] != math.floor(metres / 10 + 0.5)
                    below |= numbers[k] < 0
                wrong += states[k] != want
        held_wrong += not min(land) <= min(numbers) <= max(numbers) <= max(land)
    check(wrong == 0, f"every cell of every tile has the height and the state worked out here ({wrong} wrong)")
    check(held_wrong == 0, "held numbers stay between the lowest and highest land of their tile")
    check(set(kinds) == {0, 1, 2} and below, "the test has all three kinds of tile, and land below the sea")
    numbers, states = tiles[0][1:]
    check(numbers[100 * SIDE + 100] == -45 and states[100 * SIDE + 101] == SEA and numbers[100 * SIDE + 102] == 885 and numbers[100 * SIDE + 103] == 0,
          "-449.6, -451, 8,848.5 and 4.9 m")
    check(states[120 * SIDE:120 * SIDE + 6] == [SEA] * 5 + [LAND], "cells the source has nothing for are sea")
    check(WATER in tiles[5][2] and SEA in tiles[6][2] and WATER in tiles[6][2], "lakes are inland water, the sea is sea")


def test_peaks(peaks, source):
    by = {p.names[0]: p for p in peaks}
    check(set(by) == {"Alto", "富士山", "No Height", "In Feet", "Odd Height", "On The Corner"}, f"the named peaks of this region alone: {sorted(by)}")
    check([p.height for p in peaks] == sorted((p.height for p in peaks), reverse=True), "highest first")
    check(by["Alto"].names == ("Alto", "High One", ""), "a Spanish name that is the same is left out")
    check(by["富士山"].names == ("富士山", "Mount Fuji", "Monte Fuji"), "a volcano, with its three names")
    check((by["On The Corner"].east, by["On The Corner"].north) == (0, 0), "a peak on the south-west corner is in; on the east edge it is the next region's")
    check((by["Alto"].east, by["Alto"].north) == (25_000, 225_000), "a peak's place")

    def round_it(lon, lat):
        i, j = int((45 - lat) * SIDE + 1e-6), int((lon + 120) * SIDE + 1e-6)
        return source[i - 1:i + 2, j - 1:j + 2]
    for name, lon in (("No Height", -109.3), ("In Feet", -109.2), ("Odd Height", -109.1)):
        check(by[name].worked_out and by[name].height == math.floor(float(round_it(lon, 44.5).max()) + 0.5), f"{name}: ranked by the ground")
    for name, ele in (("Alto", 3212), ("富士山", 3000)):
        near = {"Alto": -109.5, "富士山": -109.4}[name]
        block = round_it(near, 44.5)
        fits = block.min() - builder.ELE_OFF <= ele <= block.max() + builder.ELE_OFF
        check((by[name].height == ele) == fits and by[name].worked_out != fits, f"{name}: OpenStreetMap's height when the ground agrees")


def test_parks(parks):
    by = {p.names[0]: p for p in parks}
    check(set(by) == {"Ring Park", "Big City Park", "", "Two Parts", "Over The Edge"}, f"the parks kept: {sorted(by)}")
    check([p.area for p in parks] == sorted((p.area for p in parks), reverse=True), "largest first")
    check([by[n].kind for n in ("Ring Park", "Over The Edge", "Two Parts", "", "Big City Park")] == [1, 1, 2, 2, 3], "their kinds; protect_class 2 is a national park")
    check(all(p.label_here and reader.inside(p.rings, p.east, p.north) for p in parks), "every label is inside its park")
    ring = by["Ring Park"]
    check(ring.names == ("Ring Park", "", "Parque Anillo"), "a park's Spanish name")
    check(sorted(map(shoelace, ring.rings)) == [5000.0 * 5000, 10_000.0 * 10_000] and not reader.inside(ring.rings, 10_000, 210_000), "a park with a hole; the hole is outside")
    k = 111_195 * 111_195 / 1000
    check(abs(ring.area - 0.03 * k * math.cos(math.radians(44.2))) < 2_000, f"its area leaves the hole out ({ring.area})")
    check(len(by["Two Parts"].rings) == 2, "two parts of one park, without its speck")
    edge = by["Over The Edge"]
    check(max(e for r in edge.rings for e, _ in r) == U and shoelace(edge.rings[0]) == 15_000 * 10_000, "a park over the edge is cut at it")
    check(abs(edge.area - 0.08 * k * math.cos(math.radians(41.1))) < 2_000, "and keeps the whole park's area")


# ---------------------------------------------------------------------------------------------------------
# Parts of the builder alone. One small tile of land keeps these quick.


def patch(value=100.0):
    what = np.zeros((5 * SIDE, 5 * SIDE), np.uint8)
    what[10:20, 10:20] = LAND
    return np.full(what.shape, value), what


def build(features, west=WEST, **more):
    data, counts = builder.build(SOUTH * 2, west * 2, *patch(), [(f["id"], f["properties"], f["geometry"]) for f in features], **more)
    return reader.read_all(data), counts


def test_caps():
    rng = random.Random(2)
    many = [peak(f"n{i}", WEST + rng.uniform(0, 4.99), SOUTH + rng.uniform(0, 4.99), name=f"P{i}", ele=str(rng.randint(100, 690))) for i in range(reader.MOST_PEAKS + 200)]
    (region, _, peaks, _), counts = build(many)
    eles = sorted((int(f["properties"]["ele"]) for f in many), reverse=True)
    check(len(peaks) == reader.MOST_PEAKS and counts["peaks_found"] == reader.MOST_PEAKS + 200 and [p.height for p in peaks] == eles[:reader.MOST_PEAKS], "the 60,000 highest peaks are kept")
    ring = [(0, 0), (9, 0), (9, 9), (0, 9)]
    parks = [reader.Park(3, True, 100 - i, 5, 5, ("", "", ""), [ring]) for i in range(10)]
    check(builder.cap_parks(parks, 4, 1000) == parks[:4] and builder.cap_parks(parks, 100, 13) == parks[:3] and builder.cap_parks(parks) == parks, "the largest parks are kept, up to either limit")
    (_, _, _, parks), _ = build(FEATURES, park_km2=0.1)
    check("Small City Park" in {p.names[0] for p in parks}, "a lower threshold lets a smaller park in")


def test_edges():
    """A ragged park across the line between two regions: the pieces add up, and one of them has the label."""
    rng = random.Random(9)
    for turn in range(12):
        cx, cy, size = WEST + 5 + rng.uniform(-0.04, 0.04), SOUTH + rng.uniform(1, 4), rng.uniform(0.1, 0.6)
        ring = [[cx + size * math.cos(t / 60 * math.tau) * rng.uniform(0.5, 1), cy + size * math.sin(t / 60 * math.tau) * rng.uniform(0.5, 1)] for t in range(60)]
        f = area("a1", polygon(ring + ring[:1]), boundary="national_park", name="Both")
        (_, _, _, left), _ = build([f])
        (_, _, _, right), _ = build([f], WEST + 5)
        whole = builder.make_park(1, f["properties"], f["geometry"], (int((WEST + 3) * 50_000), int(SOUTH * 50_000)), 0, builder.PARK_M)
        if not (left and right and whole):
            check(False, f"park {turn} is in both regions")
            continue
        check(left[0].label_here != right[0].label_here and left[0].area == right[0].area, f"park {turn}: one label, one area")
        check(all(reader.inside(p[0].rings, p[0].east, p[0].north) for p in (left, right)), f"park {turn}: both pieces' own places are inside")
        seam = [sorted(n for r in p[0].rings for e, n in r if e == bound) for p, bound in ((left, U), (right, 0))]
        check(seam[0] == seam[1] and seam[0], f"park {turn}: both regions cut it at the same places")
    sliver = area("a1", polygon([[WEST + 1, SOUTH + 1], [WEST + 2, SOUTH + 1], [WEST + 2, SOUTH + 1.00001], [WEST + 1, SOUTH + 1.00001], [WEST + 1, SOUTH + 1]]), boundary="national_park", name="Sliver")
    (_, _, _, parks), _ = build([sliver])
    check(parks == [], "a sliver with no room for a label is dropped")


# ---------------------------------------------------------------------------------------------------------
# Damage.


def reseal(data):
    """The same file with its checksum made right again, so damage reaches the checks behind it."""
    data = bytes(data)
    return data[:16] + struct.pack("<I", zlib.crc32(data[:16] + data[20:])) + data[20:]


FLAT = (1, b"\x0a" + bytes(SIDE * SIDE))            # a tile all at 50 m
v = lambda *numbers: bytes(numbers)     # noqa: E731 - every number here is under 128, so one byte each
GOOD_PEAK = v(0x80, 0x20, 5, 6, 1, 65, 0, 0)        # 2,048 more than the lowest, not worked out
GOOD_PARK = v(5, 9, 5, 5, 1, 65, 0, 0, 1, 3, 1, 1, 8, 0, 0, 8)


def whole(tile=FLAT, peaks=GOOD_PEAK, peak_count=1, parks=GOOD_PARK, park_count=1):
    return builder.assemble(80, -220, 7, [tile] + [(0, b"")] * 24, peaks, peak_count, parks, park_count)


def test_refusals():
    data = whole()
    region, tiles, peaks, parks = reader.read_all(data)
    check(peaks == [reader.Peak(1048, False, 5, 6, ("A", "", ""))], "a hand-made peak reads")
    check(parks == [reader.Park(1, True, 9, 5, 5, ("A", "", ""), [[(4, 4), (8, 4), (8, 8)]])], "a hand-made park reads")
    check(set(tiles[0][1]) == {5}, "a hand-made tile reads")
    put = lambda at, new: data[:at] + new + data[at + len(new):]     # noqa: E731
    u32 = lambda n: struct.pack("<I", n)     # noqa: E731
    opening = {
        "the magic": put(0, b"FWL2"), "the version": put(4, b"\x02"), "the step": put(5, b"\x14"), "south of the pole": put(6, struct.pack("<h", -190)),
        "a corner between regions": put(6, struct.pack("<h", 81)), "east of the date line": put(8, struct.pack("<h", 360)),
        "one byte more": data + b"\0", "one byte less": data[:-1], "nothing": b"", "the head alone": data[:reader.HEAD], "a length that lies": put(12, u32(len(data) + 1)),
        "a tile of kind 3": put(44, b"\x03"), "no tile with land": put(44, b"\x00"), "a kind without its tile": put(45, b"\x01"),
        "a tile without its kind": put(77, u32(5)), "a tile too long": put(73, u32(reader.MOST_TILE + 1)), "a tile longer than the file": put(69, u32(len(data))),
        "peaks without a count": put(20, u32(0)), "too many peaks": put(20, u32(reader.MOST_PEAKS + 1)), "too many parks": put(32, u32(reader.MOST_PARKS + 1)),
        "peaks over 8 MiB": put(28, u32(reader.MOST_PIECE + 1)), "parks with no length": put(40, u32(0)),
    }
    for label, bad in opening.items():
        refused(lambda bad=bad: reader.Region(reseal(bad)), f"opening refuses {label}")
    for at in (9, 30, 100, len(data) - 1):
        refused(lambda at=at: reader.Region(put(at, bytes([data[at] ^ 1]))), f"opening refuses a changed byte at {at}")
    for n in range(0, len(data), 13):
        refused(lambda n=n: reader.Region(data[:n]), f"cut to {n} bytes")

    cells, bits = SIDE * SIDE, lambda on: np.packbits(np.arange(SIDE * SIDE) < on, bitorder="little").tobytes()     # noqa: E731
    mixed = lambda land, water, first=0: (2, bits(land) + water + b"\x0a" + bytes(cells - 1) + bytes([first]))     # noqa: E731
    check(reader.Region(whole(mixed(9, bytes(reader.MASK)))).tile(0)[1][:10] == [LAND] * 9 + [SEA], "a hand-made mixed tile reads")
    bad_tiles = {
        "a cell short": (1, FLAT[1][:-1]), "a cell too many": (1, FLAT[1] + b"\0"), "both land and water": mixed(9, bits(3)), "a mixed tile all land": mixed(cells, bytes(reader.MASK)),
        "a mixed tile with no land": mixed(0, bits(9)), "a step on a sea cell": mixed(9, bytes(reader.MASK), 2), "too high": (1, builder_number(901) + bytes(cells)),
        "too low": (1, builder_number(-46) + bytes(cells)), "a step out of range": (1, b"\x0a" + bytes(cells - 1) + b"\x7f"), "a mask cut short": (2, bits(9)),
    }
    for label, tile in bad_tiles.items():
        opened = reader.Region(whole(tile))
        refused(lambda opened=opened: opened.tile(0), f"a tile refuses {label}")
        check(len(opened.peaks()) == 1, f"and the peaks still read ({label})")
    check(set(reader.Region(whole((1, builder_number(900) + bytes(cells)))).tile(0)[0]) == {900}, "the highest number allowed reads")

    bad_peaks = {
        "a height above the range": v(0xA2, 0x9C, 1, 5, 6, 1, 65, 0, 0), "a place outside": v(2, 0x91, 0xA1, 15, 6, 1, 65, 0, 0), "no name": v(2, 5, 6, 0, 0, 0),
        "a name that is not UTF-8": v(2, 5, 6, 2, 0xC3, 0x28, 0, 0), "a name past the end": v(2, 5, 6, 9, 65, 0, 0), "a long name": v(2, 5, 6, 0x80, 2) + b"A" * 256 + v(0, 0),
        "bytes left over": GOOD_PEAK + b"\0", "a number of six bytes": v(0x80, 0x80, 0x80, 0x80, 0x80, 1, 5, 6, 1, 65, 0, 0), "a number over 32 bits": v(0xFF, 0xFF, 0xFF, 0xFF, 0x7F, 5, 6, 1, 65, 0, 0),
    }
    for label, raw in bad_peaks.items():
        refused(lambda raw=raw: reader.Region(whole(peaks=raw)).peaks(), f"peaks refuse {label}")
    refused(lambda: reader.Region(whole(peaks=GOOD_PEAK * 3, peak_count=3)).peaks(), "peaks refuse a height below the range")
    refused(lambda: reader.Region(whole(peak_count=2)).peaks(), "peaks refuse fewer than the count")
    bad_parks = {
        "kind 0": v(4) + GOOD_PARK[1:], "an unknown mark": v(9) + GOOD_PARK[1:], "no ring": GOOD_PARK[:8] + v(0), "a ring of two": GOOD_PARK[:9] + v(2, 1, 1, 8, 0),
        "a ring count the bytes cannot hold": GOOD_PARK[:8] + v(99) + GOOD_PARK[9:], "a point count the bytes cannot hold": GOOD_PARK[:9] + v(99) + GOOD_PARK[10:],
        "a point outside": GOOD_PARK[:9] + v(3, 11, 1, 8, 0, 0, 8), "bytes left over": GOOD_PARK + b"\0",
    }
    for label, raw in bad_parks.items():
        refused(lambda raw=raw: reader.Region(whole(parks=raw)).parks(), f"parks refuse {label}")
    refused(lambda: reader.Region(whole(parks=GOOD_PARK + v(5, 10) + GOOD_PARK[2:], park_count=2)).parks(), "parks refuse an area under 0")
    big = v(5, 9, 5, 5, 1, 65, 0, 0, 1) + v(0xC1, 0x84, 0x3D) + bytes(2 * (reader.MOST_POINTS + 1))
    refused(lambda: reader.Region(whole(parks=big)).parks(), "parks refuse too many points")

    stored = builder.xz(GOOD_PEAK)
    for label, bad in (("not xz", b"\0" * 40), ("cut short", stored[:-1]), ("with bytes after it", stored + b"\0")):
        refused(lambda bad=bad: reader.unpack(bad, len(GOOD_PEAK)), f"a stream {label} is refused")
    for off in (-1, 1):
        refused(lambda off=off: reader.unpack(stored, len(GOOD_PEAK) + off), f"a stream {off:+d} off its listed length is refused")
    check(lzma.decompress(stored) == GOOD_PEAK, "a stored piece is a plain xz stream")


def builder_number(value):
    out = bytearray()
    builder.varint(builder.zig(value), out)
    return bytes(out)


def test_random_damage(real):
    """Thousands of damaged files and pieces: each is refused or reads, and nothing but Refused is ever raised."""
    rng, outcomes = random.Random(11), {"refused": 0, "read": 0}
    region = reader.Region(real)
    peaks, parks, tile = region.raw(reader.TILES), region.raw(reader.TILES + 1), region.raw(6)
    small = whole()

    def spoil(data):
        bad = bytearray(data)
        for _ in range(rng.randint(1, 3)):
            bad[rng.randrange(len(bad))] = rng.randrange(256)
        return bytes(bad[:rng.randrange(len(bad))] if rng.random() < 0.15 else bad)

    def opened(data):
        one = reader.Region(data)
        one.peaks(), one.parks()
    ways = [(2500, lambda: reader.read_peaks(spoil(peaks), region.peak_count)), (4000, lambda: reader.read_parks(spoil(parks), region.park_count)),
            (2500, lambda: opened(reseal(spoil(small).ljust(20, b"\0")))), (60, lambda: reader.read_tile(spoil(tile), region.kinds[6]))]
    for times, attempt in ways:
        for _ in range(times):
            try:
                attempt()
                outcomes["read"] += 1
            except reader.Refused:
                outcomes["refused"] += 1
            except Exception as other:      # noqa: BLE001
                return check(False, f"random damage raised {type(other).__name__}: {other}")
    check(outcomes["refused"] > 4000 and outcomes["read"] > 100, f"random damage: {outcomes['refused']} refused, {outcomes['read']} still read, nothing else raised")


# ---------------------------------------------------------------------------------------------------------
# The sample the app's tests read.

SAMPLE = os.path.join(HERE, "..", "..", "Tests", "TestData", "Land-Sample-Region.pack")


def sample_region():
    """A small made-up region: all three kinds of tile, awkward names, every kind of park, the ends of every range."""
    i, j = np.mgrid[0:5 * SIDE, 0:5 * SIDE]
    steps, what = 150 + i // 9 - j // 13, np.zeros((5 * SIDE, 5 * SIDE), np.uint8)
    what[:SIDE, :SIDE] = LAND                               # tile 0: all land, with the lowest and the highest number
    steps[3, 4], steps[3, 5] = reader.LOWEST, reader.HIGHEST
    what[SIDE:2 * SIDE, SIDE:SIDE + 200] = LAND             # tile 6: land, a lake in it and the sea to the east
    what[SIDE + 100:SIDE + 120, SIDE + 50:SIDE + 80] = WATER
    raws = []
    for t in range(reader.TILES):
        part = np.s_[t // 5 * SIDE:(t // 5 + 1) * SIDE, t % 5 * SIDE:(t % 5 + 1) * SIDE]
        raws.append(builder.pack_tile(steps[part], what[part])[:2])
    tricky = 'Pico "Bél" \\ 山道 \U0001f3d4 e\u0301\t/'
    peaks = [reader.Peak(9000, False, 0, U, (tricky, "High Peak", "Pico Alto")), reader.Peak(1200, True, U, 0, ("富士山", "", "Monte Fuji")),
             reader.Peak(1200, False, 5, 6, ("A" * 255, "", "")), reader.Peak(-1000, False, 7, 8, ("Low", "", ""))]
    square = lambda w, s, e, n: [(w, s), (e, s), (e, n), (w, n)]     # noqa: E731
    parks = [reader.Park(1, True, 4_000_000_000, 10, 10, ("Ring Park", "", "Parque Anillo"), [square(0, 0, 100_000, 100_000), square(40_000, 40_000, 60_000, 60_000)]),
             reader.Park(2, False, 700, U, U, ("", "", ""), [square(U - 10, U - 10, U, U), [(5, 5), (9, 5), (9, 9)]]),
             reader.Park(3, True, 700, 50_000, 50_000, (tricky, "", ""), [square(45_000, 45_000, 55_000, 55_000)]),
             reader.Park(3, True, 0, 1, 1, ("Speck", "", ""), [square(0, 0, 2, 2)])]
    return builder.assemble(80, -220, 2553, raws, builder.pack_peaks(peaks), len(peaks), builder.pack_parks(parks), len(parks))


def region_digest(data):
    region, tiles, peaks, parks = reader.read_all(data)
    return reader.digest(region.south, region.west, region.day, tiles, peaks, parks)


def test_sample():
    """The committed sample is what sample_region() makes. By digest: another xz library may pack it to other bytes."""
    with open(SAMPLE, "rb") as fh:
        check(region_digest(fh.read()) == region_digest(sample_region()), "the app tests' sample decodes to what is built here")


# ---------------------------------------------------------------------------------------------------------
# Sources by country.


def osm_file(path, nodes, ways, relations):
    """A made-up OpenStreetMap file. `ways` is number: nodes, `relations` number: (name, ways)."""
    text = ['<osm version="0.6">']
    text += [f'<node id="{n}" lon="{nodes[n][0]}" lat="{nodes[n][1]}"/>' for n in sorted({n for w in ways.values() for n in w})]
    text += [f'<way id="{w}">' + "".join(f'<nd ref="{n}"/>' for n in ways[w]) + "</way>" for w in sorted(ways)]
    text += [f'<relation id="{r}">' + "".join(f'<member type="way" ref="{w}" role="outer"/>' for w in members)
             + f'<tag k="type" v="boundary"/><tag k="boundary" v="protected_area"/><tag k="name" v="{name}"/></relation>'
             for r, (name, members) in sorted(relations.items())]
    with open(path + ".osm", "w") as fh:
        fh.write("\n".join(text + ["</osm>"]))
    subprocess.run(["osmium", "cat", path + ".osm", "-O", "-o", path + ".osm.pbf"], check=True, capture_output=True)
    return path + ".osm.pbf"


def test_rings():
    """Parks whose lines osmium refuses."""
    square = lambda x, y, side: [(x, y), (x + side, y), (x + side, y + side), (x, y + side), (x, y)]
    area = lambda polygons: sum(area_rings.twice_area(p[0]) - sum(map(area_rings.twice_area, p[1:])) for p in polygons) / 2
    near = lambda polygons, wanted: abs(area(polygons) - wanted) < 1e-9
    big, hole = square(0, 0, 10), square(2, 2, 3)
    check(near(area_rings.area_of([big, hole]), 91), "rings: a ring in a ring is its hole")
    check(near(area_rings.area_of([big, hole, square(3, 3, 1)]), 92), "rings: a park in the hole counts again")
    check(near(area_rings.area_of([big[:3], big[2:]]), 100), "rings: two lines make a ring")
    many = [square(i, j, 1) for i in range(0, 30) for j in range(0, 30) if (i + j) % 2 == 0]
    check(near(area_rings.area_of(many), 450), "rings: 450 parcels that touch at their corners are all there")
    check(near(area_rings.area_of([square(0, 0, 4), square(4, 0, 4)]), 32), "rings: the seam between two parts goes")
    gap = big[:-1] + [(0, 0.5)]
    check(near(area_rings.area_of([gap, hole]), 91), "rings: a small gap is shut")
    check(area_rings.area_of([big[:4], hole]) == [], "rings: a wide gap is not, and the hole inside never becomes a park")
    check(near(area_rings.area_of([big[:4], hole, square(20, 0, 2)]), 4), "rings: a part beside the open one stays")


def test_borders(work):
    """A park on a border, half of its outline in each country's file, is whole in both its regions after the merge."""
    if not shutil.which("osmium"):
        return print("(no osmium: the merge of the country files is not checked)")
    nodes = {1: (-110.1, 41.0), 2: (-110.1, 41.2), 3: (-109.9, 41.2), 4: (-109.9, 41.0)}
    parks = {7: ("Dinosaur, half &amp; half", [11, 12]), 8: ("Never whole", [11, 99])}
    # Its edge crosses itself with no place where it does, which osmium refuses.
    nodes.update({21: (-107.0, 42.0), 22: (-106.8, 42.2), 23: (-106.8, 42.0), 24: (-107.0, 42.1)})
    west = osm_file(os.path.join(work, "utah-261227.land"), nodes, {11: [4, 1, 2, 3]}, parks)
    east = osm_file(os.path.join(work, "colorado-261227.land"), nodes, {12: [3, 4]}, parks)
    world = os.path.join(work, "world-261227.land.osm.pbf")
    script = lambda name, *more: subprocess.run([sys.executable, os.path.join(HERE, name), *more], capture_output=True, text=True)
    merge = lambda *paths: script("merge_land_sources.py", "--out", world, *paths)

    def regions(source, mended=0):
        out = os.path.join(work, "split-" + os.path.basename(source).split("-")[0])
        ran = script("split_land_sources.py", "--source", source, "--out", out)
        check(ran.returncode == 0, "borders: the file is sorted " + ran.stderr[-300:])
        check(f"; {mended} parks osmium refused" in ran.stdout, "borders: how many were put together " + ran.stdout)
        folder, found = os.path.join(out, os.path.basename(source).split(".")[0]), {}
        for name in os.listdir(folder):
            with gzip.open(os.path.join(folder, name), "rt") as fh:
                found[name.split(".")[0]] = [json.loads(line) for line in fh]
        return found

    ran = merge(west, east)
    check(ran.returncode == 0 and "2 were whole in no file, 1 of them are now; 1 still lack a way" in ran.stdout, "borders: the count " + ran.stdout + ran.stderr[-300:])
    with open(world + ".json") as fh:
        told = json.load(fh)
    check(told["mended"] == {"r7": "Dinosaur, half & half"} and told["left"] == {"r8": {"name": "Never whole", "missing": ["w99"]}}, "borders: the list")
    check(regions(west) == {} and regions(east) == {}, "borders: neither country alone has the park")
    found = regions(world)
    check(sorted(found) == ["n080w220-10", "n080w230-10"], f"borders: the park is in both regions ({sorted(found)})")
    for name, features in found.items():
        places = {tuple(p) for f in features for p in np.reshape(f["geometry"]["coordinates"], (-1, 2)).tolist()}
        check(len(features) == 1 and places == {nodes[n] for n in (1, 2, 3, 4)}, f"borders: the park is whole in {name}")
    crossed = osm_file(os.path.join(work, "crossed-261227.land"), nodes, {13: [21, 22, 23, 24, 21]}, {9: ("Crossed", [13])})
    alone = [f for some in regions(crossed, 1).values() for f in some]
    check(len(alone) == 1 and alone[0]["id"] == "a19" and alone[0]["properties"]["name"] == "Crossed", f"borders: a park osmium refuses is put together ({len(alone)})")
    os.rename(west, west.replace("261227", "261228"))
    check(merge(west.replace("261227", "261228"), east).returncode != 0, "borders: files of two days are refused")


def main():
    if sys.argv[1:] == ["--write-sample"]:
        data = sample_region()
        with open(SAMPLE, "wb") as fh:
            fh.write(data)
        print(f"{len(data):,} bytes", region_digest(data), sep="\n")
        return 0
    work = tempfile.mkdtemp(prefix="land-selftest-")
    try:
        data = test_region(work)
        test_caps()
        test_edges()
        test_refusals()
        test_sample()
        test_rings()
        test_borders(work)
        if data:
            test_random_damage(data)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("land self-test: %d passed, %d failed" % (PASSES[0], len(FAILURES)))
    return 1 if FAILURES else 0


if __name__ == "__main__":
    sys.exit(main())
