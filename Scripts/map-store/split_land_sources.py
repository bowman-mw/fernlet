#!/usr/bin/env python3
"""Sort one continent's peaks and parks into the regions they lie in, for the land files.

    Scripts/map-store/split_land_sources.py --source europe-261227.land.osm.pbf --out WORK/split-land

The land files' twin of split_sources.py, which sorts rivers, lakes and roads; the two are apart so that neither one's
output or stamp changes with the other. Writes WORK/split-land/<continent>/<region>.geojsonseq.gz, one feature a line,
what build_land_region.py reads. Every park is whole, past the region's edge too, and is written to each region its box
touches; what build_land_region.py would not use is left out. Works in <continent>.partial and renames it at the end,
so a folder without that ending is complete. Needs osmium-tool.
"""
import argparse, json, os, shutil, subprocess, sys, tempfile
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from multiprocessing import Pool

import build_land_region as land
from split_sources import FLUSH, WORKERS, blocks, flush, regions_of

# Without `linear_tags: false` a park drawn as one closed way would come out as a line too.
EXPORT = {"linear_tags": False, "area_tags": ["boundary=national_park,protected_area", "leisure=nature_reserve,park"],
          "include_tags": ["name", "name:en", "name:es", "natural", "ele", "boundary", "protect_class", "leisure"]}


def sort_block(block):
    """One block of lines, as the bytes to add to each region, and how many features were read and kept."""
    out, read, kept = defaultdict(list), 0, 0
    for line in block.split(b"\n"):
        line = line.lstrip(b"\x1e")
        if not line:
            continue
        read += 1
        f = json.loads(line)
        g, tags = f["geometry"], f["properties"]
        if land.is_peak(tags, g["type"]):
            points = [g["coordinates"]]
        else:
            kind = land.park_kind(tags, g["type"])
            if kind is None:
                continue
            polygons = [g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]
            if sum(land.ring_m2(polygon[0]) for polygon in polygons) < (land.PARK_KM2 * 1e6 if kind == land.OTHER else land.LEAST_M2):
                continue
            points = [point for polygon in polygons for point in polygon[0]]
        kept += 1
        for name in regions_of(points):
            out[name].append(line)
    return {name: b"\n".join(lines) + b"\n" for name, lines in out.items()}, read, kept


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
    print(f"{os.path.basename(final)}: {read} features, {kept} kept, {len(os.listdir(final))} regions")


if __name__ == "__main__":
    main()
