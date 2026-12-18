import QtQuick
import QtQuick.Window
import qs.Commons
import "BreatherModel.js" as Model

// A small panel of square pixels showing a figure doing one exercise, from
// pictograms.json, in the theme's colours. The figure steps from the start
// pose to the end pose and back, a frame at a time like an LED sign. Each
// pixel is a whole number of screen pixels, so it stays sharp.
//
// Cheap by design: the unlit grid is painted once, each frame of the figure
// is worked out the first time it is needed and kept, and the animation runs
// only while `running` is true (the card is on screen).
Item {
  id: root

  property var spec: null
  property color ink: "white"       // the figure
  property color mark: "orange"     // bands and highlights
  property color muted: "grey"      // props and the floor
  property color background: "black"
  property color highlight: "white" // mixed into the near arm so it reads over the body
  property int columns: 35
  // Screen pixels per grid pixel, before the display's scale.
  property int pixelSize: 4
  property bool running: true
  // Previews draw a fixed moment: set animate false and t from 0 to 1.
  property bool animate: true
  property real t: 1

  readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
  readonly property int cellDevice: Math.max(3, Math.round(pixelSize * dpr))
  readonly property real cellSize: cellDevice / dpr
  readonly property int rows: Math.round(columns * Model.PICTO.height / Model.PICTO.width)
  readonly property int steps: 12
  readonly property bool motion: animate && running && !!spec && Style.duration(1000) > 0

  implicitWidth: columns * cellSize
  implicitHeight: rows * cellSize

  // How far the pixels are moved so they start on a whole screen pixel: the
  // card can sit at a fraction of one when the display is scaled by 1.25 or
  // 1.5, which would leave every edge half a pixel soft.
  property real alignX: 0
  property real alignY: 0

  function realign() {
    if (!visible || !Window.window) return
    var p = mapToItem(null, 0, 0)
    var dx = (Math.round(p.x * dpr) - p.x * dpr) / dpr
    var dy = (Math.round(p.y * dpr) - p.y * dpr) / dpr
    if (Math.abs(dx - alignX) > 0.001) alignX = dx
    if (Math.abs(dy - alignY) > 0.001) alignY = dy
  }

  property var frames: []
  property var sequence: []
  property int tick: 0
  property var shown: null

  function mixColor(a, b, k) { return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, 1) }

  // Fill colours by kind (prop, far limb, body, near arm, mark) and level.
  readonly property var colours: {
    var near = mixColor(ink, highlight, 0.3)
    var full = [muted, mixColor(ink, background, 0.5), ink, near, mark]
    var half = full.map(function(c) { return mixColor(c, background, 0.5) })
    return { full: full, half: half, off: mixColor(background, muted, 0.16) }
  }

  // The frame for step i, worked out once. Steps follow an eased curve, so the
  // figure lingers at each end and moves fastest in between.
  function frame(i) {
    if (!spec) return null
    if (!frames[i]) {
      var t = (1 - Math.cos(Math.PI * i / steps)) / 2
      var next = frames.slice()
      next[i] = Model.pictogramPixels(spec, t, columns)
      frames = next
    }
    return frames[i]
  }

  function rebuild() {
    frames = []
    // Hold at the start, step to the end, hold, step back.
    var hold = Math.max(1, Math.round(steps * 0.45))
    var seq = []
    for (var a = 0; a < hold; a++) seq.push(0)
    for (var i = 1; i <= steps; i++) seq.push(i)
    for (var b = 0; b < hold; b++) seq.push(steps)
    for (var j = steps - 1; j >= 1; j--) seq.push(j)
    sequence = seq
    tick = 0
    refresh()
  }

  function refresh() {
    if (!spec) { shown = null }
    else if (!animate) shown = Model.pictogramPixels(spec, t, columns)
    else if (!motion) shown = frame(steps)
    else shown = frame(sequence[tick % sequence.length])
    figure.requestPaint()
    realign()
  }

  Component.onCompleted: rebuild()
  onSpecChanged: rebuild()
  onColumnsChanged: rebuild()
  onTChanged: if (!animate) refresh()
  onMotionChanged: refresh()
  onColoursChanged: { grid.requestPaint(); figure.requestPaint() }
  onVisibleChanged: if (visible) settle.restart()
  onDprChanged: settle.restart()
  onXChanged: settle.restart()
  onYChanged: settle.restart()

  // The card grows in when it opens; check again once it has settled.
  Timer {
    id: settle
    interval: Math.max(50, Style.duration(400))
    onTriggered: root.realign()
  }

  Timer {
    // A whole cycle lasts spec.seconds (4 by default).
    interval: Math.max(50, Math.round((root.spec && root.spec.seconds > 0 ? root.spec.seconds : 4) * 1000 / Math.max(1, root.sequence.length)))
    repeat: true
    running: root.motion
    onTriggered: { root.tick = (root.tick + 1) % Math.max(1, root.sequence.length); root.refresh() }
  }

  Item {
    x: root.alignX
    y: root.alignY
    width: root.width
    height: root.height

    Canvas {
      id: grid
      anchors.fill: parent
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        ctx.fillStyle = root.colours.off
        var size = root.cellSize - 1 / root.dpr
        for (var y = 0; y < root.rows; y++)
          for (var x = 0; x < root.columns; x++) ctx.fillRect(x * root.cellSize, y * root.cellSize, size, size)
      }
    }

    Canvas {
      id: figure
      anchors.fill: parent
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var f = root.shown
        if (!f) return
        var size = root.cellSize - 1 / root.dpr
        var c = f.cells
        for (var i = 0; i < c.length; i += 4) {
          ctx.fillStyle = (c[i + 3] === 2 ? root.colours.full : root.colours.half)[c[i + 2]]
          ctx.fillRect(c[i] * root.cellSize, c[i + 1] * root.cellSize, size, size)
        }
      }
    }
  }
}
