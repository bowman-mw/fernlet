#!/usr/bin/env python3
"""Sort one continent's peaks and parks into the regions they lie in, for the land files.

    Scripts/map-store/split_land_sources.py --source europe-261227.land.osm.pbf --out WORK/split-land

The land files' twin of split_sources.py, which sorts rivers, lakes and roads; the two are apart so that neither one's
output or stamp changes with the other. Writes WORK/split-land/<continent>/<region>.geojsonseq.gz, one feature a line,
what build_land_region.py reads. Every park is whole, past the region's edge too, and is written to each region its box
touches; what build_land_region.py would not use is left out. Works in <continent>.partial and renames it at the end,
so a folder without that ending is complete. Needs osmium-tool.

`osmium export` leaves out, without failing, a park relation whose lines touch each other in over 100 places, cross each
other or do not close. refused() finds those that are whole in the file and puts them together from their ways (area_rings.py).
"""
import argparse, json, os, shutil, subprocess, sys, tempfile
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from multiprocessing import Pool

import area_rings
import build_land_region as land
import merge_land_sources as opl
from split_sources import FLUSH, WORKERS, blocks, flush, regions_of

# Without `linear_tags: false` a park drawn as one closed way would come out as a line too.
EXPORT = {"linear_tags": False, "area_tags": ["boundary=national_park,protected_area", "leisure=nature_reserve,park"],
          "include_tags": ["name", "name:en", "name:es", "natural", "ele", "boundary", "protect_class", "leisure"]}


def sort_block(block):
    """One block of lines, as the bytes to add to each region, and how many features were read and kept, and the relations among them."""
    out, read, kept, relations = defaultdict(list), 0, 0, []
    for line in block.split(b"\n"):
        line = line.lstrip(b"\x1e")
        if not line:
            continue
        read += 1
        f = json.loads(line)
        g, tags, ident = f["geometry"], f["properties"], str(f.get("id"))
        if ident[:1] == "a" and int(ident[1:]) % 2:         # osmium's number for the area of relation n is 2n + 1
            relations.append("r%d" % (int(ident[1:]) // 2))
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
    return {name: b"\n".join(lines) + b"\n" for name, lines in out.items()}, read, kept, relations


def refused(source, made, scratch):
    """The park relations that are whole in the file and that osmium did not make, as lines like its own, and the numbers of
    those that give no outline."""
    lost = {}
    for line in opl.lines(source, "relation"):
        ident, tags = line.split(" ", 1)[0], opl.field(line, "T").split(",")
        if ident not in made and opl.is_park(set(tags)):
            tags = dict(map(opl.unescape, tag.split("=", 1)) for tag in tags if "=" in tag)
            members = dict.fromkeys(m.split("@")[0] for m in opl.field(line, "M").split(",") if m[:1] == "w")
            if members:
                lost[ident] = {k: v for k, v in tags.items() if k in EXPORT["include_tags"]}, list(members)
    if not lost:
        return [], []
    path = os.path.join(scratch, "lost.osm.pbf")
    got = subprocess.run(["osmium", "getid", "-r", source, *lost, "-f", "pbf", "-O", "-o", path], capture_output=True, text=True)
    if got.returncode and (got.returncode != 1 or got.stderr):      # 1 is getid's word for: some are not there
        raise RuntimeError(f"osmium getid: {got.stderr[-2000:]}")
    places = {line.split(" ", 1)[0]: (float(opl.field(line, "x")), float(opl.field(line, "y"))) for line in opl.lines(path, "node") if opl.field(line, "x")}
    ways = {line.split(" ", 1)[0]: [places[n] for n in opl.field(line, "N").split(",") if n in places] for line in opl.lines(path, "way")}
    out, nothing = [], []
    for ident, (tags, members) in lost.items():
        polygons = area_rings.area_of([ways[w] for w in members]) if all(w in ways for w in members) else []
        if polygons:
            out.append(json.dumps({"type": "Feature", "id": "a%d" % (2 * int(ident[1:]) + 1), "geometry": {"type": "MultiPolygon", "coordinates": polygons},
                                   "properties": tags}, ensure_ascii=False).encode() + b"\n")
        else:
            nothing.append(ident)
    return out, nothing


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
            held, size, read, kept, made, mended, nothing = defaultdict(list), 0, 0, 0, set(), [], []
            with Pool(WORKERS) as pool, ThreadPoolExecutor(4) as packers:
                def sorted_blocks():
                    yield from pool.imap(sort_block, blocks(export.stdout), 1)
                    if not export.wait():                   # every area osmium made is known now
                        mended[:], nothing[:] = refused(a.source, made, scratch)
                        yield from pool.imap(sort_block, mended, 1)
                for out, r, k, relations in sorted_blocks():
                    read += r; kept += k; made.update(relations)
                    for name, data in out.items():
                        held[name].append(data); size += len(data)
                    if size > FLUSH:
                        flush(held, partial, packers); size = 0
                flush(held, partial, packers)
        if export.wait():
            with open(problems) as fh:
                sys.exit(f"osmium export failed: {fh.read()[-2000:]}")
    os.rename(partial, final)
    print(f"{os.path.basename(final)}: {read} features, {kept} kept, {len(os.listdir(final))} regions; "
          f"{len(mended)} parks osmium refused put together from their ways, {len(nothing)} with nothing to draw: {' '.join(nothing)}")


if __name__ == "__main__":
    main()
