#!/usr/bin/env python3
"""Sort one filtered continent into the World regions its rivers, lakes and roads lie in.

    Scripts/map-store/split_sources.py --source europe-261227.kept.osm.pbf --out WORK/split

Writes WORK/split/<continent>/<region>.geojsonseq.gz, one feature a line: unpacked, what build_world_region.py reads. Every feature is
whole, past the region's edge too, and is written to each region its box touches. Left out here, by that script's own
rules: water below ground or seasonal, and lakes too small or too big for the map; most of the data is small ponds.
Works in WORK/split/<continent>.partial and renames it at the end, so a folder without that ending is complete.
Needs osmium-tool. It streams: no continent is held in memory.
"""
import argparse, gzip, json, math, os, shutil, subprocess, sys, tempfile
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from multiprocessing import Pool

import build_world_region as region
import region_roads

KEYS = ("highway", "ref", "name", "area", "waterway", "natural", "landuse", "water", "intermittent", "tunnel")
# A closed way is a line for a river or a road, and an area for water. Without this a ring road is exported as an area
# too, and would be read as a lake.
EXPORT = {"linear_tags": ["highway", "waterway=river"],
          "area_tags": ["natural=water", "landuse=reservoir", "waterway=riverbank"],
          "include_tags": list(KEYS)}
BLOCK = 4 << 20
FLUSH = 256 << 20
WORKERS = 6


def region_name(south, west):
    return f"{'n' if south >= 0 else 's'}{abs(south):03d}{'e' if west >= 0 else 'w'}{abs(west):03d}-{region.SIDE:02d}"


def regions_of(points):
    """The names of the regions the box around `points` touches."""
    half = region.SIDE / 2
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    cell = lambda v, low, high: min(max(math.floor(v / half), low), high)
    for y in range(cell(min(ys), -18, 17), cell(max(ys), -18, 17) + 1):
        for x in range(cell(min(xs), -36, 35), cell(max(xs), -36, 35) + 1):
            yield region_name(y * region.SIDE, x * region.SIDE)


def wanted(g, p):
    """The points a feature is placed by, or None when build_world_region.py would not use it."""
    if region_roads.major(p, g) is not None:
        return g["coordinates"]
    if p.get("intermittent") == "yes" or p.get("tunnel") not in (None, "no"):
        return None
    if g["type"] == "LineString":
        return g["coordinates"] if p.get("waterway") == "river" else None
    if g["type"] not in ("Polygon", "MultiPolygon"):
        return None
    polygons = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
    if p.get("water") != "river" and p.get("waterway") != "riverbank":
        if p.get("water") in region.NOT_LAKES or p.get("waterway") is not None:
            return None
        low, high = region.LAKE_M2
        if not any(low <= region.ring_area(q[0])[0] - sum(region.ring_area(h)[0] for h in q[1:]) <= high for q in polygons):
            return None
    return [c for q in polygons for c in q[0]]


def sort_block(block):
    """One block of lines, as the bytes to add to each region, and how many features were read and kept."""
    out, read, kept = defaultdict(list), 0, 0
    for line in block.split(b"\n"):
        line = line.lstrip(b"\x1e")
        if not line:
            continue
        read += 1
        f = json.loads(line)
        points = wanted(f["geometry"], f["properties"])
        if points:
            kept += 1
            for name in regions_of(points):
                out[name].append(line)
    return {name: b"\n".join(lines) + b"\n" for name, lines in out.items()}, read, kept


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


def pack(item):
    """Adds one region's text to its file. Gzip files written one after another read as one."""
    path, parts = item
    with open(path, "ab") as fh:
        fh.write(gzip.compress(b"".join(parts), 3))


def flush(held, folder, pool):
    list(pool.map(pack, [(os.path.join(folder, name + ".geojsonseq.gz"), parts) for name, parts in held.items()]))
    held.clear()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", required=True); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    final = os.path.join(a.out, os.path.basename(a.source).split(".")[0])
    if os.path.isdir(final):
        print(f"{final}: already sorted"); return
    partial = final + ".partial"
    shutil.rmtree(partial, ignore_errors=True)      # only ever this script's own unfinished work
    os.makedirs(partial)
    with tempfile.TemporaryDirectory(dir=a.out) as scratch:
        config, problems = os.path.join(scratch, "export.json"), os.path.join(scratch, "export.err")
        with open(config, "w") as fh:
            json.dump(EXPORT, fh)
        with open(problems, "wb") as err:
            export = subprocess.Popen(
                ["osmium", "export", a.source, "-c", config, "-f", "geojsonseq", "--add-unique-id=type_id", "--no-progress",
                 "-i", f"sparse_file_array,{os.path.join(scratch, 'nodes')}"], stdout=subprocess.PIPE, stderr=err)
            held, size, read, kept = defaultdict(list), 0, 0, 0
            with Pool(WORKERS) as pool, ThreadPoolExecutor(4) as packers:
                for out, r, k in pool.imap(sort_block, blocks(export.stdout), 1):
                    read += r; kept += k
                    for name, data in out.items():
                        held[name].append(data); size += len(data)
                    if size > FLUSH:
                        flush(held, partial, packers); size = 0
                flush(held, partial, packers)
        if export.wait():
            with open(problems) as fh:
                sys.exit(f"osmium export failed: {fh.read()[-2000:]}")
    os.rename(partial, final)
    total = sum(e.stat().st_size for e in os.scandir(final))
    print(f"{os.path.basename(final)}: {read} features, {kept} kept, {len(os.listdir(final))} regions, {total / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
