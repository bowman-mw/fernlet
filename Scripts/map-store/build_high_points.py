#!/usr/bin/env python3
"""build_high_points.py - the highest named peak of each state or province, for Your world (WorldHighPoints.tsv).

    Scripts/map-store/check-maps.sh TOOL
    Scripts/map-store/build_high_points.py --check TOOL --packs LAND_FOLDER --out App/Fernlet/World/Atlas/WorldHighPoints.tsv

Every name, place and height is a peak of the land files (OpenStreetMap, ODbL). A state is a plate group of
WorldAtlas.pack, whose outlines are thinned: a summit on a border can fall on the wrong side, and high points often stand
on borders. So a state's peak is kept only when one of these holds:

- known-high-points.tsv (Wikidata's "highest point", CC0) names it, and no peak well inside the state is higher;
- no peak within 2 km of the state's edge, on either side, is higher than the highest one well inside.

Every other state is left out and has no mark. The first rule only chooses among the land files' peaks: of those at the
known height, the one with the known name (Mount Rainier, not its Columbia Crest), else the nearest in height.

OpenStreetMap joins two spellings of a name with ";": the first is kept. A "name" that is only a height is no name, and
its state is left out.
"""
import argparse
import collections
import csv
import pathlib
import subprocess

HERE = pathlib.Path(__file__).resolve().parent
ATLAS = HERE.parents[1] / "App/Fernlet/World/Atlas/WorldAtlas.pack"
KNOWN = HERE / "known-high-points.tsv"
# How far a peak's height may be from the known one's, and how much higher another must be to cast doubt, in metres.
SAME_HEIGHT, DOUBT = 60, 5
JOBS = 4


def rows(tool, packs):
    """What the app's readers find in every land file, read by JOBS programs at once."""
    files = sorted(str(path) for path in pathlib.Path(packs).glob("*.pack"))
    if not files:
        raise SystemExit("no land files in " + str(packs))
    runs = [subprocess.Popen([tool, "high-points", ATLAS, KNOWN, *files[start::JOBS]], stdout=subprocess.PIPE, text=True)
            for start in range(min(JOBS, len(files)))]
    found = []
    for run in runs:
        text, _ = run.communicate()
        if run.returncode:
            raise SystemExit("the reader failed")
        found += [line.split("\t") for line in text.split("\n") if line]
    return found


def highest(found, label):
    best = {}
    for row in found:
        if row[0] == label and (row[1] not in best or int(row[2]) > int(best[row[1]][0])):
            best[row[1]] = row[2:]
    return best


def plain(name):
    """A name as it is compared: any case, and "Mt." as "Mount"."""
    return name.casefold().replace("mt. ", "mount ")


def known_peaks(found):
    """The land files' own peak for each known high point: the one so named, else the nearest in height."""
    heights, names = {}, collections.defaultdict(set)
    with open(KNOWN, encoding="utf-8") as file:
        for row in csv.reader((line for line in file if not line.startswith("#")), delimiter="\t", quoting=csv.QUOTE_NONE):
            heights.setdefault(row[0], []).append(float(row[2]) if row[2] else None)
            names[row[0]].add(plain(row[1]))
    near = collections.defaultdict(list)
    for row in found:
        if row[0] == "known":
            near[row[1]].append(row[2:])
    chosen = {}
    for token, peaks in near.items():
        metres = max((height for height in heights[token] if height is not None), default=None)
        if metres is not None:
            fitting = [peak for peak in peaks if abs(int(peak[0]) - metres) <= SAME_HEIGHT]
            if fitting:
                chosen[token] = min(fitting, key=lambda peak: (names[token].isdisjoint(map(plain, peak[3:])),
                                                                abs(int(peak[0]) - metres), peak))
    return chosen, near


def main():
    options = argparse.ArgumentParser()
    for name in ("--check", "--packs", "--out"):
        options.add_argument(name, required=True)
    given = options.parse_args()
    found = rows(given.check, given.packs)
    inside, touching = highest(found, "inside"), highest(found, "touching")
    chosen, near = known_peaks(found)
    kept, why = {}, collections.Counter()
    for token, top in touching.items():
        clear, peak = inside.get(token) == top, chosen.get(token)
        beaten = peak is not None and token in inside and int(inside[token][0]) > int(peak[0]) + DOUBT
        if peak is not None and not beaten:
            kept[token], reason = peak, "known"
        elif clear and top in near.get(token, []):
            kept[token], reason = top, "known, and clear of every border"
        elif beaten:
            reason = "left out: a higher peak than the known one"
        elif clear:
            kept[token], reason = top, "clear of every border"
        else:
            reason = "left out: a higher peak on the border"
        if token in kept:
            kept[token] = kept[token][:3] + [name.split(";")[0].strip() for name in kept[token][3:]]
            if sum(letter.isalpha() for letter in kept[token][3]) < 2:
                del kept[token]
                reason = "left out: no real name"
        why[reason] += 1
    with open(given.out, "w", encoding="utf-8", newline="\n") as file:
        file.write("# The highest named peak of each state or province. (c) OpenStreetMap contributors, ODbL 1.0. Built by\n")
        file.write("# Scripts/map-store/build_high_points.py. token, metres, latitude, longitude, name, English, Spanish\n")
        for token in sorted(kept):
            file.write("\t".join([token, *kept[token]]) + "\n")
    print(len(kept), "states kept of", len(touching), "with a named peak")
    for reason, count in sorted(why.items()):
        print(count, reason)


if __name__ == "__main__":
    main()
