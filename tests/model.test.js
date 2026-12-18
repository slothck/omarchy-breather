// Run: node tests/model.test.js
const fs = require("fs")
const path = require("path")
const assert = require("assert")
const vm = require("vm")

const root = path.join(__dirname, "..")
const source = fs.readFileSync(path.join(root, "BreatherModel.js"), "utf8").replace(/^\.pragma library\s*$/m, "")
const sandbox = { module: { exports: {} } }
vm.runInNewContext(source, sandbox)
const M = sandbox.module.exports
const library = JSON.parse(fs.readFileSync(path.join(root, "exercises.json"), "utf8"))

let failures = 0
function test(name, fn) {
  try { fn(); console.log("ok   " + name) }
  catch (e) { failures++; console.log("FAIL " + name + "\n     " + e.message) }
}
const eq = (a, b) => assert.deepStrictEqual(JSON.parse(JSON.stringify(a)), b)

const NOW = new Date(2026, 11, 18, 10, 0, 0).getTime()
function settingsWith(equipment, extra) {
  return M.normalizeSettings(Object.assign({
    profiles: { home: { equipment }, office: { equipment: ["desk"] } },
    bands: [
      { type: "loop", label: "red", kg: 10 },
      { type: "loop", label: "yellow", kg: 4 },
      { type: "loop", label: "black", kg: 20 },
      { type: "mini", label: "green", kg: 12 }
    ]
  }, extra || {}))
}

test("library: ids unique, categories and equipment known, both languages", () => {
  const ids = new Set()
  for (const ex of library.exercises) {
    assert(!ids.has(ex.id), "duplicate " + ex.id); ids.add(ex.id)
    assert(/^[a-z0-9_]+$/.test(ex.id), ex.id)
    assert(M.CATEGORIES.includes(ex.category), ex.id + " category")
    for (const req of ex.equipment) for (const id of req.split("|")) assert(M.EQUIPMENT.includes(id), ex.id + " " + id)
    for (const lang of ["en", "pl"]) {
      assert(ex.name[lang] && ex.dose[lang], ex.id + " " + lang)
      assert(ex.cues[lang].length >= 2, ex.id + " cues " + lang)
    }
    if (ex.evidence) assert(library.evidence[ex.evidence], ex.id + " evidence")
  }
  for (const c of M.CATEGORIES) assert(library.exercises.some(e => c === e.category && e.equipment.length === 0), "no-equipment " + c)
})

test("settings: defaults, clamps, unknown equipment and bad bands dropped", () => {
  const s = M.normalizeSettings({ workMinutes: 3, profile: "gym", profiles: { home: { equipment: ["desk", "laser", "desk"] } },
    bands: [{ type: "rope", kg: 3 }, { type: "loop", label: "x\u0007y", kg: "9" }], links: { "Bad Key": "x", ok_key: "/a" } })
  eq(s.workMinutes, 15); eq(s.profile, "home"); eq(s.profiles.home.equipment, ["desk"])
  eq(s.bands, [{ type: "loop", label: "xy", kg: 9 }]); eq(s.links, { ok_key: "/a" })
  eq(M.normalizeSettings(null).workMinutes, 50)
})

test("state: garbage in, clean state out", () => {
  const s = M.normalizeState({ days: { "nope": {}, "2026-12-18": { done: "2", byCategory: { neck: 1, fake: 4 } } },
    disabled: ["a", "a", 5, "B"], lastDone: { x: "nan" }, progress: { y: { bandStep: 99 } } })
  eq(s.days["2026-12-18"].done, 2); eq(s.days["2026-12-18"].byCategory, { neck: 1 })
  eq(s.disabled, ["a"]); eq(s.lastDone, {}); eq(s.progress.y.bandStep, 20)
})

test("category: a day's order, every second break a position change", () => {
  let st = M.defaultState()
  const seen = []
  for (let i = 0; i < 12; i++) {
    const c = M.chooseCategory(st, NOW)
    seen.push(c)
    st = M.record(st, "done", { id: "x" + i }, c, NOW)
  }
  eq(seen, ["neck", "move", "snack", "move", "neck", "move", "snack", "move", "snack", "move", "mobility", "move"])
})

test("pick: the daily band exercise first, then the rest of the neck pool", () => {
  const s = settingsWith(["loop_band", "door_anchor"])
  let st = M.defaultState()
  for (let i = 0; i < 5; i++) eq(M.pickExercise(library, s, st, NOW, { category: "neck", random: () => 0.99 }).exercise.id, "band_lateral_raise")
  st = M.record(st, "done", { id: "band_lateral_raise" }, "neck", NOW)
  const next = M.pickExercise(library, s, st, NOW, { category: "neck", random: () => 0 }).exercise.id
  assert(next !== "band_lateral_raise", next)
  const tomorrow = M.pickExercise(library, s, st, NOW + 86400000, { category: "neck", random: () => 0.99 }).exercise.id
  eq(tomorrow, "band_lateral_raise")
})

test("pick: respects equipment, floor and disabled", () => {
  const office = settingsWith([], { profile: "office" })
  const st = M.defaultState()
  for (let i = 0; i < 30; i++) {
    const p = M.pickExercise(library, office, st, NOW, { random: () => (i % 3) / 3 })
    assert(p, "something to pick")
    assert(p.exercise.place !== "floor", "no floor in office: " + p.exercise.id)
    for (const req of p.exercise.equipment) assert(req === "desk", "office has only the desk: " + p.exercise.id)
  }
  const home = settingsWith(["loop_band"])
  const p = M.pickExercise(library, home, M.disable(st, "band_lateral_raise"), NOW, { category: "neck", random: () => 0 })
  assert(p.exercise.id !== "band_lateral_raise")
  assert(!p.exercise.equipment.includes("door_anchor"), "no anchor owned")
})

test("pick: the exercise done longest ago comes first", () => {
  const s = settingsWith([])
  let st = M.defaultState()
  st = M.record(st, "done", { id: "chin_tuck" }, "neck", NOW - 1000)
  const p = M.pickExercise(library, s, st, NOW, { category: "neck", random: () => 0 })
  eq(p.exercise.id, "wall_slide")
})

test("pick: 'other' excludes the current one but never comes back empty", () => {
  const s = settingsWith([])
  const p = M.pickExercise(library, s, M.defaultState(), NOW, { category: "neck", excludeId: "chin_tuck", random: () => 0 })
  assert(p.exercise.id !== "chin_tuck")
})

test("band: lightest fitting band, steps up when too easy, then reps", () => {
  const s = settingsWith(["loop_band"])
  const ex = library.exercises.find(e => e.id === "band_lateral_raise")
  let st = M.defaultState()
  eq(M.resolveBand(ex, s, st).band.label, "yellow")
  let r = M.makeHarder(ex, s, st); eq(r.change, "band"); st = r.state
  eq(M.resolveBand(ex, s, st).band.label, "red")
  st = M.makeHarder(ex, s, st).state
  eq(M.resolveBand(ex, s, st).band.label, "black")
  r = M.makeHarder(ex, s, st); eq(r.change, "reps")
  eq(M.repsFor(ex, r.state), 12 + 2)
  const row = library.exercises.find(e => e.id === "band_row")
  eq(M.resolveBand(row, s, M.defaultState()).band.label, "red")
  const bridge = library.exercises.find(e => e.id === "glute_bridge")
  eq(M.resolveBand(bridge, settingsWith(["mini_band", "mat"]), M.defaultState()).band.label, "green")
  eq(M.resolveBand(bridge, settingsWith(["mat"]), M.defaultState()), null)
})

test("record and stats: today and the last seven days", () => {
  let st = M.defaultState()
  st = M.record(st, "done", { id: "a" }, "neck", NOW)
  st = M.record(st, "natural", null, null, NOW)
  st = M.record(st, "snoozed", null, null, NOW)
  st = M.record(st, "done", { id: "b" }, "snack", NOW - 3 * 86400000)
  st = M.record(st, "done", { id: "c" }, "snack", NOW - 9 * 86400000)
  eq(M.stats(st, NOW), { todayDone: 1, todayNatural: 1, todayWater: 0, weekDone: 2, weekNatural: 1 })
  eq(st.breakCount, 3)
  const old = M.record(st, "done", { id: "d" }, "move", NOW + 200 * 86400000)
  eq(Object.keys(old.days).length, 1)
})

test("links: web, home and absolute paths only", () => {
  eq(M.resolveLink("https://example.com/a", "/home/u"), "https://example.com/a")
  eq(M.resolveLink("~/Documents/band guide.pdf", "/home/u"), "file:///home/u/Documents/band%20guide.pdf")
  eq(M.resolveLink("javascript:alert(1)", "/home/u"), "")
  eq(M.resolveLink("relative/file", "/home/u"), "")
})

test("localized: language, base language, English", () => {
  eq(M.localized({ en: "a", pl: "b" }, "pl"), "b")
  eq(M.localized({ en: "a", pt: "c" }, "pt-BR"), "c")
  eq(M.localized({ en: "a" }, "de"), "a")
})

test("session: kept across a quick restart, new after a long gap", () => {
  const brk = 5 * 60000
  const kept = M.resumeSession({ workStartMs: NOW - 30 * 60000, focusUntilMs: NOW + 1000, snoozeUntilMs: 0, lastSeenMs: NOW - 60000 }, NOW, brk)
  eq(kept.workStartMs, NOW - 30 * 60000); eq(kept.focusUntilMs, NOW + 1000); eq(kept.lastSeenMs, NOW)
  const fresh = M.resumeSession({ workStartMs: NOW - 30 * 60000, focusUntilMs: NOW - 1, snoozeUntilMs: NOW + 5, lastSeenMs: NOW - 6 * 60000 }, NOW, brk)
  eq(fresh.workStartMs, NOW); eq(fresh.focusUntilMs, 0); eq(fresh.snoozeUntilMs, 0)
  eq(M.resumeSession(M.defaultState().session, NOW, brk).workStartMs, NOW)
  eq(M.normalizeState({ session: { workStartMs: "x", lastSeenMs: 5 } }).session, { workStartMs: 0, focusUntilMs: 0, snoozeUntilMs: 0, restSinceMs: 0, snoozeStreak: 0, lastSeenMs: 5, windDownSnoozeUntilMs: 0 })
  eq(M.resumeSession({ workStartMs: NOW - 1000, restSinceMs: NOW - 900, lastSeenMs: NOW - 6 * 60000 }, NOW, brk).restSinceMs, 0)
})

test("video: browsers and video players count, music players do not", () => {
  const s = M.normalizeSettings({})
  assert(M.isVideoApp("Chrome", "google-chrome", s))
  assert(M.isVideoApp("Brave", "brave-browser", s))
  assert(M.isVideoApp("Mozilla Firefox", "firefox", s))
  assert(M.isVideoApp("mpv", "mpv", s))
  assert(!M.isVideoApp("Spotify", "spotify", s))
  assert(!M.isVideoApp("", "", s))
  const own = M.normalizeSettings({ videoApps: ["Rhythmbox"], audioApps: ["brave", 7] })
  eq(own.videoApps, ["rhythmbox"]); eq(own.audioApps, ["brave"])
  assert(M.isVideoApp("Rhythmbox", "org.gnome.Rhythmbox3", own))
  assert(!M.isVideoApp("Brave", "brave-browser", own))
})

test("water: counts glasses, nudges after a long stretch without one", () => {
  const s = M.normalizeSettings({})
  eq(s.water, { enabled: true, glassMl: 250, goalGlasses: 0, nudgeMinutes: 150 })
  eq(M.normalizeSettings({ water: { enabled: false, glassMl: 9999, goalGlasses: "x" } }).water,
    { enabled: false, glassMl: 2000, goalGlasses: 0, nudgeMinutes: 150 })
  let st = M.markSeen(M.defaultState(), NOW)
  eq(M.minutesWithoutWater(st, s, NOW + 60 * 60000), 60)
  assert(!M.waterDue(st, s, NOW + 149 * 60000))
  assert(M.waterDue(st, s, NOW + 150 * 60000))
  st = M.addWater(st, 1, NOW + 100 * 60000)
  assert(!M.waterDue(st, s, NOW + 200 * 60000))
  st = M.addWater(st, 1, NOW + 101 * 60000)
  eq(M.stats(st, NOW + 102 * 60000).todayWater, 2)
  st = M.addWater(st, -1, NOW + 102 * 60000)
  eq(M.stats(st, NOW + 102 * 60000).todayWater, 1)
  eq(M.markSeen(st, NOW + 300 * 60000).days[M.dayKey(NOW)].firstMs, NOW)
  eq(M.minutesWithoutWater(st, M.normalizeSettings({ water: { enabled: false } }), NOW), -1)
  // Yesterday's glass does not count today.
  const tomorrow = NOW + 86400000
  const next = M.markSeen(st, tomorrow)
  eq(M.minutesWithoutWater(next, s, tomorrow + 30 * 60000), 30)
  eq(M.normalizeState(next).days[M.dayKey(NOW)].water, 1)
})

test("watch: off by default, buzzes once as the last step", () => {
  eq(M.normalizeSettings({}).watch.method, "off")
  const w = M.normalizeSettings({ watch: { method: "kdeconnect", device: "a b;rm", quietFrom: "21:00", quietTo: "8:00", escalateMinutes: 99 } })
  eq(w.watch, { method: "kdeconnect", device: "", when: "escalate", escalateMinutes: 30, quietFrom: "21:00", quietTo: "08:00", duringDnd: false })
  const s = M.normalizeSettings({ watch: { method: "kdeconnect" } })
  const open = NOW - 60000
  const ctx = { cardOpenSinceMs: open, snoozeStreak: 0, buzzed: false, focus: false, away: false, dnd: false }
  assert(!M.shouldBuzz(M.normalizeSettings({}), Object.assign({}, ctx, { cardOpenSinceMs: NOW - 3600000 }), NOW))
  assert(!M.shouldBuzz(s, ctx, NOW))                       // card open 1 min: not yet
  assert(M.shouldBuzz(s, ctx, open + 3 * 60000))            // 3 min unanswered
  assert(M.shouldBuzz(s, Object.assign({}, ctx, { snoozeStreak: 2 }), NOW))
  for (const k of ["buzzed", "focus", "away", "dnd"])
    assert(!M.shouldBuzz(s, Object.assign({}, ctx, { [k]: true }), open + 10 * 60000), k)
  assert(!M.shouldBuzz(s, Object.assign({}, ctx, { cardOpenSinceMs: 0 }), NOW))
  const always = M.normalizeSettings({ watch: { method: "kdeconnect", when: "always", duringDnd: true } })
  assert(M.shouldBuzz(always, Object.assign({}, ctx, { dnd: true }), NOW))
})

test("watch: quiet hours, also past midnight", () => {
  const w = M.normalizeSettings({ watch: { quietFrom: "21:00", quietTo: "08:00" } }).watch
  const at = (h, m) => new Date(2026, 11, 18, h, m).getTime()
  assert(M.inQuietHours(w, at(22, 0))); assert(M.inQuietHours(w, at(7, 59)))
  assert(!M.inQuietHours(w, at(8, 0))); assert(!M.inQuietHours(w, at(14, 0)))
  const day = M.normalizeSettings({ watch: { quietFrom: "12:00", quietTo: "13:00" } }).watch
  assert(M.inQuietHours(day, at(12, 30))); assert(!M.inQuietHours(day, at(13, 30)))
})

test("watch: devices from kdeconnect-cli, the chosen one when reachable", () => {
  const list = M.parseDevices("71e46b2c Pixel 11\nlonely\n  \nabc_123 Tablet\n")
  eq(list, [{ id: "71e46b2c", name: "Pixel 11" }, { id: "abc_123", name: "Tablet" }])
  eq(M.chooseDevice(list, "abc_123").name, "Tablet")
  eq(M.chooseDevice(list, "gone").name, "Pixel 11")
  eq(M.chooseDevice([], ""), null)
})

test("pictograms: one for every exercise, every pose inside the frame", () => {
  const pics = JSON.parse(fs.readFileSync(path.join(root, "pictograms.json"), "utf8")).pictograms
  const ids = library.exercises.map(e => e.id)
  eq(Object.keys(pics).filter(id => !ids.includes(id)), [])
  eq(ids.filter(id => !pics[id]), [])
  for (const id of ids) {
    const spec = pics[id]
    const zoom = spec.zoom ? spec.zoom.scale : 1
    for (const t of [0, 0.25, 0.5, 0.75, 1]) {
      const pose = M.pictogramPose(spec, t)
      assert(pose, id)
      for (const [name, p] of Object.entries(pose.joints)) {
        assert(Number.isFinite(p[0]) && Number.isFinite(p[1]), id + " " + name + " not a number")
        // What is drawn must land on the canvas (zoom changes the frame).
        if (zoom === 1) assert(p[0] >= 0 && p[0] <= 120 && p[1] >= 0 && p[1] <= 98, id + " " + name + " off canvas at t " + t + ": " + p)
      }
      const h = pose.joints.head
      if (zoom === 1) assert(h[1] - M.PICTO.headR >= 0, id + " head cut off at t " + t)
    }
  }
})

test("pictograms: limbs keep their length and planted feet stay put", () => {
  const leg = M.solveLimb([60, 55], [64, 88], 19, 19, 1)
  const d = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1])
  assert(Math.abs(d([60, 55], leg.mid) - 19) < 1e-6 && Math.abs(d(leg.mid, leg.end) - 19) < 1e-6)
  assert(leg.mid[0] > 62, "bend +1 puts the knee forward")
  const spec = { view: "side", frames: [
    { pelvis: [60, 55], legs: [[60, 93, 1], [60, 93, 1]] },
    { pelvis: [50, 73], trunk: 40, legs: [[60, 93, 1], [60, 93, 1]] }] }
  for (const t of [0, 0.3, 0.7, 1]) {
    const a = M.pictogramPose(spec, t).joints.ankle1
    assert(Math.abs(a[0] - 60) < 0.05 && Math.abs(a[1] - 93) < 0.05, "ankle moved at t " + t)
  }
  eq(M.pictogramPose({ frames: [] }, 0), null)
})

test("pixels: every pictogram lights cells on the grid, bands in the highlight", () => {
  const pics = JSON.parse(fs.readFileSync(path.join(root, "pictograms.json"), "utf8")).pictograms
  for (const [id, spec] of Object.entries(pics))
    for (const t of [0, 0.5, 1]) {
      const r = M.pictogramPixels(spec, t, 35)
      eq([r.cols, r.rows], [35, 29])
      const body = []
      for (let i = 0; i < r.cells.length; i += 4) {
        const [x, y, kind, level] = r.cells.slice(i, i + 4)
        assert(x >= 0 && x < 35 && y >= 0 && y < 29 && kind >= 0 && kind <= 4 && (level === 1 || level === 2), id)
        if (kind === 2 && level === 2) body.push(1)
      }
      assert(body.length > 15, id + " has hardly any body at t " + t)
    }
  const raise = M.pictogramPixels(pics.band_lateral_raise, 1, 35).cells
  let bands = 0
  for (let i = 0; i < raise.length; i += 4) if (raise[i + 2] === 4) bands++
  assert(bands > 20, "the band shows")
  eq(JSON.stringify(M.pictogramPixels(pics.cat_cow, 0.3, 35)), JSON.stringify(M.pictogramPixels(pics.cat_cow, 0.3, 35)))
})

test("wind-down: due once an evening, after its time, until 5 in the morning", () => {
  const at = (d, h, m) => new Date(2026, 11, d, h, m).getTime()
  const settings = M.normalizeSettings({})
  eq(settings.windDown, { enabled: true, at: "22:30" })
  eq(M.normalizeSettings({ windDown: { enabled: false, at: "25:00" } }).windDown, { enabled: false, at: "22:30" })
  let state = M.defaultState()
  assert(!M.windDownDue(settings, state, at(18, 22, 29)), "not before its time")
  assert(M.windDownDue(settings, state, at(18, 22, 30)), "due at its time")
  assert(M.windDownDue(settings, state, at(19, 1, 30)), "still due after midnight")
  assert(!M.windDownDue(settings, state, at(19, 5, 0)), "a new day at 5")
  assert(!M.windDownDue(settings, state, at(18, 15, 0)), "not in the afternoon")
  eq(M.eveningKey(at(19, 1, 30)), "2026-12-18")

  // Later: snoozed until then, due again after.
  state.session.windDownSnoozeUntilMs = at(18, 23, 0)
  assert(!M.windDownDue(settings, state, at(18, 22, 45)), "snoozed")
  assert(M.windDownDue(settings, state, at(18, 23, 1)), "due after the snooze")

  // Done: not due again that evening, breaks turn calm, gone by morning.
  const done = M.recordWindDown(state, "done", at(19, 0, 10))
  eq(done.days["2026-12-18"].windDown, "done")
  eq(done.session.windDownSnoozeUntilMs, 0)
  assert(!M.windDownDue(settings, done, at(18, 23, 30)), "not again after done")
  assert(M.windingDown(settings, done, at(19, 1, 0)), "calm breaks after done")
  assert(!M.windingDown(settings, done, at(19, 9, 0)), "a new day in the morning")
  assert(M.windDownDue(settings, done, at(19, 22, 40)), "due the next evening")

  // Not today: no card, and breaks stay as they are.
  const skipped = M.recordWindDown(M.defaultState(), "skipped", at(18, 22, 40))
  assert(!M.windDownDue(settings, skipped, at(18, 23, 0)) && !M.windingDown(settings, skipped, at(18, 23, 0)))

  // Cleared: due again at its time, the snooze gone too.
  const later = M.recordWindDown(M.defaultState(), "skipped", at(18, 20, 40))
  later.session.windDownSnoozeUntilMs = at(18, 23, 0)
  const cleared = M.clearWindDown(later, at(18, 20, 45))
  eq(cleared.days["2026-12-18"].windDown, "")
  assert(M.windDownDue(settings, cleared, at(18, 22, 30)), "due again after clearing")
  eq(M.clearWindDown(M.defaultState(), at(18, 20, 45)).days, {})

  // It survives a save and load; switched off, never due.
  eq(M.normalizeState(JSON.parse(JSON.stringify(done))).days["2026-12-18"].windDown, "done")
  const off = M.normalizeSettings({ windDown: { enabled: false } })
  assert(!M.windDownDue(off, M.defaultState(), at(18, 23, 0)))

  // An early time works across the 5 o'clock edge.
  const early = M.normalizeSettings({ windDown: { at: "21:00" } })
  assert(M.windDownDue(early, M.defaultState(), at(18, 21, 0)) && !M.windDownDue(early, M.defaultState(), at(18, 20, 59)))
})

if (failures) { console.log(failures + " failed"); process.exit(1) }
console.log("all passed")
