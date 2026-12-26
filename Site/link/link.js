/* A Fernlet link in a browser — fernlet.com/plan/ and fernlet.com/recipe/.

   Reads the part of this page's address after the #, which a browser keeps to itself, and writes what
   is in it into the page as text. No cookies, no storage, no network requests, and the link is never
   logged or sent anywhere. The pages say what Fernlet is without this file.

   A plan is shown one day at a time. Which day is showing is kept in this script's own memory and
   nowhere else: not in the address, and not in any storage.

   After the # comes "v1." and then base64url, with a "_" inserted after every 64 characters. Decoded:
   "C", frame version 1, "P" (plan) or "R" (recipe), the document's length (two bytes), the first four
   bytes of its SHA-256, then the document (JSON) as raw DEFLATE. The app applies the same rules. */
(function () {
  "use strict";

  var LIMITS = {
    packed: 5100, chunk: 64, header: 9, document: 12 * 1024,
    days: 30, sessions: 4, exercises: 20, ingredients: 100, steps: 60,
    name: 80, ingredientName: 200, unit: 40, text: 2000, planText: 5000,
    sets: 20, rest: 900, change: 30, group: 6, minutes: 1440, miles: 1000,
    servings: 99, quantity: 5000, grams: 10000
  };
  var VERSION = 1, NEWEST_PLAN_SCHEMA = 2;
  var BROKEN = "broken", NEWER = "newer", CANT = "cant";
  var WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
  var MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  var FRACTIONS = [[0.25, "¼"], [1 / 3, "⅓"], [0.5, "½"], [2 / 3, "⅔"], [0.75, "¾"]];

  var kind = document.body.getAttribute("data-kind");
  var root = document.getElementById("link-root");
  if (!root) return;
  /* The page's own static parts, kept aside so a later render can put them back. */
  var parts = {
    head: root.querySelector(".link-head"), cant: document.getElementById("link-cant"),
    get: document.getElementById("link-get"), about: document.getElementById("link-about"),
    note: document.getElementById("link-note")
  };
  var latest = 0;
  /* The plan's day viewer while a plan is showing, for the arrow keys. */
  var viewer = null;

  /* ── Reading the link ──────────────────────────── */

  function need(condition, reason) {
    if (!condition) throw reason || BROKEN;
  }

  /* The text with its separators taken out by position: "_" is in the alphabet too. */
  function unseparated(text) {
    var pieces = [];
    for (var at = 0; at < text.length; at += LIMITS.chunk + 1) {
      pieces.push(text.slice(at, at + LIMITS.chunk));
      var mark = at + LIMITS.chunk;
      if (mark < text.length) need(text.charAt(mark) === "_" && mark + 1 < text.length);
    }
    return pieces.join("");
  }

  function frameBytes(fragment) {
    var prefix = /^v([0-9]{1,6})\./.exec(fragment);
    need(prefix);
    need(Number(prefix[1]) <= VERSION, NEWER);
    need(Number(prefix[1]) === VERSION);
    var packed = fragment.slice(prefix[0].length);
    need(packed.length > 0 && packed.length <= LIMITS.packed);
    var text = unseparated(packed);
    need(/^[A-Za-z0-9_-]+$/.test(text) && text.length % 4 !== 1);
    var standard = text.replace(/-/g, "+").replace(/_/g, "/");
    var binary = window.atob(standard + "===".slice((standard.length + 3) % 4));
    /* One spelling only: spare bits set in the last character mean it was changed. */
    need(window.btoa(binary).replace(/=+$/, "") === standard);
    var bytes = new Uint8Array(binary.length);
    for (var i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return bytes;
  }

  /* Inflates raw DEFLATE, never past the length the frame declares. */
  async function inflate(compressed, length) {
    var stream;
    try {
      stream = new window.DecompressionStream("deflate-raw");
    } catch (unsupported) {
      throw CANT;
    }
    var writer = stream.writable.getWriter();
    /* A damaged stream fails on the reading side, which is where it is caught. */
    writer.write(compressed).catch(function () {});
    writer.close().catch(function () {});
    var reader = stream.readable.getReader(), output = new Uint8Array(length), count = 0;
    for (var turn = 0; turn <= length; turn++) {
      var step = await reader.read();
      if (step.done) {
        need(count === length);
        return output;
      }
      if (count + step.value.length > length) break;
      output.set(step.value, count);
      count += step.value.length;
    }
    reader.cancel().catch(function () {});
    throw BROKEN;
  }

  async function readDocument(fragment) {
    var frame = frameBytes(fragment);
    need(frame.length > LIMITS.header && frame[0] === 0x43);
    need(frame[1] <= VERSION, NEWER);
    need(frame[1] === VERSION && frame[2] === (kind === "plan" ? 0x50 : 0x52));
    var length = frame[3] * 256 + frame[4];
    need(length > 0 && length <= LIMITS.document);
    need(window.DecompressionStream && window.TextDecoder && window.crypto && window.crypto.subtle, CANT);
    var bytes = await inflate(frame.subarray(LIMITS.header), length);
    var digest = new Uint8Array(await window.crypto.subtle.digest("SHA-256", bytes));
    for (var i = 0; i < 4; i++) need(digest[i] === frame[5 + i]);
    return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  }

  /* ── Checking what it says ─────────────────────── */

  function isObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
  }

  /* A string from the link: control and direction-override characters out, and no longer than `limit`. */
  function clean(value, limit) {
    if (typeof value !== "string") return "";
    var plain = value.replace(/[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069]/g, "").trim();
    return Array.from(plain).slice(0, limit).join("");
  }

  /* A list from the link. One that is too long is refused, as the app refuses it. */
  function list(value, limit) {
    if (value === undefined || value === null) return [];
    need(Array.isArray(value) && value.length <= limit && value.every(isObject));
    return value;
  }

  function whole(value, max) {
    return typeof value === "number" && isFinite(value) && value > 0 ? Math.min(Math.floor(value), max) : 0;
  }

  /* Seconds from the link, 0 included; null when the link gives none. */
  function seconds(value, max) {
    return typeof value === "number" && isFinite(value) && value >= 0 ? Math.min(Math.floor(value), max) : null;
  }

  function content(doc) {
    need(isObject(doc) && doc.format === "fernlet.coach.link" && typeof doc.version === "number");
    need(doc.version <= VERSION, NEWER);
    need(doc.version === VERSION && typeof doc.id === "string" && typeof doc.made === "number");
    var mine = kind === "plan" ? doc.plan : doc.recipe;
    var other = kind === "plan" ? doc.recipe : doc.plan;
    need(isObject(mine) && (other === undefined || other === null));
    var coach = isObject(doc.coach) ? clean(doc.coach.name, LIMITS.name) : "";
    return { coach: coach, value: kind === "plan" ? plan(mine) : recipe(mine) };
  }

  function plan(raw) {
    need(!(raw.schemaVersion > NEWEST_PLAN_SCHEMA), NEWER);
    need(raw.format === undefined || raw.format === "fernlet.coach.plan");
    need(typeof raw.planID === "string" && ((raw.days && raw.days.length) || (raw.edits && raw.edits.length)));
    var days = list(raw.days, LIMITS.days), counted = days.every(function (day) { return !day.dayIndex; });
    var read = days.map(function (day, i) {
      var index = counted ? i + 1 : day.dayIndex;
      need(Number.isInteger(index) && index >= 1 && index <= 366);
      var title = clean(day.title, LIMITS.name);
      return {
        index: index, title: title,
        sessions: list(day.sessions, LIMITS.sessions).map(function (one) { return session(one, title); })
      };
    });
    read.sort(function (a, b) { return a.index - b.index; });
    var policy = isObject(raw.startPolicy) ? raw.startPolicy : {};
    return {
      title: clean(raw.title, LIMITS.name) || "Workout plan",
      notes: clean(raw.notes, LIMITS.planText),
      start: policy.kind === "fixedDate" ? startDate(policy.dayKey) : null,
      days: read
    };
  }

  function session(raw, dayTitle) {
    var miles = raw.distanceMiles;
    return {
      title: clean(raw.title, LIMITS.name) || dayTitle || "Workout",
      minutes: whole(raw.durationMinutes, LIMITS.minutes),
      miles: typeof miles === "number" && miles > 0 && miles <= LIMITS.miles ? Math.round(miles * 100) / 100 : 0,
      effort: whole(raw.effort, 10),
      notes: clean(raw.notes, LIMITS.planText),
      conditioning: clean(raw.conditioning, LIMITS.planText),
      exercises: list(raw.exercises, LIMITS.exercises).map(exercise)
    };
  }

  /* One exercise as the link gives it. A superset label is one of the app's ten; anything else is none. */
  function exercise(one) {
    var group = clean(one.superset, 2).toUpperCase();
    return {
      name: clean(one.name, LIMITS.name),
      sets: whole(one.sets, LIMITS.sets),
      reps: clean(typeof one.reps === "number" ? String(one.reps) : one.reps, LIMITS.name),
      rest: seconds(one.restSeconds, LIMITS.rest),
      change: seconds(one.switchSeconds, LIMITS.change),
      group: /^[A-HJK]$/.test(group) ? group : "",
      drop: dropSet(one.dropSet),
      weight: weight(one.weight),
      cue: clean(one.guidance, LIMITS.planText),
      how: clean(one.description, LIMITS.planText),
      block: clean(one.block, LIMITS.name),
      backup: isObject(one.backup) ? clean(one.backup.name, LIMITS.name) : ""
    };
  }

  /* The coach's weight, as "60 kg": a number above 0, at most 5,000, with at most two decimals, in kg or
     lb, shown as it was entered and never converted. Anything else is no weight, as in the app. */
  function weight(raw) {
    if (!isObject(raw) || typeof raw.value !== "number" || !isFinite(raw.value)) return "";
    if (raw.unit !== "kg" && raw.unit !== "lb") return "";
    var hundredths = raw.value * 100;
    if (!(raw.value > 0) || raw.value > 5000 || Math.abs(hundredths - Math.round(hundredths)) > 1e-6) return "";
    return String(Math.round(hundredths) / 100) + " " + raw.unit;
  }

  /* A drop set: `true` is half the weight to failure. The weight stays within 30 to 90 percent, as in the app. */
  function dropSet(raw) {
    if (raw !== true && !isObject(raw)) return null;
    var given = isObject(raw) && typeof raw.weightPercent === "number" && isFinite(raw.weightPercent);
    var percent = given ? Math.floor(raw.weightPercent) : 50;
    return { percent: Math.min(90, Math.max(30, percent)), reps: isObject(raw) ? whole(raw.reps, 50) : 0 };
  }

  /* "2026-12-21" as a UTC date, or null for anything that is not a real day. */
  function startDate(key) {
    var found = typeof key === "string" && /^(\d{4})-(\d{2})-(\d{2})$/.exec(key);
    if (!found) return null;
    var date = new Date(Date.UTC(Number(found[1]), Number(found[2]) - 1, Number(found[3])));
    return date.toISOString().slice(0, 10) === key ? date : null;
  }

  function recipe(raw) {
    need(!(raw.version > 1), NEWER);
    need(raw.format === "fernlet.recipe" && raw.version === 1);
    var lines = list(raw.ingredients, LIMITS.ingredients);
    var servings = Math.max(whole(raw.servings, LIMITS.servings), 1);
    return {
      name: clean(raw.name, LIMITS.ingredientName) || "Recipe",
      servings: servings,
      each: perServing(lines, servings),
      ingredients: lines.map(function (line) {
        return { name: clean(line.name, LIMITS.ingredientName), amount: amount(line.quantity, clean(line.unit, LIMITS.unit)) };
      }),
      steps: list(raw.steps, LIMITS.steps).map(function (step) { return clean(step.text, LIMITS.text); })
        .filter(Boolean)
    };
  }

  /* One serving's grams and calories from the lines' own numbers, counted as the app counts them:
     summed, divided, rounded to the gram; fibre at 2 kcal inside the carbs, alcohol at 7.
     Null when the link carries no numbers. */
  function perServing(lines, servings) {
    var total = { protein: 0, carbs: 0, fat: 0, alcohol: 0, fiber: 0 };
    lines.forEach(function (line) {
      var exact = isObject(line.preciseMacros) ? line.preciseMacros : line;
      Object.keys(total).forEach(function (key) {
        var grams = (key === "alcohol" || key === "fiber" ? line : exact)[key];
        if (typeof grams === "number" && grams > 0) total[key] += Math.min(grams, LIMITS.grams);
      });
    });
    var each = {};
    Object.keys(total).forEach(function (key) { each[key] = Math.round(total[key] / servings); });
    var fiber = Math.min(each.fiber, each.carbs);
    each.calories = each.protein * 4 + (each.carbs - fiber) * 4 + fiber * 2 + each.fat * 9 + each.alcohol * 7;
    return each.calories > 0 ? each : null;
  }

  function amount(quantity, unit) {
    if (typeof quantity !== "number" || !(quantity > 0) || quantity > LIMITS.quantity) return unit;
    var base = Math.floor(quantity), rest = quantity - base;
    var fraction = FRACTIONS.find(function (pair) { return Math.abs(pair[0] - rest) < 0.011; });
    var number = fraction ? (base ? base + " " : "") + fraction[1] : String(Math.round(quantity * 100) / 100);
    return unit ? number + " " + unit : number;
  }

  /* ── Writing the page ──────────────────────────── */

  /* Every string from the link goes in through textContent. */
  function make(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function add(parent) {
    for (var i = 1; i < arguments.length; i++) {
      if (arguments[i]) parent.appendChild(arguments[i]);
    }
    return parent;
  }

  function counted(number, one) {
    return number + " " + one + (number === 1 ? "" : "s");
  }

  function dayLabel(start, index, withMonth) {
    if (!start) return "Day " + index;
    var date = new Date(start.getTime() + (index - 1) * 86400000);
    return WEEKDAYS[date.getUTCDay()] + " " + date.getUTCDate() + (withMonth ? " " + MONTHS[date.getUTCMonth()] : "");
  }

  function planSummary(read) {
    if (!read.days.length) return "";
    var length = counted(read.days[read.days.length - 1].index, "day");
    var workouts = read.days.reduce(function (sum, day) { return sum + day.sessions.length; }, 0);
    var from = read.start ? " from " + dayLabel(read.start, 1, true) : "";
    return length + from + ", " + counted(workouts, "workout");
  }

  /* ── A plan, one day at a time ─────────────────── */

  function dayName(day) {
    return day.title || (day.sessions.length ? day.sessions[0].title : "Rest");
  }

  /* "90 s", "2 min", "2 min 30 s". */
  function restWords(time) {
    if (time < 120) return time + " s";
    return Math.floor(time / 60) + " min" + (time % 60 ? " " + (time % 60) + " s" : "");
  }

  /* A session's exercises as the app runs them: one at a time, or a superset (neighbours with one
     label, six at most) that goes from lift to lift and rests after its last one for as long as its
     first one says. */
  function units(exercises) {
    var found = [], open = null;
    exercises.forEach(function (exercise, i) {
      var next = exercises[i + 1];
      if (!open) open = { members: [], rest: exercise.rest, label: exercise.group, block: exercise.block };
      open.members.push(exercise);
      var onward = exercise.group !== "" && next !== undefined && next.group === exercise.group
        && open.members.length < LIMITS.group;
      if (!onward) {
        found.push(open);
        open = null;
      }
    });
    return found;
  }

  /* A large number or word with a small label under it. */
  function stat(value, label) {
    var cell = add(make("span", Array.from(value).length > 10 ? "link-stat long" : "link-stat"), make("b", "", value));
    if (label) add(cell, document.createTextNode(" "), make("span", "", label));
    return cell;
  }

  /* One exercise. `rest` is null inside a superset, whose rest is said once under it; `onward` is the
     line that leads to the superset's next lift. */
  function exerciseCard(exercise, rest, onward) {
    var card = add(make("li", "link-ex"), make("p", "link-exname", exercise.name)), stats = make("p", "link-stats");
    if (exercise.sets) add(stats, stat(String(exercise.sets), exercise.sets === 1 ? "set" : "sets"));
    if (exercise.reps) {
      var plain = /^\d+(\s*[-–]\s*\d+)?$/.test(exercise.reps);
      add(stats, stat(exercise.reps, plain ? (exercise.reps === "1" ? "rep" : "reps") : ""));
    }
    if (exercise.weight) add(stats, stat(exercise.weight, "weight"));
    if (rest !== null) add(stats, stat(restWords(rest), "rest"));
    if (stats.firstChild) add(card, stats);
    if (exercise.drop) {
      add(card, make("p", "link-extra", "Drop set after each set: " + exercise.drop.percent + "% of the weight, "
        + (exercise.drop.reps ? counted(exercise.drop.reps, "rep") : "to failure") + "."));
    }
    if (exercise.cue) add(card, make("p", "link-cue", exercise.cue));
    if (exercise.how) add(card, make("p", "link-label", "How to do it"), make("p", "link-how", exercise.how));
    if (exercise.backup) add(card, make("p", "link-extra", "Or instead: " + exercise.backup));
    if (onward) add(card, make("p", "link-onward", onward));
    return card;
  }

  function supersetCard(unit) {
    var members = make("ol", "link-exlist");
    unit.members.forEach(function (exercise, i) {
      var onward = "";
      if (i < unit.members.length - 1) {
        onward = exercise.change === null ? "Then the next"
          : (exercise.change ? exercise.change + " s to switch" : "Straight to the next");
      }
      add(members, exerciseCard(exercise, null, onward));
    });
    var card = add(make("li", "link-set"), make("p", "link-setname", "Superset " + unit.label), members);
    if (unit.rest !== null) add(card, make("p", "link-setrest", "Rest " + restWords(unit.rest) + " after each round."));
    return card;
  }

  /* The exercises of a session, under their blocks' names where the plan gives blocks. */
  function exerciseLists(exercises, blockTag) {
    var nodes = [], rows = null, block = null;
    units(exercises).forEach(function (unit) {
      if (!rows || unit.block !== block) {
        block = unit.block;
        if (block) nodes.push(make(blockTag, "link-blockname", block));
        rows = make("ol", "link-exlist");
        nodes.push(rows);
      }
      add(rows, unit.members.length > 1 ? supersetCard(unit) : exerciseCard(unit.members[0], unit.rest, ""));
    });
    return nodes;
  }

  function sessionBlock(one, titled) {
    var block = make("div", "link-session"), facts = [];
    if (titled) add(block, make("h3", "link-sessionname", one.title));
    if (one.minutes) facts.push(one.minutes + " min");
    if (one.miles) facts.push(one.miles + (one.miles === 1 ? " mile" : " miles"));
    if (one.effort) facts.push("Effort " + one.effort + " of 10");
    if (facts.length) add(block, make("p", "link-facts", facts.join(" · ")));
    if (one.notes) add(block, make("p", "link-cue", one.notes));
    if (one.conditioning) add(block, make("p", "link-cue", one.conditioning));
    exerciseLists(one.exercises, titled ? "h4" : "h3").forEach(function (node) { add(block, node); });
    return block;
  }

  function dayView(read, day) {
    var when = dayLabel(read.start, day.index, true), name = dayName(day);
    var title = add(make("h2", "link-daytitle"), make("span", "link-daywhen", when));
    if (name.toLowerCase() !== when.toLowerCase()) add(title, document.createTextNode(" "), make("span", "", name));
    title.id = "link-day-title";
    title.tabIndex = -1;
    var view = add(make("section", "link-dayview"), title);
    view.setAttribute("aria-labelledby", title.id);
    if (!day.sessions.length) add(view, make("p", "link-facts", "No workout this day."));
    day.sessions.forEach(function (one) {
      var titled = day.sessions.length > 1 || one.title.toLowerCase() !== name.toLowerCase();
      add(view, sessionBlock(one, titled));
    });
    return view;
  }

  /* The day list, the day that is showing, and Previous and Next. Opens on the first day. */
  function planViewer(read) {
    var days = read.days;
    if (!days.length) return null;
    var current = 0, chips = [], box = make("div", "link-viewer"), holder = make("div");
    var strip = make("nav", "link-days"), pager = make("div", "link-pager");
    var previous = make("button", "link-go"), next = make("button", "link-go next");
    strip.setAttribute("aria-label", "Days");
    previous.type = next.type = "button";

    function chipName(day) {
      var when = dayLabel(read.start, day.index, false), name = dayName(day);
      return name.toLowerCase() === when.toLowerCase() ? [when] : [when, name];
    }

    function fill(button, word, day) {
      button.hidden = !day;
      button.replaceChildren();
      if (day) add(button, make("b", "", word), document.createTextNode(" "), make("span", "", chipName(day).join(" · ")));
    }

    function draw() {
      chips.forEach(function (chip, i) {
        if (i === current) chip.setAttribute("aria-current", "true");
        else chip.removeAttribute("aria-current");
      });
      holder.replaceChildren(dayView(read, days[current]));
      fill(previous, "Previous", days[current - 1]);
      fill(next, "Next", days[current + 1]);
      var chip = chips[current];
      if (!chip) return;
      var left = chip.offsetLeft, right = left + chip.offsetWidth;
      if (left < strip.scrollLeft) strip.scrollLeft = left - 12;
      else if (right > strip.scrollLeft + strip.clientWidth) strip.scrollLeft = right - strip.clientWidth + 12;
    }

    /* Shows day `to`. Focus goes to the day's heading, so a screen reader starts there; with the arrow
       keys inside the day list it stays in the list. Nothing here is animated. */
    function go(to, keys) {
      if (to < 0 || to >= days.length || to === current) return false;
      var inList = keys && strip.contains(document.activeElement);
      current = to;
      draw();
      if (inList) {
        chips[current].focus();
        return true;
      }
      var title = holder.querySelector(".link-daytitle");
      title.focus({ preventScroll: true });
      var top = box.getBoundingClientRect().top;
      if (top < 0 || top > window.innerHeight * 0.5) box.scrollIntoView({ block: "start", behavior: "instant" });
      return true;
    }

    if (days.length > 1) {
      /* With dates, a week runs Sunday to Saturday, so the first and last can be short. With day numbers
         only there is no weekday to go by, and a week is seven days counted from day 1. */
      var lead = read.start ? read.start.getUTCDay() : 0;
      var weekOf = function (day) { return Math.floor((day.index - 1 + lead) / 7) + 1; };
      var weeks = weekOf(days[days.length - 1]) > 1, row = null, week = 0;
      days.forEach(function (day, i) {
        var number = weeks ? weekOf(day) : 1;
        if (number !== week) {
          week = number;
          row = make("ul");
          var group = make("div", "link-week");
          if (weeks) {
            group.setAttribute("role", "group");
            group.setAttribute("aria-label", "Week " + week);
            add(group, make("p", "link-weekname", "Week " + week));
          }
          add(strip, add(group, row));
        }
        var words = chipName(day), chip = add(make("button", "link-chip"), make("span", "", words[0]));
        if (words[1]) add(chip, document.createTextNode(" "), make("b", "", words[1]));
        chip.type = "button";
        chip.addEventListener("click", function () { go(i, false); });
        chips.push(chip);
        add(row, add(make("li"), chip));
      });
      previous.addEventListener("click", function () { go(current - 1, false); });
      next.addEventListener("click", function () { go(current + 1, false); });
      add(box, strip, holder, add(pager, previous, next));
    } else {
      add(box, holder);
    }
    draw();
    return { node: box, step: function (by) { return go(current + by, true); } };
  }

  function recipeSummary(read) {
    var servings = counted(read.servings, "serving"), each = read.each;
    if (!each) return servings;
    return servings + ". Each has " + each.calories + " calories, " + each.protein + " g protein, "
      + each.carbs + " g carbs, " + each.fat + " g fat.";
  }

  function recipeCards(read) {
    var cards = [];
    if (read.ingredients.length) {
      var ingredients = make("ul", "link-list");
      read.ingredients.forEach(function (line) {
        add(ingredients, add(make("li"), make("span", "", line.name), make("span", "link-amount", line.amount)));
      });
      cards.push(add(make("div", "link-card"), make("h2", "", "Ingredients"), ingredients));
    }
    if (read.steps.length) {
      var steps = make("ol", "link-list steps");
      read.steps.forEach(function (text, i) {
        add(steps, add(make("li"), make("span", "link-step", String(i + 1)), make("span", "", text)));
      });
      cards.push(add(make("div", "link-card"), make("h2", "", "Steps"), steps));
    }
    return cards;
  }

  function show(read) {
    var value = read.value, isPlan = kind === "plan";
    var head = make("div", "link-head");
    add(head, make("div", "eyebrow", isPlan ? "Workout plan" : "Recipe"),
      make("h1", "", isPlan ? value.title : value.name),
      make("p", "link-summary", isPlan ? planSummary(value) : recipeSummary(value)));
    if (read.coach) {
      var coach = /^coach\s/i.test(read.coach) ? read.coach : "Coach " + read.coach;
      add(head, make("p", "link-from", "The link says it’s from " + coach + ". This page can’t check that."));
    }
    if (isPlan && value.notes) add(head, make("p", "link-notes", value.notes));
    add(head, parts.get.cloneNode(true));
    var cards = make("div", "link-cards");
    viewer = isPlan ? planViewer(value) : null;
    if (viewer) add(cards, viewer.node);
    if (!isPlan) recipeCards(value).forEach(function (card) { add(cards, card); });
    root.classList.add("has-content");
    root.replaceChildren(head, cards);
    if (parts.note) {
      var note = parts.note.cloneNode(true);
      note.hidden = false;
      add(root, note);
    }
  }

  /* The pages with nothing from the link to show. */
  function refuse(reason) {
    var head = parts.head.cloneNode(true), about = parts.about.cloneNode(true);
    viewer = null;
    root.classList.remove("has-content");
    if (reason === CANT) {
      head.querySelector("#link-cant").hidden = false;
      root.replaceChildren(head, about);
      return;
    }
    head = make("div", "link-head");
    if (reason === NEWER) {
      add(head, make("h1", "", "Update Fernlet to open this"),
        make("p", "lede", "This " + kind + " was made with a newer version."));
    } else {
      add(head, make("h1", "", "This link is incomplete or damaged"), make("p", "lede",
        "Ask the person who sent it to send it again. If you copied it, make sure the whole link came along."));
    }
    root.replaceChildren(head, about);
  }

  async function read() {
    var turn = ++latest;
    var address = window.location.href, hash = address.indexOf("#");
    try {
      var doc = await readDocument(hash === -1 ? "" : address.slice(hash + 1));
      var found = content(doc);
      if (turn === latest) show(found);
    } catch (reason) {
      /* Nothing about the link is logged; an unexpected error reads as a damaged link. */
      if (turn === latest) refuse(reason === NEWER || reason === CANT ? reason : BROKEN);
    }
  }

  /* Left and right arrows move between a plan's days. */
  document.addEventListener("keydown", function (event) {
    if (!viewer || event.defaultPrevented || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
    if (viewer.step(event.key === "ArrowRight" ? 1 : -1)) event.preventDefault();
  });

  window.addEventListener("hashchange", read);
  read();
})();
