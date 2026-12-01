#!/usr/bin/env python3
# -*- coding: utf-8 -*-
#
# fill-es-mx-catalogs.py: give every Spanish string an es-MX entry, keeping the ones already written, then make every
# es-419 entry a copy of its es-MX entry.
#
# iOS does not fall back from es-MX to es key by key. Once a bundle has an es-MX.lproj, a key missing from that
# table is simply missing and draws its English default (measured on the iOS 26.5 simulator, 2026-11-01: 6,313 of
# 7,259 keys). So es-MX has to be complete, and this copies es into es-MX wherever es-MX has nothing yet. A copied
# string reads the same in Mexico and Spain until someone gives it a Mexican wording.
#
# es-419 (Latin America, and the regional es-XX settings iOS resolves to it) reads Mexico's copy: the owner's call,
# 2026-11-13. Nobody writes es-419 by hand. It is derived, so this overwrites every es-419 entry with its es-MX
# entry and removes an es-419 entry whose key has no es-MX. Edit es-MX, then run this.
#
# Run it after adding or editing Spanish translations, then replace any Spain-only wording in what it copied into
# es-MX (Docs/Localization-es-MX.md), and run it again so es-419 picks the wording up. LocalizationBoundaryTests
# fails while a Spanish string has no es-MX entry, or while es-419 differs from es-MX.
#
# Usage: Scripts/fill-es-mx-catalogs.py            fill es-MX, mirror es-419, write the catalogs
#        Scripts/fill-es-mx-catalogs.py --check    write nothing; exit 1 if a run would change a catalog (CI)

import copy
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPAIN, MEXICO, LATIN_AMERICA = "es", "es-MX", "es-419"


def render(node, depth=0):
    """Xcode's own .xcstrings layout, so a fill leaves every other line of the file alone."""
    pad = "  " * depth
    if isinstance(node, dict):
        if not node:
            return "{\n\n" + pad + "}"
        rows = ["  " * (depth + 1) + json.dumps(k, ensure_ascii=False) + " : " + render(v, depth + 1) for k, v in node.items()]
        return "{\n" + ",\n".join(rows) + "\n" + pad + "}"
    if isinstance(node, list):
        rows = ["  " * (depth + 1) + render(v, depth + 1) for v in node]
        return "[\n" + ",\n".join(rows) + "\n" + pad + "]"
    return json.dumps(node, ensure_ascii=False)


def spanish_variants(localizations):
    """The entry's localizations with es-MX filled from es where missing and es-419 set to es-MX, in Xcode's
    alphabetical order (es, es-419, es-MX), and how many es-MX entries it filled (0 or 1)."""
    mexico = localizations.get(MEXICO)
    filled = 0
    if mexico is None and SPAIN in localizations:
        mexico, filled = copy.deepcopy(localizations[SPAIN]), 1
    others = {language: value for language, value in localizations.items() if language not in (MEXICO, LATIN_AMERICA)}
    if mexico is not None:
        others[MEXICO] = mexico
        others[LATIN_AMERICA] = copy.deepcopy(mexico)
    return {language: others[language] for language in sorted(others)}, filled


def main():
    check = sys.argv[1:] == ["--check"]
    if sys.argv[1:] and not check:
        sys.exit("usage: Scripts/fill-es-mx-catalogs.py [--check]")
    listed = subprocess.check_output(["git", "-C", ROOT, "ls-files", "*.xcstrings"]).decode().split("\n")
    filled = 0
    stale = []
    for name in filter(None, listed):
        path = os.path.join(ROOT, name)
        with open(path, encoding="utf-8") as handle:
            raw = handle.read()
        catalog = json.loads(raw)
        for entry in catalog["strings"].values():
            if "localizations" in entry:
                entry["localizations"], count = spanish_variants(entry["localizations"])
                filled += count
        text = render(catalog) + ("\n" if raw.endswith("\n") else "")
        if text == raw:
            continue
        stale.append(name)
        if not check:
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)
    if check:
        for name in stale:
            print(f"{name}: es-MX or es-419 out of date; run Scripts/fill-es-mx-catalogs.py")
        sys.exit(1 if stale else 0)
    print(f"filled {filled} es-MX entries; mirrored es-419 into {len(stale)} catalogs")


if __name__ == "__main__":
    main()
