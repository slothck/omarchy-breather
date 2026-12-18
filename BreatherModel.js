.pragma library

// Pure logic for Breather: settings and state validation, which exercise to
// offer next, band choice and progression, and the break log. No QML here,
// so tests/model.test.js can run it under node.

var CATEGORIES = ["move", "neck", "snack", "mobility", "calm"]
var EQUIPMENT = ["desk", "loop_band", "tube_band", "mini_band", "door_anchor", "pushup_handles",
                 "rehab_ball", "massage_ball", "mat", "balance_disc", "stairs"]
var BAND_TYPES = ["loop", "tube", "mini"]
var BAND_TYPE_FOR = { loop_band: "loop", tube_band: "tube", mini_band: "mini" }
var EQUIPMENT_FOR_BAND = { loop: "loop_band", tube: "tube_band", mini: "mini_band" }
var KEEP_DAYS = 120

function isObject(v) {
  return v !== null && typeof v === "object" && !Array.isArray(v)
}

function clampNumber(v, lo, hi, fallback) {
  var n = Number(v)
  if (!isFinite(n)) return fallback
  return Math.min(hi, Math.max(lo, n))
}

function cleanString(v, max) {
  if (typeof v !== "string") return ""
  return v.replace(/[\u0000-\u001f\u007f]/g, "").slice(0, max)
}

function pad2(n) {
  return n < 10 ? "0" + n : String(n)
}

function dayKey(ms) {
  var d = new Date(ms)
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
}

function defaultProfiles() {
  return {
    home: { equipment: [], floor: true, noisy: true },
    office: { equipment: [], floor: false, noisy: false }
  }
}

function defaultSettings() {
  return {
    version: 1,
    workMinutes: 50,
    snoozeMinutes: 10,
    naturalBreakMinutes: 5,
    profile: "home",
    profiles: defaultProfiles(),
    bands: [],
    links: {},
    videoApps: [],
    audioApps: [],
    water: { enabled: true, glassMl: 250, goalGlasses: 0, nudgeMinutes: 150 },
    watch: defaultWatch(),
    windDown: defaultWindDown()
  }
}

// The evening card that asks you to wrap up the day.
function defaultWindDown() {
  return { enabled: true, at: "22:30" }
}

function normalizeWindDown(raw) {
  var w = isObject(raw) ? raw : {}
  return { enabled: w.enabled !== false, at: cleanTime(w.at) || defaultWindDown().at }
}

// The phone, and the watch that mirrors its notifications. Off unless chosen.
function defaultWatch() {
  return { method: "off", device: "", when: "escalate", escalateMinutes: 3, quietFrom: "", quietTo: "", duringDnd: false }
}

function cleanTime(v) {
  var t = cleanString(v, 5)
  var m = /^(\d{1,2}):(\d{2})$/.exec(t)
  if (!m || Number(m[1]) > 23 || Number(m[2]) > 59) return ""
  return pad2(Number(m[1])) + ":" + m[2]
}

function normalizeWatch(raw) {
  var w = isObject(raw) ? raw : {}
  var d = defaultWatch()
  var device = cleanString(w.device, 64)
  return {
    method: w.method === "kdeconnect" ? "kdeconnect" : "off",
    device: /^[A-Za-z0-9_-]{1,64}$/.test(device) ? device : "",
    when: w.when === "always" ? "always" : "escalate",
    escalateMinutes: Math.round(clampNumber(w.escalateMinutes, 1, 30, d.escalateMinutes)),
    quietFrom: cleanTime(w.quietFrom),
    quietTo: cleanTime(w.quietTo),
    duringDnd: w.duringDnd === true
  }
}

function minuteOfDay(hhmm) {
  return Number(hhmm.slice(0, 2)) * 60 + Number(hhmm.slice(3, 5))
}

// Quiet hours may run past midnight (21:00 to 08:00).
function inQuietHours(watch, now) {
  if (watch.quietFrom === "" || watch.quietTo === "") return false
  var d = new Date(now)
  var m = d.getHours() * 60 + d.getMinutes()
  var from = minuteOfDay(watch.quietFrom)
  var to = minuteOfDay(watch.quietTo)
  if (from === to) return false
  return from < to ? (m >= from && m < to) : (m >= from || m < to)
}

// Whether to buzz the watch now: the last step after the ring and the card,
// once per break at most. ctx: { cardOpenSinceMs, snoozeStreak, buzzed,
// focus, away, dnd }.
function shouldBuzz(settings, ctx, now) {
  var w = settings.watch
  if (!w || w.method === "off") return false
  if (ctx.buzzed || ctx.focus || ctx.away) return false
  if (!(ctx.cardOpenSinceMs > 0)) return false
  if (ctx.dnd && !w.duringDnd) return false
  if (inQuietHours(w, now)) return false
  if (w.when === "always") return true
  if (ctx.snoozeStreak >= 2) return true
  return now - ctx.cardOpenSinceMs >= w.escalateMinutes * 60000
}

// "id name" lines from kdeconnect-cli --id-name-only, then the device to use:
// the chosen one when it is reachable, otherwise the first.
function parseDevices(text) {
  var out = []
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length && out.length < 20; i++) {
    var m = /^([A-Za-z0-9_-]{1,64})\s+(.+)$/.exec(lines[i].trim())
    if (m) out.push({ id: m[1], name: cleanString(m[2], 60) })
  }
  return out
}

function chooseDevice(devices, wanted) {
  if (!devices || devices.length === 0) return null
  for (var i = 0; i < devices.length; i++) if (devices[i].id === wanted) return devices[i]
  return devices[0]
}

function normalizeAppList(raw) {
  var out = []
  if (!Array.isArray(raw)) return out
  for (var i = 0; i < raw.length && out.length < 20; i++) {
    var name = cleanString(raw[i], 40).toLowerCase().trim()
    if (name !== "" && out.indexOf(name) === -1) out.push(name)
  }
  return out
}

function normalizeWater(raw, d) {
  var w = isObject(raw) ? raw : {}
  return {
    enabled: typeof w.enabled === "boolean" ? w.enabled : d.enabled,
    glassMl: Math.round(clampNumber(w.glassMl, 50, 2000, d.glassMl)),
    // 0 means no goal: the card only counts.
    goalGlasses: Math.round(clampNumber(w.goalGlasses, 0, 30, d.goalGlasses)),
    nudgeMinutes: Math.round(clampNumber(w.nudgeMinutes, 30, 600, d.nudgeMinutes))
  }
}

function normalizeProfile(raw, fallback) {
  var p = isObject(raw) ? raw : {}
  var equipment = []
  if (Array.isArray(p.equipment)) {
    for (var i = 0; i < p.equipment.length; i++) {
      var id = p.equipment[i]
      if (EQUIPMENT.indexOf(id) !== -1 && equipment.indexOf(id) === -1) equipment.push(id)
    }
  }
  return {
    equipment: equipment,
    floor: typeof p.floor === "boolean" ? p.floor : fallback.floor,
    noisy: typeof p.noisy === "boolean" ? p.noisy : fallback.noisy
  }
}

function normalizeSettings(raw) {
  var s = isObject(raw) ? raw : {}
  var d = defaultSettings()
  var out = {
    version: 1,
    workMinutes: Math.round(clampNumber(s.workMinutes, 15, 120, d.workMinutes)),
    snoozeMinutes: Math.round(clampNumber(s.snoozeMinutes, 2, 60, d.snoozeMinutes)),
    naturalBreakMinutes: Math.round(clampNumber(s.naturalBreakMinutes, 2, 30, d.naturalBreakMinutes)),
    profile: s.profile === "office" ? "office" : "home",
    profiles: {},
    bands: [],
    links: {},
    videoApps: normalizeAppList(s.videoApps),
    audioApps: normalizeAppList(s.audioApps),
    water: normalizeWater(s.water, d.water),
    watch: normalizeWatch(s.watch),
    windDown: normalizeWindDown(s.windDown)
  }
  var rawProfiles = isObject(s.profiles) ? s.profiles : {}
  out.profiles.home = normalizeProfile(rawProfiles.home, d.profiles.home)
  out.profiles.office = normalizeProfile(rawProfiles.office, d.profiles.office)

  if (Array.isArray(s.bands)) {
    for (var i = 0; i < s.bands.length && out.bands.length < 20; i++) {
      var b = s.bands[i]
      if (!isObject(b) || BAND_TYPES.indexOf(b.type) === -1) continue
      out.bands.push({
        type: b.type,
        label: cleanString(b.label, 40),
        kg: clampNumber(b.kg, 0, 200, 0)
      })
    }
  }

  if (isObject(s.links)) {
    var count = 0
    for (var key in s.links) {
      if (count >= 100) break
      if (!/^[a-z0-9_]{1,40}$/.test(key)) continue
      var link = cleanString(s.links[key], 500)
      if (link === "") continue
      out.links[key] = link
      count++
    }
  }
  return out
}

// Players whose playback means you are watching the screen: browsers (YouTube
// and the like) and video players. Music players are left out on purpose:
// an album with your eyes closed is a break, a video is still screen time.
var VIDEO_APP_PATTERN = /(chrom|brave|firefox|librewolf|zen|vivaldi|opera|edge|epiphany|qutebrowser|floorp|waterfox|mpv|vlc|celluloid|totem|showtime|haruna|smplayer|kodi|jellyfin|plex|freetube|stremio|clapper|mplayer)/

function isVideoApp(identity, desktopEntry, settings) {
  var names = []
  var raw = [desktopEntry, identity]
  for (var i = 0; i < raw.length; i++) {
    var n = String(raw[i] || "").toLowerCase()
    if (n !== "") names.push(n)
  }
  if (names.length === 0) return false
  var audio = settings && Array.isArray(settings.audioApps) ? settings.audioApps : []
  var video = settings && Array.isArray(settings.videoApps) ? settings.videoApps : []
  for (var a = 0; a < audio.length; a++)
    for (var j = 0; j < names.length; j++) if (names[j].indexOf(audio[a]) !== -1) return false
  for (var v = 0; v < video.length; v++)
    for (var k = 0; k < names.length; k++) if (names[k].indexOf(video[v]) !== -1) return true
  for (var m = 0; m < names.length; m++) if (VIDEO_APP_PATTERN.test(names[m])) return true
  return false
}

function defaultSession() {
  return { workStartMs: 0, focusUntilMs: 0, snoozeUntilMs: 0, restSinceMs: 0, snoozeStreak: 0, lastSeenMs: 0, windDownSnoozeUntilMs: 0 }
}

function defaultState() {
  return { version: 1, days: {}, lastDone: {}, progress: {}, disabled: [], breakCount: 0, lastWaterMs: 0, session: defaultSession() }
}

function normalizeState(raw) {
  var s = isObject(raw) ? raw : {}
  var out = defaultState()
  out.breakCount = Math.round(clampNumber(s.breakCount, 0, 1e9, 0))
  out.lastWaterMs = clampNumber(s.lastWaterMs, 0, 1e14, 0)
  if (isObject(s.session)) {
    var keys = ["workStartMs", "focusUntilMs", "snoozeUntilMs", "restSinceMs", "snoozeStreak", "lastSeenMs", "windDownSnoozeUntilMs"]
    for (var si = 0; si < keys.length; si++)
      out.session[keys[si]] = clampNumber(s.session[keys[si]], 0, 1e14, 0)
  }

  if (isObject(s.days)) {
    for (var day in s.days) {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || !isObject(s.days[day])) continue
      var src = s.days[day]
      var entry = {
        done: Math.round(clampNumber(src.done, 0, 1000, 0)),
        skipped: Math.round(clampNumber(src.skipped, 0, 1000, 0)),
        snoozed: Math.round(clampNumber(src.snoozed, 0, 1000, 0)),
        natural: Math.round(clampNumber(src.natural, 0, 1000, 0)),
        water: Math.round(clampNumber(src.water, 0, 100, 0)),
        firstMs: clampNumber(src.firstMs, 0, 1e14, 0),
        windDown: src.windDown === "done" || src.windDown === "skipped" ? src.windDown : "",
        byCategory: {}
      }
      if (isObject(src.byCategory)) {
        for (var i = 0; i < CATEGORIES.length; i++) {
          var c = CATEGORIES[i]
          var n = Math.round(clampNumber(src.byCategory[c], 0, 1000, 0))
          if (n > 0) entry.byCategory[c] = n
        }
      }
      out.days[day] = entry
    }
  }
  if (isObject(s.lastDone)) {
    for (var id in s.lastDone) {
      if (!/^[a-z0-9_]{1,40}$/.test(id)) continue
      var t = Number(s.lastDone[id])
      if (isFinite(t) && t > 0) out.lastDone[id] = t
    }
  }
  if (isObject(s.progress)) {
    for (var pid in s.progress) {
      if (!/^[a-z0-9_]{1,40}$/.test(pid) || !isObject(s.progress[pid])) continue
      out.progress[pid] = {
        bandStep: Math.round(clampNumber(s.progress[pid].bandStep, 0, 20, 0)),
        extraReps: Math.round(clampNumber(s.progress[pid].extraReps, 0, 100, 0))
      }
    }
  }
  if (Array.isArray(s.disabled)) {
    for (var k = 0; k < s.disabled.length && out.disabled.length < 200; k++) {
      var did = s.disabled[k]
      if (typeof did === "string" && /^[a-z0-9_]{1,40}$/.test(did) && out.disabled.indexOf(did) === -1)
        out.disabled.push(did)
    }
  }
  return out
}

function copy(v) {
  return JSON.parse(JSON.stringify(v))
}

function activeProfile(settings) {
  return settings.profiles[settings.profile] || settings.profiles.home
}

function ownsRequirement(profile, requirement) {
  var options = String(requirement).split("|")
  for (var i = 0; i < options.length; i++) {
    if (profile.equipment.indexOf(options[i]) !== -1) return true
  }
  return false
}

function isEligible(ex, profile, state) {
  if (!ex || state.disabled.indexOf(ex.id) !== -1) return false
  if (ex.place === "floor" && !profile.floor) return false
  if (ex.noisy && !profile.noisy) return false
  var eq = Array.isArray(ex.equipment) ? ex.equipment : []
  for (var i = 0; i < eq.length; i++) {
    if (!ownsRequirement(profile, eq[i])) return false
  }
  return true
}

function todayEntry(state, now) {
  return state.days[dayKey(now)] || { done: 0, skipped: 0, snoozed: 0, natural: 0, byCategory: {} }
}

// Every second break is a change of position; the rest follow the day's
// targets in turn: neck and shoulders (the daily band work of Andersen 2011
// first), a short vigorous burst, neck and shoulders again, two more bursts,
// then mobility and calm by turns.
function chooseCategory(state, now) {
  if (state.breakCount % 2 === 1) return "move"
  var by = todayEntry(state, now).byCategory
  var neck = by.neck || 0
  var snack = by.snack || 0
  if (neck < 1) return "neck"
  if (snack < 1) return "snack"
  if (neck < 2) return "neck"
  if (snack < 3) return "snack"
  return (by.mobility || 0) <= (by.calm || 0) ? "mobility" : "calm"
}

function doneToday(state, id, now) {
  var t = state.lastDone[id]
  return t > 0 && dayKey(t) === dayKey(now)
}

function fallbackOrder(category) {
  var order = [category]
  var rest = ["neck", "snack", "mobility", "move", "calm"]
  for (var i = 0; i < rest.length; i++) if (rest[i] !== category) order.push(rest[i])
  return order
}

// The exercise not done for longest wins, with a little chance among the
// three oldest so a day does not repeat the same order.
function pickExercise(library, settings, state, now, opts) {
  var options = opts || {}
  var rand = typeof options.random === "function" ? options.random : Math.random
  var profile = activeProfile(settings)
  var exercises = library && Array.isArray(library.exercises) ? library.exercises : []
  var category = options.category || chooseCategory(state, now)
  var order = fallbackOrder(category)

  for (var pass = 0; pass < 2; pass++) {
    for (var c = 0; c < order.length; c++) {
      var candidates = []
      for (var i = 0; i < exercises.length; i++) {
        var ex = exercises[i]
        if (ex.category !== order[c]) continue
        if (pass === 0 && options.excludeId && ex.id === options.excludeId) continue
        if (isEligible(ex, profile, state)) candidates.push(ex)
      }
      if (candidates.length === 0) continue
      // An exercise meant for every day comes first until it is done today.
      for (var d = 0; d < candidates.length; d++) {
        if (candidates[d].daily && !doneToday(state, candidates[d].id, now))
          return { exercise: candidates[d], category: order[c] }
      }
      // Oldest first; ties keep the library's order (sort may not be stable).
      var position = {}
      for (var k = 0; k < candidates.length; k++) position[candidates[k].id] = k
      candidates.sort(function(a, b) {
        var age = (state.lastDone[a.id] || 0) - (state.lastDone[b.id] || 0)
        return age !== 0 ? age : position[a.id] - position[b.id]
      })
      var pool = candidates.slice(0, Math.min(3, candidates.length))
      var chosen = pool[Math.floor(rand() * pool.length) % pool.length]
      return { exercise: chosen, category: order[c] }
    }
  }
  return null
}

function bandTypesFor(ex, profile) {
  if (!ex.band) return []
  if (ex.band.type) return [ex.band.type]
  var types = []
  var eq = Array.isArray(ex.equipment) ? ex.equipment : []
  for (var i = 0; i < eq.length; i++) {
    var options = String(eq[i]).split("|")
    for (var j = 0; j < options.length; j++) {
      var t = BAND_TYPE_FOR[options[j]]
      if (t && profile.equipment.indexOf(options[j]) !== -1 && types.indexOf(t) === -1) types.push(t)
    }
  }
  return types
}

// The band to use: the exercise's starting level among the user's own bands
// of a fitting type, lightest first, moved up by any "too easy" steps.
function resolveBand(ex, settings, state) {
  if (!ex || !ex.band) return null
  var profile = activeProfile(settings)
  var types = bandTypesFor(ex, profile)
  var bands = []
  for (var i = 0; i < settings.bands.length; i++) {
    var b = settings.bands[i]
    if (types.indexOf(b.type) !== -1 && profile.equipment.indexOf(EQUIPMENT_FOR_BAND[b.type]) !== -1)
      bands.push(b)
  }
  if (bands.length === 0) return null
  bands.sort(function(a, b) { return a.kg - b.kg })
  var step = state.progress[ex.id] ? state.progress[ex.id].bandStep : 0
  var level = Math.max(1, Number(ex.band.level) || 1)
  var index = Math.max(0, Math.min(bands.length - 1, level - 1 + step))
  return { band: bands[index], index: index, atTop: index === bands.length - 1 }
}

function repsFor(ex, state) {
  if (!ex || !ex.reps) return 0
  var extra = state.progress[ex.id] ? state.progress[ex.id].extraReps : 0
  return ex.reps + extra
}

function progressEntry(state, id) {
  return state.progress[id] ? copy(state.progress[id]) : { bandStep: 0, extraReps: 0 }
}

// "Too easy": a heavier band while there is one, then more repetitions.
function makeHarder(ex, settings, state) {
  var next = copy(state)
  var entry = progressEntry(next, ex.id)
  var band = resolveBand(ex, settings, state)
  var change = "none"
  if (band && !band.atTop) {
    entry.bandStep += 1
    change = "band"
  } else if (ex.reps) {
    entry.extraReps = Math.min(100, entry.extraReps + Math.max(2, Math.round(ex.reps * 0.2)))
    change = "reps"
  }
  next.progress[ex.id] = entry
  return { state: next, change: change }
}

function pruneDays(days, now) {
  var cutoff = dayKey(now - KEEP_DAYS * 86400000)
  var out = {}
  for (var day in days) if (day >= cutoff) out[day] = days[day]
  return out
}

// Where a work stretch starts after loading saved state: the saved start, unless
// the shell was gone (restart, shutdown, suspend) for a whole natural break.
function resumeSession(session, now, naturalBreakMs) {
  var next = copy(session)
  var gone = next.lastSeenMs > 0 ? now - next.lastSeenMs : Infinity
  if (!(next.workStartMs > 0) || next.workStartMs > now || gone >= naturalBreakMs) {
    next.workStartMs = now
    next.snoozeUntilMs = 0
    next.restSinceMs = 0
  }
  if (next.focusUntilMs <= now) next.focusUntilMs = 0
  next.lastSeenMs = now
  return next
}

// kind: "done", "skipped", "snoozed" or "natural" (away long enough on your own).
function record(state, kind, ex, category, now) {
  var next = copy(state)
  var key = dayKey(now)
  var entry = next.days[key] || emptyDay(now)
  if (kind === "done" || kind === "skipped" || kind === "snoozed" || kind === "natural")
    entry[kind] = (entry[kind] || 0) + 1
  if (kind === "done" && category && CATEGORIES.indexOf(category) !== -1)
    entry.byCategory[category] = (entry.byCategory[category] || 0) + 1
  if (kind === "done" && ex) next.lastDone[ex.id] = now
  if (kind === "done" || kind === "skipped") next.breakCount += 1
  next.days[key] = entry
  next.days = pruneDays(next.days, now)
  return next
}

function emptyDay(now) {
  return { done: 0, skipped: 0, snoozed: 0, natural: 0, water: 0, firstMs: now, windDown: "", byCategory: {} }
}

// Notes the first moment of the day at the computer, the start of the
// stretch the water nudge measures when nothing has been drunk yet today.
function markSeen(state, now) {
  var key = dayKey(now)
  if (state.days[key] && state.days[key].firstMs > 0) return state
  var next = copy(state)
  var entry = next.days[key] || emptyDay(now)
  if (!(entry.firstMs > 0)) entry.firstMs = now
  next.days[key] = entry
  next.days = pruneDays(next.days, now)
  return next
}

// delta +1 for a glass drunk, -1 to take back one counted by mistake.
function addWater(state, delta, now) {
  var next = copy(state)
  var key = dayKey(now)
  var entry = next.days[key] || emptyDay(now)
  entry.water = Math.max(0, Math.min(100, (entry.water || 0) + (delta < 0 ? -1 : 1)))
  if (delta > 0) next.lastWaterMs = now
  next.days[key] = entry
  next.days = pruneDays(next.days, now)
  return next
}

// Minutes since the last glass, counted from today's first moment at the
// computer when nothing has been drunk today; -1 when water is switched off.
function minutesWithoutWater(state, settings, now) {
  if (!settings.water || !settings.water.enabled) return -1
  var today = state.days[dayKey(now)]
  var since = today && today.firstMs > 0 ? today.firstMs : now
  if (state.lastWaterMs > since) since = state.lastWaterMs
  return Math.max(0, Math.floor((now - since) / 60000))
}

function waterDue(state, settings, now) {
  var m = minutesWithoutWater(state, settings, now)
  return m >= 0 && m >= settings.water.nudgeMinutes
}

// ------------------------------------------------------------ wind-down
//
// An evening runs until 5 in the morning: a late night still belongs to the
// day it started on, and its wind-down is kept under that day.

var EVENING_ENDS_MINUTE = 5 * 60

function eveningKey(now) {
  return dayKey(now - EVENING_ENDS_MINUTE * 60000)
}

function eveningMinute(minute) {
  return (minute - EVENING_ENDS_MINUTE + 1440) % 1440
}

// Whether the wind-down time has come this evening.
function windDownPassed(settings, now) {
  var w = settings.windDown
  if (!w || !w.enabled) return false
  var d = new Date(now)
  return eveningMinute(d.getHours() * 60 + d.getMinutes()) >= eveningMinute(minuteOfDay(w.at))
}

// "done", "skipped" or "" for this evening.
function windDownResult(state, now) {
  var entry = state.days[eveningKey(now)]
  return entry && entry.windDown ? entry.windDown : ""
}

function windDownDue(settings, state, now) {
  return windDownPassed(settings, now) && windDownResult(state, now) === ""
    && !(state.session.windDownSnoozeUntilMs > now)
}

// After "I'm done for today" the evening's breaks are calm ones.
function windingDown(settings, state, now) {
  return windDownPassed(settings, now) && windDownResult(state, now) === "done"
}

function recordWindDown(state, result, now) {
  var next = copy(state)
  var key = eveningKey(now)
  var entry = next.days[key] || emptyDay(now)
  entry.windDown = result === "done" ? "done" : "skipped"
  next.days[key] = entry
  next.session.windDownSnoozeUntilMs = 0
  next.days = pruneDays(next.days, now)
  return next
}

// Forgets this evening's answer and any "later", so the card comes again at
// its time: for a card answered by mistake or while trying it out.
function clearWindDown(state, now) {
  var next = copy(state)
  var entry = next.days[eveningKey(now)]
  if (entry) entry.windDown = ""
  next.session.windDownSnoozeUntilMs = 0
  return next
}

function disable(state, id) {
  var next = copy(state)
  if (next.disabled.indexOf(id) === -1) next.disabled.push(id)
  return next
}

function stats(state, now) {
  var today = todayEntry(state, now)
  var weekDone = 0
  var weekNatural = 0
  for (var i = 0; i < 7; i++) {
    var e = state.days[dayKey(now - i * 86400000)]
    if (!e) continue
    weekDone += e.done || 0
    weekNatural += e.natural || 0
  }
  return {
    todayDone: today.done || 0,
    todayNatural: today.natural || 0,
    todayWater: today.water || 0,
    weekDone: weekDone,
    weekNatural: weekNatural
  }
}

function localized(obj, lang) {
  if (typeof obj === "string") return obj
  if (!isObject(obj)) return ""
  var code = String(lang || "en")
  return obj[code] || obj[code.split("-")[0]] || obj.en || ""
}

function localizedList(obj, lang) {
  if (!isObject(obj)) return []
  var code = String(lang || "en")
  var list = obj[code] || obj[code.split("-")[0]] || obj.en || []
  return Array.isArray(list) ? list : []
}

// A user's own instruction for an exercise: a web address, or a file path
// (absolute or under ~). Anything else is ignored.
function resolveLink(link, home) {
  var s = cleanString(link, 500)
  if (/^https?:\/\/[^\s]+$/.test(s)) return s
  var path = ""
  if (s.indexOf("~/") === 0 && home) path = home + s.slice(1)
  else if (s.indexOf("/") === 0) path = s
  if (path === "") return ""
  return "file://" + encodeURI(path)
}

// ------------------------------------------------------------ pictograms
//
// A pictogram is a stick figure on a 120 x 100 canvas (floor at y 94), drawn
// from data in pictograms.json and moved from a start pose to an end pose.
// A pose gives the pelvis, the lean of the trunk and head, and each arm and
// leg either as a target for the hand or ankle (planted feet stay planted
// while the body moves), as segment angles (an arm sweeping out), or through
// a fixed elbow or knee. Side view faces right: index 0 is the far limb.
// Front view: index 0 is on the viewer's left.

var PICTO = {
  width: 120, height: 100, floorY: 94,
  trunk: 30, shoulderAt: 26, headDist: 8.5, headR: 6.5,
  upperArm: 15, foreArm: 14, thigh: 19, shin: 19, foot: 5,
  shoulderHalf: 9, hipHalf: 5
}

function lerp(a, b, t) { return a + (b - a) * t }
function lerpPt(a, b, t) { return [lerp(a[0], b[0], t), lerp(a[1], b[1], t)] }
function addPt(a, v, k) { return [a[0] + v[0] * k, a[1] + v[1] * k] }
// Trunk and head: 0 is straight up, positive leans forward (side view) or to
// the viewer's right (front view). Limbs: 0 is straight down, positive
// forward (side view) or outward (front view).
function dirUp(deg) { var r = deg * Math.PI / 180; return [Math.sin(r), -Math.cos(r)] }
function dirDown(deg) { var r = deg * Math.PI / 180; return [Math.sin(r), Math.cos(r)] }

function limbForm(limb) {
  if (Array.isArray(limb)) return "target"
  if (isObject(limb) && Array.isArray(limb.via)) return "via"
  return "deg"
}

// Two segments from root towards target. bend +1 puts the middle joint on
// the forward side in side view (knees forward) and outward in front view;
// -1 the other way; 0 keeps the limb straight, shortened to fit.
function solveLimb(root, target, a, b, bend) {
  var dx = target[0] - root[0], dy = target[1] - root[1]
  var d = Math.sqrt(dx * dx + dy * dy)
  if (d < 1e-6) return { mid: [root[0], root[1] + a], end: [root[0], root[1] + a + b] }
  var u = [dx / d, dy / d]
  if (bend === 0) return { mid: addPt(root, u, d * a / (a + b)), end: target }
  var reach = Math.min(Math.max(d, Math.abs(a - b) + 0.01), (a + b) * 0.999)
  var cosA = (a * a + reach * reach - b * b) / (2 * a * reach)
  var alpha = Math.acos(Math.max(-1, Math.min(1, cosA)))
  var best = null
  for (var k = -1; k <= 1; k += 2) {
    var c = Math.cos(alpha * k), sn = Math.sin(alpha * k)
    var v = [u[0] * c - u[1] * sn, u[0] * sn + u[1] * c]
    var cross = u[0] * v[1] - u[1] * v[0]
    if ((bend > 0 && cross < 0) || (bend < 0 && cross > 0)) best = v
  }
  var mid = addPt(root, best, a)
  return { mid: mid, end: d > reach ? addPt(root, u, reach) : target }
}

function limbPoints(limb, root, a, b, mirror, flip) {
  var form = limbForm(limb)
  if (form === "target") return solveLimb(root, [limb[0], limb[1]], a, b, (limb[2] || 0) * flip)
  if (form === "via") return { mid: [limb.via[0], limb.via[1]], end: [limb.to[0], limb.to[1]] }
  var deg = Array.isArray(limb && limb.deg) ? limb.deg : [0, 0]
  var len = Array.isArray(limb && limb.len) ? limb.len : [1, 1]
  var d1 = dirDown(deg[0]), d2 = dirDown(deg[1])
  if (mirror) { d1[0] = -d1[0]; d2[0] = -d2[0] }
  var mid = addPt(root, d1, a * len[0])
  return { mid: mid, end: addPt(mid, d2, b * len[1]) }
}

function mixLimb(la, lb, t) {
  var fa = limbForm(la), fb = limbForm(lb)
  if (fa !== fb) return null
  if (fa === "target") return [lerp(la[0], lb[0], t), lerp(la[1], lb[1], t), t < 0.5 ? (la[2] || 0) : (lb[2] || 0)]
  if (fa === "via") return { via: lerpPt(la.via, lb.via, t), to: lerpPt(la.to, lb.to, t) }
  var da = la && la.deg || [0, 0], db = lb && lb.deg || [0, 0]
  var na = la && la.len || [1, 1], nb = lb && lb.len || [1, 1]
  return { deg: [lerp(da[0], db[0], t), lerp(da[1], db[1], t)], len: [lerp(na[0], nb[0], t), lerp(na[1], nb[1], t)] }
}

function num(v, fallback) { return typeof v === "number" && isFinite(v) ? v : fallback }

// The joints of one frame, with limbs already mixed where they can be.
function frameJoints(f, view) {
  var front = view === "front"
  var P = f.pelvis
  var td = dirUp(f.trunk)
  var right = [-td[1], td[0]]
  var neck = addPt(P, td, PICTO.trunk)
  var sc = addPt(P, td, PICTO.shoulderAt)
  var head = addPt(neck, dirUp(f.head), PICTO.headDist)
  var j = { pelvis: P, neck: neck, head: head }
  var sw = PICTO.shoulderHalf * f.shoulderScale
  for (var i = 0; i < 2; i++) {
    var side = i === 0 ? -1 : 1
    var flip = front && i === 0 ? -1 : 1
    var shoulder = front ? addPt(sc, right, side * sw) : sc
    var hip = front ? addPt(P, right, side * PICTO.hipHalf) : P
    var arm = limbPoints(f.arms[i], shoulder, PICTO.upperArm, PICTO.foreArm, front && i === 0, flip)
    var leg = limbPoints(f.legs[i], hip, PICTO.thigh, PICTO.shin, front && i === 0, flip)
    j["shoulder" + i] = shoulder; j["elbow" + i] = arm.mid; j["hand" + i] = arm.end
    j["hip" + i] = hip; j["knee" + i] = leg.mid; j["ankle" + i] = leg.end
    j["toe" + i] = front ? leg.end : addPt(leg.end, dirDown(f.feet[i]), PICTO.foot)
  }
  return j
}

function normalFrame(raw) {
  var f = isObject(raw) ? raw : {}
  var trunk = num(f.trunk, 0)
  return {
    pelvis: Array.isArray(f.pelvis) ? f.pelvis : [60, 55],
    trunk: trunk,
    head: num(f.head, trunk),
    curve: num(f.curve, 0),
    shoulderScale: num(f.shoulderScale, 1),
    arms: Array.isArray(f.arms) ? f.arms : [{ deg: [4, 4] }, { deg: [4, 4] }],
    legs: Array.isArray(f.legs) ? f.legs : [{ deg: [2, 2] }, { deg: [2, 2] }],
    feet: Array.isArray(f.feet) ? f.feet : [90, 90]
  }
}

// The figure at t (0 = start pose, 1 = end pose): joints, head, nose and
// spine curve, and the props with their points resolved.
function pictogramPose(spec, t) {
  if (!isObject(spec) || !Array.isArray(spec.frames) || spec.frames.length === 0) return null
  var view = spec.view === "front" ? "front" : "side"
  var a = normalFrame(spec.frames[0])
  var b = normalFrame(spec.frames[spec.frames.length - 1])
  t = Math.max(0, Math.min(1, num(t, 0)))
  var f = {
    pelvis: lerpPt(a.pelvis, b.pelvis, t), trunk: lerp(a.trunk, b.trunk, t), head: lerp(a.head, b.head, t),
    curve: lerp(a.curve, b.curve, t), shoulderScale: lerp(a.shoulderScale, b.shoulderScale, t),
    feet: [lerp(a.feet[0], b.feet[0], t), lerp(a.feet[1], b.feet[1], t)], arms: [], legs: []
  }
  var limbs = ["arms", "legs"]
  var fallback = null
  for (var li = 0; li < 2; li++)
    for (var i = 0; i < 2; i++) {
      var mixed = mixLimb(a[limbs[li]][i], b[limbs[li]][i], t)
      if (mixed === null) fallback = fallback || []
      f[limbs[li]].push(mixed)
    }
  var joints
  if (fallback) {
    // Limbs given differently in the two poses: move their points straight.
    var ja = frameJoints(a, view), jb = frameJoints(b, view)
    for (var li2 = 0; li2 < 2; li2++)
      for (var i2 = 0; i2 < 2; i2++) if (f[limbs[li2]][i2] === null) f[limbs[li2]][i2] = a[limbs[li2]][i2]
    joints = frameJoints(f, view)
    var names = ["elbow", "hand", "knee", "ankle", "toe"]
    for (var li3 = 0; li3 < 2; li3++)
      for (var i3 = 0; i3 < 2; i3++) {
        if (mixLimb(a[limbs[li3]][i3], b[limbs[li3]][i3], 0) !== null) continue
        var group = li3 === 0 ? ["elbow", "hand"] : ["knee", "ankle", "toe"]
        for (var n = 0; n < group.length; n++) {
          var key = group[n] + i3
          joints[key] = lerpPt(ja[key], jb[key], t)
        }
      }
  } else {
    joints = frameJoints(f, view)
  }
  return { view: view, joints: joints, curve: f.curve, headR: PICTO.headR, props: resolveProps(spec.props, joints, t) }
}

function resolveRef(ref, joints) {
  if (typeof ref === "string") return joints[ref] ? joints[ref] : null
  if (Array.isArray(ref) && ref.length >= 2 && isFinite(ref[0]) && isFinite(ref[1])) return [Number(ref[0]), Number(ref[1])]
  return null
}

var PROP_TYPES = ["line", "band", "ball", "disc", "loop", "headphones", "breath", "gaze", "note"]

function resolveProps(raw, joints, t) {
  var out = []
  if (!Array.isArray(raw)) return out
  for (var i = 0; i < raw.length && i < 40; i++) {
    var p = raw[i]
    if (!isObject(p) || PROP_TYPES.indexOf(p.type) === -1) continue
    var r = { type: p.type, front: p.front === true, width: num(p.width, 0), opacity: 1, accent: p.accent === true || p.type === "band" || p.type === "loop" }
    if (p.show === "end") r.opacity = t
    else if (p.show === "start") r.opacity = 1 - t
    var pts = Array.isArray(p.points) ? p.points : []
    var ptsEnd = Array.isArray(p.pointsEnd) && p.pointsEnd.length === pts.length ? p.pointsEnd : null
    r.points = []
    for (var k = 0; k < pts.length && k < 40; k++) {
      var pa = resolveRef(pts[k], joints)
      if (!pa) continue
      var pb = ptsEnd ? resolveRef(ptsEnd[k], joints) : null
      r.points.push(pb ? lerpPt(pa, pb, t) : pa)
    }
    var at = resolveRef(p.at, joints)
    var atEnd = resolveRef(p.atEnd, joints)
    r.at = at ? (atEnd ? lerpPt(at, atEnd, t) : at) : null
    r.r = num(p.r, 4)
    r.w = num(p.w, 30)
    r.h = num(p.h, 5)
    out.push(r)
  }
  return out
}

// ------------------------------------------------------------ pixel grid
//
// The figure is shown on a grid of square pixels, like a small LED panel: a
// cell lights fully where the figure covers it and at half strength along its
// edges. Each lit cell is [column, row, kind, level]: kind 0 a prop, 1 a far
// limb, 2 the body, 3 the near arm in side view, 4 a band or highlight;
// level 1 half, 2 full.

var PIXEL_KIND = { prop: 0, far: 1, body: 2, near: 3, mark: 4 }

function circlePoints(c, rx, ry, from, to, n) {
  var out = []
  for (var i = 0; i <= n; i++) {
    var a = from + (to - from) * i / n
    out.push([c[0] + Math.cos(a) * rx, c[1] + Math.sin(a) * ry])
  }
  return out
}

// The trunk's outline: wider at the chest than at the waist in side view,
// following the spine's curve; shoulders to hips in front view.
function trunkPolygon(pose) {
  var j = pose.joints
  if (pose.view === "front") {
    var s0 = j.shoulder0, s1 = j.shoulder1, h0 = j.hip0, h1 = j.hip1
    return [[s0[0], s0[1] - 1], [s1[0], s1[1] - 1], [h1[0] + 0.6, h1[1] + 1.5], [h0[0] - 0.6, h0[1] + 1.5]]
  }
  var P = j.pelvis, N = j.neck
  var dx = N[0] - P[0], dy = N[1] - P[1]
  var len = Math.sqrt(dx * dx + dy * dy) || 1
  var back = [dy / len, -dx / len]
  var ctrl = [(P[0] + N[0]) / 2 + back[0] * pose.curve * 2, (P[1] + N[1]) / 2 + back[1] * pose.curve * 2]
  var widths = [3.6, 3.3, 3.6, 4.4, 4.6, 4.2, 2.6]
  var left = [], right = []
  for (var i = 0; i < widths.length; i++) {
    var t = i / (widths.length - 1)
    var u = 1 - t
    var pt = [u * u * P[0] + 2 * u * t * ctrl[0] + t * t * N[0], u * u * P[1] + 2 * u * t * ctrl[1] + t * t * N[1]]
    var tx = 2 * u * (ctrl[0] - P[0]) + 2 * t * (N[0] - ctrl[0]), ty = 2 * u * (ctrl[1] - P[1]) + 2 * t * (N[1] - ctrl[1])
    var tl = Math.sqrt(tx * tx + ty * ty) || 1
    var nx = ty / tl, ny = -tx / tl
    left.push([pt[0] + nx * widths[i], pt[1] + ny * widths[i]])
    right.unshift([pt[0] - nx * widths[i], pt[1] - ny * widths[i]])
  }
  return left.concat(right)
}

// Everything to light, as shapes: lines with a half width, filled polygons
// and discs, each with its kind and an opacity.
function pixelShapes(pose) {
  var j = pose.joints
  var side = pose.view === "side"
  var shapes = []
  function line(pts, hw, kind, opacity) { shapes.push({ pts: pts, hw: hw, kind: kind, opacity: opacity === undefined ? 1 : opacity }) }
  shapes.push({ pts: [[-20, PICTO.floorY + 1.5], [140, PICTO.floorY + 1.5]], hw: 0.9, kind: PIXEL_KIND.prop, opacity: 1 })
  for (var k = 0; k < pose.props.length; k++) {
    var p = pose.props[k]
    var kind = p.accent ? PIXEL_KIND.mark : PIXEL_KIND.prop
    if (p.type === "line") line(p.points, Math.max(0.9, (p.width || 1.6) * 0.55), kind, p.opacity)
    else if (p.type === "band") line(p.points, 0.9, PIXEL_KIND.mark, p.opacity)
    else if (p.type === "ball" && p.at) shapes.push({ disc: p.at, r: p.r, kind: kind, opacity: p.opacity })
    else if (p.type === "loop" && p.at) line(circlePoints(p.at, p.r, p.r, 0, Math.PI * 2, 12), 0.9, PIXEL_KIND.mark, p.opacity)
    else if (p.type === "disc" && p.at) line(circlePoints(p.at, p.w / 2, p.h / 2, 0, Math.PI * 2, 24), 1, kind, p.opacity)
    else if (p.type === "headphones" && p.at) {
      line(circlePoints(p.at, p.r + 2.4, p.r + 2.4, Math.PI * 1.05, Math.PI * 1.95, 10), 0.9, PIXEL_KIND.mark, p.opacity)
      shapes.push({ disc: p.at, r: 3, kind: PIXEL_KIND.mark, opacity: p.opacity, front: true })
    } else if (p.type === "breath" && p.at) {
      for (var b = 0; b < 3; b++) line(circlePoints(p.at, 3 + b * 3.4, 3 + b * 3.4, -0.55, 0.55, 6), 0.8, kind, p.opacity)
    } else if (p.type === "gaze" && p.points.length >= 2) {
      var a0 = p.points[0], a1 = p.points[1]
      // Three dashes, thick enough to stay whole on the grid.
      for (var g = 0; g < 7; g += 3)
        line([[a0[0] + (a1[0] - a0[0]) * g / 8, a0[1] + (a1[1] - a0[1]) * g / 8],
              [a0[0] + (a1[0] - a0[0]) * (g + 2) / 8, a0[1] + (a1[1] - a0[1]) * (g + 2) / 8]], 1.2, kind, p.opacity)
    } else if (p.type === "note" && p.at) {
      shapes.push({ disc: [p.at[0] - 0.5, p.at[1]], r: 2, kind: kind, opacity: p.opacity })
      line([[p.at[0] + 1.3, p.at[1]], [p.at[0] + 1.3, p.at[1] - 8], [p.at[0] + 4.5, p.at[1] - 6]], 0.8, kind, p.opacity)
    }
  }
  function limb(i, arm, kind) {
    if (arm) line([j["shoulder" + i], j["elbow" + i], j["hand" + i]], 2.0, kind)
    else line(side ? [j["hip" + i], j["knee" + i], j["ankle" + i], j["toe" + i]] : [j["hip" + i], j["knee" + i], j["ankle" + i]], 2.4, kind)
  }
  if (side) { limb(0, false, PIXEL_KIND.far); limb(0, true, PIXEL_KIND.far) }
  shapes.push({ poly: trunkPolygon(pose), kind: PIXEL_KIND.body, opacity: 1 })
  shapes.push({ disc: j.head, r: pose.headR - 0.2, kind: PIXEL_KIND.body, opacity: 1 })
  if (side) { limb(1, false, PIXEL_KIND.body); limb(1, true, PIXEL_KIND.near) }
  else for (var i = 0; i < 2; i++) { limb(i, false, PIXEL_KIND.body); limb(i, true, PIXEL_KIND.body) }
  return shapes
}

var PIXEL_PRIORITY = [0, 1, 2, 3, 4]

// The lit cells of the pictogram at t on a grid `cols` cells wide.
function pictogramPixels(spec, t, cols) {
  var pose = pictogramPose(spec, t)
  if (!pose) return null
  cols = Math.max(8, Math.min(120, Math.round(num(cols, 35))))
  var cell = PICTO.width / cols
  var rows = Math.round(PICTO.height / cell)
  var zoom = isObject(spec.zoom) && spec.zoom.scale > 0 && Array.isArray(spec.zoom.center) ? spec.zoom : null
  function view(p) {
    if (!zoom) return p
    return [(p[0] - zoom.center[0]) * zoom.scale + PICTO.width / 2, (p[1] - zoom.center[1]) * zoom.scale + PICTO.height / 2]
  }
  var scale = zoom ? zoom.scale : 1
  var size = cols * rows
  var kinds = new Array(size)
  var best = new Array(size)
  var shapeV = new Array(size)
  var touched = []
  function mark(idx, v) {
    if (v < 0.25) return
    if (shapeV[idx] === undefined) { touched.push(idx); shapeV[idx] = v }
    else if (v > shapeV[idx]) shapeV[idx] = v
  }
  function range(lo, hi, n) { return [Math.max(0, Math.floor(lo / cell)), Math.min(n - 1, Math.floor(hi / cell))] }
  // Distance from (x, y) to the segment a-b, without allocating.
  function dSeg(x, y, ax, ay, bx, by) {
    var dx = bx - ax, dy = by - ay, len = dx * dx + dy * dy
    var t = len === 0 ? 0 : ((x - ax) * dx + (y - ay) * dy) / len
    t = t < 0 ? 0 : (t > 1 ? 1 : t)
    var ex = ax + dx * t - x, ey = ay + dy * t - y
    return Math.sqrt(ex * ex + ey * ey)
  }
  function strength(d, opacity) { var v = 0.5 - d / cell; return (v < 0 ? 0 : (v > 1 ? 1 : v)) * opacity }
  var shapes = pixelShapes(pose)
  for (var s = 0; s < shapes.length; s++) {
    var sh = shapes[s]
    if (sh.opacity <= 0.02) continue
    var gx, gy, xr, yr
    if (sh.pts) {
      var pts = sh.pts.map(view), hw = sh.hw * scale, reach = hw + cell
      for (var m = 0; m + 1 < pts.length; m++) {
        var ax = pts[m][0], ay = pts[m][1], bx = pts[m + 1][0], by = pts[m + 1][1]
        xr = range(Math.min(ax, bx) - reach, Math.max(ax, bx) + reach, cols)
        yr = range(Math.min(ay, by) - reach, Math.max(ay, by) + reach, rows)
        for (gy = yr[0]; gy <= yr[1]; gy++)
          for (gx = xr[0]; gx <= xr[1]; gx++)
            mark(gy * cols + gx, strength(dSeg((gx + 0.5) * cell, (gy + 0.5) * cell, ax, ay, bx, by) - hw, sh.opacity))
      }
    } else if (sh.poly) {
      var poly = sh.poly.map(view), np = poly.length
      var px0 = Infinity, py0 = Infinity, px1 = -Infinity, py1 = -Infinity
      for (var q = 0; q < np; q++) {
        px0 = Math.min(px0, poly[q][0]); px1 = Math.max(px1, poly[q][0])
        py0 = Math.min(py0, poly[q][1]); py1 = Math.max(py1, poly[q][1])
      }
      xr = range(px0 - cell, px1 + cell, cols)
      yr = range(py0 - cell, py1 + cell, rows)
      for (gy = yr[0]; gy <= yr[1]; gy++)
        for (gx = xr[0]; gx <= xr[1]; gx++) {
          var cx = (gx + 0.5) * cell, cy = (gy + 0.5) * cell, d = Infinity, inside = false
          for (var e = 0, f = np - 1; e < np; f = e++) {
            var ex0 = poly[e][0], ey0 = poly[e][1], ex1 = poly[f][0], ey1 = poly[f][1]
            d = Math.min(d, dSeg(cx, cy, ex0, ey0, ex1, ey1))
            if ((ey0 > cy) !== (ey1 > cy) && cx < (ex1 - ex0) * (cy - ey0) / (ey1 - ey0) + ex0) inside = !inside
          }
          mark(gy * cols + gx, strength(inside ? -d : d, sh.opacity))
        }
    } else {
      var disc = view(sh.disc), r = sh.r * scale
      xr = range(disc[0] - r - cell, disc[0] + r + cell, cols)
      yr = range(disc[1] - r - cell, disc[1] + r + cell, rows)
      for (gy = yr[0]; gy <= yr[1]; gy++)
        for (gx = xr[0]; gx <= xr[1]; gx++) {
          var ddx = (gx + 0.5) * cell - disc[0], ddy = (gy + 0.5) * cell - disc[1]
          mark(gy * cols + gx, strength(Math.sqrt(ddx * ddx + ddy * ddy) - r, sh.opacity))
        }
    }
    var pr = PIXEL_PRIORITY[sh.kind]
    for (var k = 0; k < touched.length; k++) {
      var idx = touched[k], v = shapeV[idx]
      var cur = kinds[idx]
      if (cur === undefined || pr > PIXEL_PRIORITY[cur] || (pr === PIXEL_PRIORITY[cur] && v > best[idx])) {
        kinds[idx] = sh.kind
        best[idx] = v
      }
      shapeV[idx] = undefined
    }
    touched = []
  }
  var cells = []
  for (var n = 0; n < kinds.length; n++)
    if (kinds[n] !== undefined) cells.push(n % cols, Math.floor(n / cols), kinds[n], best[n] >= 0.6 ? 2 : 1)
  return { cols: cols, rows: rows, cells: cells }
}

if (typeof module !== "undefined") {
  module.exports = {
    CATEGORIES: CATEGORIES, EQUIPMENT: EQUIPMENT, dayKey: dayKey,
    defaultSettings: defaultSettings, normalizeSettings: normalizeSettings,
    defaultState: defaultState, normalizeState: normalizeState,
    activeProfile: activeProfile, isEligible: isEligible, chooseCategory: chooseCategory,
    pickExercise: pickExercise, resolveBand: resolveBand, repsFor: repsFor,
    makeHarder: makeHarder, resumeSession: resumeSession, isVideoApp: isVideoApp, record: record,
    markSeen: markSeen, shouldBuzz: shouldBuzz, inQuietHours: inQuietHours,
    parseDevices: parseDevices, chooseDevice: chooseDevice,
    windDownDue: windDownDue, windingDown: windingDown, windDownPassed: windDownPassed,
    windDownResult: windDownResult, recordWindDown: recordWindDown, clearWindDown: clearWindDown, eveningKey: eveningKey,
    PICTO: PICTO, pictogramPose: pictogramPose, solveLimb: solveLimb, pictogramPixels: pictogramPixels, addWater: addWater, minutesWithoutWater: minutesWithoutWater, waterDue: waterDue, disable: disable, stats: stats,
    localized: localized, localizedList: localizedList, resolveLink: resolveLink
  }
}
