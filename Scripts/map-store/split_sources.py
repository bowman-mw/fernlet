#!/usr/bin/env python3
"""Sort one filtered continent into the World regions its rivers, lakes and roads lie in.

    Scripts/map-store/split_sources.py --source europe-261227.kept.osm.pbf --out WORK/split

Writes WORK/split/<continent>/<region>.geojsonseq, one feature a line, what build_world_region.py reads. Every feature is
whole, past the region's edge too, and is written to each region its box touches. Left out here, by that script's own
rules: water below ground or seasonal, and lakes too small or too big for the map; most of the data is small ponds.
rivers.geojsonseq beside them holds the continent's rivers once, lines and areas, thinned to THIN_M so that
build_world_region.py --measure-rivers, which holds them all in memory, can take a whole continent.
Works in WORK/split/<continent>.partial and renames it at the end, so a folder without that ending is complete.
Needs osmium-tool. It streams: no continent is held in memory.
"""
import argparse, json, math, os, shutil, subprocess, sys, tempfile
from collections import defaultdict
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
THIN_M = 5.0
RIVERS = "rivers"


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


def thinned(f):
    """A river's line or area as a line of text, its points thinned."""
    g, thin = f["geometry"], lambda line: region.simplify(line, THIN_M) if len(line) > 4 else line
    if g["type"] == "LineString":
        g["coordinates"] = thin(g["coordinates"])
    else:
        polygons = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
        g.update(type="MultiPolygon", coordinates=[[thin(ring) for ring in q] for q in polygons])
    return json.dumps(f, ensure_ascii=False, separators=(",", ":")).encode()


def is_river(g, p):
    return (p.get("waterway") == "river" if g["type"] == "LineString"
            else p.get("water") == "river" or p.get("waterway") == "riverbank")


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
            if is_river(f["geometry"], f["properties"]) and region_roads.major(f["properties"], f["geometry"]) is None:
                out[RIVERS].append(thinned(f))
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


def flush(held, folder):
    for name, parts in held.items():
        with open(os.path.join(folder, name + ".geojsonseq"), "ab") as fh:
            fh.write(b"".join(parts))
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
    open(os.path.join(partial, RIVERS + ".geojsonseq"), "w").close()      # there even when there are none
    with tempfile.TemporaryDirectory(dir=a.out) as scratch:
        config, problems = os.path.join(scratch, "export.json"), os.path.join(scratch, "export.err")
        with open(config, "w") as fh:
            json.dump(EXPORT, fh)
        with open(problems, "wb") as err:
            export = subprocess.Popen(
                ["osmium", "export", a.source, "-c", config, "-f", "geojsonseq", "--add-unique-id=type_id", "--no-progress",
                 "-i", f"sparse_file_array,{os.path.join(scratch, 'nodes')}"], stdout=subprocess.PIPE, stderr=err)
            held, size, read, kept = defaultdict(list), 0, 0, 0
            with Pool(WORKERS) as pool:
                for out, r, k in pool.imap(sort_block, blocks(export.stdout), 1):
                    read += r; kept += k
                    for name, data in out.items():
                        held[name].append(data); size += len(data)
                    if size > FLUSH:
                        flush(held, partial); size = 0
            flush(held, partial)
        if export.wait():
            with open(problems) as fh:
                sys.exit(f"osmium export failed: {fh.read()[-2000:]}")
    os.rename(partial, final)
    total = sum(e.stat().st_size for e in os.scandir(final))
    print(f"{os.path.basename(final)}: {read} features, {kept} kept, {len([n for n in os.listdir(final) if not n.startswith(RIVERS)])} regions, {total / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
