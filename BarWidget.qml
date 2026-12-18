import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "BreatherModel.js" as Model

// A small ring on the bar that fills up while you work. When a break is due it
// pulses gently; at the next lull in your typing a card slides out of it with
// one exercise. The card never takes the keyboard and never covers the screen.
// Clicking the ring shows today's breaks and the settings.
BarWidget {
  id: root
  moduleName: "ck2nb.breather"

  property var service: null
  readonly property bool hasService: !!service && service.ready

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property string lang: Commons.I18n.language

  // The service registers on its own schedule; look again until it is there.
  function findService() {
    if (!service && bar && bar.shell && typeof bar.shell.serviceFor === "function")
      service = bar.shell.serviceFor("ck2nb.breather")
  }
  onBarChanged: findService()
  Component.onCompleted: findService()
  Timer {
    interval: 1000
    repeat: true
    running: !root.service
    onTriggered: root.findService()
  }

  // ------------------------------------------------------------ state

  property bool popupOpen: false
  property bool statusRequested: false
  // Previews draw the pictogram at a fixed moment; 0 means animate.
  property real previewT: 0
  onPopupOpenChanged: if (popupOpen && hasService && service.watchOn) service.refreshPhones()
  property real suppressedUntil: 0
  property string cardNote: ""

  readonly property string screenName: {
    var w = root.QsWindow.window
    return w && w.screen ? String(w.screen.name) : ""
  }
  readonly property bool onFocusedScreen: !Hyprland.focusedMonitor || Hyprland.focusedMonitor.name === screenName
  readonly property bool windDownActive: hasService && !!service.windDownOpen
  readonly property bool cardActive: hasService && (service.cardOpen || windDownActive)
  readonly property bool breakVisible: cardActive && onFocusedScreen && !underFullscreen
    && !(bar && bar.sessionLocked) && service.nowMs >= suppressedUntil
  readonly property bool cardShown: popupOpen || breakVisible
  readonly property string view: !cardActive || statusRequested ? "status" : windDownActive ? "winddown" : "break"
  readonly property bool waitingForLull: hasService && service.due && !service.cardOpen

  readonly property var exercise: hasService ? service.currentExercise : null
  readonly property string currentId: hasService ? service.currentId : ""
  onCurrentIdChanged: cardNote = ""
  onCardActiveChanged: if (!cardActive) { statusRequested = false; suppressedUntil = 0 }

  function close() {
    if (popupOpen) {
      popupOpen = false
      statusRequested = false
    } else if (cardActive) {
      // Something else took the bar's popout spot: step aside for a while.
      suppressedUntil = Date.now() + 2 * 60000
    }
  }

  readonly property var categoryGlyphs: ({ move: "󰖃", neck: "󰙌", snack: "󰿗", mobility: "󱅼", calm: "󱅻" })
  readonly property var slices: ["󰪞", "󰪟", "󰪠", "󰪡", "󰪢", "󰪣", "󰪤", "󰪥"]

  readonly property string glyph: {
    if (!hasService) return "󰝦"
    if (service.resting) return "󰅶"
    if (service.focusActive) return "󰒲"
    if (service.windDownOpen) return "󰖔"
    if (service.due || service.cardOpen) return "󰳑"
    var p = service.progress
    if (p < 1 / 16) return "󰝦"
    return slices[Math.max(0, Math.min(7, Math.ceil(p * 8) - 1))]
  }

  readonly property string statusText: {
    if (!service) return strings.t("status.noService")
    if (!service.ready) return strings.t("status.starting")
    if (service.resting) return strings.t("status.resting").arg(Commons.I18n.formatNumber(service.restMinutes))
    if (service.focusActive) return strings.t("status.focus").arg(Commons.I18n.formatNumber(service.minutesLeft))
    if (service.windDownOpen) return strings.t("windDown.title")
    if (service.due || service.cardOpen) return strings.t("status.due")
    if (service.snoozed) return strings.t("status.snoozed").arg(Commons.I18n.formatNumber(service.minutesLeft))
    return strings.t("status.next").arg(Commons.I18n.formatNumber(service.minutesLeft))
  }

  function bandText() {
    var b = hasService ? service.currentBand : null
    if (!b) return ""
    var label = b.band.label || ""
    var text = b.band.kg > 0
      ? strings.t("card.bandKg").arg(label).arg(Commons.I18n.formatNumber(b.band.kg))
      : label
    return strings.t("card.band").arg(text)
  }

  // ------------------------------------------------------------ bar mark

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.glyph
    foreground: root.hasService && (root.service.due || root.service.cardOpen)
      ? Commons.Color.accent
      : (root.bar ? root.bar.barForeground : Commons.Color.foreground)
    tooltipText: root.popupOpen ? "" : root.statusText
    onPressed: function(mouseButton) {
      if (root.cardActive) {
        root.statusRequested = !root.statusRequested
        root.popupOpen = root.statusRequested
      } else {
        root.popupOpen = !root.popupOpen
      }
    }

    // A slow breath while a due break waits for a lull in your typing.
    SequentialAnimation on opacity {
      running: root.waitingForLull && !Style.reduceMotion && root.visible && !root.underFullscreen
        && !!root.bar && !root.bar.barHidden
      loops: Animation.Infinite
      onRunningChanged: if (!running) button.opacity = 1
      NumberAnimation { to: 0.45; duration: 1400; easing.type: Easing.InOutSine }
      NumberAnimation { to: 1; duration: 1400; easing.type: Easing.InOutSine }
    }
  }

  // ------------------------------------------------------------ card

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.cardShown
    triggerMode: root.popupOpen ? "click" : "hover"
    contentWidth: popup.fittedContentWidth(Style.space(360))
    contentHeight: popup.fittedContentHeight(card.implicitHeight)

    CardContent {
      id: card
      width: parent.width
      host: root
    }
  }
}
