#!/usr/bin/env python3
"""Count the documentation warnings in Fernlet's own sources from an `xcodebuild docbuild` log.

Usage: Scripts/docc-warnings.py LOG [REPO_ROOT] [--max N] [--list]

Each warning is counted once: xcodebuild prints every one twice (once with ` (in target …)`), and the
warnings in dependencies' sources (anything under SourcePackages/, or outside REPO_ROOT) are theirs.
Prints a Markdown summary (the count, then the ten modules with the most). With `--list`, every warning
as `path:line:col: message` under it. With `--max N`, exits 1 when the count is above N.

The backlog was 581 on 2026-10-17 and reached 0 on 2026-11-30, so `.github/workflows/scheduled-report.yml`
runs this with `--max 0`: a new broken symbol link or undocumented parameter turns the weekly run red.
Run it locally the same way after a docbuild:

    xcodebuild docbuild -workspace Fernlet.xcworkspace -scheme Fernlet \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath <outside App/> \
        ARCHS=arm64 2>&1 | tee docc.log
    Scripts/docc-warnings.py docc.log --max 0 --list
"""

import collections
import os
import re
import sys

PATTERN = re.compile(r"^(/.*?):(\d+):(\d+): warning: (.*?)(?: \(in target '[^']*' from project '[^']*'\))?$")


def module_of(relative):
    """The module a repo-relative path belongs to: FernletKit's module name, else the top folder's child."""
    parts = relative.split("/")
    if parts[0] == "FernletKit" and len(parts) > 2:
        return parts[2]
    return parts[min(1, len(parts) - 1)]


def main(argv):
    args = [a for a in argv[1:] if not a.startswith("--")]
    flags = argv[1:]
    if not args:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    log = args[0]
    # Links resolved on both sides: from a checkout under /private/tmp, xcodebuild prints the app's own
    # files as /tmp/…, and a plain prefix test dropped every one of them (a false 0 on 2026-12-19).
    root = os.path.realpath(args[1] if len(args) > 1 else os.getcwd()).rstrip("/") + "/"
    limit = None
    if "--max" in flags:
        limit = int(flags[flags.index("--max") + 1])
    seen = set()
    # Bounded: one pass over the finite log.
    with open(log, encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            match = PATTERN.match(raw.rstrip("\n"))
            if not match:
                continue
            path = os.path.realpath(match.group(1))
            if path.startswith(root) and "/SourcePackages/" not in path:
                seen.add((path,) + match.groups()[1:])
    modules = collections.Counter(module_of(path[len(root):]) for path, _, _, _ in seen)
    print(f"- documentation warnings in Fernlet's sources: {len(seen)}")
    for name, count in modules.most_common(10):
        print(f"  - {name}: {count}")
    if "--list" in flags:
        for path, line, column, message in sorted(seen, key=lambda w: (w[0], int(w[1]), int(w[2]))):
            print(f"{path[len(root):]}:{line}:{column}: {message}")
    if limit is not None and len(seen) > limit:
        print(f"::error::{len(seen)} documentation warnings, more than the {limit} allowed.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
