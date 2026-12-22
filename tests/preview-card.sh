#!/bin/bash
# Render Breather's card offscreen with stand-in data and save it as an image,
# without touching the running shell or putting a window on screen. It reads
# your Breather settings; set XDG_CONFIG_HOME to use others, and
# OMARCHY_LANGUAGE_FILE to a file holding a language code to pick a language,
# BREATHER_WATER_DUE=1 to show the reminder to drink, BREATHER_VIDEO=1 for a
# playing video, BREATHER_PICTOGRAM_T (0 to 1) for the pictogram's moment, and
# BREATHER_SETTINGS=1 to unfold the settings on the status card.
#
#   tests/preview-card.sh break band_lateral_raise out.png [note]
#   tests/preview-card.sh status - out.png
#   tests/preview-card.sh winddown - out.png
set -uo pipefail

view=${1:-break}
exercise=${2:-band_lateral_raise}
out=${3:-/tmp/breather-card.png}
note=${4:-}
plugin=$(realpath "$(dirname "$0")/..")
: "${OMARCHY_PATH:?OMARCHY_PATH is not set}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/config"
for item in "$OMARCHY_PATH"/shell/*; do
  [[ $(basename "$item") == "shell.qml" ]] || ln -s "$item" "$work/config/$(basename "$item")"
done

cat > "$work/config/shell.qml" <<EOF
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "file://$plugin/BreatherModel.js" as Model
import "file://$plugin" as Breather

ShellRoot {
  id: shellRoot
  property int step: 0

  FileView { id: lib; path: "$plugin/exercises.json"; blockLoading: true }
  FileView { id: pics; path: "$plugin/pictograms.json"; blockLoading: true }
  FileView { id: cfg; path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/breather/settings.json"; blockLoading: true; printErrors: false }

  QtObject {
    id: svc
    property bool ready: true
    property var library: JSON.parse(lib.text())
    property var settings: Model.normalizeSettings((function() { try { return JSON.parse(cfg.text()) } catch (e) { return null } })())
    property var store: Model.defaultState()
    property string currentId: "$exercise"
    property var currentExercise: { for (var i = 0; i < library.exercises.length; i++) if (library.exercises[i].id === currentId) return library.exercises[i]; return null }
    property string currentCategory: currentExercise ? currentExercise.category : ""
    property var currentBand: currentExercise ? Model.resolveBand(currentExercise, settings, store) : null
    property int currentReps: currentExercise ? Model.repsFor(currentExercise, store) : 0
    property string markColor: "$(grep -oP "^\s*(icon_mark|color5)\s*=\s*\"\K#[0-9a-fA-F]{6}" "${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/current/theme/colors.toml" 2>/dev/null | head -1)"
    property var currentPictogram: { try { return JSON.parse(pics.text()).pictograms[currentId] || null } catch (e) { return null } }
    property var currentEvidence: currentExercise && currentExercise.evidence ? library.evidence[currentExercise.evidence] : null
    property string currentLink: currentExercise && settings.links[currentExercise.id] ? "file:///x" : ""
    property var profile: Model.activeProfile(settings)
    property var stats: ({ todayDone: 3, todayNatural: 2, todayWater: 4, weekDone: 14, weekNatural: 6 })
    property bool waterEnabled: settings.water.enabled
    property bool waterDue: "${BREATHER_WATER_DUE:-}" === "1"
    property int minutesWithoutWater: 170
    function addWater(delta) {}
    property bool watchOn: settings.watch.method !== "off"
    property var phone: ({ id: "x", name: "Pixel" })
    property string phoneState: "ok"
    property string sendResult: ""
    property bool focusActive: false
    property bool resting: false
    property int restMinutes: 0
    property bool videoPlaying: "${BREATHER_VIDEO:-}" === "1"
    property bool due: false
    property bool cardOpen: "$view" === "break"
    property bool windDownOpen: "$view" === "winddown"
    property real nowMs: Date.now()
  }

  Item {
    id: host
    property var service: svc
    property bool hasService: true
    property string view: "$view"
    property string cardNote: "$note"
    property var exercise: svc.currentExercise
    property bool cardActive: svc.cardOpen || svc.windDownOpen
    property bool cardShown: true
    property bool popupOpen: false
    property bool statusRequested: false
    property real suppressedUntil: 0
    property bool settingsOpen: "${BREATHER_SETTINGS:-}" === "1"
    property string lang: Commons.I18n.language
    property real previewT: Number("${BREATHER_PICTOGRAM_T:-1}")
    property var categoryGlyphs: ({ move: "󰖃", neck: "󰙌", snack: "󰿗", mobility: "󱅼", calm: "󱅻" })
    property string glyph: "󰪢"
    property string statusText: strings.t("status.next").arg(23)
    Commons.Translations { id: strings; directory: "file://$plugin/i18n" }
    function bandText() {
      var b = svc.currentBand
      if (!b) return ""
      return strings.t("card.band").arg(strings.t("card.bandKg").arg(b.band.label).arg(b.band.kg))
    }
  }

  FloatingWindow {
    implicitWidth: 420
    implicitHeight: 900
    color: Commons.Color.background
    BorderSurface {
      id: frame
      x: 10; y: 10
      width: Style.space(360) + Style.spacing.popupPadding * 2
      height: card.implicitHeight + Style.spacing.popupPadding * 2
      color: Commons.Color.popups.background
      borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      Breather.CardContent {
        id: card
        x: Style.spacing.popupPadding; y: Style.spacing.popupPadding
        width: Style.space(360)
        host: host
      }
    }
  }

  Timer {
    interval: 800; repeat: true; running: true
    onTriggered: {
      if (shellRoot.step === 2) frame.grabToImage(function(r) { r.saveToFile("$work/shot.png"); console.log("PREVIEW_SAVED"); Qt.quit() })
      shellRoot.step++
    }
  }
}
EOF

QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE= \
  timeout 20 quickshell -p "$work/config" --no-color >"$work/log" 2>&1 </dev/null
if [[ ! -s $work/shot.png ]]; then
  echo "did not render" >&2
  grep -E "WARN|ERROR|qml" "$work/log" | head -30 >&2
  exit 1
fi
cp "$work/shot.png" "$out"
grep -E "WARN|ERROR" "$work/log" | grep -F "$plugin" | sort -u | head -20
echo "saved $out"
