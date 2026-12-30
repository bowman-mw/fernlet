#!/usr/bin/env python3
"""Build every square of the watch's topographic map, grouped for build_edition.py --topo. Stop it at any time and run it again.

    1. Scripts/map-store/check-maps.sh CHECK                       the app's own reader, as a program for this Mac
    2. Scripts/map-store/build_topo_world.py plan  --tiers T --groups G [--day 261227]            what it would take
    3. Scripts/map-store/build_topo_world.py build --tiers T --groups G --day 261227 --check CHECK

T is world-tiers.npy and G is world-groups.json, both from Scripts/topo-pack/tune_world_tiers.py. Ask the owner before step 3:
it downloads about 84 GB from Geofabrik and hundreds of GB of heights. `plan` asks the servers for sizes and downloads
nothing else but the small lists it keeps in WORK/ref.

--work defaults to ~/Library/Caches/Fernlet/topo-build. What happens there, several things at once:
    raw/      Geofabrik's files of one day (world-sources.txt), checked against their md5, filtered, sorted, deleted
    split/    what each square needs of each file (split_topo_sources.py), deleted when the square is built
    border/   parks, woods and lakes that a file has only a part of, until the neighbour's file brings the rest
    heights/  each square's heights, read straight out of the hosts' files: only the blocks its cells lie in
    squares/  built squares until their group is whole
    packs/topo/  the groups, ready for build_edition.py
    sources.csv, squares.csv, groups.csv: a row for each when it is done. That is all a new run needs to know.
A square is built when every file that covers it is sorted, and every file that may hold the rest of an area cut by a border
in it, by a process of its own; the reference reader compares every
cell with what was packed, and the app's reader (CHECK) must decode the same from it. A group is opened by both again.
A group whose squares came out too large for 32 files is halved, by the world count's own rule.

Heights: USGS inside the United States where it has the whole square, else Copernicus GLO-30, else (Armenia, Azerbaijan)
GLO-90, and there a full cell is stored small, because GLO-90 has no more detail than that.

--land also writes land/<name>-<day>.land.osm.pbf with the tags of fetch_map_sources.py --land, from the same download.
--only n076w216-04,... builds those groups alone, --squares n38w108,... those squares, --sources FILE uses another list of
Geofabrik files, --partial leaves out what those files do not cover. For a trial; give it a --work of its own.
A run stops cleanly on Ctrl-C, on a WORK/stop file, and when less than KEEP_FREE is left and nothing under way would give
any back. It takes the Mac's one-heavy-job lock only while it sorts or builds, a few minutes at a time.
"""
import argparse, csv, fcntl, glob, hashlib, http.client, json, math, os, queue, re, shutil, signal, site, socket, struct, subprocess, sys, threading, time
from concurrent.futures import FIRST_COMPLETED, ThreadPoolExecutor, wait
from contextlib import contextmanager

sys.path.append(site.getusersitepackages())
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "../topo-pack")]
import build_topo_square as topo  # noqa: E402
import read_topo_square as reader  # noqa: E402
import split_topo_sources as split  # noqa: E402
import fetch_trail_sources as geofabrik  # noqa: E402
from fetch_map_sources import KEEP_LAND  # noqa: E402

LOCK = os.path.expanduser(os.environ.get("HEAVY_JOB_LOCK", "~/Library/Caches/heavy-job.lock"))    # another file only for a tiny trial
AGENT = "map-build-script/1.0"
GLO30 = "https://copernicus-dem-30m.s3.amazonaws.com"
GLO90 = "https://copernicus-dem-90m.s3.amazonaws.com"
USGS = "https://prd-tnm.s3.amazonaws.com"
USGS_FOLDER = "StagedProducts/Elevation/1/TIFF/current/"
KEEP_FREE = 15_300_000_000
SORTED_SHARE = 0.9              # room set aside for a file's filtered and sorted copies, as a share of the file
FILE_LANES, HEIGHT_LANES = 2, 4
WAITING_FILES = 40              # downloaded files that may wait for the lock; the room on the disk is what mostly limits them
HEIGHTS_AHEAD = 4000            # squares whose heights may lie ready, 1.2 MB each
JOBS = 7
INPUT_AT_ONCE = 60 << 20        # sorted source being read at one time; Python needs many times this in memory
BATCH_BYTES, BATCH_SQUARES = 4 << 20, 12
HOLD_SECONDS, REST_SECONDS = 180, 5
STALLED = 1200                  # seconds in which nothing moves because the disk has no room for the next file
MOST_MISSING = 0.002            # the share of a square's heights the USGS may lack before Copernicus is used instead
SCRIPTS = ["build_topo_square.py", "read_topo_square.py", "split_topo_sources.py"]
SOURCE_COLUMNS = ["source", "bytes", "md5", "squares", "sorted_bytes", "land_bytes", "minutes"]
SQUARE_COLUMNS = ["square", "south", "west", "source", "bytes", "estimate", "small", "full", "made_small", "routes", "heights_bytes",
                  "lines_bytes", "missing", "height_input", "input_bytes", "seconds", "decoded"]
GROUP_COLUMNS = ["group", "south", "west", "side", "squares", "bytes", "files", "estimate"]
stop = threading.Event()


def say(text):
    print(time.strftime("%d %H:%M:%S"), text, flush=True)


@contextmanager
def heavy_lock():
    """The lock `lockf -k` takes. A thread waits in the queue for it, as lockf does: only asking now and then would let every
    other job that waits go first, for as long as there is one."""
    fd, held = os.open(LOCK, os.O_RDWR | os.O_CREAT, 0o644), threading.Event()
    threading.Thread(target=lambda: (fcntl.flock(fd, fcntl.LOCK_EX), held.set()), daemon=True).start()
    while not held.wait(1):
        if stop.is_set():
            break                           # the thread ends with this process, and what it holds with it
    try:
        yield
    finally:
        if held.is_set():
            fcntl.flock(fd, fcntl.LOCK_UN); os.close(fd)


def free(path):
    return shutil.disk_usage(path).free


def corner(name):
    m = re.fullmatch(r"([ns])(\d+)([ew])(\d+)", name)
    return int(m[2]) * (1 if m[1] == "n" else -1), int(m[4]) * (1 if m[3] == "e" else -1)


def group_name(south, west, side):
    s, w = south * 2, west * 2
    return f"{'n' if s >= 0 else 's'}{abs(s):03d}{'e' if w >= 0 else 'w'}{abs(w):03d}-{side * 2:02d}"


# ---------------------------------------------------------------------------------------------------------
# What is where: the lists in WORK/ref.


def curl(url, path):
    subprocess.run(["curl", "-fsSL", "-A", AGENT, "--retry", "5", "--retry-delay", "3", "--max-time", "300", "-o", path + ".partial", url], check=True)
    os.replace(path + ".partial", path)


def references(ref):
    """Geofabrik's extents and the three hosts' lists of height files, each asked for once."""
    os.makedirs(ref, exist_ok=True)
    at = lambda name: os.path.join(ref, name)
    for name, url in (("extents.json", geofabrik.SITE + "index-v1.json"), ("glo30.txt", GLO30 + "/tileList.txt"), ("glo90.txt", GLO90 + "/tileList.txt")):
        if not os.path.exists(at(name)):
            curl(url, at(name))
    if not os.path.exists(at("usgs.txt")):
        found, token = [], ""
        for _ in range(100):
            curl(f"{USGS}/?list-type=2&prefix={USGS_FOLDER}&delimiter=/" + (f"&continuation-token={token}" if token else ""), at("page.xml"))
            with open(at("page.xml")) as fh:
                page = fh.read()
            found += re.findall(r"/current/([ns]\d+[ew]\d+)/<", page)
            more = re.search(r"<NextContinuationToken>([^<]+)", page)
            if not more:
                break
            token = more[1].replace("+", "%2B").replace("/", "%2F").replace("=", "%3D")
        os.remove(at("page.xml"))
        with open(at("usgs.txt"), "w") as fh:
            fh.write("\n".join(sorted(set(found))) + "\n")


def height_files(ref):
    """{source: the squares it has a file for}, by south-west corner. Every file covers exactly one whole square."""
    out = {}
    for source, pattern in (("glo30", r"([NS])(\d+)_00_([EW])(\d+)_00_DEM"), ("glo90", r"([NS])(\d+)_00_([EW])(\d+)_00_DEM"), ("usgs", r"([ns])(\d+)([ew])(\d+)")):
        with open(os.path.join(ref, source + ".txt")) as fh:
            corners = [(int(b) * (1 if a in "Nn" else -1), int(d) * (1 if c in "Ee" else -1)) for a, b, c, d in re.findall(pattern, fh.read())]
        out[source] = {(s - 1, w) for s, w in corners} if source == "usgs" else set(corners)      # the USGS names the north-west corner
    return out


def height_url(source, south, west):
    if source == "usgs":
        name = topo.square_name(south + 1, west)
        return f"{USGS}/{USGS_FOLDER}{name}/USGS_1_{name}.tif"
    place = f"{'N' if south >= 0 else 'S'}{abs(south):02d}_00_{'E' if west >= 0 else 'W'}{abs(west):03d}_00"
    host, arc = (GLO30, 10) if source == "glo30" else (GLO90, 30)
    return f"{host}/Copernicus_DSM_COG_{arc}_{place}_DEM/Copernicus_DSM_COG_{arc}_{place}_DEM.tif"


def choices(files, south, west):
    """The height sources to try for a square, best first."""
    return [s for s in ("usgs", "glo30", "glo90") if (south, west) in files[s]][:2]


def coverage(names, ref, tiers):
    """{square: the files of `names` that cover a cell of it that has a tier}. Extents are drawn on the 0.1-degree cells."""
    from PIL import Image, ImageDraw
    with open(os.path.join(ref, "extents.json")) as fh:
        shapes = {f["properties"]["urls"]["pbf"].split("geofabrik.de/")[1]: f["geometry"]["coordinates"] for f in json.load(fh)["features"]}
    out = {}
    for name in names:
        short = name.split("/")[-1]
        polygons = shapes.get(f"{name}/{short}-latest.osm.pbf") or shapes.get(f"{name}-latest.osm.pbf")
        if polygons is None:
            sys.exit(f"{name}: Geofabrik's list has no extent for it")
        page = Image.new("1", (3600, 1800))
        pen = ImageDraw.Draw(page)
        for polygon in polygons:
            pen.polygon([((x + 180) * 10, (90 - y) * 10) for x, y in polygon[0]], fill=1, outline=1)
        for r, c in np.argwhere((np.asarray(page) & (tiers > 0)).reshape(180, 10, 360, 10).any(axis=(1, 3))):
            out.setdefault((89 - int(r), int(c) - 180), []).append(name)
    return out


# ---------------------------------------------------------------------------------------------------------
# The world, and what is done of it.


class Table:
    """A CSV with a row for each thing done; a row is on disk before anything that led to it is deleted."""

    def __init__(self, path, columns):
        self.path, self.columns, self.guard, self.rows = path, columns, threading.Lock(), {}
        if os.path.exists(path):
            with open(path, newline="") as fh:
                self.rows = {r[columns[0]]: r for r in csv.DictReader(fh) if r[columns[-1]] is not None}
        else:
            with open(path, "w", newline="") as fh:
                csv.writer(fh).writerow(columns)

    def add(self, row):
        with self.guard:
            with open(self.path, "a", newline="") as fh:
                csv.DictWriter(fh, self.columns, extrasaction="ignore").writerow(row)
                fh.flush(); os.fsync(fh.fileno())
            self.rows[row[self.columns[0]]] = {k: str(row.get(k, "")) for k in self.columns}


class World:
    def __init__(self, a):
        self.work, self.day, self.tiers_path = a.work, a.day, os.path.abspath(a.tiers)
        self.tiers = np.load(a.tiers)
        with open(a.groups) as fh:
            self.groups = {group_name(s, w, n): (s, w, n, b) for s, w, n, b in json.load(fh)["groups"]}
        ref = os.path.join(a.work, "ref")
        references(ref)
        self.files = height_files(ref)
        with open(a.sources) as fh:
            self.names = [line.strip().replace("-latest.osm.pbf", "") for line in fh if line.strip()]
        shorts = [n.split("/")[-1] for n in self.names]
        if len(set(shorts)) != len(shorts):
            sys.exit("two files of --sources have one name")
        has = (self.tiers > 0).reshape(180, 10, 360, 10).any(axis=(1, 3))
        self.squares = {(89 - int(r), int(c) - 180) for r, c in np.argwhere(has)}
        self.covered = coverage(self.names, ref, self.tiers)
        home = {}
        for name, (s, w, n, _) in self.groups.items():
            home.update(((south, west), name) for south in range(s, s + n) for west in range(w, w + n) if (south, west) in self.squares)
        self.home = home
        if set(home) != self.squares:
            sys.exit(f"{len(self.squares - set(home))} squares with a tier are in no group: --tiers and --groups are not one pair")
        if a.only:
            wanted = {n for n in a.only.split(",") if n}
            if wanted - set(self.groups):
                sys.exit(f"no such group: {', '.join(sorted(wanted - set(self.groups)))}")
            self.squares = {q for q in self.squares if home[q] in wanted}
        if a.squares:
            self.squares &= {corner(n) for n in a.squares.split(",")}
        bare = self.squares - set(self.covered)
        if bare and not a.partial:
            sys.exit(f"{len(bare)} squares are in no file of --sources: {sorted(bare)[:10]}")
        self.squares -= bare
        self.needed = [n for n in self.names if any(n in self.covered[q] for q in self.squares)]

    def cells(self, square):
        """A square's tiers as they are stored, how many full cells its heights make small, and its height sources."""
        tiers, sources = topo.square_tiers(self.tiers, *square), choices(self.files, *square)
        if sources == ["glo90"]:
            return [min(t, 1) for t in tiers], tiers.count(2), sources
        return tiers, 0, sources


# ---------------------------------------------------------------------------------------------------------
# Heights.


lines = threading.local()       # each thread's open connections, by host


def ask(url, first, last, mark=None):
    """Bytes `first` to `last` of a file, and its entity tag. With `mark` the file must still be the one that had that tag."""
    host, path = re.fullmatch(r"https://([^/]+)(/.*)", url).groups()
    held = lines.__dict__.setdefault("held", {})
    for attempt in range(6):
        try:
            if host not in held:
                held[host] = http.client.HTTPSConnection(host, timeout=60)
            held[host].request("GET", path, headers={"Range": f"bytes={first}-{last}", "User-Agent": AGENT, **({"If-Match": mark} if mark else {})})
            answer = held[host].getresponse()
            data = answer.read()
            size = int((answer.getheader("Content-Range") or "/0").split("/")[1])
            if answer.status == 206 and len(data) == min(last + 1, size) - first:
                return data, answer.getheader("ETag")
            why = f"answer {answer.status}, {len(data)} bytes"
            if answer.status in (403, 404, 412):
                raise RuntimeError(f"{url}: {why}")
        except (OSError, http.client.HTTPException) as error:
            why = f"{type(error).__name__} {error}"
        if host in held:
            held.pop(host).close()
        if attempt == 5 or stop.wait(3 * 2 ** attempt):
            break
    raise RuntimeError(f"{url}: {why}")


def first_directory(head):
    """The tags of a little-endian TIFF's first directory (its full-size picture) from the file's first bytes, or None when
    they end too soon. Each tag's numbers as a list."""
    if head[:4] != b"II*\0":
        raise ValueError("not a plain little-endian TIFF")
    at = struct.unpack_from("<I", head, 4)[0]
    kinds, tags = {3: ("H", 2), 4: ("I", 4)}, {}
    if at + 2 > len(head) or at + 2 + 12 * struct.unpack_from("<H", head, at)[0] > len(head):
        return None
    for n in range(struct.unpack_from("<H", head, at)[0]):
        tag, kind, count, _ = struct.unpack_from("<HHII", head, at + 2 + 12 * n)
        if kind in kinds:
            letter, size = kinds[kind]
            place = at + 10 + 12 * n if count * size <= 4 else struct.unpack_from("<I", head, at + 10 + 12 * n)[0]
            if place + count * size > len(head):
                return None
            tags[tag] = list(struct.unpack_from(f"<{count}{letter}", head, place))
    return tags


def stored_blocks(source, square, tiers):
    """A height file's address, first bytes and tag, and the (offset, length) of the blocks that hold the square's cells
    with a tier, with the sum of all its blocks. Every file starts on the square's north-west corner, the USGS's six samples before."""
    url, more = height_url(source, *square), 32768
    head, mark = ask(url, 0, more - 1)
    while first_directory(head) is None:
        if more > 4_000_000:
            raise ValueError(f"{url}: no directory in its first bytes")
        more *= 4
        head, mark = ask(url, 0, more - 1)
    tags = first_directory(head)
    wide, tall, side = tags[256][0], tags[257][0], tags[322][0]
    if tags[323][0] != side:
        raise ValueError(f"{url}: blocks that are not square")
    edge, across, down = (6 if source == "usgs" else 0), -(-wide // side), -(-tall // side)
    per_degree = (wide - 2 * edge, tall - 2 * edge)
    # A sample more on each side: between two samples, a height needs both.
    span = lambda n, whole, limit: range(max(edge + n * whole // 10 - 1, 0) // side, min(edge + -(-(n + 1) * whole // 10) + 1, limit - 1) // side + 1)
    wanted = sorted({y * across + x for k in range(100) if tiers[k] for y in span(k // 10, per_degree[1], tall) for x in span(k % 10, per_degree[0], wide)})
    if len(tags[324]) != across * down:
        raise ValueError(f"{url}: a list of blocks of the wrong length")
    return url, head, mark, [(tags[324][n], tags[325][n]) for n in wanted if tags[325][n]], sum(tags[325])


def read_heights(source, square, tiers, folder):
    """The square's 3600 x 3600 heights, only where `tiers` has a cell, and the share of those the source lacks. The blocks
    are laid into a file with holes, at their own places, and read from there."""
    import rasterio
    url, head, mark, blocks, _ = stored_blocks(source, square, tiers)
    path = os.path.join(folder, topo.square_name(*square) + ".tif")
    runs = []
    for at, length in sorted(blocks):       # blocks that follow each other come in one piece, of at most 16 MB
        if runs and at - sum(runs[-1]) in range(0, 65) and at + length - runs[-1][0] < 16 << 20:
            runs[-1][1] = at + length - runs[-1][0]
        else:
            runs.append([at, length])
    try:
        with open(path, "wb") as fh:
            fh.write(head)
            for at, length in runs:
                fh.seek(at)
                fh.write(ask(url, at, at + length - 1, mark)[0])
        out, cells = np.full((topo.ARC, topo.ARC), np.nan, np.float32), [k for k in range(100) if tiers[k]]
        with rasterio.open(path) as src:
            topo.tile_into(out, src, *square, cells=cells)
    finally:
        if os.path.exists(path):
            os.remove(path)
    lost = sum(int(np.isnan(out[k // 10 * 360:k // 10 * 360 + 360, k % 10 * 360:k % 10 * 360 + 360]).sum()) for k in cells)
    return out, lost / (len(cells) * 360 * 360), len(head) + sum(length for _, length in runs)


def fetch_heights(square, tiers, sources, path):
    """Reads one square's heights from the best of `sources` that has them and leaves its cells' grids at `path`."""
    fetched = 0
    for n, source in enumerate(sources):
        dem, missing, size = read_heights(source, square, tiers, os.path.dirname(path))
        fetched += size
        if missing <= MOST_MISSING or n + 1 == len(sources) or sources[n + 1] == "glo90":
            break
    if not sources:
        dem, missing, source = np.full((topo.ARC, topo.ARC), np.nan, np.float32), 1.0, "glo30"      # an islet no source has: level at 0
    grids = {f"c{k}": z.astype(np.int16) for k, z in topo.cell_heights(dem, tiers).items()}
    with open(path + ".partial", "wb") as fh:
        np.savez(fh, source=source, missing=missing, fetched=fetched, tiers=np.asarray(tiers, np.uint8), **grids)
    os.replace(path + ".partial", path)


def serve_heights(a):
    """A process that fetches the heights its standard input asks for, a line of JSON each, and answers each with "" or why
    not. The driver runs one a lane and never loads rasterio itself: its PROJ breaks every process started after it."""
    for line in sys.stdin:
        name, tiers, sources = json.loads(line)
        try:
            fetch_heights(corner(name), tiers, sources, os.path.join(a.work, "heights", name + ".npz"))
            print(json.dumps(""), flush=True)
        except Exception as why:            # noqa: BLE001 - rasterio has many of its own; one square is given up, not the lane
            print(json.dumps(f"{type(why).__name__}: {why}"), flush=True)


# ---------------------------------------------------------------------------------------------------------
# One process: some squares, built and opened by both readers.


def put_sorted(builder, routes, feature):
    """Puts one feature of split_topo_sources.read_square() into the builder, and what its routes are into `routes`."""
    kind, title, height, marks, shapes = feature
    routes.update((m[0], m[1:]) for m in marks)
    pairs = lambda points: [tuple(p) for p in points]       # noqa: E731
    if kind == topo.PEAK:
        shapes = pairs(shapes)
    elif kind in reader.AREAS:
        shapes = [[pairs(ring) for ring in rings] for rings in shapes]
    else:
        shapes = [pairs(points) for points in shapes]
    builder.put(kind, title, height, [m[0] for m in marks], shapes)


def make(a):
    """Builds the squares named in a.names; prints a JSON row for each, or its name and what went wrong."""
    for name in a.names.split(","):
        began, square = time.time(), corner(name)
        inputs = sorted(glob.glob(os.path.join(a.work, "split", "*", name + ".gz")))
        try:
            with np.load(os.path.join(a.work, "heights", name + ".npz")) as z:
                source, missing, fetched, tiers = str(z["source"]), float(z["missing"]), int(z["fetched"]), z["tiers"].tolist()
                heights = {k: z[f"c{k}"] for k in range(100) if tiers[k]}
            builder, routes = topo.Builder(*square, tiers), {}
            for feature in split.read_square(p for p in inputs if ".partial" not in p):
                put_sorted(builder, routes, feature)
            out = os.path.join(a.work, "squares")
            row = topo.write_square(builder, heights, source, a.day, routes, out, heights_missing=round(missing, 5))
            read = subprocess.run([a.check, "topo", os.path.join(out, name + ".fwt")], capture_output=True, text=True)
            if read.returncode or f"decoded sha256 {row['decoded']}\n" not in read.stdout:
                raise RuntimeError(f"the app's reader reads something else: {(read.stdout + read.stderr)[-500:]}")
            os.remove(os.path.join(out, name + ".report.json"))
            row.pop("cells")
            print(json.dumps({**row, "square": name, "missing": round(missing, 5), "height_input": fetched, "input_bytes": sum(map(os.path.getsize, inputs)),
                              "seconds": round(time.time() - began, 1)}), flush=True)
        except (RuntimeError, ValueError, OSError, KeyError) as why:
            print(json.dumps({"square": name, "failed": f"{type(why).__name__}: {why}"}), flush=True)


# ---------------------------------------------------------------------------------------------------------
# The run.


class Run:
    def __init__(self, a, world):
        self.a, self.world, self.work = a, world, a.work
        for name in ("raw", "split", "heights", "squares", "packs/topo", "land", "border"):
            os.makedirs(os.path.join(a.work, name), exist_ok=True)
        table = lambda name, columns: Table(os.path.join(a.work, name + ".csv"), columns)
        self.sources, self.built, self.packed = table("sources", SOURCE_COLUMNS), table("squares", SQUARE_COLUMNS), table("groups", GROUP_COLUMNS)
        self.state, self.room, self.bad, self.tried = threading.Lock(), {}, {}, set()
        self.to_sort, self.kills = queue.Queue(), 0
        in_pack = {n for n, r in self.built.rows.items() if self.pack_of(corner(n))}
        self.done = {n for n in self.built.rows if n in in_pack or os.path.exists(self.at("squares", n + ".fwt"))}
        self.todo = {topo.square_name(*q): q for q in world.squares if topo.square_name(*q) not in self.done}
        self.heights = {f[:-4] for f in os.listdir(self.at("heights")) if f.endswith(".npz")}
        self.sorted = {n for n in world.names if n in self.sources.rows}
        needed = {n for q in self.todo.values() for n in world.covered[q]}
        lost = [n for n in needed & self.sorted if not os.path.isdir(self.at("split", n.split("/")[-1]))]
        if lost:
            sys.exit(f"sorted, but gone from split: {', '.join(lost)}. Take their rows out of sources.csv to fetch them again")
        self.fetch = [n for n in world.names if n in needed - self.sorted]
        self.began, self.short, self.moved = time.time(), 0, (None, time.time())
        self.cuts, self.joined, self.let_go, self.waiting = {}, set(), set(), set()
        if os.path.exists(self.at("border", "joined.json")):
            with open(self.at("border", "joined.json")) as fh:
                self.joined = set(json.load(fh))
        for name in sorted(self.sorted):
            self.take_cuts(name)
        self.find_waiting()

    def at(self, *parts):
        return os.path.join(self.work, *parts)

    def pack_of(self, square):
        """Whether a finished group holds the square."""
        for row in self.packed.rows.values():
            s, w, n = int(row["south"]), int(row["west"]), int(row["side"])
            if s <= square[0] < s + n and w <= square[1] < w + n:
                return True
        return False

    # Areas that a border cuts: a square one lies in waits for the files that may hold the rest.

    def take_cuts(self, name):
        path = self.at("border", name.split("/")[-1] + ".json")
        if not os.path.exists(path):
            return                          # sorted, and its squares all built, before anything was kept of it
        with open(path) as fh:
            for ident, cut in json.load(fh).items():
                old = self.cuts.setdefault(ident, {"missing": set(cut["missing"]), "box": cut["box"], "files": []})
                old["missing"] &= set(cut["missing"])
                old["box"] = [min(p) for p in zip(old["box"][:2], cut["box"][:2])] + [max(p) for p in zip(old["box"][2:], cut["box"][2:])]
                old["files"].append(name.split("/")[-1])

    def find_waiting(self):
        """Which squares wait: those in the box of a cut area while a file that covers a square in or beside it is to come."""
        coming, waiting = {n for n in self.fetch if n not in self.sorted}, set()
        near = {q for q, names in self.world.covered.items() if not coming.isdisjoint(names)}
        for ident, cut in self.cuts.items():
            if ident in self.joined or ident in self.let_go:
                continue
            west, south, east, north = (v // topo.DEGREE for v in cut["box"])
            if any((s, w) in near for s in range(south - 1, north + 2) for w in range(west - 1, east + 2)):
                waiting.update(topo.square_name(s, w) for s in range(south, north + 1) for w in range(west, east + 1))
        self.waiting = waiting

    def join_cuts(self):
        """Puts together the cut areas of which every way has come, and sorts them as one more file."""
        whole = sorted(i for i, cut in self.cuts.items() if i not in self.joined and not cut["missing"])
        if whole:
            name = f"joined-{len(self.joined) + len(whole)}"
            files = sorted({f for i in whole for f in self.cuts[i]["files"]})
            ran = subprocess.run([sys.executable, "-I", os.path.join(HERE, "split_topo_sources.py"), "--join", " ".join(whole), "--source",
                                  *(self.at("border", f + ".osm.pbf") for f in files), "--name", name,
                                  "--tiers", self.world.tiers_path, "--out", self.at("split")], capture_output=True, text=True)
            if ran.returncode:
                raise RuntimeError(f"joining {len(whole)} areas: {ran.stderr[-1500:]}")
            self.joined.update(whole)
            with open(self.at("border", "joined.partial"), "w") as fh:
                json.dump(sorted(self.joined), fh)
            os.replace(self.at("border", "joined.partial"), self.at("border", "joined.json"))
            late = [f.name[:-3] for f in os.scandir(self.at("split", name)) if f.name[:-3] in self.done]
            self.drop_unwanted(name)
            say(f"{len(whole)} areas put together across borders" + (f"; too late for {', '.join(sorted(late))}" if late else ""))
        self.find_waiting()

    # Downloads: two lanes of files, four of heights. None of it holds the lock.

    def file_lane(self, todo):
        while not stop.is_set():
            try:
                name = todo.get_nowait()
            except queue.Empty:
                break
            began, dated = time.time(), f"{name}-{self.world.day}.osm.pbf"
            raw = self.at("raw", os.path.basename(dated))
            try:
                want = geofabrik.length(geofabrik.SITE + dated)
                if want is None:
                    raise RuntimeError("Geofabrik has no such file (any more)")
                if not self.wait_for_room(name, max(want - geofabrik.size(raw), 0), int(want * SORTED_SHARE)):
                    break
                for attempt in range(6):
                    if stop.is_set() or geofabrik.fetch(geofabrik.SITE + dated, raw, want):
                        break
                    if geofabrik.size(raw) >= want:
                        os.remove(raw)      # whole and wrong
                    stop.wait(20 * (attempt + 1))
                else:
                    raise RuntimeError("the download keeps failing")
                if stop.is_set():
                    break
                with self.state:
                    self.room[name] = int(want * SORTED_SHARE)
                say(f"{dated}: {want / 1e9:.2f} GB in {(time.time() - began) / 60:.1f} min")
                self.to_sort.put((name, raw, want, geofabrik.md5(raw), time.time() - began))
            except (RuntimeError, OSError) as why:
                self.once_more(name, why, todo, "download.geofabrik.de")

    def once_more(self, name, why, todo, host):
        """Puts a failed download back in its queue the first time, and whenever `host` could not be reached at all: a
        night without a network costs time, not squares. Else it is given up for this run."""
        away = False
        while not stop.is_set():
            try:
                socket.create_connection((host, 443), timeout=20).close()
                break
            except OSError:
                if not away:
                    say(f"{host} cannot be reached; waiting")
                away = True
                stop.wait(30)
        if stop.is_set():
            return
        if away or name not in self.tried:
            with self.state:
                self.tried.add(name); self.room.pop(name, None)
            todo.put(name)
        else:
            self.fail(name, why)

    def fail(self, name, why):
        say(f"FAILED {name}: {why}")
        with self.state:
            self.bad[name] = str(why)
            self.room.pop(name, None)

    def wait_for_room(self, name, coming, after):
        told = False
        while not stop.is_set():
            with self.state:
                if self.to_sort.qsize() < WAITING_FILES and free(self.work) - sum(self.room.values()) >= coming + after + KEEP_FREE:
                    self.room[name] = coming + after
                    self.short -= told
                    return True
            if not told and self.to_sort.qsize() < WAITING_FILES:
                say(f"{name}: waits for room"); told = True
                with self.state:
                    self.short += 1
            stop.wait(10)
        return False

    def height_lane(self, todo):
        helper = subprocess.Popen([sys.executable, "-I", os.path.abspath(__file__), "heights", "--work", self.work], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True, start_new_session=True)
        while not stop.is_set():
            if len(self.heights - self.waiting) >= HEIGHTS_AHEAD or free(self.work) < KEEP_FREE + 1_000_000_000:
                stop.wait(5)
                continue
            try:
                name = todo.get_nowait()
            except queue.Empty:
                break
            tiers, _, sources = self.world.cells(corner(name))
            helper.stdin.write(json.dumps([name, tiers, sources]) + "\n"); helper.stdin.flush()
            said = helper.stdout.readline()
            if said and not json.loads(said):
                with self.state:
                    self.heights.add(name)
            elif not stop.is_set():
                if not said:
                    if not stop.is_set():
                        self.killed(f"the process reading heights, at {name}", helper.wait())
                    self.fail(name, "heights: the helper ended")
                    break
                self.once_more(name, "heights: " + json.loads(said), todo, "prd-tnm.s3.amazonaws.com" if sources[:1] == ["usgs"] else "copernicus-dem-30m.s3.amazonaws.com")
        helper.stdin.close()

    # The heavy half, under the lock.

    def killed(self, what, code):
        """Says when a process was ended by a signal, and stops the run at the third: that is a fault of this Mac or of these
        scripts, and every square after it would only be marked as failed."""
        if code >= 0:
            return
        self.kills += 1
        say(f"CRASHED {what}: ended by {signal.Signals(-code).name}" + ("; that is the third, so the run stops" if self.kills == 3 else ""))
        if self.kills == 3:
            stop.set()

    def sort(self, name, raw, want, md5, seconds):
        """Filters one checked file, sorts it into squares and deletes it."""
        began, short = time.time(), name.split("/")[-1]
        filtered = self.at("raw", short + ".topo.osm.pbf")
        keep = lambda tags, path: subprocess.run(["osmium", "tags-filter", raw, *tags, "-f", "pbf,add_metadata=false", "-O", "-o", path, "--no-progress"], check=True)
        land = self.at("land", f"{short}-{self.world.day}.land.osm.pbf")
        if self.a.land and not os.path.exists(land):
            keep(KEEP_LAND, land + ".partial.osm.pbf")
            os.replace(land + ".partial.osm.pbf", land)
        keep(split.TAGS, filtered)
        ran = subprocess.run([sys.executable, "-I", os.path.join(HERE, "split_topo_sources.py"), "--source", filtered, "--name", short,
                              "--tiers", self.world.tiers_path, "--out", self.at("split"), "--border", self.at("border")], capture_output=True, text=True)
        if ran.returncode:
            self.killed(f"sorting {name}", ran.returncode)
            raise RuntimeError(f"sorting ended with {ran.returncode}: {ran.stderr[-1500:]}")
        made = [f.stat().st_size for f in os.scandir(self.at("split", short))]
        self.sources.add(dict(source=name, bytes=want, md5=md5, squares=len(made), sorted_bytes=sum(made),
                              land_bytes=geofabrik.size(land), minutes=round((seconds + time.time() - began) / 60, 1)))
        os.remove(raw); os.remove(filtered)
        with self.state:
            self.sorted.add(name); self.room.pop(name, None)
        self.drop_unwanted(short)
        self.take_cuts(name); self.join_cuts()
        say(f"{ran.stdout.strip()}, {sum(made) / 1e6:.0f} MB, {time.time() - began:.0f} s; {free(self.work) / 1e9:.0f} GB free")

    def drop_unwanted(self, short):
        """Deletes a sorted file's squares that no square still to be built wants: they lie outside this run."""
        for f in os.scandir(self.at("split", short)):
            if f.name[:-3] not in self.todo:
                os.remove(f.path)

    def ready(self):
        """Squares whose files are all sorted and whose heights are here, the largest input first."""
        out = []
        for name, square in self.todo.items():
            if name in self.heights and name not in self.bad and name not in self.waiting and self.sorted.issuperset(self.world.covered[square]):
                out.append((sum(geofabrik.size(self.at("split", n.split("/")[-1], name + ".gz")) for n in self.world.covered[square]), name))
        return sorted(out, reverse=True)

    def batches(self, ready):
        """Several small squares to a process, a large one alone."""
        out, batch, size = [], [], 0
        for weight, name in ready:
            if batch and (size + weight > BATCH_BYTES or len(batch) >= BATCH_SQUARES):
                out.append((size, batch)); batch, size = [], 0
            batch.append(name); size += weight
        return out + ([(size, batch)] if batch else [])

    def build_batch(self, names):
        ran = subprocess.run([sys.executable, "-I", os.path.abspath(__file__), "make", "--work", self.work, "--check", self.a.check,
                              "--day", f"20{self.world.day[:2]}-{self.world.day[2:4]}-{self.world.day[4:]}", "--names", ",".join(names)], capture_output=True, text=True)
        rows = [json.loads(line) for line in ran.stdout.splitlines() if line.startswith("{")]
        self.killed(f"the process building {', '.join(names)}", ran.returncode)
        for name in set(names) - {r["square"] for r in rows}:
            rows.append({"square": name, "failed": f"its process ended with {ran.returncode}: {ran.stderr[-800:]}"})
        for row in rows:
            name = row["square"]
            if "failed" in row:
                self.fail(name, row["failed"])
                continue
            square = self.todo[name]
            row["made_small"], row["estimate"] = self.world.cells(square)[1], round(self.estimate(square))
            self.built.add(row)
            with self.state:
                self.done.add(name); self.heights.discard(name); del self.todo[name]
            os.remove(self.at("heights", name + ".npz"))
            for path in glob.glob(self.at("split", "*", name + ".gz")):
                os.remove(path)

    def estimate(self, square):
        """The world count's estimate for one square, when its scripts' inputs are beside --tiers; else 0."""
        if not hasattr(self, "costs"):
            self.costs = square_estimates(self.world)
        return 0 if self.costs is None else float(self.costs[89 - square[0], square[1] + 180])

    def build_for_a_while(self, ready):
        todo, until, running = self.batches(ready), time.time() + HOLD_SECONDS, {}
        with ThreadPoolExecutor(JOBS) as pool:
            while running or (todo and time.time() < until and not stop.is_set()):
                while todo and time.time() < until and len(running) < JOBS and not stop.is_set():
                    room = INPUT_AT_ONCE - sum(running.values())
                    n = next((n for n, job in enumerate(todo) if job[0] <= room), None if running else 0)
                    if n is None:
                        break
                    size, names = todo.pop(n)
                    running[pool.submit(self.build_batch, names)] = size
                for job in wait(running, return_when=FIRST_COMPLETED)[0]:
                    del running[job]
                    job.result()

    def pack_groups(self):
        """Lays every group whose squares are all built into its file, halved when it is over 32 files."""
        members = {}
        for square in self.world.squares:
            members.setdefault(self.world.home[square], []).append(square)
        for name, squares in members.items():
            names = [topo.square_name(*q) for q in squares]
            if any(n not in self.done for n in names) or not os.path.exists(self.at("squares", names[0] + ".fwt")):
                continue
            south, west, side, _ = self.world.groups[name]
            data = {}
            for n, q in zip(names, squares):
                if os.path.exists(self.at("squares", n + ".fwt")):
                    with open(self.at("squares", n + ".fwt"), "rb") as fh:
                        data[q] = fh.read()
            blocks = [(south, west, side)]
            while blocks:
                s, w, n = blocks.pop()
                inside = sorted((q[0], q[1], d) for q, d in data.items() if s <= q[0] < s + n and w <= q[1] < w + n)
                size = reader.GROUP_HEAD + sum(reader.GROUP_ENTRY + len(d) for _, _, d in inside)
                if size > topo.PART * topo.MOST_PARTS and n > 1:
                    say(f"{group_name(s, w, n)}: {size / 1e6:.1f} MB is over {topo.MOST_PARTS} files, halved")
                    blocks += [(s + ds, w + dw, n // 2) for ds in (0, n // 2) for dw in (0, n // 2)]
                elif inside:
                    self.pack(s, w, n, inside)
            for n in names:
                if os.path.exists(self.at("squares", n + ".fwt")):
                    os.remove(self.at("squares", n + ".fwt"))

    def pack(self, south, west, side, squares):
        name = group_name(south, west, side)
        data, path = topo.pack_group(south, west, side, squares), self.at("packs", "topo", name + ".pack")
        wanted = []
        for entry in reader.read_group(data):
            row = self.built.rows[topo.square_name(entry[0], entry[1])]
            if reader.group_square(data, entry).data != dict(((s, w), d) for s, w, d in squares)[entry[:2]]:
                raise RuntimeError(f"{name}: a square does not come out as it went in")
            wanted.append(row["decoded"])
        with open(path + ".partial", "wb") as fh:
            fh.write(data)
        read = subprocess.run([self.a.check, "topo", path + ".partial"], capture_output=True, text=True)
        if read.returncode or re.findall(r"decoded sha256 (\w+)", read.stdout) != wanted:
            raise RuntimeError(f"{name}: the app's reader reads something else from the group: {read.stderr[-500:]}")
        os.replace(path + ".partial", path)
        self.packed.add(dict(group=name, south=south, west=west, side=side, squares=len(squares), bytes=len(data), files=-(-len(data) // topo.PART),
                             estimate=round(sum(self.estimate((s, w)) for s, w, _ in squares))))

    def tell(self, last=[None, set()]):         # noqa: B006 - what was said before
        """A line every few minutes, and one when a continent is finished."""
        left = {}
        for square in self.world.squares:
            part = self.world.covered[square][0].split("/")[0]
            left.setdefault(part, 0)
            left[part] += topo.square_name(*square) not in self.done
        for part, n in left.items():
            if n == 0 and part not in last[1]:
                last[1].add(part); say(f"FINISHED {part}: every square built and opened by both readers")
        now = (len(self.done), len(self.sorted), len(self.packed.rows))
        if now != last[0]:
            last[0] = now
            size = sum(int(r["bytes"]) for r in self.built.rows.values())
            say(f"{len(self.todo)} squares left of {len(self.world.squares)}, {size / 1e9:.2f} GB built; {len(self.fetch) - len(self.sorted & set(self.fetch))} files to sort, "
                f"{len(self.heights)} heights ready, {len(self.packed.rows)} groups, {free(self.work) / 1e9:.0f} GB free, {(time.time() - self.began) / 3600:.1f} h")

    def watch_stop_file(self):
        while not stop.wait(2):
            if os.path.exists(self.at("stop")):
                say("stopping: there is a stop file"); stop.set()

    def go(self):
        order = sorted(self.fetch, key=lambda n: n.count("/") == 0)
        files, heights = queue.Queue(), queue.Queue()
        for name in order:
            files.put(name)
        rank = {n: k for k, n in enumerate(order)}
        beside = lambda q: [(q[0] + n, q[1] + e) for n in (-1, 0, 1) for e in (-1, 0, 1)]
        last = lambda name: max(rank.get(n, -1) for q in beside(self.todo[name]) for n in self.world.covered.get(q, ()))
        for name in sorted(set(self.todo) - self.heights, key=last):       # in the order the files come
            heights.put(name)
        lanes = [threading.Thread(target=self.file_lane, args=(files,), daemon=True) for _ in range(min(FILE_LANES, len(order)))]
        if "rasterio" in sys.modules:
            raise RuntimeError("the driver has rasterio loaded, whose PROJ crashes every process started from here on")
        lanes += [threading.Thread(target=self.height_lane, args=(heights,), daemon=True) for _ in range(HEIGHT_LANES)]
        for lane in [*lanes, threading.Thread(target=self.watch_stop_file, daemon=True)]:
            lane.start()
        while not stop.is_set():
            self.pack_groups()
            ready = self.ready()
            if not self.to_sort.empty():
                job = self.to_sort.get()
                try:
                    with heavy_lock():
                        if not stop.is_set():
                            self.sort(*job)
                except (RuntimeError, OSError, subprocess.CalledProcessError) as why:
                    self.killed(f"osmium on {job[0]}", getattr(why, "returncode", 0))
                    self.fail(job[0], why)
            elif ready:
                with heavy_lock():
                    self.build_for_a_while(ready)
            elif not any(lane.is_alive() for lane in lanes):
                break                       # nothing is ready and nothing more is coming
            else:
                if free(self.work) < KEEP_FREE and not self.moving():
                    say(f"stopped: {free(self.work) / 1e9:.1f} GB free, and nothing here would free any"); stop.set()
                elif self.short and self.stalled():
                    self.make_room()
                stop.wait(REST_SECONDS)
                continue
            self.tell()
            stop.wait(REST_SECONDS if not self.to_sort.empty() or len(ready) > 50 else 1)
        for lane in lanes:
            lane.join(timeout=90)
        self.pack_groups()
        self.tell()
        return self.finish()

    def stalled(self):
        """Whether nothing has been downloaded, sorted or built for STALLED seconds."""
        now = (sum(f.stat().st_size for f in os.scandir(self.at("raw"))), len(self.heights), len(self.done), len(self.sorted))
        if now != self.moved[0]:
            self.moved = now, time.time()
        return time.time() - self.moved[1] > STALLED

    def make_room(self):
        """The next file has no room, and what would make some waits for that file: the cut areas are given up, or the run."""
        held = {i for i in self.cuts if i not in self.joined | self.let_go}
        if self.waiting and held:
            say(f"no room for the next file: {len(held)} areas cut by a border are no longer waited for: {' '.join(sorted(held))}")
            self.let_go |= held
            self.find_waiting()
        else:
            say(f"stopped: {free(self.work) / 1e9:.1f} GB free is too little for the next file"); stop.set()

    def moving(self):
        """Whether a download is still growing (its room was set aside before it began)."""
        now = sum(f.stat().st_size for f in os.scandir(self.at("raw")))
        moved, self.last_raw = now != getattr(self, "last_raw", None), now
        return moved

    def finish(self):
        rows, groups = list(self.built.rows.values()), list(self.packed.rows.values())
        total = lambda rows, key: sum(int(r[key]) for r in rows)
        say(f"{len(rows)} squares, {total(rows, 'bytes') / 1e6:.1f} MB (estimate {total(rows, 'estimate') / 1e6:.1f}); {len(groups)} groups, "
            f"{total(groups, 'files')} files of {topo.PART:,}, the largest {max((int(g['files']) for g in groups), default=0)}; all opened by both readers")
        for name, why in sorted(self.bad.items()):
            say(f"not done: {name}: {why[:300]}")
        apart = sorted(i for i in self.cuts if i not in self.joined)
        say(f"areas cut by a border: {len(self.joined)} put together, {len(apart)} not: {' '.join(apart[:200])}")
        if self.todo:
            say(f"{len(self.todo)} squares not built yet; run it again to carry on")
        return 1 if self.bad or self.todo else 0


def square_estimates(world):
    """Bytes per square as tune_world_tiers.py estimated them, or None when relief.npy and land.npy are not beside --tiers."""
    import tune_world_tiers as tune
    folder = os.path.dirname(world.tiers_path)
    if not all(os.path.exists(os.path.join(folder, n)) for n in ("cells.npz", "relief.npy", "land.npy", "highest.npy")):
        return None
    return tune.World(folder, None).sizes(world.tiers)[0].reshape(180, 10, 360, 10).sum(axis=(1, 3))


def stamp(world):
    """Stops when what is in --work was made from another day, other tiers or by other scripts."""
    h = hashlib.sha256()
    for path in [os.path.join(HERE, s) for s in SCRIPTS] + [world.tiers_path]:
        with open(path, "rb") as fh:
            h.update(fh.read())
    now, path = {"day": world.day, "made by": h.hexdigest()}, os.path.join(world.work, "stamp.json")
    if os.path.exists(path):
        with open(path) as fh:
            if json.load(fh) != now:
                sys.exit(f"{world.work} was made from another day's data, other tiers or by other scripts. Use a new --work, or move it away")
    with open(path, "w") as fh:
        json.dump(now, fh)


# ---------------------------------------------------------------------------------------------------------
# The figures.


def plan(a, world):
    """Prints what the run would take. Asks for sizes only."""
    first, tiers = {}, {}
    for square in world.squares:
        tiers[square], _, sources = world.cells(square)
        first.setdefault(sources[0] if sources else "none", []).append(square)
    print(f"{len(world.squares)} squares in {len({world.home[q] for q in world.squares})} groups")
    print("heights: " + ", ".join(f"{len(q)} squares from {s}" for s, q in sorted(first.items())))
    for source in ("glo90", "none"):
        cells = [topo.square_tiers(world.tiers, *q) for q in first.get(source, [])]
        print(f"{source}: {sorted(first.get(source, []))}, {sum(t.count(1) for t in cells)} small and {sum(t.count(2) for t in cells)} full cells")
    rng, picked = np.random.default_rng(1), []
    for source in ("glo30", "usgs"):
        pool = sorted(first.get(source, []))
        picked += [(source, pool[n]) for n in rng.choice(len(pool), min(a.sample, len(pool)), replace=False)] if pool else []
    if a.sample:
        with ThreadPoolExecutor(HEIGHT_LANES) as lanes:
            found = [(p[0], sum(b[1] for b in got[3]), got[4]) for p, got in
                     zip(picked, lanes.map(lambda p: stored_blocks(p[0], p[1], tiers[p[1]]), picked))]
        for source in ("glo30", "usgs"):
            needed, whole = np.array([f[1] for f in found if f[0] == source]), np.array([f[2] for f in found if f[0] == source])
            if len(needed):
                n = len(first[source])
                print(f"{source}: {needed.mean() / 1e6:.1f} MB a square of files of {whole.mean() / 1e6:.1f} MB, from {len(needed)} squares: "
                      f"{needed.mean() * n / 1e9:.0f} GB, give or take {2 * needed.std() / math.sqrt(len(needed)) * n / 1e9:.0f} (whole files {whole.mean() * n / 1e9:.0f} GB)")
    if a.day:
        with ThreadPoolExecutor(4) as lanes:
            sizes = list(lanes.map(lambda n: geofabrik.length(f"{geofabrik.SITE}{n}-{a.day}.osm.pbf"), world.needed))
        gone = [n for n, size in zip(world.needed, sizes) if size is None]
        print(f"OpenStreetMap of {a.day}: {len(sizes) - len(gone)} files, {sum(s or 0 for s in sizes) / 1e9:.1f} GB, the largest {max(s or 0 for s in sizes) / 1e9:.1f} GB; "
              f"not there: {', '.join(gone) or 'none'}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("what", choices=("plan", "build", "make", "heights"))
    ap.add_argument("--work", default=os.path.expanduser("~/Library/Caches/Fernlet/topo-build"))
    ap.add_argument("--tiers"); ap.add_argument("--groups"); ap.add_argument("--day", help="Geofabrik's day, YYMMDD")
    ap.add_argument("--check"); ap.add_argument("--land", action="store_true"); ap.add_argument("--partial", action="store_true")
    ap.add_argument("--sources", default=os.path.join(HERE, "../topo-pack/world-sources.txt"))
    ap.add_argument("--only", default=""); ap.add_argument("--squares", default="")
    ap.add_argument("--sample", type=int, default=120, help="plan: height files of each host whose sizes are looked up")
    ap.add_argument("--names", help=argparse.SUPPRESS)
    a = ap.parse_args()
    a.work = os.path.abspath(a.work)
    if a.what in ("make", "heights"):
        return make(a) if a.what == "make" else serve_heights(a)
    if not (a.tiers and a.groups):
        ap.error("--tiers and --groups are needed")
    os.makedirs(a.work, exist_ok=True)
    if a.what == "plan":
        return plan(a, World(a))
    if not (a.check and re.fullmatch(r"\d{6}", a.day or "")):
        ap.error("--check and --day YYMMDD are needed")
    a.check = os.path.abspath(a.check)
    only_one = os.open(os.path.join(a.work, "running"), os.O_RDWR | os.O_CREAT, 0o644)
    try:
        fcntl.flock(only_one, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit("another run is working in this --work")
    for sign in (signal.SIGINT, signal.SIGTERM):
        signal.signal(sign, lambda *_: (say("stopping; what is under way is finished or left to carry on"), stop.set()))
    world = World(a)
    stamp(world)
    sys.exit(Run(a, world).go())


if __name__ == "__main__":
    main()
