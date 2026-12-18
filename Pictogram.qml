import QtQuick
import qs.Commons
import "BreatherModel.js" as Model

// A stick figure doing one exercise, from pictograms.json: drawn in the
// theme's colours and moving gently from the start pose to the end pose and
// back. A faint copy of the start pose stays behind it. With animations
// turned off it shows the end pose over the faint start.
Item {
  id: root

  property var spec: null
  property color ink: "white"
  property color accent: "orange"
  // Set false to draw a fixed moment, t (0 start, 1 end), as the previews do.
  property bool animate: true
  property real t: 0

  readonly property real unit: width / Model.PICTO.width
  readonly property bool motion: animate && visible && !!spec && Style.duration(1000) > 0
  readonly property int cycleMs: Math.round((spec && spec.seconds > 0 ? spec.seconds : 4) * 1000)

  implicitWidth: 132
  implicitHeight: implicitWidth * Model.PICTO.height / Model.PICTO.width

  onSpecChanged: { if (!motion && animate) t = 1; canvas.requestPaint() }
  onTChanged: canvas.requestPaint()
  onInkChanged: canvas.requestPaint()
  onAccentChanged: canvas.requestPaint()
  onMotionChanged: if (!motion && animate) t = 1

  SequentialAnimation on t {
    running: root.motion
    loops: Animation.Infinite
    PauseAnimation { duration: root.cycleMs * 0.15 }
    NumberAnimation { from: 0; to: 1; duration: root.cycleMs * 0.35; easing.type: Easing.InOutSine }
    PauseAnimation { duration: root.cycleMs * 0.15 }
    NumberAnimation { from: 1; to: 0; duration: root.cycleMs * 0.35; easing.type: Easing.InOutSine }
  }

  Canvas {
    id: canvas
    anchors.fill: parent
    antialiasing: true
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function rgba(c, alpha) { return Qt.rgba(c.r, c.g, c.b, c.a * alpha) }

    function stroke(ctx, pts, color, width) {
      if (!pts || pts.length < 2) return
      ctx.strokeStyle = color
      ctx.lineWidth = width
      ctx.beginPath()
      ctx.moveTo(pts[0][0], pts[0][1])
      for (var i = 1; i < pts.length; i++) ctx.lineTo(pts[i][0], pts[i][1])
      ctx.stroke()
    }

    function drawProp(ctx, p) {
      var color = rgba(p.accent ? root.accent : root.ink, p.opacity * (p.accent ? 1 : 0.55))
      if (p.opacity <= 0.01) return
      if (p.type === "line") {
        stroke(ctx, p.points, color, p.width > 0 ? p.width : 1.6)
      } else if (p.type === "band") {
        stroke(ctx, p.points, color, p.width > 0 ? p.width : 1.4)
      } else if (p.type === "ball" && p.at) {
        ctx.strokeStyle = color
        ctx.lineWidth = 1.6
        ctx.beginPath(); ctx.arc(p.at[0], p.at[1], p.r, 0, Math.PI * 2); ctx.stroke()
      } else if (p.type === "loop" && p.at) {
        ctx.strokeStyle = color
        ctx.lineWidth = 1.4
        ctx.beginPath(); ctx.arc(p.at[0], p.at[1], p.r, 0, Math.PI * 2); ctx.stroke()
      } else if (p.type === "disc" && p.at) {
        ctx.strokeStyle = color
        ctx.lineWidth = 1.6
        ctx.beginPath(); ctx.ellipse(p.at[0] - p.w / 2, p.at[1] - p.h / 2, p.w, p.h); ctx.stroke()
      } else if (p.type === "headphones" && p.at) {
        ctx.strokeStyle = color
        ctx.lineWidth = 1.6
        ctx.beginPath(); ctx.arc(p.at[0], p.at[1], p.r + 2.2, Math.PI * 1.05, Math.PI * 1.95); ctx.stroke()
        ctx.fillStyle = color
        ctx.beginPath(); ctx.ellipse(p.at[0] - 2.6, p.at[1] - 1, 5.2, 6); ctx.fill()
      } else if (p.type === "breath" && p.at) {
        ctx.strokeStyle = color
        ctx.lineWidth = 1.2
        for (var k = 0; k < 3; k++) {
          ctx.beginPath()
          ctx.arc(p.at[0], p.at[1], 3 + k * 3, -0.5, 0.5)
          ctx.stroke()
        }
      } else if (p.type === "gaze" && p.points.length >= 2) {
        ctx.strokeStyle = color
        ctx.lineWidth = 1
        var a = p.points[0], b = p.points[1]
        var dx = b[0] - a[0], dy = b[1] - a[1]
        var n = Math.max(1, Math.floor(Math.sqrt(dx * dx + dy * dy) / 4))
        for (var s = 0; s < n; s += 2) {
          ctx.beginPath()
          ctx.moveTo(a[0] + dx * s / n, a[1] + dy * s / n)
          ctx.lineTo(a[0] + dx * (s + 1) / n, a[1] + dy * (s + 1) / n)
          ctx.stroke()
        }
      } else if (p.type === "note" && p.at) {
        ctx.fillStyle = color
        ctx.strokeStyle = color
        ctx.lineWidth = 1.2
        ctx.beginPath(); ctx.ellipse(p.at[0] - 2, p.at[1] - 1.4, 4, 2.8); ctx.fill()
        ctx.beginPath(); ctx.moveTo(p.at[0] + 1.8, p.at[1]); ctx.lineTo(p.at[0] + 1.8, p.at[1] - 8); ctx.lineTo(p.at[0] + 4.5, p.at[1] - 6); ctx.stroke()
      }
    }

    function drawFigure(ctx, pose, alpha, outline) {
      var j = pose.joints
      var side = pose.view === "side"
      var ink = rgba(root.ink, alpha)
      var far = rgba(root.ink, alpha * (side ? 0.42 : 1))
      var w = 3.2
      ctx.lineCap = "round"
      ctx.lineJoin = "round"

      function limb(i, isArm, color) {
        if (isArm) stroke(ctx, [j["shoulder" + i], j["elbow" + i], j["hand" + i]], color, w * 0.85)
        else stroke(ctx, [j["hip" + i], j["knee" + i], j["ankle" + i], j["toe" + i]], color, w)
      }

      if (side) { limb(0, false, far); limb(0, true, far) }

      // Spine, curved for the cat and the cow.
      ctx.strokeStyle = ink
      ctx.lineWidth = w * 1.15
      ctx.beginPath()
      ctx.moveTo(j.pelvis[0], j.pelvis[1])
      var mx = (j.pelvis[0] + j.neck[0]) / 2, my = (j.pelvis[1] + j.neck[1]) / 2
      var dx = j.neck[0] - j.pelvis[0], dy = j.neck[1] - j.pelvis[1]
      var len = Math.sqrt(dx * dx + dy * dy) || 1
      // The back's side: the trunk direction turned a quarter towards the back.
      ctx.quadraticCurveTo(mx + dy / len * pose.curve * 2, my - dx / len * pose.curve * 2, j.neck[0], j.neck[1])
      ctx.stroke()
      if (!side) {
        stroke(ctx, [j.shoulder0, j.shoulder1], ink, w)
        stroke(ctx, [j.hip0, j.hip1], ink, w)
      }

      // Head, with a short nose in side view so its tilt reads.
      if (outline) {
        ctx.strokeStyle = ink
        ctx.lineWidth = 1.4
        ctx.beginPath(); ctx.arc(j.head[0], j.head[1], pose.headR, 0, Math.PI * 2); ctx.stroke()
      } else {
        ctx.fillStyle = ink
        ctx.beginPath(); ctx.arc(j.head[0], j.head[1], pose.headR, 0, Math.PI * 2); ctx.fill()
        if (pose.face !== null) {
          var r = pose.face * Math.PI / 180
          var nx = Math.sin(r), ny = Math.cos(r)
          stroke(ctx, [[j.head[0] + nx * (pose.headR - 1), j.head[1] + ny * (pose.headR - 1)],
                       [j.head[0] + nx * (pose.headR + 1.8), j.head[1] + ny * (pose.headR + 1.8)]], ink, 2.2)
        }
      }

      if (side) { limb(1, false, ink); limb(1, true, ink) }
      else { limb(0, false, ink); limb(1, false, ink); limb(0, true, ink); limb(1, true, ink) }
    }

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      if (!root.spec) return
      var pose = Model.pictogramPose(root.spec, root.t)
      if (!pose) return
      ctx.save()
      ctx.scale(root.unit, root.unit)
      var zoom = root.spec.zoom
      if (zoom && zoom.scale > 0 && Array.isArray(zoom.center)) {
        ctx.translate(Model.PICTO.width / 2, Model.PICTO.height / 2)
        ctx.scale(zoom.scale, zoom.scale)
        ctx.translate(-zoom.center[0], -zoom.center[1])
      }
      ctx.lineCap = "round"
      ctx.lineJoin = "round"
      if (root.spec.floor !== false)
        stroke(ctx, [[-200, Model.PICTO.floorY + 2], [320, Model.PICTO.floorY + 2]], rgba(root.ink, 0.3), 1.2)
      for (var i = 0; i < pose.props.length; i++) if (!pose.props[i].front) drawProp(ctx, pose.props[i])
      if (root.spec.ghost !== false && root.t > 0.02) {
        var start = Model.pictogramPose(root.spec, 0)
        drawFigure(ctx, start, 0.16 * Math.min(1, root.t * 3), true)
      }
      drawFigure(ctx, pose, 1, false)
      for (var k = 0; k < pose.props.length; k++) if (pose.props[k].front) drawProp(ctx, pose.props[k])
      ctx.restore()
    }
  }
}
