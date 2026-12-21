#!/usr/bin/env python3
"""Measure what an offline topographic region pack would weigh, for the owner's size question (step 10c).

Not the pack builder: it packs one region the planned way (0.1-degree squares; heights to the metre with a
median-edge predictor, then LZMA; map lines simplified, quantized to about 1 m, delta-coded, then LZMA) at
several ground spacings, prints the sizes and build times, and keeps the decoded pieces needed to draw
sample watch pictures. Sources are read only; nothing is written outside --out.

    python3 -I Scripts/topo-pack/measure_topo_pack.py \
        --dem ~/Library/Caches/Fernlet/topo-sources/colorado/dem \
        --features /path/features.geojsonseq \
        --box 37,-109,41,-102 --out /path/results
"""
import argparse, glob, json, lzma, math, os, site, struct, sys, time

sys.path.append(site.getusersitepackages())  # numpy and rasterio live there on this Mac (run with -I)
import numpy as np  # noqa: E402

SQ = 0.1            # square size in degrees
ARC = 3600          # 1 arc-second samples per degree
PER_SQ = int(round(SQ * ARC))  # 360 samples per square side at 30 m
UNITS = 10000       # map-line units per square side (about 0.85 m east-west, 1.1 m north-south at 40 N)

PATHS = {"path", "footway", "track", "bridleway", "steps", "cycleway", "via_ferrata"}
MAJOR = {"motorway", "trunk", "primary", "secondary", "motorway_link", "trunk_link", "primary_link", "secondary_link"}
MINOR = {"tertiary", "tertiary_link", "unclassified"}
TOWN = {"residential", "service", "living_street", "pedestrian", "road", "busway"}
WATERWAYS = {"stream", "river", "canal"}


def xz(b):
    return len(lzma.compress(b, format=lzma.FORMAT_XZ, preset=9 | lzma.PRESET_EXTREME))


def med_residuals(z):
    """Median-edge-detector prediction residuals (LOCO-I), int32, for an int32 grid."""
    a = np.zeros_like(z); b = np.zeros_like(z); c = np.zeros_like(z)
    a[:, 1:] = z[:, :-1]; b[1:, :] = z[:-1, :]; c[1:, 1:] = z[:-1, :-1]
    a[:, 0] = b[:, 0]; b[0, :] = a[0, :]; c[0, :] = a[0, :]; c[:, 0] = b[:, 0]
    pred = np.where(c >= np.maximum(a, b), np.minimum(a, b),
                    np.where(c <= np.minimum(a, b), np.maximum(a, b), a + b - c))
    pred[0, 0] = 0
    return z - pred


def encode_heights(z):
    """Heights (metres, int) of one square -> bytes before LZMA: zigzag residuals split into byte planes."""
    r = med_residuals(z.astype(np.int32)).ravel()
    zz = ((r << 1) ^ (r >> 31)).astype(np.uint32)
    if zz.max() > 0xFFFF:
        raise ValueError("residual too large for 16 bits")
    zz = zz.astype(np.uint16)
    return (zz & 0xFF).astype(np.uint8).tobytes() + (zz >> 8).astype(np.uint8).tobytes()


def decode_heights(blob, n):
    lo = np.frombuffer(blob[:n * n], np.uint8).astype(np.uint32)
    hi = np.frombuffer(blob[n * n:], np.uint8).astype(np.uint32)
    zz = (lo | (hi << 8)).astype(np.int64)
    r = ((zz >> 1) ^ -(zz & 1)).reshape(n, n)
    z = np.zeros((n, n), np.int64)
    for i in range(n):          # decode row by row (reference decoder; the app's reader does the same)
        for j in range(n):
            a = z[i, j - 1] if j else (z[i - 1, j] if i else 0)
            b = z[i - 1, j] if i else a
            c = z[i - 1, j - 1] if (i and j) else (b if i else a)
            if i == 0 and j == 0:
                p = 0
            elif c >= max(a, b):
                p = min(a, b)
            elif c <= min(a, b):
                p = max(a, b)
            else:
                p = a + b - c
            z[i, j] = p + r[i, j]
    return z


def load_dem(dem_dir, s, w, n, e):
    """Mosaic of 1 arc-second heights over the box, rows north to south, float32 metres."""
    import rasterio
    rows, cols = int(round((n - s) * ARC)), int(round((e - w) * ARC))
    out = np.full((rows, cols), np.nan, np.float32)
    for path in sorted(glob.glob(os.path.join(dem_dir, "*.tif"))):
        with rasterio.open(path) as src:
            t = src.transform
            band = src.read(1).astype(np.float32)
            if src.nodata is not None:
                band[band == src.nodata] = np.nan
            band[band < -1000] = np.nan
            top, left = t.f, t.c
            north, west = round(top), round(left)  # the tile's whole-degree corner (tiles overlap by 6 samples)
            r0 = int(round((top - north) / -t.e)) if t.e else 0
            c0 = int(round((west - left) / t.a))
            tile = band[r0:r0 + ARC, c0:c0 + ARC]
            # Rows and columns of the tile, in the mosaic's numbering; keep the overlap only.
            orow = int(round((n - north) * ARC)); ocol = int(round((west - w) * ARC))
            r_a, r_b = max(orow, 0), min(orow + ARC, rows)
            c_a, c_b = max(ocol, 0), min(ocol + ARC, cols)
            if r_a >= r_b or c_a >= c_b:
                continue
            out[r_a:r_b, c_a:c_b] = tile[r_a - orow:r_b - orow, c_a - ocol:c_b - ocol]
    return out


def measure_heights(dem, factors, keep_square):
    """Per spacing factor: total bytes, square count, seconds; plus the encoded blobs of keep_square."""
    rows, cols = dem.shape
    res = {}
    kept = {}
    for f in factors:
        t0 = time.time(); total = 0; count = 0
        n = PER_SQ // f
        for i in range(0, rows, PER_SQ):
            for j in range(0, cols, PER_SQ):
                blk = dem[i:i + PER_SQ, j:j + PER_SQ]
                if blk.shape != (PER_SQ, PER_SQ):
                    continue
                if f > 1:
                    blk = np.nanmean(blk.reshape(n, f, n, f), axis=(1, 3))
                filled = np.where(np.isnan(blk), np.nanmean(blk) if not np.all(np.isnan(blk)) else 0, blk)
                raw = encode_heights(np.rint(filled).astype(np.int32))
                total += xz(raw); count += 1
                if (i // PER_SQ, j // PER_SQ) in keep_square:
                    kept[(f, i // PER_SQ, j // PER_SQ)] = raw
        res[f] = {"bytes": total, "squares": count, "seconds": round(time.time() - t0, 1)}
        print(f"heights x{f}: {total / 1e6:.1f} MB in {count} squares, {res[f]['seconds']} s", flush=True)
    return res, kept


def dp(pts, tol):
    """Douglas-Peucker on an (n,2) array in metres."""
    if len(pts) < 3:
        return pts
    keep = np.zeros(len(pts), bool); keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        a, b = stack.pop()
        if b <= a + 1:
            continue
        p, q = pts[a], pts[b]
        d = q - p; L = math.hypot(*d)
        seg = pts[a + 1:b] - p
        dist = np.abs(seg[:, 0] * d[1] - seg[:, 1] * d[0]) / L if L else np.hypot(seg[:, 0], seg[:, 1])
        k = int(np.argmax(dist))
        if dist[k] > tol:
            m = a + 1 + k; keep[m] = True; stack += [(a, m), (m, b)]
    return pts[keep]


def varint(v, out):
    v = (v << 1) ^ (v >> 63)
    while True:
        b = v & 0x7F; v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b); return


def classify(props, gtype):
    hw, ww, nat, lu = props.get("highway"), props.get("waterway"), props.get("natural"), props.get("landuse")
    if gtype == "Point":
        return "peak" if nat == "peak" else None
    if gtype in ("Polygon", "MultiPolygon"):
        if nat == "wood" or lu == "forest":
            return "woods"
        if nat == "water" or ww == "riverbank" or lu == "reservoir":
            return "water_area"
        return None
    if hw in PATHS:
        return "path"
    if hw in MAJOR:
        return "road_major"
    if hw in MINOR:
        return "road_minor"
    if hw in TOWN:
        return "road_town"
    if ww in WATERWAYS:
        return "stream"
    return None


def measure_features(path, box, tol_line, tol_area, min_area_m2, keep_box):
    s, w, n, e = box
    lat0 = (s + n) / 2; mx = 111320 * math.cos(math.radians(lat0)); my = 110540
    squares = {}   # (row, col) -> {category: bytearray}, names
    sample = []    # features near the picture spot, in lon/lat, after simplification
    counts = {}
    with open(path) as fh:
        for line in fh:
            line = line.strip().lstrip("\x1e")
            if not line:
                continue
            f = json.loads(line)
            g = f["geometry"]; props = f.get("properties", {})
            cat = classify(props, g["type"])
            if not cat:
                continue
            if g["type"] == "Point":
                rings = [[g["coordinates"]]]
            elif g["type"] == "LineString":
                rings = [g["coordinates"]]
            elif g["type"] == "Polygon":
                rings = g["coordinates"]
            else:
                rings = [r for poly in g["coordinates"] for r in poly]
            name = props.get("name") if cat in ("path", "peak") else None
            ele = props.get("ele") if cat == "peak" else None
            for k, ring in enumerate(rings):
                a = np.asarray(ring, float)
                if a.ndim != 2 or len(a) == 0:
                    continue
                cx, cy = a[:, 0].mean(), a[:, 1].mean()
                if not (s <= cy < n and w <= cx < e):
                    continue
                m = np.column_stack(((a[:, 0] - w) * mx, (a[:, 1] - s) * my))
                if cat in ("woods", "water_area"):
                    x, y = m[:, 0], m[:, 1]
                    area = 0.5 * abs(np.dot(x, np.roll(y, 1)) - np.dot(y, np.roll(x, 1)))
                    if area < min_area_m2 and k == 0:
                        break
                    m = dp(m, tol_area)
                elif len(m) > 1:
                    m = dp(m, tol_line)
                r, c = int((cy - s) / SQ), int((cx - w) / SQ)
                sq = squares.setdefault((r, c), {"names": []})
                buf = sq.setdefault(cat, bytearray())
                ox, oy = c * SQ * mx, r * SQ * my
                u = np.rint((m[:, 0] - ox) / (SQ * mx) * UNITS).astype(np.int64)
                v = np.rint((m[:, 1] - oy) / (SQ * my) * UNITS).astype(np.int64)
                varint(len(u), buf)
                px = py = 0
                for X, Y in zip(u.tolist(), v.tolist()):
                    varint(X - px, buf); varint(Y - py, buf); px, py = X, Y
                label = name if k == 0 else None
                if ele and k == 0:
                    label = f"{name or ''}|{ele}"
                if label:
                    sq["names"].append(label)
                    varint(len(sq["names"]), buf)
                else:
                    varint(0, buf)
                counts[cat] = counts.get(cat, 0) + 1
                ks, kw, kn, ke = keep_box
                if ks <= cy <= kn and kw <= cx <= ke:
                    back = np.column_stack((m[:, 0] / mx + w, m[:, 1] / my + s))
                    sample.append({"cat": cat, "pts": back.tolist(), "name": label, "ring": k})
    return squares, sample, counts


def feature_sizes(squares, drop):
    total = 0; names = 0
    per_cat = {}
    for sq in squares.values():
        blob = bytearray()
        for cat, buf in sq.items():
            if cat == "names" or cat in drop:
                continue
            blob += buf
            per_cat[cat] = per_cat.get(cat, 0) + len(buf)
        nm = "\n".join(sq["names"]).encode() if "path" not in drop else b""
        names += len(nm)
        total += xz(bytes(blob) + nm)
    return total, per_cat, names


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dem", required=True); ap.add_argument("--features", required=True)
    ap.add_argument("--box", required=True, help="south,west,north,east")
    ap.add_argument("--spot", default="40.31,-105.645", help="lat,lon of the sample picture")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    s, w, n, e = map(float, a.box.split(","))
    slat, slon = map(float, a.spot.split(","))
    os.makedirs(a.out, exist_ok=True)
    report = {"box": [s, w, n, e]}

    t0 = time.time()
    dem = load_dem(a.dem, s, w, n, e)
    print(f"DEM {dem.shape}, missing {np.isnan(dem).mean() * 100:.2f} %, {time.time() - t0:.0f} s", flush=True)
    # The picture needs the heights 6 km around the spot at each spacing.
    pr, pc = int((n - slat) * ARC), int((slon - w) * ARC)
    rad = int(0.06 * ARC)
    for f in (1, 2, 3):
        win = dem[pr - rad:pr + rad, pc - rad:pc + rad]
        k = win.shape[0] // f
        win = win[:k * f, :k * f]
        if f > 1:
            win = np.nanmean(win.reshape(k, f, k, f), axis=(1, 3))
        np.save(os.path.join(a.out, f"spot_heights_x{f}.npy"), np.rint(win).astype(np.int32))
    keep = {(int((n - slat) / SQ), int((slon - w) / SQ))}
    hres, kept = measure_heights(dem, (1, 2, 3), keep)
    report["heights"] = {str(k): v for k, v in hres.items()}
    # Round-trip check of the height coding on one square at each spacing.
    for (f, i, j), raw in kept.items():
        nn = PER_SQ // f
        back = decode_heights(raw, nn)
        blk = dem[i * PER_SQ:(i + 1) * PER_SQ, j * PER_SQ:(j + 1) * PER_SQ]
        if f > 1:
            blk = np.nanmean(blk.reshape(nn, f, nn, f), axis=(1, 3))
        assert np.array_equal(back, np.rint(blk).astype(np.int64)), f"round trip failed x{f}"
    print("height coding round-trips", flush=True)
    del dem

    t1 = time.time()
    keep_box = (slat - 0.06, slon - 0.08, slat + 0.06, slon + 0.08)
    squares, sample, counts = measure_features(a.features, (s, w, n, e), 4.0, 12.0, 5000.0, keep_box)
    report["feature_counts"] = counts
    full, per_cat, names = feature_sizes(squares, drop=set())
    small, _, _ = feature_sizes(squares, drop={"road_town"})
    report["features"] = {"all_bytes": full, "no_town_streets_bytes": small, "raw_by_category": per_cat,
                          "names_raw_bytes": names, "seconds": round(time.time() - t1, 1)}
    print(f"features: all {full / 1e6:.1f} MB, without town streets {small / 1e6:.1f} MB, {time.time() - t1:.0f} s", flush=True)
    with open(os.path.join(a.out, "spot_features.json"), "w") as fh:
        json.dump(sample, fh)
    with open(os.path.join(a.out, "report.json"), "w") as fh:
        json.dump(report, fh, indent=1)
    print(json.dumps(report, indent=1))


if __name__ == "__main__":
    main()
