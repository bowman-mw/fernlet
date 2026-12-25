/* A Fernlet link in a browser — fernlet.com/plan/ and fernlet.com/recipe/.

   Reads the part of this page's address after the #, which a browser keeps to itself, and writes what
   is in it into the page as text. No cookies, no storage, no network requests, and the link is never
   logged or sent anywhere. The pages say what Fernlet is without this file.

   After the # comes "v1." and then base64url, with a "_" inserted after every 64 characters. Decoded:
   "C", frame version 1, "P" (plan) or "R" (recipe), the document's length (two bytes), the first four
   bytes of its SHA-256, then the document (JSON) as raw DEFLATE. The app applies the same rules. */
(function () {
  "use strict";

  var LIMITS = {
    packed: 5100, chunk: 64, header: 9, document: 12 * 1024,
    days: 30, sessions: 4, exercises: 20, ingredients: 100, steps: 60,
    name: 80, ingredientName: 200, unit: 40, text: 2000,
    sets: 20, rest: 900, minutes: 1440, servings: 99, quantity: 5000, grams: 10000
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
        index: index,
        sessions: list(day.sessions, LIMITS.sessions).map(function (one) { return session(one, title); })
      };
    });
    read.sort(function (a, b) { return a.index - b.index; });
    var policy = isObject(raw.startPolicy) ? raw.startPolicy : {};
    return {
      title: clean(raw.title, LIMITS.name) || "Workout plan",
      start: policy.kind === "fixedDate" ? startDate(policy.dayKey) : null,
      days: read
    };
  }

  function session(raw, dayTitle) {
    return {
      title: clean(raw.title, LIMITS.name) || dayTitle || "Workout",
      minutes: whole(raw.durationMinutes, LIMITS.minutes),
      conditioning: clean(raw.conditioning, LIMITS.text),
      exercises: list(raw.exercises, LIMITS.exercises).map(function (one) {
        return {
          name: clean(one.name, LIMITS.name),
          sets: whole(one.sets, LIMITS.sets),
          reps: clean(typeof one.reps === "number" ? String(one.reps) : one.reps, LIMITS.name),
          rest: whole(one.restSeconds, LIMITS.rest),
          group: clean(one.superset, 2).toUpperCase()
        };
      })
    };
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

  /* The lines of a session. A superset (neighbours with one label, six at most) goes straight from one
     lift to the next, and rests after its last lift for as long as its first one says, as the app runs it. */
  function exerciseRows(exercises) {
    var rows = make("ul", "link-list"), members = 0, groupRest = 0;
    exercises.forEach(function (exercise, i) {
      var next = exercises[i + 1];
      if (!members) groupRest = exercise.rest;
      members += 1;
      var onward = exercise.group !== "" && next !== undefined && next.group === exercise.group && members < 6;
      var rest = onward ? "no rest, then the next" : "";
      var seconds = members > 1 ? groupRest : exercise.rest;
      if (!onward) {
        if (seconds) rest = "rest " + seconds + " s";
        members = 0;
      }
      add(rows, exerciseRow(exercise, rest));
    });
    return rows;
  }

  function exerciseRow(exercise, rest) {
    var dose = exercise.sets && exercise.reps ? exercise.sets + " × " + exercise.reps : exercise.reps;
    var right = add(make("span", "link-dose", dose), rest ? make("span", "link-rest", rest) : null);
    return add(make("li"), make("span", "", exercise.name), right);
  }

  function sessionBlock(one, when, open) {
    var number = one.exercises.length;
    var count = number ? counted(number, "exercise") : (one.minutes ? one.minutes + " min" : "");
    var opens = number > 0 || one.conditioning !== "";
    var row = add(make(opens ? "summary" : "div", "link-row"),
      make("span", "link-when", when), make("span", "link-name", one.title), make("span", "link-count", count));
    var block = make(opens ? "details" : "div", "link-day");
    add(block, row);
    if (!opens) return block;
    block.open = open;
    if (one.conditioning) add(block, make("p", "link-more", one.conditioning));
    if (number) add(block, exerciseRows(one.exercises));
    return block;
  }

  function planCards(read) {
    var card = make("div", "link-card"), shown = 0;
    var openCount = window.matchMedia("(min-width: 961px)").matches ? 2 : 1;
    read.days.forEach(function (day) {
      day.sessions.forEach(function (one) {
        add(card, sessionBlock(one, dayLabel(read.start, day.index, false), shown < openCount));
        shown += 1;
      });
    });
    return shown ? [card] : [];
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
    add(head, parts.get.cloneNode(true));
    var cards = make("div", "link-cards");
    (isPlan ? planCards(value) : recipeCards(value)).forEach(function (card) { add(cards, card); });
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

  window.addEventListener("hashchange", read);
  read();
})();
