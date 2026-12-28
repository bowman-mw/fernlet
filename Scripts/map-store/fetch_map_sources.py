#!/usr/bin/env python3
"""Download OpenStreetMap by continent and keep only what the World regions need: rivers, lakes and major roads.

    Scripts/map-store/fetch_map_sources.py [--out ~/Library/Caches/Fernlet/map-build/sources]

Only the build machine does this; the app never fetches any of it. The files are Geofabrik's (ODbL), 87 GB in all. Each is
downloaded, checked against map-sources.md5, filtered to <continent>.kept.osm.pbf and deleted; Europe alone is 36 GB. Two
download at a time, one from Geofabrik's mirror, which holds the biggest and is quicker, and one from Geofabrik. A file
starts only when there is room for it beside the others under way, and everything pauses below KEEP_FREE. Run it again after
any stop: a half download carries on, a finished continent is skipped.

All files are one day's data, so a way or a lake that two of them hold is the same in both. For newer data change the date
and the sums in map-sources.md5 together (Geofabrik keeps a dated file for some days, its sum beside it as <file>.md5) and
use a new, empty --out. Needs osmium-tool.
"""
import argparse, hashlib, os, re, shutil, subprocess, sys, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
SITE = "https://download.geofabrik.de/"
MIRROR = "https://ftp.gwdg.de/pub/misc/openstreetmap/download.geofabrik.de/"     # only the newest day, as <continent>-latest
LOCK = os.path.expanduser("~/Library/Caches/heavy-job.lock")
KEEP = ["w/highway=motorway,trunk,primary", "wr/waterway=river,riverbank", "wr/natural=water", "wr/landuse=reservoir"]
KEEP_FREE = 15_300_000_000
FILTERED_SHARE = 0.05           # room set aside for a file's filtered copy
SMALL = 1_000_000_000           # a file under this filters in seconds, without the Mac's one-heavy-job lock
TRIES = 200

state = threading.Condition()
room = {}                       # bytes still to be written, by file under way
failed = []


def say(text):
    print(time.strftime("%H:%M"), text, flush=True)


def size(path):
    return os.path.getsize(path) if os.path.exists(path) else 0


def length(url):
    """The size the server gives for `url`, or None when it has no such file."""
    ran = subprocess.run(["curl", "-fsIL", "--retry", "3", "--max-time", "60", url], capture_output=True, text=True)
    found = re.findall(r"(?im)^content-length:\s*(\d+)", ran.stdout)
    return int(found[-1]) if ran.returncode == 0 and found else None


def source(name, want):
    """Where to take `name` from now: the mirror while its newest day is still ours, else Geofabrik."""
    latest = MIRROR + re.sub(r"-\d{6}\.", "-latest.", name)
    return latest if length(latest) == want else SITE + name


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(8 << 20), b""):
            h.update(block)
    return h.hexdigest()


def download(name, raw, want):
    for _ in range(TRIES):
        if size(raw) >= want:
            return
        while shutil.disk_usage(raw if os.path.exists(raw) else os.path.dirname(raw)).free < KEEP_FREE:
            time.sleep(60)
        curl = subprocess.Popen(["curl", "-fsSL", "-C", "-", "--speed-limit", "50000", "--speed-time", "60", "-o", raw, source(name, want)])
        try:
            while curl.poll() is None:
                time.sleep(5)
                with state:
                    room[name] = max(0, want - size(raw)) + int(want * FILTERED_SHARE)
                if shutil.disk_usage(os.path.dirname(raw)).free < KEEP_FREE:
                    say(f"{name}: paused, free space is low")
                    curl.terminate()
        finally:
            if curl.poll() is None:
                curl.terminate()
        if curl.returncode:
            time.sleep(20)
    raise RuntimeError("the download keeps stopping")


def one(name, total, want, folder):
    """Fetches, checks and filters one file."""
    raw = os.path.join(folder, name)
    kept = raw.replace(".osm.pbf", ".kept.osm.pbf")
    need, told = want - size(raw) + int(want * FILTERED_SHARE), False
    while True:
        with state:
            if shutil.disk_usage(folder).free - sum(room.values()) >= need + KEEP_FREE:
                room[name] = need
                break
            if not room:
                raise RuntimeError(f"needs {(need + KEEP_FREE) / 1e9:.0f} GB free, there is {shutil.disk_usage(folder).free / 1e9:.0f}")
        if not told:
            say(f"{name}: waits for room"); told = True
        time.sleep(15)
    say(f"{name}: {want / 1e9:.2f} GB")
    began = time.time()
    download(name, raw, want)
    if md5(raw) != total:
        raise RuntimeError(f"wrong checksum; look at {raw}, then delete it to start again")
    say(f"{name}: downloaded and checked, {(time.time() - began) / 60:.0f} min")
    # Version numbers are left out: one day's data has one version of each object.
    lock = ["lockf", "-k", LOCK, "nice"] if want > SMALL else []
    subprocess.run([*lock, "osmium", "tags-filter", raw, *KEEP, "-f", "pbf,add_metadata=false", "-O", "-o", kept + ".partial",
                    "--no-progress"], check=True)
    subprocess.run(["osmium", "fileinfo", "-F", "pbf", kept + ".partial"], check=True, stdout=subprocess.DEVNULL)
    os.replace(kept + ".partial", kept)
    os.remove(raw)
    say(f"{name}: kept {size(kept) / 1e6:.0f} MB, {shutil.disk_usage(folder).free / 1e9:.0f} GB free")


def lane(files, folder):
    """Each file's download and filter; the next download starts while this one filters."""
    filters = []

    def work(item, landed):
        name = item[0]
        try:
            one(*item, folder)
        except (RuntimeError, OSError, subprocess.CalledProcessError) as why:
            failed.append(name); say(f"{name}: FAILED {why}")
        finally:
            with state:
                room.pop(name, None)
            landed.set()

    for item in files:
        landed, raw = threading.Event(), os.path.join(folder, item[0])
        job = threading.Thread(target=work, args=(item, landed)); job.start(); filters.append(job)
        while not landed.is_set() and size(raw) < item[2]:
            landed.wait(10)
    for job in filters:
        job.join()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.expanduser("~/Library/Caches/Fernlet/map-build/sources"))
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    near, far = [], []
    with open(os.path.join(HERE, "map-sources.md5")) as fh:
        for total, name in (line.split() for line in fh if line.strip()):
            if os.path.exists(os.path.join(a.out, name.replace(".osm.pbf", ".kept.osm.pbf"))):
                say(f"{name}: already filtered")
                continue
            want = length(SITE + name)
            if want is None:
                sys.exit(f"{name}: Geofabrik has no such file any more; see the top of this script")
            (far if source(name, want).startswith(SITE) else near).append((name, total, want))
    lanes = [threading.Thread(target=lane, args=(files, a.out)) for files in (near, far) if files]
    for t in lanes:
        t.start()
        time.sleep(20)          # the mirror's file, the biggest, takes its room first
    for t in lanes:
        t.join()
    if failed:
        sys.exit(f"not done: {', '.join(failed)}")
    say("every continent is filtered")


if __name__ == "__main__":
    main()
