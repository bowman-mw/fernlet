#!/usr/bin/env python3
"""Build every World region from the sorted sources, ready for build_edition.py. Stop it at any time and run it again.

    1. Scripts/map-store/fetch_map_sources.py                     87 GB from Geofabrik, about 7 GB kept
    2. Scripts/map-store/check-maps.sh CHECK                      the app's own reader, as a program for this Mac
    3. Scripts/map-store/build_world.py --work WORK --check CHECK
    4. Scripts/map-store/build_edition.py --packs WORK/packs --number N --out OUT

--work defaults to ~/Library/Caches/Fernlet/map-build, where step 1 puts its `sources`. Step 3 sorts each continent into
WORK/split (split_sources.py), measures every river over the whole world (river_sizes.py), so that it has one size on both
sides of a region's edge, then runs build_world_region.py for each region into WORK/packs/world. A region is made in a folder of its own, opened with the app's reader, and moved into place only when that accepts it, so everything in
WORK/packs is good. WORK/report.csv has a row for each: size, files, what is in it, seconds.

--only n100e010,s040w360 builds those regions alone. --partial builds from the continents sorted so far, for a trial:
give it a --work of its own, since a region on the edge of a missing continent would be wrong.
A region with nothing in it is left out: no river, lake or road, and all of it sea or all of it land. The app shows its
own map there. Regions already made are kept only while the sources and the scripts are the same (WORK/stamp.json).
It holds the Mac's one-heavy-job lock for a few minutes at a time and lets it go in between.

--land builds the land files instead (heights, peaks and parks: build_land_region.py), for every region with land:
    1. Scripts/map-store/fetch_map_sources.py --land              87 GB again; NOAA's heights go to WORK/heights/sources15
    2. Scripts/map-store/check-maps.sh CHECK
    3. Scripts/map-store/build_world.py --land --work WORK --check CHECK
Sources by country instead (build_topo_world.py --land) are first put into one file, world-<day>.land.osm.pbf, by
merge_land_sources.py, and its folder given as --sources; the eight continents are then not asked for.
It works in the same folder beside the World's own files and touches none of them: WORK/split-land, packs/land,
report-land.csv and stamp-land.json. Each file is opened by the reference reader and by the app's own, and is kept only when both
read the same out of it.
"""
import argparse, csv, fcntl, gzip, hashlib, json, os, re, shutil, struct, subprocess, sys, time, zlib
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from contextlib import contextmanager
from multiprocessing import Pool

import build_world_region as region
import river_sizes
from split_sources import region_name

HERE = os.path.dirname(os.path.abspath(__file__))
WORLD = os.path.join(HERE, "../../App/Fernlet/World/Atlas")
LOCK = os.path.expanduser(os.environ.get("HEAVY_JOB_LOCK", "~/Library/Caches/heavy-job.lock"))    # another file only for a tiny trial
MAX_PARTS, PART_BYTES = 64, 500_000
JOBS = 8
INPUT_AT_ONCE = 80 << 20        # packed source being read at one time: Python needs many times this in memory
HOLD_SECONDS, REST_SECONDS = 180, 5
KEEP_FREE = 16_000_000_000
RIVER_WAY = re.compile(rb'^\{"type":"Feature","id":"(w\d+)","geometry":\{"type":"LineString"')
LAND_SCRIPTS = ["build_land_region.py", "read_land_region.py", "build_heights_overview.py", "split_land_sources.py", "split_sources.py", "area_rings.py"]
LAND_COLUMNS = ["region", "bytes", "files", "height_bytes", "peaks", "peaks_found", "peak_bytes", "parks", "parks_found", "park_bytes",
                "park_points", "parks_small", "parks_slivers", "parks_cut", "parks_label_elsewhere", "peaks_worked_out", "decoded",
                "source_bytes", "seconds"]
COLUMNS = ["region", "bytes", "files", "rivers", "lakes", "roads", "shore_bytes", "source_bytes", "seconds"]


@contextmanager
def heavy_lock():
    """The lock `lockf -k` takes."""
    fd = os.open(LOCK, os.O_RDWR | os.O_CREAT, 0o644)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


def digest(paths):
    h = hashlib.sha256()
    for path in paths:
        with open(path, "rb") as fh:
            for block in iter(lambda: fh.read(1 << 20), b""):
                h.update(block)
    return h.hexdigest()


def corners():
    """Every region on the globe: (south, west) in half degrees."""
    return [(s, w) for s in range(-180, 180, region.SIDE) for w in range(-360, 360, region.SIDE)]


def ground(shore_pack):
    """The regions whose land and water is worth a file: not all sea, and not all land without water."""
    with open(shore_pack, "rb") as fh:
        head = fh.read(24)
        table = zlib.decompress(fh.read(struct.unpack("<I", head[8:12])[0]), -15)
    world, out = 180 * 360, set()
    for south, west in corners():
        tiles = [(89 - (south // 2 + r)) * 360 + west // 2 + c + 180 for r in range(5) for c in range(5)]
        if len({table[i] for i in tiles}) > 1 or table[tiles[0]] == 2 or any(table[world + i] for i in tiles):
            out.add(region_name(south, west))
    return out


def corner(name):
    """A region's south-west corner in half degrees, from its name."""
    m = re.match(r"([ns])(\d+)([ew])(\d+)", name)
    return int(m[2]) * (1 if m[1] == "n" else -1), int(m[4]) * (1 if m[3] == "e" else -1)


def river_table(path, files):
    """Way id to (km, width), measured once and kept at `path`."""
    if not os.path.exists(path):
        jobs = [(tuple(v // region.SIDE for v in corner(name)), paths) for name, paths in files.items()]
        jobs.sort(key=lambda job: -sum(map(os.path.getsize, job[1])))
        with heavy_lock(), Pool(4) as pool:
            river_sizes.write(river_sizes.whole(pool.imap_unordered(river_sizes.partial, jobs)), path)
    with open(path) as fh:
        return {way: (int(km), int(wide)) for way, km, wide in (line.split("\t") for line in fh)}


def free(path):
    return shutil.disk_usage(path).free


def build(name, inputs, a, packs):
    """Makes, checks and files one region; its row for the report."""
    south, west = corner(name)
    room = os.path.join(a.work, "making", name)
    shutil.rmtree(room, ignore_errors=True)
    os.makedirs(room)
    began, sizes = time.time(), os.path.join(room, "sizes.tsv")
    texts = []
    with open(sizes, "w") as out:
        for n, path in enumerate(inputs):
            texts.append(os.path.join(room, f"{n}.geojsonseq"))
            with gzip.open(path) as fh, open(texts[-1], "wb") as text:
                for line in fh:
                    text.write(line)
                    m = RIVER_WAY.match(line)
                    way = m and m[1].decode()
                    if way in a.sizes:
                        out.write("{}\t{}\t{}\n".format(way, *a.sizes[way]))
    ran = subprocess.run([sys.executable, os.path.join(HERE, "build_world_region.py"), "--south", str(south), "--west", str(west),
                          "--shore", a.shore, "--atlas", a.atlas, "--out", room, "--rivers", sizes, *(texts or [os.devnull])],
                         capture_output=True, text=True)
    if ran.returncode:
        raise RuntimeError(f"{name}: {ran.stderr[-1500:]}")
    made = os.path.join(room, name + ".pack")
    size = os.path.getsize(made)
    if size > MAX_PARTS * PART_BYTES:
        raise RuntimeError(f"{name}: {size} bytes is over {MAX_PARTS} files")
    good = subprocess.run([a.check, "regions", made], capture_output=True, text=True)
    if good.returncode:
        raise RuntimeError(good.stdout + good.stderr)
    said = ran.stdout
    count = lambda what: int(re.search(rf"(\d+) {what}", said)[1])
    row = dict(region=name, bytes=size, files=-(-size // PART_BYTES), rivers=count("river lines"), lakes=count("lakes"),
               roads=count("roads"), shore_bytes=count("bytes of land"), source_bytes=sum(map(os.path.getsize, texts)),
               seconds=round(time.time() - began, 1))
    row["empty"] = not (row["rivers"] or row["lakes"] or row["roads"] or name in a.ground)
    if not row["empty"]:
        os.replace(made, os.path.join(packs, name + ".pack"))
    shutil.rmtree(room)
    return row


def build_land(name, inputs, a, packs):
    """Makes and files one region's land file; its row for the report."""
    south, west = corner(name)
    room = os.path.join(a.work, "making", "land-" + name)
    shutil.rmtree(room, ignore_errors=True)
    os.makedirs(room)
    began, counts = time.time(), os.path.join(room, "counts.json")
    ran = subprocess.run([sys.executable, os.path.join(HERE, "build_land_region.py"), "--south", str(south), "--west", str(west),
                          "--heights", a.heights, "--shore", a.shore, "--out", room, "--report", counts,
                          *(["--osm-day", a.day] if a.day else []), *sorted(inputs)], capture_output=True, text=True)
    if ran.returncode:
        raise RuntimeError(f"{name}: {ran.stderr[-1500:]}")
    with open(counts) as fh:
        row = dict(dict.fromkeys(LAND_COLUMNS, 0), **json.load(fh))
    if row["bytes"] > MAX_PARTS * PART_BYTES:
        raise RuntimeError(f"{name}: {row['bytes']} bytes is over {MAX_PARTS} files")
    if row["bytes"]:
        read = subprocess.run([a.check, "land", os.path.join(room, name + ".pack")], capture_output=True, text=True)
        if read.returncode or f"decoded sha256 {row['decoded']}\n" not in read.stdout:
            raise RuntimeError(f"{name}: the app's reader reads something else: {read.stdout + read.stderr}")
    row.update(region=name, files=-(-row["bytes"] // PART_BYTES), source_bytes=sum(map(os.path.getsize, inputs)),
               seconds=round(time.time() - began, 1), empty=not row["bytes"])
    if not row["empty"]:
        os.replace(os.path.join(room, name + ".pack"), os.path.join(packs, name + ".pack"))
    shutil.rmtree(room)
    return row


def dry(shore_pack):
    """The regions with land in them."""
    with open(shore_pack, "rb") as fh:
        head = fh.read(24)
        coast = zlib.decompress(fh.read(struct.unpack("<I", head[8:12])[0]), -15)[:180 * 360]
    return {region_name(south, west) for south, west in corners()
            if any(coast[(89 - (south // 2 + r)) * 360 + west // 2 + c + 180] for r in range(5) for c in range(5))}


def sort_sources(a, sources, split, part, script, whole=()):
    """Sorts every continent's <continent>.<part>.osm.pbf into `split`; the continents there are. `whole` is the name of
    one file that holds the world instead, if there is one."""
    os.makedirs(split, exist_ok=True)
    path = lambda n: os.path.join(sources, f"{n}.{part}.osm.pbf")
    with open(os.path.join(HERE, "map-sources.md5")) as fh:
        wanted = list(whole) or [line.split()[1].split(".")[0] for line in fh if line.strip()]
    here = [n for n in wanted if os.path.exists(path(n)) or os.path.isdir(os.path.join(split, n))]
    if here != wanted and not a.partial:
        sys.exit(f"missing continents: {', '.join(sorted(set(wanted) - set(here)))}")
    for n in here:
        if not os.path.isdir(os.path.join(split, n)):
            if free(a.work) < KEEP_FREE + 2 * os.path.getsize(path(n)):
                sys.exit(f"{n}: too little free space to sort it")
            with heavy_lock():
                subprocess.run([sys.executable, os.path.join(HERE, script), "--out", split, "--source", path(n)], check=True)
            time.sleep(REST_SECONDS)
    return here


def keep_stamp(path, stamp, what):
    """Stops when what is there was made from other sources or by other scripts than `stamp` says."""
    if os.path.exists(path):
        with open(path) as fh:
            if json.load(fh) != stamp:
                sys.exit(f"{what[0]} was made from other sources or by other scripts. Move {', '.join(['it', *what[1:]])} and {os.path.basename(path)} away to start again.")
    with open(path, "w") as fh:
        json.dump(stamp, fh)


def split_files(split, here):
    """Each region's extracts, over every continent."""
    files = {}
    for n in here:
        for f in os.scandir(os.path.join(split, n)):
            files.setdefault(f.name.split(".")[0], []).append(f.path)
    return files


def make_all(a, names, files, make, packs, report, columns):
    """Makes every region of `names` that has no row in `report` yet, several at a time."""
    done = {}
    if os.path.exists(report):
        with open(report) as fh:
            done = {r["region"]: r for r in csv.DictReader(fh)}
    todo = [n for n in names if n not in done]
    weight = {n: sum(map(os.path.getsize, files.get(n, []))) for n in todo}
    todo.sort(key=weight.get, reverse=True)
    print(f"{len(names)} regions, {len(todo)} to make, {sum(weight.values()) / 1e9:.2f} GB to read", flush=True)

    fresh = not os.path.exists(report)
    bad, low, began = [], False, time.time()
    with open(report, "a", newline="") as fh, ThreadPoolExecutor(JOBS) as pool:
        out = csv.DictWriter(fh, columns, extrasaction="ignore")
        if fresh:
            out.writeheader()
        while todo:
            with heavy_lock():
                until, running = time.time() + HOLD_SECONDS, {}
                while running or (todo and time.time() < until):
                    # The biggest that fits beside what is running, or the biggest alone.
                    while todo and time.time() < until and len(running) < JOBS:
                        room = INPUT_AT_ONCE - sum(weight[n] for n in running.values())
                        nxt = next((n for n in todo if weight[n] <= room), None if running else todo[0])
                        if nxt is None:
                            break
                        todo.remove(nxt)
                        running[pool.submit(make, nxt, files.get(nxt, []), a, packs)] = nxt
                    ready, _ = wait(running, return_when=FIRST_COMPLETED)
                    for job in ready:
                        name = running.pop(job)
                        try:
                            row = job.result()
                        except RuntimeError as why:
                            bad.append(name); print(f"FAILED {why}", flush=True)
                            continue
                        if row["empty"]:
                            row["files"] = 0
                        out.writerow(row); fh.flush()
                    if free(a.work) < KEEP_FREE:
                        todo.clear(); low = True
            print(f"{len(todo)} left, {(time.time() - began) / 60:.0f} min", flush=True)
            time.sleep(REST_SECONDS)

    with open(report) as fh:
        rows = [r for r in csv.DictReader(fh) if int(r["files"])]
    print(f"{len(rows)} regions, {sum(int(r['bytes']) for r in rows) / 1e6:.0f} MB, {sum(int(r['files']) for r in rows)} files; "
          f"the largest is {max((int(r['bytes']) for r in rows), default=0) / 1e6:.1f} MB")
    if low:
        print("stopped: little free space; run it again to carry on")
    if bad or low:
        sys.exit(f"not made: {', '.join(bad) or 'the rest'}")


def land(a):
    """The land files of the world."""
    sources, split = a.sources or os.path.join(a.work, "sources"), os.path.join(a.work, "split-land")
    packs, report = os.path.join(a.work, "packs", "land"), os.path.join(a.work, "report-land.csv")
    a.heights = a.heights or os.path.join(a.work, "heights", "sources15")
    os.makedirs(packs, exist_ok=True)
    world = sorted({f.split(".")[0] for folder in (sources, split) if os.path.isdir(folder) for f in os.listdir(folder)
                    if re.fullmatch(r"world-\d{6}(\.land\.osm\.pbf)?", f)})
    if len(world) > 1:
        sys.exit(f"files of the whole world of more than one day: {', '.join(world)}")
    here = sort_sources(a, sources, split, "land", "split_land_sources.py", world)
    tiles = sorted((f.name, f.stat().st_size) for f in os.scandir(a.heights) if f.name.endswith(".tif"))
    if len(tiles) != 288 and not a.partial:
        sys.exit(f"{a.heights}: {len(tiles)} of NOAA's 288 height tiles")
    keep_stamp(os.path.join(a.work, "stamp-land.json"),
               {"sources": here, "heights": hashlib.sha256(json.dumps(tiles).encode()).hexdigest(),
                "made by": digest([*(os.path.join(HERE, script) for script in LAND_SCRIPTS), a.shore])}, [packs, "report-land.csv"])
    days = {m[1] for n in here for m in [re.search(r"-(\d{6})$", n)] if m}
    a.day = "20{}{}-{}{}-{}{}".format(*days.pop()) if len(days) == 1 else None
    make_all(a, sorted(a.only or dry(a.shore)), split_files(split, here), build_land, packs, report, LAND_COLUMNS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--work", default=os.path.expanduser("~/Library/Caches/Fernlet/map-build")); ap.add_argument("--check")
    ap.add_argument("--sources"); ap.add_argument("--only", default=""); ap.add_argument("--partial", action="store_true")
    ap.add_argument("--shore", default=os.path.join(WORLD, "WorldShore.pack"))
    ap.add_argument("--atlas", default=os.path.join(WORLD, "WorldAtlas.pack"))
    ap.add_argument("--land", action="store_true"); ap.add_argument("--heights")
    a = ap.parse_args()
    a.only = [region_name(*corner(name)) for name in a.only.split(",") if name]
    if not a.check:
        ap.error("--check is needed: the app's own reader opens every file")
    a.check = os.path.abspath(a.check)
    if a.land:
        return land(a)
    sources, split = a.sources or os.path.join(a.work, "sources"), os.path.join(a.work, "split")
    packs, report = os.path.join(a.work, "packs", "world"), os.path.join(a.work, "report.csv")
    os.makedirs(packs, exist_ok=True)

    here = sort_sources(a, sources, split, "kept", "split_sources.py")
    stamp = {"sources": here, "made by": digest([os.path.join(HERE, "build_world_region.py"), os.path.join(HERE, "region_roads.py"),
                                                 os.path.join(HERE, "split_sources.py"), os.path.join(HERE, "river_sizes.py"), a.shore, a.atlas])}
    keep_stamp(os.path.join(a.work, "stamp.json"), stamp, [packs, "rivers.tsv", "report.csv"])

    a.ground = ground(a.shore)
    files = split_files(split, here)
    a.sizes = river_table(os.path.join(a.work, "rivers.tsv"), files)
    names = sorted(a.only or a.ground | set(files))
    make_all(a, names, files, build, packs, report, COLUMNS)


if __name__ == "__main__":
    main()
