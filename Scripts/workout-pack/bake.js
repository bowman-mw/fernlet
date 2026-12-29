/* Workout pack bake driver (macOS JavaScriptCore through `osascript -l JavaScript`).
   Never run on its own: `Scripts/workout-pack/convert` evaluates it AFTER the approved, unchanged
   `movements.js` and `motion-engine.js` from WorkoutPack/Engine (concatenated in that order, as the
   tests' ExerciseAnimationLiveEngine evaluates them, and the app's engine did until build step 3), so it
   reads their global `movements`, `sampleExercise`, `socket` and `V` exactly as that bridge does. It only samples and copies fields; rounding and
   the compact layout happen in `convert`.

   Arguments: OUT MODE [FRAMES] [CUTS] [IDS]
     OUT     the JSON-lines file to write, one line per exercise.
     MODE    `frames`: the pose at t = i / FRAMES for i = 0 ... FRAMES (the closing frame included,
             so the camera's 49 framing samples are baked samples whenever FRAMES is a multiple of
             48), then, for every jump CUTS lists, the pose just before and at the jump.
             `midpoints`: the pose at t = (i + 0.5) / FRAMES, half-way between two baked frames, which
             the equivalence check compares the blended playback with.
             `cuts`: every jump in the motion (a side switch), found by scanning 384 steps and
             bisecting a large step to under 1e-9 of the loop; a jump is one the figure still makes
             across that width (more than CUT_UNITS). Written as [before, at] progress pairs.
     FRAMES  frames per loop (default 48).
     CUTS    JSON {id: [[before, at], ...]} from a `cuts` run (default none).
     IDS     comma-separated exercise ids to bake (default all).
   The pose is what the app's bridge `sample` returns (`poseOut(..., true)`).
   The code is under the Mozilla Public License 2.0 (LICENSE). */
function bakeRun(argv) {
  const outPath = argv[0], mode = argv[1] || 'frames', FRAMES = Number(argv[2] || 48);
  const cuts = argv[3] ? JSON.parse(argv[3]) : {};
  const only = argv[4] ? new Set(argv[4].split(',')) : null;
  const lines = [];
  for (const e of movements) {
    if (only && !only.has(e.id)) continue;
    if (mode === 'cuts') {
      lines.push(JSON.stringify({ id: e.id, cuts: e.hold ? [] : findCuts(e) }));
      continue;
    }
    const row = { id: e.id, framesPerLoop: FRAMES, hold: !!e.hold,
                  viewPreset: typeof e.viewPreset === 'string' ? e.viewPreset : null,
                  viewElevation: e.viewElevation ?? null, cuts: [], frames: [], reachErrors: 0, error: null };
    try {
      const times = [];
      if (e.hold) times.push(0);
      else if (mode === 'midpoints') for (let i = 0; i < FRAMES; i++) times.push((i + 0.5) / FRAMES);
      else {
        for (let i = 0; i <= FRAMES; i++) times.push(i / FRAMES);
        for (const pair of cuts[e.id] || []) {
          row.cuts.push({ before: pair[0], at: pair[1], beforeFrame: times.length, atFrame: times.length + 1 });
          times.push(pair[0], pair[1]);
        }
      }
      for (const t of times) {
        const p = sampleExercise(e, t);
        row.reachErrors += p.errors ? p.errors.length : 0;
        row.frames.push(poseOut(p));
      }
    } catch (err) {
      row.frames = [];
      row.error = String(err);
    }
    lines.push(JSON.stringify(row));
  }
  const text = $.NSString.alloc.initWithUTF8String(lines.join('\n') + '\n');
  const ok = text.writeToFileAtomicallyEncodingError(outPath, true, $.NSUTF8StringEncoding, null);
  return ok ? 'baked ' + lines.length : 'write failed';
}
// The app bridge's objectOut and poseOut (ExerciseAnimationEngine.bridgeSource), sockets included.
function objectOut(o) {
  const b = o.basis;
  return { type: o.type, color: o.color, points: o.points, width: o.width, center: o.center,
           size: o.size, basis: b ? { right: b.right, forward: b.forward, up: b.up } : null,
           axis: o.axis, half: o.half, radius: o.radius, length: o.length, direction: o.direction };
}
function poseOut(p) {
  return { center: p.center, view: p.view, hip: p.hip, up: p.up, forward: p.forward, right: p.right,
           hipRight: p.hipRight, shoulder: p.shoulder, head: p.head, headUp: p.headUp || null,
           headRight: p.headRight || null, grip: p.grip ? String(p.grip) : null,
           handStyle: typeof p.handStyle === 'string' ? p.handStyle : null, spine: p.spine, j: p.j,
           feet: p.feet.map(function (f) { return { ankle: f.ankle, right: f.right, forward: f.forward, up: f.up }; }),
           objects: p.objects.map(objectOut),
           sockets: [socket(p, -1), socket(p, 1), socket(p, -1, false), socket(p, 1, false)] };
}
// The figure's points (hip, shoulder, head, the spine, the 11 joints, the ankles): what a jump moves.
function bodyPoints(p) {
  const out = [p.hip, p.shoulder, p.head].concat(p.spine || []);
  for (const k of Object.keys(p.j).sort()) out.push(p.j[k]);
  for (const f of p.feet) out.push(f.ankle);
  return out;
}
function largestMove(e, a, b) {
  const p = bodyPoints(sampleExercise(e, a)), q = bodyPoints(sampleExercise(e, b));
  let worst = p.length === q.length ? 0 : Infinity;
  for (let i = 0; i < Math.min(p.length, q.length); i++) worst = Math.max(worst, V.len(V.sub(p[i], q[i])));
  return worst;
}
function findCuts(e) {
  const SCAN = 384, CUT_UNITS = 1, found = [];
  for (let i = 0; i < SCAN; i++) {
    let a = i / SCAN, b = (i + 1) / SCAN;
    if (largestMove(e, a, b) < 2) continue;
    for (let k = 0; k < 40 && b - a > 1e-9; k++) {
      const m = (a + b) / 2;
      if (largestMove(e, a, m) >= largestMove(e, m, b)) b = m; else a = m;
    }
    if (largestMove(e, a, b) > CUT_UNITS) found.push([a, b]);
  }
  return found;
}
function run(argv) { return bakeRun(argv); }
