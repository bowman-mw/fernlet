#!/usr/bin/env python3
"""Download OpenStreetMap by continent and keep only what the World regions need: rivers, lakes and major roads.

    Scripts/map-store/fetch_map_sources.py [--land] [--out ~/Library/Caches/Fernlet/map-build/sources]

Only the build machine does this; the app never fetches any of it. The files are Geofabrik's (ODbL), 87 GB in all. Each is
downloaded in pieces, checked against map-sources.md5, filtered to <continent>.kept.osm.pbf and deleted; Europe alone is
36 GB. Pieces come from Geofabrik and, for the files it holds, its mirror, PER_HOST connections to each, and a connection
that slows down is dropped and made anew. A file starts only when there is room for it beside the others under way, and
everything pauses below KEEP_FREE. Run it again after any stop: a half download carries on (<file>.pieces lists what is
there), a finished continent is skipped.

--land also keeps what the land files need (build_land_region.py): named peaks, volcanoes and parks, KEEP_LAND, in
<continent>.land.osm.pbf. A continent that has only its .kept file is then downloaded again, all of it, and its .kept file
is left as it is. The two are never one file: build_world_region.py would take a park's area for a lake.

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
KEEP_LAND = ["n/natural=peak,volcano", "wr/boundary=national_park,protected_area", "wr/leisure=nature_reserve,park"]
KEEP_FREE = 15_300_000_000
FILTERED_SHARE = 0.05           # room set aside for a file's filtered copy
SMALL = 1_000_000_000           # a file under this filters in seconds, without the Mac's one-heavy-job lock
PIECE = 64 << 20
PER_HOST = 3
SLOW = "400000"                 # bytes a second; a connection under this for 30 seconds is dropped
TRIES = 3_000                   # pieces that may fail before a file is given up

state = threading.Condition()
room = {}                       # bytes still to be written, by file under way
failed = []
hosts = {SITE: threading.Semaphore(PER_HOST), MIRROR: threading.Semaphore(PER_HOST)}


def say(text):
    print(time.strftime("%H:%M"), text, flush=True)


def size(path):
    return os.path.getsize(path) if os.path.exists(path) else 0


def length(url):
    """The size the server gives for `url`, or None when it has no such file."""
    ran = subprocess.run(["curl", "-fsIL", "--retry", "3", "--max-time", "60", url], capture_output=True, text=True)
    found = re.findall(r"(?im)^content-length:\s*(\d+)", ran.stdout)
    return int(found[-1]) if ran.returncode == 0 and found else None


def address(host, name):
    return host + (name if host == SITE else re.sub(r"-\d{6}\.", "-latest.", name))


def pieces_here(raw):
    """The pieces of `raw` already written."""
    if os.path.exists(raw + ".pieces"):
        with open(raw + ".pieces") as fh:
            return {int(line) for line in fh if line.endswith("\n")}
    return set(range(size(raw) // PIECE))       # written from the front, by an ordinary download


def left(raw, want):
    """Bytes of `raw` still to come."""
    return sum(min(PIECE, want - n * PIECE) for n in set(range(-(-want // PIECE))) - pieces_here(raw))


def md5(path):
    h = hashlib.md5()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(8 << 20), b""):
            h.update(block)
    return h.hexdigest()


def download(name, raw, want):
    """Every missing piece of `raw`, each from whichever host has a connection free."""
    here = pieces_here(raw)
    todo, guard = [n for n in range(-(-want // PIECE)) if n not in here], threading.Lock()
    misses, folder = [0], os.path.dirname(raw)
    with open(raw + ".pieces", "w") as fh:
        fh.writelines(f"{n}\n" for n in sorted(here))
    out, log = os.open(raw, os.O_RDWR | os.O_CREAT, 0o644), open(raw + ".pieces", "a", buffering=1)

    def take(host):
        while misses[0] < TRIES:
            while shutil.disk_usage(folder).free < KEEP_FREE:
                time.sleep(30)
            with guard:
                if not todo:
                    return
                n = todo.pop(0)
            start, count = n * PIECE, min(PIECE, want - n * PIECE)
            with hosts[host]:
                got = subprocess.run(["curl", "-fsSL", "-D", "/dev/stderr", "-r", f"{start}-{start + count - 1}", "--connect-timeout", "20",
                                      "--speed-limit", SLOW, "--speed-time", "30", address(host, name)], capture_output=True)
            # The mirror moves on to a new day's file: only pieces of a file as long as ours are taken.
            if len(got.stdout) == count and f"/{want}".encode() in got.stderr.replace(b"\r", b"").lower():
                os.pwrite(out, got.stdout, start)
                with guard:
                    log.write(f"{n}\n"); room[name] = room.get(name, 0) - count
                continue
            with guard:
                todo.insert(0, n); misses[0] += 1
            if host == MIRROR and length(address(host, name)) != want:
                return
            time.sleep(5)

    takers = [threading.Thread(target=take, args=(host,)) for host in hosts for _ in range(PER_HOST)
              if host == SITE or length(address(host, name)) == want]
    for t in takers:
        t.start()
    for t in takers:
        t.join()
    os.close(out); log.close()
    if todo or left(raw, want):
        raise RuntimeError("the download keeps stopping")


def outputs(name, folder, land):
    """What a file is filtered to: (path, tags) each."""
    kept = [("kept", KEEP)] + ([("land", KEEP_LAND)] if land else [])
    return [(os.path.join(folder, name.replace(".osm.pbf", f".{part}.osm.pbf")), tags) for part, tags in kept]


def one(name, total, want, folder, land):
    """Fetches, checks and filters one file."""
    raw = os.path.join(folder, name)
    need, told = left(raw, want) + int(want * FILTERED_SHARE), False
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
        raise RuntimeError(f"wrong checksum; look at {raw}, then delete it and {raw}.pieces to start again")
    say(f"{name}: downloaded and checked, {(time.time() - began) / 60:.0f} min")
    # Version numbers are left out: one day's data has one version of each object.
    lock = ["lockf", "-k", LOCK, "nice"] if want > SMALL else []
    made = [(kept, tags) for kept, tags in outputs(name, folder, land) if not os.path.exists(kept)]
    for kept, tags in made:
        subprocess.run([*lock, "osmium", "tags-filter", raw, *tags, "-f", "pbf,add_metadata=false", "-O", "-o", kept + ".partial",
                        "--no-progress"], check=True)
        subprocess.run(["osmium", "fileinfo", "-F", "pbf", kept + ".partial"], check=True, stdout=subprocess.DEVNULL)
        os.replace(kept + ".partial", kept)
    os.remove(raw)
    os.remove(raw + ".pieces")
    say(f"{name}: kept {sum(size(kept) for kept, _ in made) / 1e6:.0f} MB, {shutil.disk_usage(folder).free / 1e9:.0f} GB free")


def lane(files, folder, land):
    """Each file's download and filter; the next download starts while this one filters."""
    filters = []

    def work(item, landed):
        name = item[0]
        try:
            one(*item, folder, land)
        except (RuntimeError, OSError, subprocess.CalledProcessError) as why:
            failed.append(name); say(f"{name}: FAILED {why}")
        finally:
            with state:
                room.pop(name, None)
            landed.set()

    for item in files:
        landed, raw = threading.Event(), os.path.join(folder, item[0])
        job = threading.Thread(target=work, args=(item, landed)); job.start(); filters.append(job)
        while not landed.is_set() and left(raw, item[2]):
            landed.wait(10)
    for job in filters:
        job.join()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.expanduser("~/Library/Caches/Fernlet/map-build/sources"))
    ap.add_argument("--land", action="store_true", help="keep peaks and parks too, for the land files")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    files = []
    with open(os.path.join(HERE, "map-sources.md5")) as fh:
        for total, name in (line.split() for line in fh if line.strip()):
            if all(os.path.exists(kept) for kept, _ in outputs(name, a.out, a.land)):
                say(f"{name}: already filtered")
                continue
            want = length(SITE + name)
            if want is None:
                sys.exit(f"{name}: Geofabrik has no such file any more; see the top of this script")
            files.append((name, total, want))
    # Two at a time; which is first in map-sources.md5 takes its room first.
    lanes = [threading.Thread(target=lane, args=(files[n::2], a.out, a.land)) for n in range(2)]
    for t in lanes:
        t.start()
        time.sleep(5)
    for t in lanes:
        t.join()
    if failed:
        sys.exit(f"not done: {', '.join(failed)}")
    say("every continent is filtered")


if __name__ == "__main__":
    main()
