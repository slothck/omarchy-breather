import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import qs.Ui
import qs.Commons
import qs.Commons as Commons

// A small ring on the bar that fills up while you work. When a break is due it
// pulses gently; at the next lull in your typing a card slides out of it with
// one exercise. The card never takes the keyboard and never covers the screen.
// Clicking the ring shows today's breaks and the settings.
//
// One Breather card at a time, and never beside another widget's panel: the
// bar has one popout spot. A click on the ring opens or closes the status
// card; while a break is due it brings the break card back, and from there
// goes to the status card and back. Clicking outside the status card closes
// it and leaves the break card. Another panel opening sends the break card
// away for two minutes at least, and it waits until no panel is open; it never
// closes a panel you are using.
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
  // The settings on the status card stay folded until asked for, and stay as
  // you left them while the shell runs.
  property bool settingsOpen: false

  readonly property string screenName: {
    var w = root.QsWindow.window
    return w && w.screen ? String(w.screen.name) : ""
  }
  readonly property bool onFocusedScreen: !Hyprland.focusedMonitor || Hyprland.focusedMonitor.name === screenName
  readonly property bool windDownActive: hasService && !!service.windDownOpen
  readonly property bool cardActive: hasService && (service.cardOpen || windDownActive)
  // Another widget's panel holds the bar's popout spot.
  readonly property bool otherPopoutOpen: !!bar && !!bar.activePopout && bar.activePopout !== root
  readonly property bool breakVisible: cardActive && onFocusedScreen && !underFullscreen
    && !(bar && bar.sessionLocked) && !otherPopoutOpen && service.nowMs >= suppressedUntil
  readonly property bool cardShown: popupOpen || breakVisible
  readonly property string view: !cardActive || statusRequested ? "status" : windDownActive ? "winddown" : "break"
  readonly property bool waitingForLull: hasService && service.due && !service.cardOpen

  readonly property var exercise: hasService ? service.currentExercise : null
  readonly property string currentId: hasService ? service.currentId : ""
  onCurrentIdChanged: cardNote = ""
  onCardActiveChanged: if (!cardActive) { statusRequested = false; suppressedUntil = 0 }
  onOtherPopoutOpenChanged: if (otherPopoutOpen && cardActive) stepAside()
  onViewChanged: scroller.contentY = 0

  // Out of the way for two minutes at least; the card also waits until no
  // other panel is open.
  function stepAside() {
    suppressedUntil = Math.max(suppressedUntil, Date.now() + 2 * 60000)
  }

  function close() {
    if (popupOpen) {
      popupOpen = false
      statusRequested = false
    } else if (cardActive) {
      // Something else took the bar's popout spot: step aside for a while.
      stepAside()
    }
  }

  function ringPressed() {
    if (!cardActive) {
      popupOpen = !popupOpen
    } else if (popupOpen) {
      // Status card -> back to the break.
      popupOpen = false
      statusRequested = false
      suppressedUntil = 0
    } else if (breakVisible) {
      statusRequested = true
      popupOpen = true
    } else {
      // The break stepped aside: bring it back, in place of any other panel.
      suppressedUntil = 0
      if (otherPopoutOpen && bar) bar.requestPopout(root)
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
    // No tooltip over an open card: it would cover the card's top.
    tooltipText: root.cardShown ? "" : root.statusText
    onPressed: function(mouseButton) { root.ringPressed() }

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

    // A card taller than the screen (large text, a small or scaled screen)
    // scrolls instead of losing its bottom.
    Flickable {
      id: scroller
      anchors.fill: parent
      clip: true
      contentWidth: width
      contentHeight: card.implicitHeight
      interactive: contentHeight > height
      boundsBehavior: Flickable.StopAtBounds
      ScrollBar.vertical: ScrollBar { policy: scroller.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
      WheelScroll { flickable: scroller }

      CardContent {
        id: card
        width: scroller.width
        host: root
      }
    }
  }
}
