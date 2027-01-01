"""Areas put together from the lines of their edges, for the relations `osmium export` leaves out without failing: those
whose lines touch each other in over 100 places (national forests of many parcels), cross each other or do not close.

rings_of() and polygons_of() come from the watch map's split_topo_sources.py, where a park needs only its edge. The land
files fill a park, so close() also shuts a line whose ends nearly meet. split_land_sources.py uses it all.
"""
import math

NEAR = 0.05                     # a gap of at most this part of the line's length is a mapping gap, and is shut


def rings_of(lines):
    """Lines of nodes put together: the rings they close, each cut where it touches itself, and the open lines left over. A
    stretch that is there twice is the seam between two parts and goes, as osmium has it."""
    beside = {}                 # dicts and not sets, so one file gives the same rings every time
    for line in lines:
        for a, b in zip(line, line[1:]):
            if a == b:
                continue
            if b in beside.setdefault(a, {}):
                del beside[a][b], beside[b][a]
            else:
                beside[a][b] = beside.setdefault(b, {})[a] = None
    rings, chains = [], []
    for start in [n for n, near in beside.items() if len(near) % 2] + list(beside):     # open ends first: what is left then closes
        path, place = [start], {start: 0}
        while beside[path[-1]]:
            last, node = path[-1], next(iter(beside[path[-1]]))
            del beside[last][node], beside[node][last]
            if node in place:
                first = place[node]
                rings.append(path[first:] + [node])
                for gone in path[first + 1:]:
                    del place[gone]
                del path[first + 1:]
            else:
                place[node] = len(path)
                path.append(node)
        if len(path) > 1:
            chains.append(path)
    return rings, chains


def close(chain):
    """An open line of places as a ring, or None when its ends are too far apart to be one edge with a gap."""
    k = math.cos(math.radians(chain[0][1]))
    far = lambda a, b: math.hypot((a[0] - b[0]) * k, a[1] - b[1])
    length = sum(far(a, b) for a, b in zip(chain, chain[1:]))
    return [*chain, chain[0]] if len(chain) > 2 and far(chain[0], chain[-1]) <= NEAR * length else None


def twice_area(ring):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(ring, ring[1:])))


def inside(point, ring):
    x, y = point
    return sum((a[1] > y) != (b[1] > y) and x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0] for a, b in zip(ring, ring[1:])) % 2 == 1


def polygons_of(rings):
    """Rings of places as polygons, each an outline and its holes: a ring in an odd number of others is a hole of the smallest."""
    boxes = [(min(p[0] for p in r), min(p[1] for p in r), max(p[0] for p in r), max(p[1] for p in r)) for r in rings]
    size, around = [twice_area(r) for r in rings], []
    for i, ring in enumerate(rings):
        at = (ring[0][0] + ring[1][0]) / 2, (ring[0][1] + ring[1][1]) / 2      # no corner: those are where rings touch
        around.append([j for j, b in enumerate(boxes) if size[j] > size[i] and b[0] <= at[0] <= b[2] and b[1] <= at[1] <= b[3] and inside(at, rings[j])])
    out = {i: [rings[i]] for i, outer in enumerate(around) if len(outer) % 2 == 0}
    for i, outer in enumerate(around):
        if len(outer) % 2:
            within = min((j for j in outer if j in out), key=lambda j: size[j], default=None)
            if within is not None:
                out[within].append(rings[i])
    return list(out.values())


def area_of(lines):
    """The polygons lines of places make: whole rings, and lines with a small gap shut. When a line stays open, the rings
    inside its box are left out as well: they may be holes of the part whose edge is missing."""
    rings, chains = rings_of(lines)
    open_boxes = []
    for chain in chains:
        ring = close(chain)
        if ring:
            rings.append(ring)
        else:
            xs, ys = zip(*chain)
            open_boxes.append((min(xs), min(ys), max(xs), max(ys)))
    within = lambda ring, b: all(b[0] <= x <= b[2] and b[1] <= y <= b[3] for x, y in ring)
    return polygons_of([ring for ring in rings if len(ring) > 3 and not any(within(ring, b) for b in open_boxes)])
