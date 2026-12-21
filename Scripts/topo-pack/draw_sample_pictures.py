#!/usr/bin/env python3
"""Draw the sample watch pictures from measure_topo_pack.py's results (step 10c, for the owner's size choice).

For each ground spacing it draws what the iPhone would send at Start: the 10 km square around the spot
(5 km each way) at 5 m a pixel, palette PNG, and reports its size; plus a watch-screen crop (about 2 km
across) for the comparison page. Coarser grids are smoothed back to 10 m before the contours are traced,
as the iPhone would.

    python3 -I Scripts/topo-pack/draw_sample_pictures.py --results /path/results --spot 40.31,-105.645
"""
import argparse, io, json, math, os, site, sys

sys.path.append(site.getusersitepackages())
import numpy as np  # noqa: E402
import matplotlib  # noqa: E402
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import Polygon  # noqa: E402
from scipy.ndimage import zoom  # noqa: E402
from PIL import Image  # noqa: E402

BG, WOOD, WATER, LINE, BOLD, STREAM, PATH = "#f3ead6", "#cfe0b4", "#a9cdea", "#b07a4f", "#8e5a33", "#3d86c6", "#3b2416"


def draw(heights, f, feats, spot, half_m, px_w, px_h, drop_town, path_out):
    slat, slon = spot
    mx, my = 111320 * math.cos(math.radians(slat)), 110540
    n = heights.shape[0]
    span = n * f / 3600.0  # degrees covered
    z = heights.astype(float)
    if f > 1:
        z = zoom(z, f * 3, order=3)   # back to 10 m for tracing
    else:
        z = zoom(z, 3, order=3)
    k = z.shape[0]
    xs = (np.linspace(-span / 2, span / 2, k)) * mx
    ys = (np.linspace(span / 2, -span / 2, k)) * my
    fig = plt.figure(figsize=(px_w / 100, px_h / 100), dpi=100)
    ax = fig.add_axes([0, 0, 1, 1]); ax.set_axis_off(); fig.patch.set_facecolor(BG); ax.set_facecolor(BG)
    hw = half_m * px_w / px_h if px_w > px_h else half_m
    hh = half_m if px_w > px_h else half_m * px_h / px_w
    ax.set_xlim(-hw, hw); ax.set_ylim(-hh, hh); ax.set_aspect("equal")
    P = lambda pts: np.column_stack(((np.asarray(pts)[:, 0] - slon) * mx, (np.asarray(pts)[:, 1] - slat) * my))
    for cat, color in (("woods", WOOD), ("water_area", WATER)):
        for ft in feats:
            if ft["cat"] == cat and len(ft["pts"]) > 2:
                ax.add_patch(Polygon(P(ft["pts"]), closed=True, fc=color if ft["ring"] == 0 else BG, ec="none", zorder=1 if ft["ring"] == 0 else 1.5))
    lo, hi = math.floor(np.nanmin(z) / 20) * 20, math.ceil(np.nanmax(z) / 20) * 20
    levels = np.arange(lo, hi + 20, 20)
    thin = [l for l in levels if l % 100]
    bold = [l for l in levels if l % 100 == 0]
    ax.contour(xs, ys, z, levels=thin, colors=LINE, linewidths=0.45 * px_h / 500, zorder=2)
    ax.contour(xs, ys, z, levels=bold, colors=BOLD, linewidths=1.0 * px_h / 500, zorder=2)
    sc = px_h / 500
    for ft in feats:
        c = ft["cat"]
        if c == "point" or len(ft["pts"]) < 2:
            continue
        q = P(ft["pts"])
        if c == "stream":
            ax.plot(q[:, 0], q[:, 1], color=STREAM, lw=1.1 * sc, zorder=3)
        elif c in ("road_major", "road_minor") or (c == "road_town" and not drop_town):
            w = {"road_major": 3.2, "road_minor": 2.3, "road_town": 1.6}[c] * sc
            ax.plot(q[:, 0], q[:, 1], color="#9c8f7a", lw=w + 1.2 * sc, zorder=3, solid_capstyle="round")
            ax.plot(q[:, 0], q[:, 1], color="#fffaf0", lw=w, zorder=3.1, solid_capstyle="round")
        elif c == "path":
            ax.plot(q[:, 0], q[:, 1], color=PATH, lw=1.1 * sc, dashes=(3, 2), zorder=4)
    for ft in feats:
        if ft["cat"] == "peak":
            x, y = P(ft["pts"])[0]
            ax.plot([x], [y], marker="^", color=PATH, ms=5 * sc, zorder=5)
            name, _, ele = (ft["name"] or "").partition("|")
            try:
                ele = f"{int(round(float(ele))):,} m"
            except ValueError:
                ele = ""
            label = " ".join(t for t in (name, ele) if t)
            if label:
                ax.text(x + 8 * sc * half_m / 250, y, label, fontsize=7 * sc, color=PATH, weight="bold", zorder=5, va="center")
    ax.plot([0], [0], marker="o", ms=9 * sc, mfc="#4c7a40", mec="#fffaf0", mew=2 * sc, zorder=6)
    buf = io.BytesIO(); fig.savefig(buf, format="png", dpi=100, facecolor=BG); plt.close(fig)
    img = Image.open(buf).convert("RGB").quantize(colors=48, method=Image.MEDIANCUT)
    img.save(path_out, optimize=True)
    return os.path.getsize(path_out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--results", required=True); ap.add_argument("--spot", default="40.31,-105.645")
    a = ap.parse_args()
    spot = tuple(map(float, a.spot.split(",")))
    feats = json.load(open(os.path.join(a.results, "spot_features.json")))
    sizes = {}
    for f, drop in ((1, False), (2, False), (3, True)):
        h = np.load(os.path.join(a.results, f"spot_heights_x{f}.npy"))
        big = draw(h, f, feats, spot, 5000, 2000, 2000, drop, os.path.join(a.results, f"picture_10km_x{f}.png"))
        draw(h, f, feats, spot, 1000, 416, 496, drop, os.path.join(a.results, f"watch_x{f}.png"))
        sizes[f] = big
        print(f"x{f}: 10 km picture {big / 1e3:.0f} KB", flush=True)
    json.dump(sizes, open(os.path.join(a.results, "picture_sizes.json"), "w"))


if __name__ == "__main__":
    main()
