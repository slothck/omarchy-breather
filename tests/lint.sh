#!/bin/bash
# Run Qt's qmllint on the plugin with Omarchy's own lint settings, the way
# Omarchy checks its shell. A copy is linted so the settings file applies and
# the plugin folder stays clean.
set -euo pipefail
: "${OMARCHY_PATH:?OMARCHY_PATH is not set}"
plugin=$(realpath "$(dirname "$0")/..")
qmllint=/usr/lib/qt6/bin/qmllint
[[ -x $qmllint ]] || qmllint=qmllint
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# qmllint finds the qs.* modules through a folder named qs.
ln -s "$OMARCHY_PATH/shell" "$work/qs"
mkdir "$work/plugin"
cp "$plugin"/*.qml "$plugin"/*.js "$work/plugin/"
cp "$OMARCHY_PATH/shell/.qmllint.ini" "$work/plugin/"
cd "$work/plugin"
"$qmllint" -I "$work" -I "$OMARCHY_PATH/shell" *.qml && echo "qmllint: clean"
