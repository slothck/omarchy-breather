#!/bin/bash
# Render every pictogram at its start, middle and end on one sheet, offscreen,
# to check the poses by eye.
#
#   tests/pictogram-sheet.sh out.png [exercise ids...]
set -uo pipefail

out=${1:-/tmp/breather-pictograms.png}
shift || true
ids=$(printf '"%s",' "$@")
ids="[${ids%,}]"
[[ $ids == '[""]' ]] && ids="[]"
plugin=$(realpath "$(dirname "$0")/..")
theme=${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/current/theme/colors.toml
mark=$(grep -oP '^\s*(icon_mark|color5)\s*=\s*"\K#[0-9a-fA-F]{6}' "$theme" 2>/dev/null | head -1)
mark=${mark:-#c4a35a}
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
import "file://$plugin" as Breather

ShellRoot {
  id: shellRoot
  property int step: 0
  FileView { id: file; path: "$plugin/pictograms.json"; blockLoading: true }
  readonly property var all: JSON.parse(file.text()).pictograms
  readonly property var wanted: $ids
  readonly property var ids: wanted.length > 0 ? wanted : Object.keys(all)

  FloatingWindow {
    implicitWidth: sheet.width
    implicitHeight: sheet.height
    color: Commons.Color.popups.background
    Grid {
      id: sheet
      columns: 2
      padding: 12
      spacing: 14
      Repeater {
        model: shellRoot.ids
        Column {
          id: sheetCell
          spacing: 2
          readonly property var pictogram: shellRoot.all[modelData]
          Text { text: modelData; color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: 12 }
          Row {
            spacing: 4
            Repeater {
              model: [0, 0.5, 1]
              Rectangle {
                width: 150; height: 126
                color: Commons.Color.popups.background
                Breather.Pictogram {
                  anchors.centerIn: parent
                  spec: sheetCell.pictogram
                  ink: Commons.Color.accent
                  mark: "$mark"
                  muted: Commons.Color.muted
                  background: Commons.Color.popups.background
                  highlight: Commons.Color.popups.text
                  animate: false
                  t: modelData
                }
              }
            }
          }
        }
      }
    }
  }

  Timer {
    interval: 800; repeat: true; running: true
    onTriggered: {
      if (shellRoot.step === 2) sheet.grabToImage(function(r) { r.saveToFile("$work/shot.png"); Qt.quit() })
      shellRoot.step++
    }
  }
}
EOF

QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= QT_STYLE_OVERRIDE= \
  timeout 30 quickshell -p "$work/config" --no-color >"$work/log" 2>&1 </dev/null
[[ -n ${SHEET_LOG:-} ]] && cp "$work/log" "$SHEET_LOG"
if [[ ! -s $work/shot.png ]]; then
  echo "did not render" >&2
  grep -E "WARN|ERROR|qml" "$work/log" | head -30 >&2
  exit 1
fi
cp "$work/shot.png" "$out"
grep -E "WARN|ERROR|Error|qml:" "$work/log" | grep -vE "qmlscanner|Compositor|QT_QPA|WAYLAND|window masks|--- WARNING|hyprland-toplevel" | sort -u | head -20
echo "saved $out"
