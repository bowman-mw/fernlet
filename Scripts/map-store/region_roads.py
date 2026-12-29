"""The highways and main roads of one World region, for build_world_region.py, which describes the file.

What is kept: ways tagged `highway=motorway`, `trunk` (a highway) or `primary` (a main road), never a `_link` ramp. A road
is every piece with the same first `ref` (else the same `name`) that lies within about a kilometre of another; pieces
with neither are joined into stretches between junctions. Where a road is mapped as two carriageways, one line is kept.

Each road is matched to the roads it replaces in the app's atlas (the ROAD section of WorldAtlas.pack, drawn from Natural
Earth), so that crossing either turns the whole road amber: an atlas road belongs to the region's road that runs beside it,
in the same direction, for most of its length in the square.
"""
import math, re, struct, zlib
from collections import defaultdict

KINDS = {"motorway": 1, "trunk": 1, "primary": 2}
STEP, TOLERANCE_M = 2e-5, 10.0          # the file's step for roads, in degrees; how far a line may be thinned
NEAR_CELL = 0.01                        # pieces of one road lie in the same or the next cell of this many degrees
FILLER_M = 300                          # a nameless piece this short (a roundabout) belongs to the road it touches
PAIR_M, PAIR_COS, PAIR_RUN_M = 45.0, math.cos(math.radians(30)), 150.0   # two carriageways of one road
MATCH_M, MATCH_COS, MATCH_STEP_M = 2_500.0, math.cos(math.radians(35)), 400.0
MATCH_SHARE, MATCH_MIN_M = 0.5, 2_000.0  # an atlas road is matched on half its length here, and never on less than this
CORNER_M, CORNER_OFF_M = 10_000.0, 1_000.0  # one that only cuts a corner of the square must also run this near, on average
OTHER_KIND = 0.6                        # what a main road's nearness counts for beside an atlas highway, and the reverse


def frame(lat):
    """Metres per degree east and north at `lat`."""
    return math.cos(math.radians(lat)) * 111_320, 111_320.0


def length(line):
    kx, ky = frame(line[0][1])
    return sum(math.hypot((a[0] - b[0]) * kx, (a[1] - b[1]) * ky) for a, b in zip(line, line[1:]))


def identity(tags):
    """What a way's road is known by: its first ref, else its name, else nothing."""
    for ref in re.split(r"[;,]", tags.get("ref") or ""):
        ref = re.sub(r"[\s\-]+", " ", ref).strip().upper()
        if ref:
            return ref
    name = " ".join((tags.get("name") or "").split()).casefold()
    return "=" + name if name else ""


def mark(key):
    """The number two regions know one road by: the CRC-32 of its identity, 0 for a road with none."""
    return zlib.crc32(key.encode("utf-8")) if key else 0


def major(props, geometry):
    """The kind and identity of a major road's way, or None."""
    kind = KINDS.get(props.get("highway"))
    if kind is None or geometry["type"] != "LineString" or props.get("area") == "yes":
        return None
    return kind, identity(props)


def absorb(ways):
    """`ways` as (kind, identity, points), each short nameless piece given to the longest road it touches."""
    at = defaultdict(list)
    for kind, key, pts in ways:
        if key:
            size = length(pts)
            for p in pts:
                at[p].append((size, key))
    out = []
    for kind, key, pts in ways:
        if not key and length(pts) <= FILLER_M:
            key = max((n for p in pts for n in at.get(p, ())), default=(0, ""))[1]
        out.append((kind, key, pts))
    return out


def near_groups(lines):
    """The indices of `lines` in groups: two lines are together when they come within about NEAR_CELL of each other.
    180 degrees east is 180 west, so a line that ends there goes on across it."""
    parent, around = list(range(len(lines))), round(360 / NEAR_CELL)

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]; i = parent[i]
        return i

    first = {}
    for i, line in enumerate(lines):
        for x, y in line:
            cx, cy = math.floor(x / NEAR_CELL) % around, math.floor(y / NEAR_CELL)
            if first.setdefault((cx, cy), i) != i:
                parent[root(i)] = root(first[cx, cy])
    for (cx, cy), i in first.items():
        for d in ((1, 0), (0, 1), (1, 1), (1, -1)):
            j = first.get(((cx + d[0]) % around, cy + d[1]))
            if j is not None:
                parent[root(i)] = root(j)
    groups = defaultdict(list)
    for i in range(len(lines)):
        groups[root(i)].append(i)
    return list(groups.values())


class Beside:
    """Segments in a local frame, for asking what runs beside a point."""

    def __init__(self, lat, reach):
        self.k, self.reach, self.cells = frame(lat), reach, defaultdict(list)

    def add(self, line, tag=None):
        kx, ky = self.k
        pts = [(x * kx, y * ky) for x, y in line]
        for a, b in zip(pts, pts[1:]):
            n = math.hypot(b[0] - a[0], b[1] - a[1])
            if not n:
                continue
            seg, r = (a, b, n, tag), self.reach
            for cx in range(math.floor((min(a[0], b[0]) - r) / r), math.floor((max(a[0], b[0]) + r) / r) + 1):
                for cy in range(math.floor((min(a[1], b[1]) - r) / r), math.floor((max(a[1], b[1]) + r) / r) + 1):
                    self.cells[cx, cy].append(seg)

    def nearest(self, p, direction, cos):
        """By tag, the nearest segment within reach of `p` (metres) that runs along `direction` either way: how far, where."""
        found = {}
        for a, b, n, tag in self.cells.get((math.floor(p[0] / self.reach), math.floor(p[1] / self.reach)), ()):
            ux, uy = (b[0] - a[0]) / n, (b[1] - a[1]) / n
            if abs(ux * direction[0] + uy * direction[1]) < cos:
                continue
            t = min(max((p[0] - a[0]) * ux + (p[1] - a[1]) * uy, 0), n)
            q = (a[0] + ux * t, a[1] + uy * t)
            off = math.hypot(p[0] - q[0], p[1] - q[1])
            if off <= self.reach and off < found.get(tag, (math.inf,))[0]:
                found[tag] = (off, q)
        return found


def samples(line, k, step):
    """(metres along, point, direction) about every `step` metres of `line`, both ends included, in the frame `k`."""
    out, along = [], 0.0
    for a, b in zip(line, line[1:]):
        ax, ay, bx, by = a[0] * k[0], a[1] * k[1], b[0] * k[0], b[1] * k[1]
        n = math.hypot(bx - ax, by - ay)
        if not n:
            continue
        u, parts = ((bx - ax) / n, (by - ay) / n), max(1, math.ceil(n / step))
        for i in range(parts):
            out.append((along + n * i / parts, (ax + (bx - ax) * i / parts, ay + (by - ay) * i / parts), u))
        along += n
        end = (along, (bx, by), u)
    return out + [end] if out else []


def one_carriageway(lines):
    """`lines` of one road without the stretches that run beside another of them, each cut end tied to the line kept."""
    if len(lines) < 2:
        return lines
    kept, out = Beside(lines[0][0][1], PAIR_M), []
    for line in sorted(lines, key=length, reverse=True):
        marks = samples(line, kept.k, 30.0)
        if not marks:
            continue
        near = [kept.nearest(p, u, PAIR_COS).get(None) for _, p, u in marks]
        runs, start = [], 0
        for i in range(1, len(marks) + 1):
            if i == len(marks) or (near[i] is None) != (near[start] is None):
                runs.append([start, i - 1, near[start] is not None]); start = i
        # A short stretch between two dropped ones, or one alone at an end, goes with them.
        if any(r[2] and marks[r[1]][0] - marks[r[0]][0] >= PAIR_RUN_M for r in runs):
            own = [r for r in runs if not r[2] and marks[r[1]][0] - marks[r[0]][0] >= PAIR_RUN_M]
        elif all(r[2] for r in runs):
            own = []
        else:
            own = [[0, len(marks) - 1, False]]
        merged = []
        for first, last, _ in own:
            if merged and marks[first][0] - marks[merged[-1][1]][0] < PAIR_RUN_M:
                merged[-1][1] = last
            else:
                merged.append([first, last])
        pieces = []
        for first, last in merged:
            pts = [marks[i][1] for i in range(first, last + 1)]
            if first and near[first - 1]:
                pts.insert(0, near[first - 1][1])
            if last + 1 < len(marks) and near[last + 1]:
                pts.append(near[last + 1][1])
            pieces.append([(x / kept.k[0], y / kept.k[1]) for x, y in pts])
        for piece in pieces:
            kept.add(piece); out.append(piece)
    return out


def gather(ways, join, simplify, clip, box):
    """The square's roads: each (kind, identity, lines), its lines thinned and cut at the square's edge."""
    by_key, roads = defaultdict(list), []
    for kind, key, pts in absorb(ways):
        by_key[key].append((kind, pts))
    for key, members in sorted(by_key.items()):
        if key:
            groups = [[members[i] for i in g] for g in near_groups([pts for _, pts in members])]
        else:
            groups = [[(kind, line)] for kind in (1, 2) for line in join([pts for k, pts in members if k == kind])]
        for group in groups:
            size = [sum(length(pts) for k, pts in group if k == kind) for kind in (1, 2)]
            lines = one_carriageway([simplify(line, TOLERANCE_M / 2) for line in join([pts for _, pts in group])])
            lines = [piece for line in lines for piece in clip(simplify(line, TOLERANCE_M), box)]
            if lines:
                roads.append((1 if size[0] >= size[1] else 2, key, lines))
    return roads


def atlas_roads(path):
    """The atlas's roads: number, kind, and lines in degrees."""
    with open(path, "rb") as fh:
        pack = fh.read()
    for i in range(struct.unpack("<H", pack[6:8])[0]):
        tag, at, stored, _ = struct.unpack("<4sIII", pack[8 + 16 * i:24 + 16 * i])
        if tag == b"ROAD":
            raw = zlib.decompress(pack[at:at + stored], -15)
            break
    at, roads = 4, []

    def step():
        nonlocal at
        value = shift = 0
        while True:
            byte = raw[at]; at += 1
            value |= (byte & 127) << shift; shift += 7
            if byte < 128:
                return (value >> 1) ^ -(value & 1)

    for _ in range(struct.unpack("<I", raw[:4])[0]):
        number, kind, count = struct.unpack("<IBH", raw[at:at + 7]); at += 7
        lines = []
        for _ in range(count):
            points, x, y = struct.unpack("<Hii", raw[at:at + 10]); at += 10
            line = [(x / 1e5, y / 1e5)]
            for _ in range(points - 1):
                x += step(); y += step(); line.append((x / 1e5, y / 1e5))
            lines.append(line)
        roads.append((number, kind, lines))
    return roads


def match(roads, atlas, clip, box):
    """For each of `roads`, the numbers of the atlas's roads it replaces."""
    beside, out = Beside((box[1] + box[3]) / 2, MATCH_M), [[] for _ in roads]
    for i, (_, _, lines) in enumerate(roads):
        for line in lines:
            beside.add(line, i)
    for number, kind, lines in atlas:
        marks = [m for line in lines for piece in clip(line, box) for m in samples(piece, beside.k, MATCH_STEP_M)[:-1]]
        score, share, away = defaultdict(float), defaultdict(int), defaultdict(float)
        for _, p, u in marks:
            for i, (off, _) in beside.nearest(p, u, MATCH_COS).items():
                score[i] += (1 - off / MATCH_M) * (1 if roads[i][0] == kind else OTHER_KIND); share[i] += 1; away[i] += off
        best = max(score, key=score.get, default=None)
        here = sum(length(piece) for line in lines for piece in clip(line, box)) if best is not None else 0
        if here < MATCH_MIN_M or share[best] < MATCH_SHARE * len(marks):
            continue
        if here >= CORNER_M or away[best] <= CORNER_OFF_M * share[best]:
            out[best].append(number)
    return out


def section(roads, atlas, varint, signed, corner):
    """The file's roads: the bytes, and how many points they hold."""
    out, last, points = bytearray(varint(len(roads))), (0, 0), 0
    for (kind, key, lines), numbers in zip(roads, atlas):
        out += varint(kind) + varint(mark(key)) + varint(len(numbers))
        for before, number in zip([0] + sorted(numbers), sorted(numbers)):
            out += varint(number - before)
        out += varint(len(lines))
        for line in lines:
            out += varint(len(line)); points += len(line)
            for x, y in line:
                p = (round((x - corner[0]) / STEP), round((y - corner[1]) / STEP))
                out += signed(p[0] - last[0]) + signed(p[1] - last[1]); last = p
    return bytes(out), points
