import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import qs.Commons
import qs.Commons as Commons
import "BreatherModel.js" as Model

// Breather's clock: how long you have been at the computer without a real
// break, when a break is due, and which exercise to offer. The bar widget
// only draws what this decides.
//
// Work time runs while you use the computer. Short pauses count as work;
// being away for naturalBreakMinutes (5 by default) counts as a break you
// took on your own and starts the clock again. A due break waits for a
// natural pause in your typing (or 5 minutes at most) before the card shows.
//
// Watching a video is screen time too: while a browser or video player is
// playing, not touching the keyboard is not a break. Music does not count, so
// an album with your eyes closed still is one. "Taking a break" stops the
// clock by hand, for a meditation video or anything else the screen plays.
//
// The watch is the last step after the ring and the card: when a card has
// waited unanswered for a few minutes (or after a second snooze in a row),
// Breather sends one short message to the phone through KDE Connect, and the
// watch that mirrors the phone's notifications buzzes. Once per break at most,
// never in focus mode, Do Not Disturb, quiet hours or while you are away.
Item {
  id: root

  property var shell: null
  property var manifest: null

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string configDir: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/breather"
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state")) + "/breather"
  readonly property string settingsPath: configDir + "/settings.json"
  readonly property string statePath: stateDir + "/state.json"
  readonly property string libraryPath: decodeURIComponent(String(Qt.resolvedUrl("exercises.json")).replace(/^file:\/\//, ""))

  readonly property int awayTimeoutSeconds: 60
  readonly property int pauseTimeoutSeconds: 10
  readonly property int forceShowAfterMs: 5 * 60000
  // A manual break shorter than this is not counted, and input during it
  // (starting the meditation video) does not end it.
  readonly property int restSettleMs: 2 * 60000

  property var settings: Model.defaultSettings()
  property var store: Model.defaultState()
  property var library: ({ version: 1, evidence: {}, exercises: [] })
  property var pictograms: ({})
  // The theme's highlight colour (Omarchy's icon_mark, else its magenta),
  // for the bands in the pictograms; empty when the theme has neither.
  property string markColor: ""
  property bool ready: false

  property real nowMs: Date.now()
  property real lastTickMs: Date.now()
  property real awayStartMs: 0
  property real dueSinceMs: 0
  property bool cardOpen: false
  // The evening card asking you to wrap up the day.
  property bool windDownOpen: false
  property real windDownDueSinceMs: 0
  property string currentId: ""
  property string currentCategory: ""
  property real cardOpenSinceMs: 0
  property bool buzzedThisBreak: false
  property bool dnd: false
  // Phones KDE Connect can reach: [{ id, name }]. phoneState: "unknown",
  // "missing" (no KDE Connect), "none" (nothing paired and in reach), "ok".
  property var phones: []
  property string phoneState: "unknown"
  property string pendingMessage: ""
  // "", "sending", "sent" or "failed": the last message to the phone.
  property string sendResult: ""

  readonly property var session: store.session
  readonly property int workSeconds: settings.workMinutes * 60
  readonly property bool focusActive: session.focusUntilMs > nowMs
  readonly property bool snoozed: session.snoozeUntilMs > nowMs
  readonly property real elapsedSeconds: session.workStartMs > 0 ? Math.max(0, (nowMs - session.workStartMs) / 1000) : 0
  readonly property real progress: Math.min(1, elapsedSeconds / Math.max(1, workSeconds))
  readonly property bool resting: session.restSinceMs > 0
  readonly property bool due: ready && !resting && !focusActive && !snoozed && elapsedSeconds >= workSeconds
  readonly property int restMinutes: resting ? Math.max(0, Math.floor((nowMs - session.restSinceMs) / 60000)) : 0
  readonly property real minutesLeft: {
    if (focusActive) return Math.ceil((session.focusUntilMs - nowMs) / 60000)
    if (snoozed) return Math.ceil((session.snoozeUntilMs - nowMs) / 60000)
    return Math.max(0, Math.ceil((workSeconds - elapsedSeconds) / 60))
  }
  readonly property var stats: Model.stats(store, nowMs)
  readonly property bool windDownDue: ready && Model.windDownDue(settings, store, nowMs)
  readonly property bool windingDown: Model.windingDown(settings, store, nowMs)
  readonly property bool waterEnabled: settings.water.enabled
  readonly property int minutesWithoutWater: Model.minutesWithoutWater(store, settings, nowMs)
  readonly property bool waterDue: Model.waterDue(store, settings, nowMs)
  readonly property var profile: Model.activeProfile(settings)
  readonly property bool watchOn: settings.watch.method !== "off"
  readonly property var phone: Model.chooseDevice(phones, settings.watch.device)

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Players playing a video right now (browsers and video players).
  readonly property var videoPlayers: {
    var list = Mpris.players ? Mpris.players.values : []
    var out = []
    for (var i = 0; i < list.length; i++) {
      var player = list[i]
      if (player && player.isPlaying && Model.isVideoApp(player.identity, player.desktopEntry, settings)) out.push(player)
    }
    return out
  }
  readonly property bool videoPlaying: videoPlayers.length > 0

  onVideoPlayingChanged: {
    // Away time starts when the video stops, not when the keyboard did.
    if (!awayMonitor.isIdle) return
    awayStartMs = videoPlaying ? 0 : Date.now()
  }

  readonly property var currentExercise: exerciseById(currentId)
  readonly property var currentPictogram: currentId !== "" && pictograms[currentId] ? pictograms[currentId] : null
  readonly property var currentBand: currentExercise ? Model.resolveBand(currentExercise, settings, store) : null
  readonly property int currentReps: currentExercise ? Model.repsFor(currentExercise, store) : 0
  readonly property var currentEvidence: currentExercise && currentExercise.evidence && library.evidence
    ? (library.evidence[currentExercise.evidence] || null) : null
  readonly property string currentLink: currentExercise && settings.links[currentExercise.id]
    ? Model.resolveLink(settings.links[currentExercise.id], home) : ""

  onDueChanged: {
    if (due) {
      dueSinceMs = nowMs
      maybeOpenCard()
    } else if (!cardOpen) {
      dueSinceMs = 0
    }
  }

  function exerciseById(id) {
    if (!id || !library || !Array.isArray(library.exercises)) return null
    for (var i = 0; i < library.exercises.length; i++)
      if (library.exercises[i].id === id) return library.exercises[i]
    return null
  }

  // ------------------------------------------------------------ files

  Process {
    id: mkdirs
    command: ["mkdir", "-p", root.configDir, root.stateDir]
    onExited: root.loadAll()
  }

  FileView {
    id: libraryFile
    path: root.libraryPath
    blockLoading: true
    printErrors: false
  }

  FileView {
    id: pictogramFile
    path: root.libraryPath.replace(/exercises\.json$/, "pictograms.json")
    blockLoading: true
    printErrors: false
  }

  FileView {
    id: settingsFile
    path: root.settingsPath
    blockLoading: true
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onFileChanged: { reload(); root.readSettings() }
  }

  FileView {
    id: stateFile
    path: root.statePath
    blockLoading: true
    atomicWrites: true
    printErrors: false
  }

  function parse(text) {
    try { return JSON.parse(text) } catch (e) { return null }
  }

  // Omarchy's Do Not Disturb, as its notifications service saves it.
  FileView {
    id: quietFile
    path: root.home + "/.local/state/omarchy/notifications/quiet.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      var q = root.parse(text())
      root.dnd = !!(q && q.dnd === true)
    }
    onLoadFailed: root.dnd = false
  }

  FileView {
    id: themeColors
    path: root.home + "/.local/state/omarchy/current/theme/colors.toml"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.markColor = root.themeMark(text())
    onLoadFailed: root.markColor = ""
  }

  // A theme switch replaces the file; the accent changing is the sign.
  Connections {
    target: Commons.Color
    function onAccentChanged() { themeColors.reload() }
  }

  function themeMark(text) {
    var keys = ["icon_mark", "color5"]
    for (var i = 0; i < keys.length; i++) {
      var m = new RegExp("^\\s*" + keys[i] + "\\s*=\\s*[\"']?(#[0-9a-fA-F]{6})", "m").exec(String(text || ""))
      if (m) return m[1]
    }
    return ""
  }

  function readSettings() {
    var raw = parse(settingsFile.text())
    settings = Model.normalizeSettings(raw)
    return raw !== null
  }

  function loadAll() {
    var lib = parse(libraryFile.text())
    if (lib && Array.isArray(lib.exercises)) library = lib
    else console.warn("breather: could not read exercises.json")
    var pics = parse(pictogramFile.text())
    if (pics && pics.pictograms && typeof pics.pictograms === "object") pictograms = pics.pictograms

    if (!readSettings()) saveSettings()

    var loaded = Model.normalizeState(parse(stateFile.text()))
    var now = Date.now()
    loaded.session = Model.resumeSession(loaded.session, now, settings.naturalBreakMinutes * 60000)
    store = Model.markSeen(loaded, now)
    nowMs = now
    lastTickMs = now
    ready = true
    saveState()
  }

  function saveSettings() {
    settingsFile.setText(JSON.stringify(settings, null, 2) + "\n")
  }

  function saveState() {
    stateFile.setText(JSON.stringify(store, null, 2) + "\n")
  }

  function updateSession(changes) {
    var now = Date.now()
    var next = Model.markSeen(Model.normalizeState(store), now)
    for (var key in changes) next.session[key] = changes[key]
    next.session.lastSeenMs = now
    store = next
    saveState()
  }

  // ------------------------------------------------------------ clock

  Timer {
    id: tick
    interval: 15000
    repeat: true
    running: root.ready
    onTriggered: root.onTick()
  }

  function onTick() {
    var now = Date.now()
    var gap = now - lastTickMs
    lastTickMs = now
    nowMs = now
    // A long gap between ticks means the machine slept: that was a break.
    if (gap >= settings.naturalBreakMinutes * 60000) {
      naturalBreak(now)
      return
    }
    if (focusActive === false && session.focusUntilMs > 0) updateSession({ focusUntilMs: 0 })
    if (now - session.lastSeenMs >= 5 * 60000) updateSession({})
    maybeOpenWindDown()
    maybeOpenCard()
    maybeBuzz()
  }

  IdleMonitor {
    id: awayMonitor
    enabled: root.ready
    timeout: root.awayTimeoutSeconds
    respectInhibitors: true
    onIsIdleChanged: {
      var now = Date.now()
      root.nowMs = now
      if (isIdle) {
        // Watching a video without touching anything is still screen time.
        root.awayStartMs = root.videoPlaying ? 0 : now - root.awayTimeoutSeconds * 1000
      } else if (root.awayStartMs > 0) {
        var away = now - root.awayStartMs
        root.awayStartMs = 0
        if (away >= root.settings.naturalBreakMinutes * 60000) root.naturalBreak(now)
      }
    }
  }

  // A short lull in typing: the moment to show a due card without cutting
  // into a sentence.
  IdleMonitor {
    id: pauseMonitor
    enabled: root.ready
    timeout: root.pauseTimeoutSeconds
    // A playing video holds an inhibitor; the lull we want is in the typing.
    respectInhibitors: false
    onIsIdleChanged: {
      if (isIdle) { root.maybeOpenWindDown(); root.maybeOpenCard() }
      else root.endRestOnReturn()
    }
  }

  function maybeOpenCard() {
    if (!due || cardOpen || windDownOpen) return
    var waited = dueSinceMs > 0 ? Date.now() - dueSinceMs : 0
    if (pauseMonitor.isIdle || waited >= forceShowAfterMs) openCard()
  }

  function openCard() {
    if (currentId === "" || !exerciseById(currentId)) pick("")
    if (!cardOpen) cardOpenSinceMs = Date.now()
    cardOpen = true
    maybeBuzz()
  }

  function pick(excludeId) {
    // Once you have wound down for the evening, only calm breaks.
    var choice = Model.pickExercise(library, settings, store, Date.now(),
      { excludeId: excludeId, category: windingDown ? "calm" : "" })
    currentId = choice ? choice.exercise.id : ""
    currentCategory = choice ? choice.category : ""
  }

  function closeCard() {
    cardOpen = false
    cardOpenSinceMs = 0
    dueSinceMs = 0
  }

  function restartWork(now) {
    closeCard()
    currentId = ""
    currentCategory = ""
    buzzedThisBreak = false
    updateSession({ workStartMs: now, snoozeUntilMs: 0, restSinceMs: 0, snoozeStreak: 0 })
  }

  function naturalBreak(now) {
    // Only a stretch of real work before it makes it a break worth logging.
    if (elapsedSeconds >= 10 * 60) store = Model.record(store, "natural", null, null, now)
    restartWork(now)
  }

  // ------------------------------------------------------------ actions

  function done() {
    var now = Date.now()
    store = Model.record(store, "done", currentExercise, currentCategory, now)
    restartWork(now)
  }

  function skip() {
    var now = Date.now()
    store = Model.record(store, "skipped", currentExercise, currentCategory, now)
    restartWork(now)
  }

  function snooze() {
    var now = Date.now()
    store = Model.record(store, "snoozed", null, null, now)
    closeCard()
    updateSession({ snoozeUntilMs: now + settings.snoozeMinutes * 60000, snoozeStreak: session.snoozeStreak + 1 })
  }

  function another() {
    var ex = currentExercise
    var choice = Model.pickExercise(library, settings, store, Date.now(),
      { category: currentCategory, excludeId: ex ? ex.id : "" })
    if (choice && choice.category !== currentCategory) {
      // Nothing else in this category: try the whole library for something new.
      choice = Model.pickExercise(library, settings, store, Date.now(), { excludeId: ex ? ex.id : "" })
    }
    currentId = choice ? choice.exercise.id : currentId
    currentCategory = choice ? choice.category : currentCategory
  }

  // Returns "band", "reps" or "none" so the card can say what changes.
  function harder() {
    var ex = currentExercise
    if (!ex) return "none"
    var result = Model.makeHarder(ex, settings, store)
    store = result.state
    saveState()
    return result.change
  }

  function notForMe() {
    var ex = currentExercise
    if (!ex) return
    store = Model.disable(store, ex.id)
    saveState()
    pick(ex.id)
  }

  function breakNow() {
    var now = Date.now()
    nowMs = now
    updateSession({ workStartMs: Math.min(session.workStartMs || now, now - workSeconds * 1000), snoozeUntilMs: 0, focusUntilMs: 0, restSinceMs: 0 })
    dueSinceMs = now
    openCard()
  }

  // A break you take on your own: the clock stops until you are back at the
  // keyboard, and a break of 2 minutes or more starts it again from zero.
  function startRest() {
    closeCard()
    updateSession({ restSinceMs: Date.now(), focusUntilMs: 0 })
  }

  function endRest() {
    if (!resting) return
    var now = Date.now()
    nowMs = now
    if (now - session.restSinceMs >= restSettleMs) naturalBreak(now)
    else updateSession({ restSinceMs: 0 })
  }

  function endRestOnReturn() {
    if (resting && Date.now() - session.restSinceMs >= restSettleMs) endRest()
  }

  // A glass of water, from the card, the status card or a script. -1 takes
  // back one counted by mistake.
  function addWater(delta) {
    var now = Date.now()
    nowMs = now
    store = Model.addWater(store, delta, now)
    saveState()
  }

  function pauseVideo() {
    var players = videoPlayers.slice()
    for (var i = 0; i < players.length; i++)
      if (players[i].canPause) players[i].pause()
  }

  function startFocus(minutes) {
    closeCard()
    updateSession({ focusUntilMs: Date.now() + Math.max(1, minutes) * 60000, restSinceMs: 0 })
  }

  function endFocus() {
    updateSession({ focusUntilMs: 0 })
    maybeOpenCard()
  }

  // ------------------------------------------------------------ wind-down

  // At the evening's time, at the next lull while you are at the computer:
  // not over a break card, in focus time, on a break or while you are away.
  function maybeOpenWindDown() {
    if (!windDownDue || windDownOpen || cardOpen || focusActive || resting || awayMonitor.isIdle) {
      if (!windDownDue) windDownDueSinceMs = 0
      return
    }
    var now = Date.now()
    if (windDownDueSinceMs === 0) windDownDueSinceMs = now
    if (pauseMonitor.isIdle || now - windDownDueSinceMs >= forceShowAfterMs) openWindDown()
  }

  function openWindDown() {
    windDownOpen = true
    windDownDueSinceMs = 0
  }

  // Done for today: the work clock starts again, and the evening's breaks
  // are calm ones.
  function windDownFinish() {
    var now = Date.now()
    nowMs = now
    windDownOpen = false
    store = Model.recordWindDown(store, "done", now)
    restartWork(now)
  }

  function windDownLater() {
    windDownOpen = false
    updateSession({ windDownSnoozeUntilMs: Date.now() + 30 * 60000 })
  }

  function windDownSkip() {
    var now = Date.now()
    nowMs = now
    windDownOpen = false
    store = Model.recordWindDown(store, "skipped", now)
    saveState()
  }

  function windDownReset() {
    windDownOpen = false
    store = Model.clearWindDown(store, Date.now())
    saveState()
  }

  // ------------------------------------------------------------ watch

  function maybeBuzz() {
    if (!cardOpen || !watchOn) return
    var ctx = {
      cardOpenSinceMs: cardOpenSinceMs,
      snoozeStreak: session.snoozeStreak,
      buzzed: buzzedThisBreak,
      focus: focusActive,
      away: awayMonitor.isIdle && !videoPlaying,
      dnd: dnd
    }
    if (!Model.shouldBuzz(settings, ctx, Date.now())) return
    buzzedThisBreak = true
    var ex = currentExercise
    var text = "Breather · " + (currentCategory !== "" ? strings.t("category." + currentCategory) : strings.t("status.due"))
      + (ex ? ": " + Model.localized(ex.name, I18n.language) : "")
    sendToPhone(text)
  }

  function refreshPhones() {
    if (!phoneList.running) phoneList.running = true
  }

  // Lists the reachable phones first, so a phone that came home or a new
  // pairing is used without a restart; the message goes when the list is in.
  function sendToPhone(text) {
    pendingMessage = text
    sendResult = "sending"
    refreshPhones()
  }

  function sendTest() {
    sendToPhone(strings.t("watch.testMessage"))
  }

  function onPhonesListed(text) {
    phones = Model.parseDevices(text)
    if (phoneState !== "missing") phoneState = phones.length > 0 ? "ok" : "none"
    var message = pendingMessage
    pendingMessage = ""
    if (message === "") return
    var target = phone
    if (!target || phoneState !== "ok") { sendResult = "failed"; return }
    pinger.command = ["kdeconnect-cli", "-d", target.id, "--ping-msg", message]
    pinger.running = true
  }

  Process {
    id: phoneList
    command: ["sh", "-c", "command -v kdeconnect-cli >/dev/null 2>&1 || exit 127; exec kdeconnect-cli -a --id-name-only"]
    stdout: StdioCollector { id: phoneListOut }
    onExited: function(exitCode) {
      root.phoneState = exitCode === 127 ? "missing" : "unknown"
      root.onPhonesListed(exitCode === 0 ? phoneListOut.text : "")
    }
  }

  Process {
    id: pinger
    onExited: function(exitCode) { root.sendResult = exitCode === 0 ? "sent" : "failed" }
  }

  // ------------------------------------------------------------ settings

  function setSettings(next) {
    settings = Model.normalizeSettings(next)
    saveSettings()
    if (currentId !== "" && cardOpen) {
      var ex = currentExercise
      if (!ex || !Model.isEligible(ex, profile, store)) pick("")
    }
  }

  function setWorkMinutes(minutes) {
    var next = Model.normalizeSettings(settings)
    next.workMinutes = minutes
    setSettings(next)
  }

  function setWatch(key, value) {
    var next = Model.normalizeSettings(settings)
    next.watch[key] = value
    setSettings(next)
    if (key === "method" && value !== "off") refreshPhones()
  }

  // "" switches the evening card off; a time "HH:MM" sets it.
  function setWindDown(at) {
    var next = Model.normalizeSettings(settings)
    next.windDown = at === "" ? { enabled: false, at: next.windDown.at } : { enabled: true, at: at }
    setSettings(next)
  }

  function setProfile(name) {
    var next = Model.normalizeSettings(settings)
    next.profile = name
    setSettings(next)
  }

  function toggleEquipment(id) {
    var next = Model.normalizeSettings(settings)
    var p = next.profiles[next.profile]
    var i = p.equipment.indexOf(id)
    if (i === -1) p.equipment.push(id)
    else p.equipment.splice(i, 1)
    setSettings(next)
  }

  function toggleFloor() {
    var next = Model.normalizeSettings(settings)
    next.profiles[next.profile].floor = !next.profiles[next.profile].floor
    setSettings(next)
  }

  function openSettingsFile() {
    Qt.openUrlExternally("file://" + encodeURI(settingsPath))
  }

  function openLink() {
    if (currentLink !== "") Qt.openUrlExternally(currentLink)
  }

  // ------------------------------------------------------------ IPC

  ShellIpc {
    target: "breather"

    function breakNow(): void { root.breakNow() }
    function focus(minutes: int): void { root.startFocus(minutes) }
    function endFocus(): void { root.endFocus() }
    function rest(): void { root.startRest() }
    function water(): void { root.addWater(1) }
    function watchTest(): void { root.sendTest() }
    function endRest(): void { root.endRest() }
    function windDown(): void { if (!root.cardOpen) root.openWindDown() }
    function windDownReset(): void { root.windDownReset() }
    function done(): void { if (root.cardOpen) root.done() }
    function snooze(): void { if (root.cardOpen) root.snooze() }
    function skip(): void { if (root.cardOpen) root.skip() }
    function status(): string {
      return JSON.stringify({
        ready: root.ready,
        elapsedMinutes: Math.floor(root.elapsedSeconds / 60),
        workMinutes: root.settings.workMinutes,
        due: root.due,
        cardOpen: root.cardOpen,
        windDownOpen: root.windDownOpen,
        windDownDue: root.windDownDue,
        windingDown: root.windingDown,
        windDownAt: root.settings.windDown.enabled ? root.settings.windDown.at : "",
        focus: root.focusActive,
        snoozed: root.snoozed,
        resting: root.resting,
        videoPlaying: root.videoPlaying,
        minutesWithoutWater: root.minutesWithoutWater,
        watch: root.settings.watch.method,
        phone: root.phone ? root.phone.name : "",
        phoneState: root.phoneState,
        sendResult: root.sendResult,
        dnd: root.dnd,
        exercise: root.currentId,
        today: root.stats
      })
    }
  }

  Component.onCompleted: mkdirs.running = true
  onReadyChanged: if (ready && watchOn) refreshPhones()
  Component.onDestruction: if (ready) updateSession({})
}
