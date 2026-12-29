#!/usr/bin/env python3
"""Download OpenStreetMap for the whole world and keep only what the topographic tier count needs.

    python3 -I Scripts/topo-pack/fetch_trail_sources.py [--out ~/Library/Caches/Fernlet/topo-count/sources] [--only NAME ...]

A sibling of Scripts/map-store/fetch_map_sources.py, which keeps rivers and major roads for the World map. This one keeps
hiking trails (highway=path, bridleway, steps, via_ferrata), hiking route relations with their member ways, and park
boundaries (national parks, protected areas, nature reserves). Ask the owner before running it: the files are Geofabrik's
(ODbL), about 90 GB in all.

The files are listed in world-sources.txt. Europe, Asia, Africa and North America go country by country, because Europe
in one file is 36 GB and this Mac seldom has that much room; the pieces overlap at borders, and count_world_cells.py
counts each way once. Each file is downloaded (a stopped download carries on), checked against Geofabrik's md5, filtered
to <name>.kept.osm.pbf by one worker while the downloads go on, and deleted. A file starts only when there is room for it, and KEEP_FREE is never used. Run it
again after any stop: a finished file is skipped. Needs osmium-tool and curl.
"""
import argparse, hashlib, os, queue, re, shutil, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
SITE = "https://download.geofabrik.de/"
LOCK = os.path.expanduser("~/Library/Caches/heavy-job.lock")
KEEP = ["w/highway=path,bridleway,steps,via_ferrata", "r/route=hiking,foot",
        "wr/boundary=national_park,protected_area", "wr/leisure=nature_reserve"]
KEEP_FREE = 8_000_000_000
FILTERED_SHARE = 0.10           # room set aside for a file's filtered copy
SMALL = 1_000_000_000           # a file under this filters in seconds, without the Mac's one-heavy-job lock
LANES = 4
TRIES = 3

state = threading.Condition()
room = {}                       # bytes still to be written, by file under way
failed = []
to_filter = queue.Queue()       # downloaded files; one worker filters them, so a lane never waits for the heavy-job lock


def say(text):
    print(time.strftime("%H:%M"), text, flush=True)


def size(path):
    return os.path.getsize(path) if os.path.exists(path) else 0


def length(url):
    """The size the server gives for `url`, or None when it has no such file."""
    for _ in range(4):          # Geofabrik now and then leaves a question unanswered
        ran = subprocess.run(["curl", "-fsIL", "--retry", "3", "--max-time", "60", url], capture_output=True, text=True)
        found = re.findall(r"(?im)^content-length:\s*(\d+)", ran.stdout)
        if ran.returncode == 0 and found:
            return int(found[-1])
        time.sleep(3)
    return None


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(8 << 20), b""):
            h.update(block)
    return h.hexdigest()


def wait_for_room(name, need, folder):
    told = False
    while True:
        with state:
            if shutil.disk_usage(folder).free - sum(room.values()) >= need + KEEP_FREE:
                room[name] = need
                return
            if not room:
                raise RuntimeError(f"needs {(need + KEEP_FREE) / 1e9:.0f} GB free, there is {shutil.disk_usage(folder).free / 1e9:.0f}")
        if not told:
            say(f"{name}: waits for room")
            told = True
        time.sleep(15)


def fetch(url, raw, want):
    """One try at `url`: the day's checksum first, then the file, carrying on a half download. True when they agree."""
    sums = subprocess.run(["curl", "-fsSL", "--retry", "3", "--max-time", "60", url + ".md5"], capture_output=True, text=True)
    if sums.returncode != 0 or not sums.stdout.split():
        return False
    if size(raw) != want:        # a whole file left by a stopped run is only checked
        got = subprocess.run(["curl", "-fsSL", "-C", "-", "--retry", "20", "--retry-delay", "10", "--connect-timeout", "20",
                              "--speed-limit", "50000", "--speed-time", "60", "-o", raw, url])
        if got.returncode != 0:
            return False
    return md5(raw) == sums.stdout.split()[0]


def one(path, want, folder):
    """Fetches and checks one file, then hands it to the filter worker."""
    name = os.path.basename(path)
    raw = os.path.join(folder, name)
    wait_for_room(name, max(want - size(raw), 0) + int(want * FILTERED_SHARE), folder)
    began = time.time()
    for attempt in range(TRIES):
        if fetch(SITE + path, raw, want):
            break
        # Geofabrik replaces a -latest file once a day; a download that spans the change cannot be carried on.
        say(f"{name}: try {attempt + 1} did not match the checksum, starting it again")
        if os.path.exists(raw):
            os.remove(raw)
    else:
        raise RuntimeError("the download keeps failing")
    with state:
        room[name] = int(want * FILTERED_SHARE)
    to_filter.put((name, raw, want, began))


def filter_one(name, raw, want, began):
    """Keeps what the count needs from one downloaded file and deletes the download."""
    folder = os.path.dirname(raw)
    kept = raw.replace("-latest.osm.pbf", ".kept.osm.pbf")
    lock = ["lockf", "-k", LOCK, "nice"] if want > SMALL else []
    subprocess.run([*lock, "osmium", "tags-filter", raw, *KEEP, "-f", "pbf,add_metadata=false", "-O", "-o", kept + ".partial",
                    "--no-progress"], check=True)
    subprocess.run(["osmium", "fileinfo", "-F", "pbf", kept + ".partial"], check=True, stdout=subprocess.DEVNULL)
    os.replace(kept + ".partial", kept)
    os.remove(raw)
    say(f"{name}: {want / 1e9:.2f} GB in {(time.time() - began) / 60:.0f} min, kept {size(kept) / 1e6:.0f} MB, "
        f"{shutil.disk_usage(folder).free / 1e9:.0f} GB free")


def give_up(name, why):
    failed.append(name)
    say(f"{name}: FAILED {why}")
    with state:
        room.pop(name, None)


def filter_worker():
    while True:
        item = to_filter.get()
        if item is None:
            return
        try:
            filter_one(*item)
            with state:
                room.pop(item[0], None)
        except (RuntimeError, OSError, subprocess.CalledProcessError) as why:
            give_up(item[0], why)


def lane(todo, folder):
    while True:
        try:
            path, want = todo.get_nowait()
        except queue.Empty:
            return
        try:
            one(path, want, folder)
        except (RuntimeError, OSError, subprocess.CalledProcessError) as why:
            give_up(os.path.basename(path), why)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.expanduser("~/Library/Caches/Fernlet/topo-count/sources"))
    ap.add_argument("--only", nargs="*", help="only the files whose name starts with one of these, for a trial")
    ap.add_argument("--list", action="store_true", help="print each file's size and the total, download nothing")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    files = []
    with open(os.path.join(HERE, "world-sources.txt")) as fh:
        for path in (line.strip() for line in fh if line.strip()):
            name = os.path.basename(path)
            if a.only and not any(name.startswith(o) for o in a.only):
                continue
            if os.path.exists(os.path.join(a.out, name.replace("-latest.osm.pbf", ".kept.osm.pbf"))):
                continue
            want = length(SITE + path)
            if want is None:
                sys.exit(f"{path}: Geofabrik has no such file; correct world-sources.txt")
            files.append((path, want))
    say(f"{len(files)} files to fetch, {sum(w for _, w in files) / 1e9:.1f} GB")
    if a.list:
        for path, want in sorted(files, key=lambda f: -f[1]):
            print(f"{want / 1e9:8.2f} GB  {path}")
        return
    todo = queue.Queue()
    for item in sorted(files, key=lambda f: -f[1]):       # the largest first, while the disk is emptiest
        todo.put(item)
    lanes = [threading.Thread(target=lane, args=(todo, a.out)) for _ in range(LANES)]
    for t in lanes:
        t.start()
        time.sleep(2)
    worker = threading.Thread(target=filter_worker)
    worker.start()
    for t in lanes:
        t.join()
    to_filter.put(None)
    worker.join()
    if failed:
        sys.exit(f"not done: {', '.join(failed)}")
    say("every file is filtered")


if __name__ == "__main__":
    main()
