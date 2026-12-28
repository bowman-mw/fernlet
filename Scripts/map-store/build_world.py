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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--work", default=os.path.expanduser("~/Library/Caches/Fernlet/map-build")); ap.add_argument("--check", required=True)
    ap.add_argument("--sources"); ap.add_argument("--only", default=""); ap.add_argument("--partial", action="store_true")
    ap.add_argument("--shore", default=os.path.join(WORLD, "WorldShore.pack"))
    ap.add_argument("--atlas", default=os.path.join(WORLD, "WorldAtlas.pack"))
    a = ap.parse_args()
    a.check = os.path.abspath(a.check)
    sources, split = a.sources or os.path.join(a.work, "sources"), os.path.join(a.work, "split")
    packs, report = os.path.join(a.work, "packs", "world"), os.path.join(a.work, "report.csv")
    os.makedirs(split, exist_ok=True); os.makedirs(packs, exist_ok=True)

    with open(os.path.join(HERE, "map-sources.md5")) as fh:
        wanted = [line.split()[1].split(".")[0] for line in fh if line.strip()]
    here = [n for n in wanted if os.path.exists(os.path.join(sources, n + ".kept.osm.pbf")) or os.path.isdir(os.path.join(split, n))]
    if here != wanted and not a.partial:
        sys.exit(f"missing continents: {', '.join(sorted(set(wanted) - set(here)))}")
    for n in here:
        if not os.path.isdir(os.path.join(split, n)):
            if free(a.work) < KEEP_FREE + 2 * os.path.getsize(os.path.join(sources, n + ".kept.osm.pbf")):
                sys.exit(f"{n}: too little free space to sort it")
            with heavy_lock():
                subprocess.run([sys.executable, os.path.join(HERE, "split_sources.py"), "--out", split,
                                "--source", os.path.join(sources, n + ".kept.osm.pbf")], check=True)
            time.sleep(REST_SECONDS)

    stamp = {"sources": here, "made by": digest([os.path.join(HERE, "build_world_region.py"), os.path.join(HERE, "region_roads.py"),
                                                 os.path.join(HERE, "split_sources.py"), os.path.join(HERE, "river_sizes.py"), a.shore, a.atlas])}
    stamp_path = os.path.join(a.work, "stamp.json")
    if os.path.exists(stamp_path):
        with open(stamp_path) as fh:
            if json.load(fh) != stamp:
                sys.exit(f"{packs} was made from other sources or by other scripts. Move it, rivers.tsv, report.csv and stamp.json away to start again.")
    with open(stamp_path, "w") as fh:
        json.dump(stamp, fh)

    a.ground = ground(a.shore)
    files = {}
    for n in here:
        for f in os.scandir(os.path.join(split, n)):
            files.setdefault(f.name.split(".")[0], []).append(f.path)
    a.sizes = river_table(os.path.join(a.work, "rivers.tsv"), files)
    names = sorted(a.only.split(",") if a.only else a.ground | set(files))
    done = {}
    if os.path.exists(report):
        with open(report) as fh:
            done = {r["region"]: r for r in csv.DictReader(fh)}
    todo = [n for n in names if n not in done]
    weight = {n: sum(map(os.path.getsize, files.get(n, []))) for n in todo}
    todo.sort(key=weight.get, reverse=True)
    print(f"{len(names)} regions, {len(todo)} to make, {sum(weight.values()) / 1e9:.2f} GB to read", flush=True)

    fresh = not os.path.exists(report)
    bad, began = [], time.time()
    with open(report, "a", newline="") as fh, ThreadPoolExecutor(JOBS) as pool:
        out = csv.DictWriter(fh, COLUMNS, extrasaction="ignore")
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
                        running[pool.submit(build, nxt, files.get(nxt, []), a, packs)] = nxt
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
                        todo.clear(); bad.append("(stopped: little free space)")
            print(f"{len(todo)} left, {(time.time() - began) / 60:.0f} min", flush=True)
            time.sleep(REST_SECONDS)

    with open(report) as fh:
        rows = [r for r in csv.DictReader(fh) if int(r["files"])]
    print(f"{len(rows)} regions, {sum(int(r['bytes']) for r in rows) / 1e6:.0f} MB, {sum(int(r['files']) for r in rows)} files; "
          f"the largest is {max((int(r['bytes']) for r in rows), default=0) / 1e6:.1f} MB")
    if bad:
        sys.exit(f"not made: {', '.join(bad)}")


if __name__ == "__main__":
    main()
