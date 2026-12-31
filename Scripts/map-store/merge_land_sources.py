#!/usr/bin/env python3
"""Put the parks and peaks of many OpenStreetMap files together into one file for the whole world.

    python3 -I Scripts/map-store/merge_land_sources.py --out WORK/land-sources/world-261227.land.osm.pbf COUNTRY.land.osm.pbf ...

For build_world.py --land when its sources are countries, not fetch_map_sources.py's eight continents (build_topo_world.py
--land writes such files). Geofabrik keeps a park that crosses a file's border, but only the ways on its own side, so it
is whole in neither file and osmium leaves it out of both. In one file its ways meet again. That is why this makes one
file and not eight: between two continents the gap would still be there.

Every file has to be of the day in the name of --out. It then prints how many park relations were whole in none of the files, and
those that still lack a way. OUT.json lists both. Needs osmium-tool.
"""
import argparse, json, os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

LANES = 4


def lines(path, kind):
    """The file's objects of one kind, as OPL lines."""
    with subprocess.Popen(["osmium", "cat", path, "-t", kind, "-f", "opl", "--no-progress"], stdout=subprocess.PIPE, text=True,
                          encoding="utf-8") as run:
        yield from run.stdout
    if run.returncode:
        raise RuntimeError(f"{path}: osmium cat ended with {run.returncode}")


def field(line, mark):
    return next((f[1:] for f in line.rstrip("\n").split(" ")[1:] if f[:1] == mark), "")


def is_park(tags):
    return bool({"type=multipolygon", "type=boundary"} & tags) and bool(
        {"boundary=national_park", "boundary=protected_area", "leisure=nature_reserve", "leisure=park"} & tags)


def name_of(tags):
    """The name in a set of OPL tags, with OPL's %hex% escapes undone."""
    text = next((t[5:] for t in tags if t.startswith("name=")), "")
    return re.sub(r"%([0-9a-f]+)%", lambda m: chr(int(m[1], 16)), text)


def lacking(path):
    """Every park relation of a file: its name and the ways the file does not hold."""
    ways = {line.split(" ", 1)[0] for line in lines(path, "way")}
    out = {}
    for line in lines(path, "relation"):
        tags = set(field(line, "T").split(","))
        if is_park(tags):
            members = [m.split("@")[0] for m in field(line, "M").split(",") if m[:1] == "w"]
            out[line.split(" ", 1)[0]] = (name_of(tags), sorted({w for w in members if w not in ways}))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True); ap.add_argument("sources", nargs="+")
    a = ap.parse_args()
    day = re.fullmatch(r"world-(\d{6})\.land\.osm\.pbf", os.path.basename(a.out))
    if not day:
        ap.error("--out is world-<yymmdd>.land.osm.pbf")
    other = [p for p in a.sources if not p.endswith(f"-{day[1]}.land.osm.pbf")]
    if other:
        sys.exit(f"not of {day[1]}: {', '.join(map(os.path.basename, other))}")
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    partial = a.out[:-len(".osm.pbf")] + ".partial.osm.pbf"      # osmium goes by the ending
    subprocess.run(["osmium", "merge", *a.sources, "-f", "pbf,add_metadata=false", "-O", "-o", partial, "--no-progress"], check=True)
    with ThreadPoolExecutor(LANES) as pool:
        after, *before = pool.map(lacking, [partial, *a.sources])
    whole = {r for parks in before for r, (_, missing) in parks.items() if not missing}
    cut = {r for parks in before for r in parks} - whole
    left = {r: {"name": name, "missing": missing} for r, (name, missing) in after.items() if missing}
    mended = {r: after[r][0] for r in sorted(cut) if r in after and not after[r][1]}
    with open(a.out + ".json", "w") as fh:
        json.dump({"sources": len(a.sources), "mended": mended, "left": left}, fh, ensure_ascii=False, indent=1)
    os.replace(partial, a.out)
    print(f"{len(a.sources)} files, {len(after)} park relations; {len(cut)} were whole in no file, {len(mended)} of them are now; "
          f"{len(left)} still lack a way")


if __name__ == "__main__":
    main()
