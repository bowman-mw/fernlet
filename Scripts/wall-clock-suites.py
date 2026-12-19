#!/usr/bin/env python3
"""wall-clock-suites.py: name the suites of each pass of the nightly full FernletTests run.

The nightly (.github/workflows/scheduled-report.yml) runs FernletTests in several passes, each a fresh
app. Two groups of suites hold a real-time deadline, which a crowded app misses, and run with parallel
testing off; everything else is cut into parts.

  mesh   Every mesh envelope ProximityKit 0.2.0 signs expires five minutes later
         (`MeshNetworkManager.meshEnvelopeLifetime`), and `ProximityIdentityEnvelope.verify` reads
         `Date()`. A rig that signs a frame, yields, and pumps it more than five minutes later throws
         `.expired`. About thirty suites failed that way every night from 2026-11-17, the first night
         after the 0.2.0 pin.
  timers Suites that time themselves against a few real seconds, each red on the nights named:
         FernletLockScopeTests       100 ms for a SwiftUI `onAppear` (two of five nights, 2026-11)
         AIModelDeadlineTests        5 s for a 200 ms budget (all six nights, 2026-12-09 to -15)
         OnePickPerItemTests         5 s for a 100 ms budget (the same six; it took 197 s)
         BrandedFoodPackTests        30 s of slack before a retry is due (12-13, 12-15)
         LiveAircraftTests           2 s of slack before a rest ends (12-10)
         The guided runner's two cue suites were here too, until 2026-12-19: `GuidedRunCueDirector`
         takes its clock now, and they run on one the test moves.
  partN  The other suites in path order, cut where a part would pass PART_TESTS `@Test` lines. One pass for all
         of them held 13,196 tests on 2026-12-15, then lost the runner on 12-18 and stalled on 12-19. The
         last part is selected by skipping every suite of the other passes, so a suite this script
         cannot name still runs.

The `mesh` group is read from the tree, not listed, so a new mesh battery joins it unasked: every
top-level type named `Mesh…Tests` in any file under Tests/FernletTests, and every top-level type
named `…Tests` in a file named `Mesh*.swift`. A name that turns out not to be a suite selects
nothing, in either direction, which is harmless here because each pass refuses to pass on zero
tests. The `timers` group is named by hand.

Usage:
    Scripts/wall-clock-suites.py passes          the passes' names, one per line, in running order
    Scripts/wall-clock-suites.py <pass>          that pass's suite names, one per line
    Scripts/wall-clock-suites.py --select <pass> that pass as xcodebuild `-only-testing:` words (and, for
                                                 the last part, `-skip-testing:` words)
"""

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TESTS = ROOT / "Tests" / "FernletTests"
TIMERS = [
    "AIModelDeadlineTests",
    "BrandedFoodPackTests",
    "FernletLockScopeTests",
    "LiveAircraftTests",
    "OnePickPerItemTests",
]
# S3 Wall's `household` line, 2,568 tests in one app, passes on the same runner with the same cap.
PART_TESTS = 2500
# A top-level type declaration: column 0, any attributes and modifiers, then the keyword and the name.
DECLARATION = re.compile(
    r"^(?:@[\w.]+(?:\([^)]*\))?\s+)*(?:(?:private|fileprivate|final)\s+)*(?:struct|class|enum|actor)\s+(\w+)"
)
TEST = re.compile(r"^\s*(?:@MainActor\s+)?@Test\b", re.MULTILINE)


def declared(path):
    """The file's top-level types named `…Tests`, in order."""
    matches = (DECLARATION.match(line) for line in path.read_text(encoding="utf-8").splitlines())
    return [match.group(1) for match in matches if match and match.group(1).endswith("Tests")]


def passes():
    """Each pass's name and suites, in running order: the parts, then mesh and timers."""
    files = [(path, declared(path)) for path in sorted(TESTS.rglob("*.swift"))]
    # Bounded: each loop below is one pass over the test target's finite file list.
    mesh = {name for path, names in files for name in names if path.name.startswith("Mesh") or name.startswith("Mesh")}
    known = {name for _, names in files for name in names}
    missing = [name for name in TIMERS if name not in known]
    if missing or not mesh:
        sys.exit(f"wall-clock-suites: the tree has moved: no {', '.join(missing) or 'mesh suite'}")
    parts, size = [[]], 0
    for path, names in files:
        names = [name for name in names if name not in mesh and name not in TIMERS]
        tests = len(TEST.findall(path.read_text(encoding="utf-8"))) if names else 0
        if parts[-1] and size + tests > PART_TESTS:
            parts.append([])
            size = 0
        parts[-1] += names
        size += tests
    result = {f"part{number}": names for number, names in enumerate(parts, start=1)}
    result.update(mesh=sorted(mesh), timers=list(TIMERS))
    return result


def select(all_passes, name):
    """The pass as xcodebuild selector words. The last part is everything no other pass runs."""
    last = [key for key in all_passes if key.startswith("part")][-1]
    if name != last:
        return [f"-only-testing:FernletTests/{suite}" for suite in all_passes[name]]
    others = sorted({suite for key, names in all_passes.items() if key != last for suite in names})
    return ["-only-testing:FernletTests"] + [f"-skip-testing:FernletTests/{suite}" for suite in others]


def main(argv):
    """Prints the passes' names, one pass's suites, or its selector words. Returns the exit status."""
    all_passes = passes()
    if argv == ["passes"]:
        words = list(all_passes)
    elif len(argv) == 1 and argv[0] in all_passes:
        words = all_passes[argv[0]]
    elif len(argv) == 2 and argv[0] == "--select" and argv[1] in all_passes:
        words = select(all_passes, argv[1])
    else:
        print(__doc__.split("Usage:")[1], file=sys.stderr)
        return 2
    print("\n".join(words))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
