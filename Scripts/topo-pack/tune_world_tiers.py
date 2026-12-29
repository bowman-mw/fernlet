#!/usr/bin/env python3
"""Give every 0.1-degree cell of the world its topographic tier, estimate the world's size, and draw the tier map.

    python3 -I Scripts/topo-pack/tune_world_tiers.py --etopo ETOPO1_Ice_g_geotiff.tif [--dir DIR]
        [--full-km 20] [--small-km 1] [--relief 100] [--small-only S,W,N,E ...] [--group-files 32]
        [--high-ground S,W,N,E ...] [--high-m 1500] [--towns FILE]
        [--search] [--write OUTDIR]

Reads cells.npz from count_world_cells.py and NOAA's ETOPO1 grid (public domain, 1 arc-minute, grid registered).
The rule, per cell:

    full   at least --full-km of hiking trail and --relief metres between its lowest and highest point,
           or at least --small-km of trail inside a national park
    small  at least --small-km of trail, or a hiking route crosses it
    none   everything else

--small-only names boxes where a full cell is stored as small all the same (the owner's pick of 2026-12-28 for
Nepal). --high-ground does the same with a soft edge (the pick for the Alps and the Pyrenees): inside its boxes only
cells whose highest point reaches --high-m are stored as small, and of those a cell with a town or city in it or
within --town-reach cells of it (--towns, a file of lat,lon lines from OpenStreetMap's place=town and place=city) stays full. So the
outline follows the mountains, and the valleys with towns keep full detail. Peaks are in both tiers, so they stay.

Stored size: a square alone is padded to whole 500 KB files. With --group-files, neighbouring squares share files
instead: the world starts as blocks of 32 degrees, and a block holding more than that many files is halved, down to one
square. Only a group's last file is padded.

Relief comes from ETOPO1, whose 1.8 km samples miss the sharpest ridges and gullies: on the three regions measured at
30 m it reads about 0.75 of the 30 m relief, so it is divided by RELIEF_SHARE before it meets --relief.

Sizes are estimates from the same three regions (PLAN.md section 2): heights cost more where the ground is rougher,
map lines a flat amount per tier. LOW and HIGH are the plain per-km2 costs the plan gives.
--search prints the total for a table of thresholds. --write saves the table, the picture and the numbers.
Needs numpy, Pillow and rasterio.
"""
import argparse, gzip, json, os, site, sys

sys.path.append(site.getusersitepackages())
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROWS, COLS = 1800, 3600
RELIEF_SHARE = 0.75
# Measured bytes per km2 of heights by 30 m relief (lower edge of each band), at 30 m and at 90 m spacing.
RELIEF_BANDS = [0, 1, 50, 100, 200, 400, 800, 1600]
HEIGHTS_FULL = [2, 264, 346, 383, 452, 558, 664, 780]
HEIGHTS_SMALL = [2, 39, 53, 61, 73, 91, 106, 122]
LINES_FULL, LINES_SMALL = 266, 123          # map lines, bytes per km2, in cells the approved rule made full and small
LOW, HIGH = (180, 800), (260, 1000)         # the plan's plain costs per km2: (small, full)
PART = 500_000                              # a stored file's size; a square's last file is padded to it
MOST_PARTS = 64                             # the store's limit for one square
SEA, NONE, SMALL, FULL = (222, 232, 241), (236, 233, 226), (240, 160, 40), (60, 40, 140)


def relief_and_land(etopo, folder):
    """Relief (max minus min, edges shared with the neighbours) and land share per cell, kept beside cells.npz."""
    paths = [os.path.join(folder, n) for n in ("relief.npy", "land.npy", "highest.npy")]
    if all(os.path.exists(p) for p in paths):
        return np.load(paths[0]), np.load(paths[1]), np.load(paths[2])
    import rasterio
    with rasterio.open(etopo) as src:
        z = src.read(1).astype(np.int32)
    high, low = np.full((ROWS, COLS), -99999, np.int32), np.full((ROWS, COLS), 99999, np.int32)
    for di in range(7):
        strip = z[di:di + 6 * ROWS:6]
        for dj in range(7):
            block = strip[:, dj:dj + 6 * COLS:6]
            np.maximum(high, block, out=high)
            np.minimum(low, block, out=low)
    land = (z[:10800, :21600].reshape(ROWS, 6, COLS, 6) > 0).mean(axis=(1, 3)).astype(np.float32)
    np.save(paths[0], high - low)
    np.save(paths[1], land)
    np.save(paths[2], high)
    return high - low, land, high


class World:
    def __init__(self, folder, etopo, small_only=(), group_files=32, high_ground=(), high_m=1500, towns=None, town_reach=1):
        self.small_only, self.group_files = list(small_only), group_files
        self.high_ground, self.high_m = list(high_ground), high_m
        self.near_town = np.zeros((ROWS, COLS), dtype=bool)
        if towns:
            with open(towns) as fh:
                spots = np.array([[float(v) for v in line.split(",")] for line in fh if line.strip()])
            rows, cols = ((90 - spots[:, 0]) * 10).astype(int), ((spots[:, 1] + 180) * 10).astype(int)
            for dr in range(-town_reach, town_reach + 1):
                for dc in range(-town_reach, town_reach + 1):
                    self.near_town[np.clip(rows + dr, 0, ROWS - 1), (cols + dc) % COLS] = True
        with np.load(os.path.join(folder, "cells.npz")) as z:
            self.trail, self.park_trail, self.route = z["trail_km"], z["park_trail_km"], z["route"]
            self.national, self.protected = z["national"], z["protected"]
        self.relief_coarse, self.land, self.highest = relief_and_land(etopo, folder)
        self.relief = self.relief_coarse / RELIEF_SHARE
        self.lat = 90 - (np.arange(ROWS) + 0.5) * 0.1
        self.cell_km2 = np.cos(np.radians(self.lat))[:, None] * 123.64 * np.ones((1, COLS))
        self.is_land = (self.land >= 0.5) & (self.lat[:, None] > -60)
        self.land_km2 = float(self.cell_km2[self.is_land].sum())
        # A coastal cell stores only its land; one the grid calls sea but that holds a trail is a small island.
        self.km2 = self.cell_km2 * np.maximum(self.land, 0.1)
        band = np.searchsorted(RELIEF_BANDS, self.relief, side="right") - 1
        self.cost_full = np.asarray(HEIGHTS_FULL)[band] + LINES_FULL
        self.cost_small = np.asarray(HEIGHTS_SMALL)[band] + LINES_SMALL

    def tiers(self, full_km, small_km, relief):
        full = ((self.trail >= full_km) & (self.relief >= relief)) | (self.park_trail >= small_km)
        for s, w, n, e in self.small_only:
            full[round((90 - n) * 10):round((90 - s) * 10), round((w + 180) * 10):round((e + 180) * 10)] = False
        for s, w, n, e in self.high_ground:
            box = (slice(round((90 - n) * 10), round((90 - s) * 10)), slice(round((w + 180) * 10), round((e + 180) * 10)))
            full[box] &= (self.highest[box] < self.high_m) | self.near_town[box]
        small = ~full & ((self.trail >= small_km) | self.route)
        return np.where(full, 2, np.where(small, 1, 0)).astype(np.uint8)

    def sizes(self, tier):
        """Bytes per cell: the estimate, then the plan's low and high."""
        est = np.where(tier == 2, self.cost_full, np.where(tier == 1, self.cost_small, 0)) * self.km2
        low = np.where(tier == 2, LOW[1], np.where(tier == 1, LOW[0], 0)) * self.km2
        high = np.where(tier == 2, HIGH[1], np.where(tier == 1, HIGH[0], 0)) * self.km2
        return est, low, high

    def groups(self, squares):
        """Groups of squares that share files: [south, west, side in degrees, bytes], halving any block over the limit."""
        grid = np.zeros((192, 384))
        grid[:180, :360] = squares
        out, todo = [], [(r, c, 32) for r in range(0, 192, 32) for c in range(0, 384, 32)]
        while todo:
            r, c, n = todo.pop()
            total = float(grid[r:r + n, c:c + n].sum())
            if total == 0:
                continue
            if total <= self.group_files * PART or n == 1:
                out.append([90 - r - n, c - 180, n, total])
            else:
                todo += [(r + dr, c + dc, n // 2) for dr in (0, n // 2) for dc in (0, n // 2)]
        return out

    def report(self, full_km, small_km, relief):
        tier = self.tiers(full_km, small_km, relief)
        est, low, high = self.sizes(tier)
        squares = est.reshape(180, 10, 360, 10).sum(axis=(1, 3))
        parts = np.ceil(squares / PART)
        order = np.argsort(squares, axis=None)[::-1][:10]
        share = lambda t: float(self.cell_km2[self.is_land & (tier == t)].sum() / self.land_km2 * 100)
        with_data = squares[squares > 0]
        by_trail = (self.trail >= full_km) & (self.relief >= relief)
        gb = lambda v: round(float(v) / 1e9, 2)
        mb = lambda v: round(float(v) / 1e6, 2)
        groups = self.groups(squares)
        group_parts = np.ceil(np.array([g[3] for g in groups]) / PART)
        sides = [g[2] for g in groups]
        self.last_groups = groups
        return tier, {
            "thresholds": {"full_km": full_km, "small_km": small_km, "relief_m": relief},
            "small_only_boxes": self.small_only,
            "high_ground": {"boxes": self.high_ground, "small_from_m": self.high_m, "towns_keep_full": bool(self.near_town.any())},
            "grouped": {"most_files_in_a_group": self.group_files, "groups": len(groups), "stored_files": int(group_parts.sum()),
                        "stored_gb": gb(group_parts.sum() * PART), "groups_by_side_degrees": {str(n): sides.count(n) for n in sorted(set(sides))},
                        "groups_over_the_limit": int((group_parts > self.group_files).sum())},
            "land_million_km2": round(self.land_km2 / 1e6, 1),
            "share_of_land_percent": {"none": round(share(0), 1), "small": round(share(1), 1), "full": round(share(2), 1)},
            "cells": {"small": int((tier == 1).sum()), "full": int((tier == 2).sum())},
            "full_cells_by_reason": {"trail_and_relief": int(by_trail.sum()), "national_park_only": int(((tier == 2) & ~by_trail).sum())},
            "gb": {"estimate": gb(est.sum()), "low": gb(low.sum()), "high": gb(high.sum()),
                   "small_part": gb(est[tier == 1].sum()), "full_part": gb(est[tier == 2].sum())},
            "squares_with_data": int((squares > 0).sum()),
            "square_mb": {"median": mb(np.median(with_data)), "p90": mb(np.percentile(with_data, 90)),
                          "p99": mb(np.percentile(with_data, 99)), "largest": mb(squares.max())},
            "squares_over_5_mb": int((squares > 5e6).sum()), "squares_over_20_mb": int((squares > 20e6).sum()),
            "squares_over_store_limit": int((parts > MOST_PARTS).sum()),
            "stored_files": int(parts.sum()), "stored_gb_padded": gb(parts.sum() * PART),
            "largest_squares": [{"south": int(89 - i // 360), "west": int(i % 360 - 180), "mb": mb(squares.flat[i]),
                                 "full_cells": int((tier.reshape(180, 10, 360, 10)[i // 360, :, i % 360, :] == 2).sum())} for i in order],
        }


def search(world):
    print("full km  small km  relief m | none  small  full % of land | GB est (low to high) | squares | stored GB")
    for relief in (50, 100, 150, 200, 300):
        for small_km in (0.5, 1, 2, 3, 5):
            for full_km in (5, 10, 15, 20, 25, 30, 40):
                r = world.report(full_km, small_km, relief)[1]
                s, g = r["share_of_land_percent"], r["gb"]
                print(f"{full_km:7} {small_km:9} {relief:9} | {s['none']:5.1f} {s['small']:5.1f} {s['full']:5.1f} | "
                      f"{g['estimate']:6.2f} ({g['low']:.2f} to {g['high']:.2f}) | {r['squares_with_data']:6} | {r['stored_gb_padded']:.2f}")


def picture(world, tier, text, path, box=None, scale=1):
    """The tier map: south,west,north,east in whole degrees, or the world from 60 S to 85 N."""
    s, w, n, e = box or (-60, -180, 85, 180)
    r0, r1, c0, c1 = (90 - n) * 10, (90 - s) * 10, (w + 180) * 10, (e + 180) * 10
    t, land = tier[r0:r1, c0:c1], (world.land[r0:r1, c0:c1] >= 0.5) | (tier[r0:r1, c0:c1] > 0)
    rgb = np.empty(t.shape + (3,), np.uint8)
    rgb[:] = SEA
    rgb[land] = NONE
    rgb[t == 1] = SMALL
    rgb[t == 2] = FULL
    img = Image.fromarray(rgb).resize((t.shape[1] * scale, t.shape[0] * scale), Image.NEAREST)
    k = max(img.width // 1800, 1)
    sheet = Image.new("RGB", (img.width, img.height + 70 * k), (255, 255, 255))
    sheet.paste(img, (0, 0))
    pen, font = ImageDraw.Draw(sheet), ImageFont.load_default(size=22 * k)
    x, y = 20 * k, img.height + 22 * k
    for colour, label in ((FULL, "Full: 30 m heights, all roads"), (SMALL, "Small: 90 m heights, no town streets"), (NONE, "None")):
        pen.rectangle([x, y, x + 26 * k, y + 26 * k], fill=colour, outline=(90, 90, 90))
        pen.text((x + 36 * k, y), label, fill=(20, 20, 20), font=font)
        x += 36 * k + int(pen.textlength(label, font=font)) + 40 * k
    pen.text((x, y), text, fill=(20, 20, 20), font=font)
    sheet.save(path, optimize=True)


def write(world, tier, rep, out):
    os.makedirs(out, exist_ok=True)
    keep = np.argwhere((world.trail > 0) | world.route | (world.national > 0) | (world.protected > 0))
    with gzip.open(os.path.join(out, "world-cells.csv.gz"), "wt") as fh:
        fh.write("south,west,land_share,trail_km,park_trail_km,route,national_share,protected_share,relief_etopo_m,tier\n")
        for r, c in keep:
            fh.write(f"{(899 - r) / 10:.1f},{(c - 1800) / 10:.1f},{world.land[r, c]:.2f},{world.trail[r, c]:.2f},{world.park_trail[r, c]:.2f},"
                     f"{int(world.route[r, c])},{world.national[r, c]:.2f},{world.protected[r, c]:.2f},{int(world.relief_coarse[r, c])},{tier[r, c]}\n")
    np.save(os.path.join(out, "world-tiers.npy"), tier)
    with open(os.path.join(out, "world-tiers.json"), "w") as fh:
        json.dump(rep, fh, indent=1)
    with open(os.path.join(out, "world-groups.json"), "w") as fh:
        json.dump({"columns": ["south", "west", "side_degrees", "estimated_bytes"], "groups": [[s, w, n, round(b)] for s, w, n, b in world.last_groups]}, fh)
    s, g = rep["share_of_land_percent"], rep["gb"]
    text = f"Full {s['full']} % of land, small {s['small']} %, none {s['none']} %.  About {g['estimate']} GB."
    for name, box in (("alps-pyrenees", (40, -3, 50, 18)), ("nepal", (24, 77, 33, 91))):
        picture(world, tier, "", os.path.join(out, f"world-tiers-{name}.png"), box, 8)
    picture(world, tier, text, os.path.join(out, "world-tiers.png"))
    for name, box in (("europe", (35, -11, 71, 41)), ("north-america", (24, -126, 61, -66)), ("east-asia", (20, 95, 47, 147))):
        picture(world, tier, "", os.path.join(out, f"world-tiers-{name}.png"), box, 3)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default=os.path.expanduser("~/Library/Caches/Fernlet/topo-count"))
    ap.add_argument("--etopo", required=True)
    ap.add_argument("--full-km", type=float, default=20)
    ap.add_argument("--small-km", type=float, default=1)
    ap.add_argument("--relief", type=float, default=100)
    ap.add_argument("--small-only", nargs="*", default=[], help="south,west,north,east boxes where full is stored as small")
    ap.add_argument("--group-files", type=int, default=32)
    ap.add_argument("--high-ground", nargs="*", default=[], help="boxes where high cells away from towns are stored as small")
    ap.add_argument("--high-m", type=float, default=1500)
    ap.add_argument("--towns", help="lat,lon lines; a cell with one in it or beside it stays full inside --high-ground")
    ap.add_argument("--town-reach", type=int, default=1, help="cells around a town that stay full: 0 is the town's own cell only")
    ap.add_argument("--search", action="store_true")
    ap.add_argument("--write")
    a = ap.parse_args()
    boxes = lambda items: [tuple(float(v) for v in box.split(",")) for box in items]
    world = World(a.dir, a.etopo, boxes(a.small_only), a.group_files, boxes(a.high_ground), a.high_m, a.towns, a.town_reach)
    if a.search:
        search(world)
    tier, rep = world.report(a.full_km, a.small_km, a.relief)
    print(json.dumps(rep, indent=1))
    if a.write:
        write(world, tier, rep, a.write)


if __name__ == "__main__":
    main()
