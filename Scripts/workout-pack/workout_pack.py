"""Shared pieces of the workout pack tools (convert, validate): paths, the JSON writers, the compact
motion layout and its inverse. See WorkoutPack/README.md for the format itself.

Standard library only, so the scripts run on a bare Mac with /usr/bin/python3.
"""
from __future__ import annotations

import hashlib
import json
import os
import re

SCHEMA = 1
FRAMES_PER_LOOP = 48
# The frame counts a motion may be baked at: multiples of 48, so the camera's 49 framing samples
# (t = i / 48) are always baked frames. convert takes the first whose blend stays within BLEND_TOLERANCE.
FRAME_STEPS = [48, 96, 192, 384, 768]
# Model units (the figure is about 110 tall, hip at 61): the most any body or prop point may be off the
# live engine anywhere in the loop when playback blends two frames. Under one point on a tile.
BLEND_TOLERANCE = 0.5
PRECISION_DIGITS = 2

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PACK_DIR = os.path.join(ROOT, "WorkoutPack")
FILES_DIR = os.path.join(PACK_DIR, "Workouts")
PUBLISHED_DIR = os.path.join(PACK_DIR, "Published")
# {stored name: {"id": "exercise-NNN", "drawn": [every English drawn name that went out]}}, kept by lock-names.
NAME_LOCKS_PATH = os.path.join(PUBLISHED_DIR, f"Names-v{SCHEMA}.json")
TOKENS_PATH = os.path.join(os.path.dirname(__file__), "tokens.json")

# The sources the pack is built from (build step 2 on): the pack's own row files (Exercises, Animations,
# Aliases, HowTo), edited by hand in WorkoutPack/Workouts; the how-to text's string catalog, where the
# translators work; the approved engine, which the motions are baked from (since build step 3 it lives
# here and no longer ships in the app); and the stills, which live in the pack itself since step 3.
ENGINE_DIR = os.path.join(PACK_DIR, "Engine")
TEXT_CATALOG = os.path.join(PACK_DIR, "ExerciseText.xcstrings")

# File names inside WorkoutPack/Workouts/. The schema number is part of every name: a published file
# never changes, and a new layout gets a new name (as BrandedFoods-v1.sqlite).
MANIFEST = f"Manifest-v{SCHEMA}.json"
EXERCISES = f"Exercises-v{SCHEMA}.json"
ANIMATIONS = f"Animations-v{SCHEMA}.json"
ALIASES = f"Aliases-v{SCHEMA}.json"
HOWTO = f"HowTo-v{SCHEMA}.json"
# Optional: {stored name: [English names a screen drew before today's]}.
FORMER_NAMES = f"FormerNames-v{SCHEMA}.json"
TEXT_DIR = f"Text-v{SCHEMA}"
MOTIONS_DIR = f"Motions-v{SCHEMA}"
STILLS_PACK_DIR = f"Stills-v{SCHEMA}"
STILLS_DIR = os.path.join(FILES_DIR, STILLS_PACK_DIR)

# The pose channels that hold model-space points (measured by the equivalence check).
POINT_CHANNELS = ["hip", "shoulder", "head", "center"]
TEXT_FIELDS = ["name", "mistake", "easier"]


def sha256_file(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for block in iter(lambda: handle.read(1 << 16), b""):
            digest.update(block)
    return digest.hexdigest()


def read_json(path: str):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def write_json(path: str, value, compact: bool = False) -> None:
    """Writes UTF-8 JSON with a trailing newline: indented (diffable) or compact (motions)."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if compact:
        text = json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    else:
        text = json.dumps(value, ensure_ascii=False, indent=2)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text + "\n")


def normalized(name: str) -> str:
    """WorkoutExerciseCatalog.foldedName: trimmed, lowercased, inner whitespace collapsed."""
    return " ".join(name.lower().split())


def published_manifests() -> list[str]:
    """The manifests of the packs that went out (the folder also holds the name locks)."""
    return [os.path.join(PUBLISHED_DIR, name) for name in sorted(os.listdir(PUBLISHED_DIR))
            if name.startswith("Manifest-") and name.endswith(".json")]


def drawn_names(files_dir: str) -> dict[str, str]:
    """Stored name -> the English name a screen draws, for every how-to entry with English text."""
    english = read_json(os.path.join(files_dir, TEXT_DIR, "en.json"))
    entries = read_json(os.path.join(files_dir, HOWTO))
    drawn = {entry["name"]: english.get(f"exercise.{entry['keyStem']}.name") for entry in entries}
    return {name: text for name, text in drawn.items() if text}


def former_names(files_dir: str) -> dict[str, list[str]]:
    path = os.path.join(files_dir, FORMER_NAMES)
    return read_json(path) if os.path.exists(path) else {}


def quantize(value):
    """Rounds every float to PRECISION_DIGITS places; whole numbers become ints and -0 becomes 0."""
    if isinstance(value, bool) or value is None or isinstance(value, str):
        return value
    if isinstance(value, (int, float)):
        rounded = round(float(value), PRECISION_DIGITS)
        if rounded == 0:
            return 0
        return int(rounded) if rounded == int(rounded) else rounded
    if isinstance(value, list):
        return [quantize(item) for item in value]
    if isinstance(value, dict):
        return {key: quantize(item) for key, item in value.items()}
    raise TypeError(f"unexpected value {value!r}")


def strip_undefined(shape: dict) -> dict:
    """Drops the keys the engine left undefined (JSON.stringify omits them; the decoder reads them
    as absent), keeping `basis: null` because the bridge writes it explicitly."""
    return {key: value for key, value in shape.items() if value is not None or key == "basis"}


def skeleton(value):
    """A value with every number replaced by 0: two values with one skeleton differ only in numbers."""
    if isinstance(value, bool) or value is None or isinstance(value, str):
        return value
    if isinstance(value, (int, float)):
        return 0
    if isinstance(value, list):
        return [skeleton(item) for item in value]
    return {key: skeleton(value[key]) for key in sorted(value)}


def numbers(value) -> list:
    """The numbers of a value, depth first, object keys in sorted order (the track order)."""
    if isinstance(value, bool) or value is None or isinstance(value, str):
        return []
    if isinstance(value, (int, float)):
        return [value]
    if isinstance(value, list):
        return [n for item in value for n in numbers(item)]
    return [n for key in sorted(value) for n in numbers(value[key])]


def fill(template, values: list, position: list):
    """`template` with its numbers replaced, in track order, by `values` (position is a 1-item cursor)."""
    if isinstance(template, bool) or template is None or isinstance(template, str):
        return template
    if isinstance(template, (int, float)):
        position[0] += 1
        return values[position[0] - 1]
    if isinstance(template, list):
        return [fill(item, values, position) for item in template]
    return {key: fill(template[key], values, position) for key in sorted(template)}


def encode_values(values: list) -> dict:
    """One channel over a run of frames: `{"value": v}` when it never changes; `{"template": v0,
    "tracks": [[...], ...]}` when only its numbers change, one track per number in hundredths (the first
    frame's value, then the change from each frame to the next); else `{"frames": [v0, v1, ...]}`."""
    if all(value == values[0] for value in values):
        return {"value": values[0]}
    if any(skeleton(value) != skeleton(values[0]) for value in values):
        return {"frames": values}
    columns = list(zip(*(numbers(value) for value in values)))
    tracks = []
    for column in columns:
        hundredths = [round(n * 100) for n in column]
        tracks.append([hundredths[0]] + [b - a for a, b in zip(hundredths, hundredths[1:])])
    return {"template": values[0], "tracks": tracks}


def decode_values(encoded: dict, count: int) -> list:
    """The inverse of encode_values: the channel's value in each of `count` frames."""
    if "value" in encoded:
        return [encoded["value"]] * count
    if "frames" in encoded:
        return list(encoded["frames"])
    sums = []
    for track in encoded["tracks"]:
        total, column = 0, []
        for step in track:
            total += step
            column.append(quantize(total / 100))
        sums.append(column)
    return [fill(encoded["template"], [column[f] for column in sums], [0]) for f in range(count)]


def compact_motion(raw: dict) -> dict:
    """The compact layout of one baked exercise (see WorkoutPack/README.md, "Motions")."""
    frames = [quantize(frame) for frame in raw["frames"]]
    channels: dict[str, list] = {}
    for frame in frames:
        for key, value in frame.items():
            if key == "j":
                for joint, point in value.items():
                    channels.setdefault(f"j.{joint}", []).append(point)
            elif key != "objects":
                channels.setdefault(key, []).append(value)
    for key, values in channels.items():
        if len(values) != len(frames):
            raise ValueError(f"{raw['id']}: channel {key} missing from some frames")
    runs = []
    for number, frame in enumerate(frames):
        shapes = [strip_undefined(shape) for shape in frame["objects"]]
        kinds = [skeleton(shape) for shape in shapes]
        if runs and runs[-1]["kinds"] == kinds:
            runs[-1]["shapes"].append(shapes)
        else:
            runs.append({"from": number, "kinds": kinds, "shapes": [shapes]})
    shape_runs = []
    for run in runs:
        slots = [encode_values([shapes[slot] for shapes in run["shapes"]]) for slot in range(len(run["kinds"]))]
        shape_runs.append({"from": run["from"], "count": len(run["shapes"]), "slots": slots})
    return {
        "id": raw["id"], "schema": SCHEMA, "framesPerLoop": raw["framesPerLoop"],
        "frameCount": len(frames), "hold": raw["hold"],
        "viewPreset": raw["viewPreset"], "viewElevation": raw["viewElevation"], "cuts": raw["cuts"],
        "body": {key: encode_values(values) for key, values in channels.items()},
        "shapeRuns": shape_runs,
    }


def expand_motion(motion: dict) -> list[dict]:
    """The inverse of compact_motion: one full pose per frame, in the bridge's field names."""
    count = motion["frameCount"]
    poses: list[dict] = [{"j": {}} for _ in range(count)]
    for key, encoded in motion["body"].items():
        for pose, value in zip(poses, decode_values(encoded, count)):
            if key.startswith("j."):
                pose["j"][key[2:]] = value
            else:
                pose[key] = value
    for run in motion["shapeRuns"]:
        slots = [decode_values(slot, run["count"]) for slot in run["slots"]]
        for offset in range(run["count"]):
            poses[run["from"] + offset]["objects"] = [values[offset] for values in slots]
    return poses


def blend(a, b, u: float):
    """Straight blend of two poses' numbers (strings, booleans and nulls come from `a`). Shapes blend
    pairwise when both frames draw the same kinds in the same order, else the nearer frame's are kept."""
    if isinstance(a, bool) or a is None or isinstance(a, str):
        return a
    if isinstance(a, (int, float)):
        return a + (b - a) * u
    if isinstance(a, list):
        if len(a) != len(b):
            return a if u < .5 else b
        return [blend(x, y, u) for x, y in zip(a, b)]
    if isinstance(a, dict):
        if set(a) != set(b) or a.get("type") != b.get("type"):
            return a if u < .5 else b
        return {key: blend(a[key], b[key], u) for key in a}
    raise TypeError(f"unexpected value {a!r}")


def sample(motion: dict, poses: list[dict], t: float) -> dict:
    """The reference player: the pose at loop progress t (0...1) from a motion's expanded frames.
    Blends the two baked frames around t, never across a cut: before a cut it blends towards the pose
    just before the jump, after it from the pose at the jump."""
    if motion["hold"]:
        return poses[0]
    steps = motion["framesPerLoop"]
    t = min(max(t, 0.0), 1.0)
    i = min(int(t * steps), steps - 1)
    start, end = i / steps, (i + 1) / steps
    for cut in motion["cuts"]:
        if start < cut["at"] <= end:
            if t < cut["at"]:
                span = cut["before"] - start
                u = 1.0 if span <= 0 else min((t - start) / span, 1.0)
                return blend(poses[i], poses[cut["beforeFrame"]], u)
            span = end - cut["at"]
            u = 0.0 if span <= 0 else (t - cut["at"]) / span
            return blend(poses[cut["atFrame"]], poses[i + 1], u)
    return blend(poses[i], poses[i + 1], t * steps - i)


def largest_error(pose: dict, live: dict) -> tuple[float, float]:
    """The largest distance of a body point and of a shape point between two poses."""
    body = max((dist(a, b) for a, b in zip(pose_points(pose), pose_points(live))), default=0.0)
    props = 0.0
    for sa, sb in zip(pose["objects"], live["objects"]):
        for a, b in zip(shape_points(sa), shape_points(sb)):
            props = max(props, dist(a, b))
    return body, props


def dist(a, b) -> float:
    return sum((x - y) ** 2 for x, y in zip(a, b)) ** .5


def pose_points(pose: dict) -> list[list[float]]:
    """Every model-space point a pose positions the figure with, in a fixed order."""
    points = [pose[key] for key in POINT_CHANNELS if isinstance(pose.get(key), list)]
    points += [pose["j"][joint] for joint in sorted(pose["j"])]
    points += list(pose.get("spine") or [])
    points += [foot["ankle"] for foot in pose.get("feet") or []]
    points += list(pose.get("sockets") or [])
    return points


def shape_points(shape: dict) -> list[list[float]]:
    points = list(shape.get("points") or [])
    if isinstance(shape.get("center"), list):
        points.append(shape["center"])
    return points


def swift_string_literals(text: str) -> list[str]:
    return [json.loads(f'"{body}"') for body in re.findall(r'"((?:[^"\\]|\\.)*)"', text)]
