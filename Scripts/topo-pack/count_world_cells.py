#!/usr/bin/env python3
"""Count, for every 0.1-degree cell of the world, what the topographic tier rule needs from OpenStreetMap.

    python3 -I Scripts/topo-pack/count_world_cells.py [--sources DIR] [--out DIR]

Reads the *.kept.osm.pbf files that fetch_trail_sources.py left and writes cells.npz in --out, each array 1800 x 3600,
row 0 at 90 N and column 0 at 180 W:

    trail_km       km of hiking trail (highway=path, bridleway, steps, via_ferrata; not sidewalks or crossings)
    park_trail_km  the part of it inside a national park
    route          a hiking route relation (route=hiking, foot) crosses the cell
    national       share of the cell inside a national park (boundary=national_park, or protect_class=2)
    protected      share inside any other protected area or nature reserve

A trail is cut where it leaves a cell: each piece between two of its points is counted in the cell that holds the piece's
middle. The source files overlap at borders, so each way is counted once, by its id. Parks are drawn on a grid five
times finer (0.02 degrees) before trails are counted. A stopped run carries on from the last file it finished.
Needs numpy, Pillow and osmium-tool.
"""
import argparse, glob, json, os, site, subprocess, sys, time

sys.path.append(site.getusersitepackages())
import numpy as np
from PIL import Image, ImageDraw

ROWS, COLS, FINE = 1800, 3600, 5
TRAILS = "w/highway=path,bridleway,steps,via_ferrata"
ROUTES = "r/route=hiking,foot"
PARKS = ["wr/boundary=national_park,protected_area", "wr/leisure=nature_reserve"]
CHUNK = 2_000_000               # points held before they are counted
LONGEST = 50.0                  # km; a longer piece between two points is a way cut at the 180-degree line


def say(text):
    print(time.strftime("%H:%M"), text, flush=True)


def features(pbf, expression, work, extra=()):
    """The GeoJSON features osmium exports from `pbf` for one tag expression, one at a time."""
    part = os.path.join(work, "part.osm.pbf")
    subprocess.run(["osmium", "tags-filter", pbf, *expression, "-O", "-o", part, "--no-progress"], check=True)
    ran = subprocess.Popen(["osmium", "export", part, "-f", "geojsonseq", "--add-unique-id=type_id", *extra, "-o", "-"],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    for line in ran.stdout:
        line = line.strip(b"\x1e \n")
        if line:
            yield json.loads(line)
    if ran.wait() != 0:
        raise RuntimeError(f"osmium export failed on {pbf}")


def pieces(points, counts):
    """Middle and length of every piece between two neighbouring points of the same way, and which way it belongs to."""
    a = np.asarray(points, dtype=np.float64)
    lon, lat = a[:, 0], a[:, 1]
    same = np.ones(len(a) - 1, dtype=bool)
    same[np.cumsum(counts)[:-1] - 1] = False
    mid_lat, mid_lon = (lat[:-1] + lat[1:]) / 2, (lon[:-1] + lon[1:]) / 2
    km = np.hypot((lon[1:] - lon[:-1]) * 111.32 * np.cos(np.radians(mid_lat)), (lat[1:] - lat[:-1]) * 110.57)
    same &= km < LONGEST
    way = np.repeat(np.arange(len(counts)), counts)[:-1]
    return mid_lon[same], mid_lat[same], km[same], way[same]


def cell_of(lon, lat, per_degree):
    row = np.clip(((90.0 - lat) * per_degree).astype(np.int64), 0, 180 * per_degree - 1)
    col = np.clip(((lon + 180.0) * per_degree).astype(np.int64), 0, 360 * per_degree - 1)
    return row * (360 * per_degree) + col


def draw_park(rings, grid):
    """Marks the 0.02-degree squares one polygon covers; `rings` is the outer ring, then its holes."""
    k = 10 * FINE
    outer = np.asarray(rings[0], dtype=np.float64)
    if len(outer) < 3 or outer[:, 0].max() - outer[:, 0].min() > 180:
        return
    x0, y0 = int((outer[:, 0].min() + 180) * k), int((90 - outer[:, 1].max()) * k)
    x1, y1 = int((outer[:, 0].max() + 180) * k), int((90 - outer[:, 1].min()) * k)
    x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, COLS * FINE - 1), min(y1, ROWS * FINE - 1)
    if x1 < x0 or y1 < y0:
        return
    patch = Image.new("L", (x1 - x0 + 1, y1 - y0 + 1), 0)
    pen = ImageDraw.Draw(patch)
    for n, ring in enumerate(rings):
        r = np.asarray(ring, dtype=np.float64)
        if len(r) >= 3:
            xy = np.column_stack(((r[:, 0] + 180) * k - x0 - 0.5, (90 - r[:, 1]) * k - y0 - 0.5))
            pen.polygon([tuple(p) for p in xy], fill=0 if n else 1)
    mask = np.asarray(patch, dtype=bool)
    if not mask.any():              # smaller than one square: mark the square its first corner is in
        mask = np.zeros(mask.shape, dtype=bool)
        mask[min(int((90 - outer[0, 1]) * k) - y0, mask.shape[0] - 1), min(int((outer[0, 0] + 180) * k) - x0, mask.shape[1] - 1)] = True
    grid[y0:y1 + 1, x0:x1 + 1] |= mask


def count_parks(pbf, work, s):
    n = 0
    for f in features(pbf, PARKS, work, ["--geometry-types=polygon"]):
        g, p = f["geometry"], f.get("properties", {})
        national = p.get("boundary") == "national_park" or p.get("protect_class") == "2"
        grid = s["national"] if national else s["protected"]
        for rings in ([g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]):
            draw_park(rings, grid)
        n += 1
    return n


def count_lines(pbf, expression, work, s, trails, extra=()):
    """Adds one file's trails (or, with trails False, its routes' ways) to the grids. Returns km counted."""
    points, counts, ids, fresh, total = [], [], [], [], 0.0

    def flush():
        nonlocal points, counts, ids, total
        if len(points) < 2:
            points, counts, ids = [], [], []
            return
        lon, lat, km, way = pieces(points, counts)
        if trails:
            way_ids = np.asarray(ids, dtype=np.int64)
            new = ~np.isin(way_ids, s["seen"])
            fresh.append(way_ids[new])
            keep = new[way]
            lon, lat, km = lon[keep], lat[keep], km[keep]
            cell = cell_of(lon, lat, 10)
            s["trail_km"] += np.bincount(cell, weights=km, minlength=ROWS * COLS)
            inside = s["national"].ravel()[cell_of(lon, lat, 10 * FINE)]
            s["park_trail_km"] += np.bincount(cell[inside], weights=km[inside], minlength=ROWS * COLS)
            total += float(km.sum())
        else:
            s["route"][cell_of(lon, lat, 10)] = True
            total += float(km.sum())
        points, counts, ids = [], [], []

    for f in features(pbf, expression, work, ["--geometry-types=linestring", *extra]):
        p = f.get("properties", {})
        if trails and p.get("footway") in ("sidewalk", "crossing"):
            continue
        c = f["geometry"]["coordinates"]
        if len(c) < 2 or not str(f.get("id", "")).startswith("w"):
            continue
        points.extend(c)
        counts.append(len(c))
        ids.append(int(f["id"][1:]))
        if len(points) >= CHUNK:
            flush()
    flush()
    if fresh:
        s["seen"] = np.union1d(s["seen"], np.concatenate(fresh))
    return total


def load(path):
    if os.path.exists(path):
        with np.load(path, allow_pickle=False) as z:
            s = {k: z[k] for k in z.files}
        for k in ("national", "protected"):
            s[k] = np.unpackbits(s[k])[:ROWS * FINE * COLS * FINE].reshape(ROWS * FINE, COLS * FINE).astype(bool)
        s["done"] = list(s["done"])
        return s
    return {"trail_km": np.zeros(ROWS * COLS), "park_trail_km": np.zeros(ROWS * COLS), "route": np.zeros(ROWS * COLS, dtype=bool),
            "national": np.zeros((ROWS * FINE, COLS * FINE), dtype=bool), "protected": np.zeros((ROWS * FINE, COLS * FINE), dtype=bool),
            "seen": np.zeros(0, dtype=np.int64), "done": []}


def save(path, s):
    np.savez(path + ".partial.npz", **{k: (np.packbits(v) if k in ("national", "protected") else np.asarray(v)) for k, v in s.items()})
    os.replace(path + ".partial.npz", path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sources", default=os.path.expanduser("~/Library/Caches/Fernlet/topo-count/sources"))
    ap.add_argument("--out", default=os.path.expanduser("~/Library/Caches/Fernlet/topo-count"))
    a = ap.parse_args()
    work = os.path.join(a.out, "work")
    os.makedirs(work, exist_ok=True)
    state = os.path.join(a.out, "count-state.npz")
    s = load(state)
    files = sorted(glob.glob(os.path.join(a.sources, "*.kept.osm.pbf")))
    if not files:
        sys.exit(f"no *.kept.osm.pbf in {a.sources}")
    saved = time.time()
    for pbf in files:
        name = os.path.basename(pbf).replace(".kept.osm.pbf", "")
        if name in s["done"]:
            continue
        parks = count_parks(pbf, work, s)
        km = count_lines(pbf, [TRAILS], work, s, True)
        route_km = count_lines(pbf, [ROUTES], work, s, False, ["--keep-untagged"])
        s["done"].append(name)
        say(f"{name}: {parks} parks, {km:,.0f} km of trail not counted before, {route_km:,.0f} km of route ways")
        if time.time() - saved > 120:
            save(state, s)
            saved = time.time()
    save(state, s)
    share = lambda g: g.reshape(ROWS, FINE, COLS, FINE).mean(axis=(1, 3)).astype(np.float32)
    np.savez_compressed(os.path.join(a.out, "cells.npz"), trail_km=s["trail_km"].reshape(ROWS, COLS).astype(np.float32),
                        park_trail_km=s["park_trail_km"].reshape(ROWS, COLS).astype(np.float32),
                        route=s["route"].reshape(ROWS, COLS), national=share(s["national"]), protected=share(s["protected"]))
    say(f"{len(s['done'])} files, {s['trail_km'].sum():,.0f} km of trail in {int((s['trail_km'] > 0).sum()):,} cells, "
        f"{int(s['route'].sum()):,} cells with a route, {len(s['seen']):,} ways")


if __name__ == "__main__":
    main()
