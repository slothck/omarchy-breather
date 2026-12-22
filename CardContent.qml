import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "BreatherModel.js" as Model

// What the Breather card shows: the break (one exercise and what to do with
// it) or, when asked for from the bar, today's breaks and the settings. It
// reads everything from `host`, the bar widget, so it can also be rendered on
// its own with stand-in data (tests/preview).
Item {
  id: content

  property var host: null
  readonly property var service: host ? host.service : null

  implicitHeight: !host ? 0
    : host.view === "break" ? breakView.implicitHeight
    : host.view === "winddown" ? windDownView.implicitHeight
    : statusView.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.WordWrap
  }

  // Glasses today, with litres, and the goal when one is set.
  function waterText() {
    if (!host || !host.hasService) return ""
    var svc = content.service
    var n = svc.stats.todayWater
    var litres = Commons.I18n.formatNumber(n * svc.settings.water.glassMl / 1000, 1)
    if (svc.settings.water.goalGlasses > 0)
      return strings.t("water.todayGoal").arg(Commons.I18n.formatNumber(n))
        .arg(Commons.I18n.formatNumber(svc.settings.water.goalGlasses)).arg(litres)
    return strings.tn("water.today", n).arg(Commons.I18n.formatNumber(n)).arg(litres)
  }

  component Chip: Button {
    foreground: Commons.Color.popups.text
    fontSize: Style.font.bodySmall
    horizontalPadding: Style.spacing.md
    verticalPadding: Style.spacing.xs
  }

  // ---------------------------------------------------- break view
  Column {
    id: breakView
    visible: host.view === "break"
    width: parent.width
    spacing: Style.spacing.lg

    Row {
      width: parent.width
      spacing: Style.spacing.xl

      Text {
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        text: host.categoryGlyphs[host.hasService ? content.service.currentCategory : ""] || "󰳑"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.display
      }

      Column {
        width: parent.width - Style.font.display * 1.6
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacing.xxs

        Label {
          width: parent.width
          text: host.hasService && content.service.currentCategory
            ? strings.t("category." + content.service.currentCategory)
              + (host.exercise ? "  ·  " + strings.t("card.duration").arg(Commons.I18n.formatNumber(host.exercise.minutes)) : "")
            : ""
          color: Commons.Color.accent
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        Label {
          width: parent.width
          text: host.exercise ? Model.localized(host.exercise.name, host.lang) : strings.t("card.nothing")
          font.pixelSize: Style.font.heading
          font.bold: true
        }
      }
    }

    Label {
      width: parent.width
      visible: text !== ""
      text: host.exercise ? Model.localized(host.exercise.dose, host.lang) : ""
      font.bold: true
    }

    Label {
      width: parent.width
      visible: text !== ""
      text: host.exercise ? host.bandText() : ""
      font.pixelSize: Style.font.bodySmall
    }

    Label {
      width: parent.width
      visible: !!host.exercise && !!host.exercise.reps && content.service.currentReps !== host.exercise.reps
      text: host.exercise ? strings.t("card.reps").arg(Commons.I18n.formatNumber(content.service.currentReps)) : ""
      font.pixelSize: Style.font.bodySmall
    }

    Row {
      width: parent.width
      spacing: Style.spacing.md

      Pictogram {
        id: pictogram
        visible: !!spec
        width: visible ? implicitWidth : 0
        spec: host.hasService ? content.service.currentPictogram : null
        ink: Commons.Color.accent
        mark: host.hasService && content.service.markColor ? content.service.markColor : Commons.Color.warning
        muted: Commons.Color.muted
        background: Commons.Color.popups.background
        highlight: Commons.Color.popups.text
        running: !!host.cardShown && host.view === "break"
        animate: !host.previewT
        t: host.previewT || 1
      }

      Column {
        width: parent.width - (pictogram.visible ? pictogram.width + parent.spacing : 0)
        spacing: Style.spacing.sm
        Repeater {
          model: host.exercise ? Model.localizedList(host.exercise.cues, host.lang) : []
          Label {
            required property string modelData
            required property int index
            width: parent.width
            text: (index + 1) + ".  " + modelData
          }
        }
      }
    }

    Label {
      width: parent.width
      visible: host.hasService && !!content.service.currentEvidence
      text: visible ? strings.t("card.evidence") + ": " + Model.localized(content.service.currentEvidence.label, host.lang) : ""
      color: Qt.darker(Commons.Color.popups.text, 1.35)
      font.pixelSize: Style.font.caption
    }

    Label {
      width: parent.width
      visible: host.hasService && content.service.waterEnabled
        && (content.service.waterDue || content.service.currentCategory === "move")
      text: !visible ? ""
        : "󰆫  " + (!content.service.waterDue ? strings.t("water.move")
          : content.service.stats.todayWater === 0 ? strings.t("water.nudgeToday")
          : strings.t("water.nudge").arg(Commons.I18n.formatNumber(Math.floor(content.service.minutesWithoutWater / 60))))
      color: Commons.Color.popups.text
      font.pixelSize: Style.font.bodySmall
    }

    Label {
      width: parent.width
      visible: host.cardNote !== ""
      text: host.cardNote
      color: Commons.Color.accent
      font.pixelSize: Style.font.bodySmall
    }

    Flow {
      width: parent.width
      spacing: Style.spacing.md
      Button {
        text: strings.t("card.done")
        iconText: "󰄬"
        bordered: true
        selected: true
        foreground: Commons.Color.popups.text
        onClicked: if (content.service) content.service.done()
      }
      Button {
        text: strings.t("card.snooze").arg(Commons.I18n.formatNumber(host.hasService ? content.service.settings.snoozeMinutes : 10))
        bordered: true
        foreground: Commons.Color.popups.text
        onClicked: if (content.service) content.service.snooze()
      }
      Button {
        text: strings.t("card.skip")
        bordered: true
        foreground: Commons.Color.popups.text
        onClicked: if (content.service) content.service.skip()
      }
    }

    Flow {
      width: parent.width
      spacing: Style.spacing.sm
      Chip {
        text: strings.t("water.add")
        iconText: "󰆫"
        visible: host.hasService && content.service.waterEnabled
        onClicked: {
          if (!content.service) return
          content.service.addWater(1)
          var n = content.service.stats.todayWater
          host.cardNote = strings.tn("water.added", n).arg(Commons.I18n.formatNumber(n))
        }
      }
      Chip {
        text: strings.t("card.another")
        iconText: "󰑐"
        onClicked: if (content.service) content.service.another()
      }
      Chip {
        text: strings.t("card.harder")
        iconText: "󰁝"
        visible: !!host.exercise && (!!host.exercise.band || !!host.exercise.reps)
        onClicked: {
          var change = content.service ? content.service.harder() : "none"
          host.cardNote = change === "band" ? strings.t("card.harderBand")
            : change === "reps" ? strings.t("card.harderReps") : strings.t("card.harderNone")
        }
      }
      Chip {
        text: strings.t("card.notForMe")
        iconText: "󰜺"
        visible: !!host.exercise
        onClicked: {
          if (!content.service) return
          content.service.notForMe()
          host.cardNote = strings.t("card.removed")
        }
      }
      Chip {
        text: strings.t("card.pauseVideo")
        iconText: "󰏤"
        visible: host.hasService && content.service.videoPlaying
        onClicked: if (content.service) content.service.pauseVideo()
      }
      Chip {
        text: strings.t("card.myGuide")
        iconText: "󰈙"
        visible: host.hasService && content.service.currentLink !== ""
        onClicked: if (content.service) content.service.openLink()
      }
    }
  }

  // ---------------------------------------------------- wind-down view
  Column {
    id: windDownView
    visible: host.view === "winddown"
    width: parent.width
    spacing: Style.spacing.lg

    Row {
      width: parent.width
      spacing: Style.spacing.xl

      Text {
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        text: "󰖔"
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.display
      }

      Column {
        width: parent.width - Style.font.display * 1.6
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacing.xxs

        Label {
          width: parent.width
          text: strings.t("windDown.caption")
          color: Commons.Color.accent
          font.pixelSize: Style.font.caption
          font.bold: true
        }
        Label {
          width: parent.width
          text: strings.t("windDown.title")
          font.pixelSize: Style.font.heading
          font.bold: true
        }
      }
    }

    Column {
      width: parent.width
      spacing: Style.spacing.sm
      Repeater {
        model: ["windDown.step1", "windDown.step2", "windDown.step3"]
        Label {
          width: parent.width
          text: (index + 1) + ".  " + strings.t(modelData)
        }
      }
    }

    Label {
      width: parent.width
      text: strings.t("card.evidence") + ": " + strings.t("windDown.evidence")
      color: Qt.alpha(Commons.Color.popups.text, 0.7)
      font.pixelSize: Style.font.caption
    }

    Label {
      width: parent.width
      visible: host.cardNote !== ""
      text: host.cardNote
      color: Commons.Color.accent
      font.pixelSize: Style.font.bodySmall
    }

    Flow {
      width: parent.width
      spacing: Style.spacing.md
      Button {
        text: strings.t("windDown.finish")
        iconText: "󰖔"
        bordered: true
        selected: true
        foreground: Commons.Color.popups.text
        onClicked: if (content.service) content.service.windDownFinish()
      }
      Button {
        text: strings.t("windDown.later")
        bordered: true
        foreground: Commons.Color.popups.text
        onClicked: if (content.service) content.service.windDownLater()
      }
      Button {
        text: strings.t("windDown.skip")
        bordered: true
        foreground: Commons.Color.popups.text
        onClicked: if (content.service) content.service.windDownSkip()
      }
    }

    Chip {
      text: strings.t("water.add")
      iconText: "󰆫"
      visible: host.hasService && content.service.waterEnabled
      onClicked: {
        if (!content.service) return
        content.service.addWater(1)
        var n = content.service.stats.todayWater
        host.cardNote = strings.tn("water.added", n).arg(Commons.I18n.formatNumber(n))
      }
    }
  }

  // ---------------------------------------------------- status view
  Column {
    id: statusView
    visible: host.view === "status"
    width: parent.width
    spacing: Style.spacing.lg

    Row {
      spacing: Style.spacing.lg
      Text {
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        text: host.glyph
        color: Commons.Color.accent
        font.family: Style.font.family
        font.pixelSize: Style.font.iconLarge
      }
      Label {
        anchors.verticalCenter: parent.verticalCenter
        text: strings.t("title")
        font.pixelSize: Style.font.heading
        font.bold: true
      }
    }

    Label {
      width: parent.width
      text: host.statusText
    }

    Label {
      width: parent.width
      visible: host.hasService && (content.service.resting || content.service.videoPlaying)
      text: !visible ? "" : content.service.resting ? strings.t("status.restHint") : strings.t("status.video")
      color: Qt.darker(Commons.Color.popups.text, 1.35)
      font.pixelSize: Style.font.caption
    }

    Label {
      width: parent.width
      visible: host.hasService
      text: !host.hasService ? "" : strings.tn("stats.today", content.service.stats.todayDone).arg(Commons.I18n.formatNumber(content.service.stats.todayDone))
        + (content.service.stats.todayNatural > 0
          ? " " + strings.tn("stats.natural", content.service.stats.todayNatural).arg(Commons.I18n.formatNumber(content.service.stats.todayNatural))
          : "")
      font.pixelSize: Style.font.bodySmall
    }

    Label {
      width: parent.width
      visible: host.hasService
      text: !host.hasService ? "" : strings.t("stats.week")
        .arg(Commons.I18n.formatNumber(content.service.stats.weekDone))
        .arg(Commons.I18n.formatNumber(content.service.stats.weekNatural))
      color: Qt.darker(Commons.Color.popups.text, 1.35)
      font.pixelSize: Style.font.caption
    }

    Flow {
      width: parent.width
      spacing: Style.spacing.sm
      visible: host.hasService && content.service.waterEnabled
      Label {
        height: waterPlus.height
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.NoWrap
        text: "󰆫  " + content.waterText() + "  "
        font.pixelSize: Style.font.bodySmall
      }
      Chip {
        id: waterPlus
        text: "+1"
        onClicked: if (content.service) content.service.addWater(1)
      }
      Chip {
        text: strings.t("water.undo")
        visible: host.hasService && content.service.stats.todayWater > 0
        onClicked: if (content.service) content.service.addWater(-1)
      }
    }

    Flow {
      width: parent.width
      spacing: Style.spacing.md
      visible: host.hasService
      Button {
        text: host.cardActive ? strings.t("action.backToBreak") : strings.t("action.breakNow")
        iconText: "󰳑"
        bordered: true
        foreground: Commons.Color.popups.text
        onClicked: {
          if (!content.service) return
          if (!host.cardActive) content.service.breakNow()
          host.popupOpen = false
          host.statusRequested = false
          host.suppressedUntil = 0
        }
      }
      Button {
        text: host.hasService && content.service.focusActive ? strings.t("action.endFocus") : strings.t("action.focus")
        iconText: "󰒲"
        bordered: true
        foreground: Commons.Color.popups.text
        onClicked: {
          if (!content.service) return
          if (content.service.focusActive) content.service.endFocus()
          else content.service.startFocus(60)
        }
      }
      Button {
        text: host.hasService && content.service.resting ? strings.t("action.endRest") : strings.t("action.rest")
        iconText: "󰅶"
        bordered: true
        selected: host.hasService && content.service.resting
        foreground: Commons.Color.popups.text
        onClicked: {
          if (!content.service) return
          if (content.service.resting) content.service.endRest()
          else {
            content.service.startRest()
            host.popupOpen = false
            host.statusRequested = false
          }
        }
      }
    }

    PanelSeparator { visible: host.hasService; foreground: Commons.Color.popups.text }

    // The settings fold away so the card fits a short screen; the header
    // opens them.
    Button {
      visible: host.hasService
      text: strings.t("settings.title")
      iconText: host.settingsOpen ? "󰅀" : Commons.I18n.rightToLeft ? "󰅁" : "󰅂"
      foreground: Commons.Color.popups.text
      horizontalPadding: 0
      onClicked: host.settingsOpen = !host.settingsOpen
    }

    Column {
      width: parent.width
      spacing: Style.spacing.md
      visible: host.hasService && host.settingsOpen

      PanelSectionHeader { text: strings.t("settings.place"); foreground: Commons.Color.popups.text }
      ButtonGroup {
        options: [
          { value: "home", label: strings.t("profile.home") },
          { value: "office", label: strings.t("profile.office") }
        ]
        value: host.hasService ? content.service.settings.profile : "home"
        foreground: Commons.Color.popups.text
        focusable: false
        onChanged: function(value) { if (content.service) content.service.setProfile(value) }
      }

      PanelSectionHeader { text: strings.t("settings.work"); foreground: Commons.Color.popups.text }
      ButtonGroup {
        options: [30, 45, 50, 60, 90].map(function(m) {
          return { value: String(m), label: strings.t("settings.minutes").arg(Commons.I18n.formatNumber(m)) }
        })
        value: host.hasService ? String(content.service.settings.workMinutes) : "50"
        foreground: Commons.Color.popups.text
        focusable: false
        onChanged: function(value) { if (content.service) content.service.setWorkMinutes(Number(value)) }
      }

      PanelSectionHeader { text: strings.t("windDown.setting"); foreground: Commons.Color.popups.text }
      ButtonGroup {
        readonly property var wind: host.hasService ? content.service.settings.windDown : { enabled: true, at: "22:30" }
        // The usual times, and your own when the settings file has another.
        options: {
          var times = ["22:00", "22:30", "23:00", "23:30"]
          if (times.indexOf(wind.at) === -1) times.push(wind.at)
          return [{ value: "", label: strings.t("windDown.off") }].concat(times.map(function(t) { return { value: t, label: t } }))
        }
        value: wind.enabled ? wind.at : ""
        foreground: Commons.Color.popups.text
        focusable: false
        onChanged: function(value) { if (content.service) content.service.setWindDown(value) }
      }

      PanelSectionHeader { text: strings.t("watch.title"); foreground: Commons.Color.popups.text }
      ButtonGroup {
        options: [
          { value: "off", label: strings.t("watch.off") },
          { value: "kdeconnect", label: strings.t("watch.kdeconnect") }
        ]
        value: host.hasService ? content.service.settings.watch.method : "off"
        foreground: Commons.Color.popups.text
        focusable: false
        onChanged: function(value) { if (content.service) content.service.setWatch("method", value) }
      }
      ButtonGroup {
        visible: host.hasService && content.service.watchOn
        options: [
          { value: "escalate", label: strings.t("watch.escalate") },
          { value: "always", label: strings.t("watch.always") }
        ]
        value: host.hasService ? content.service.settings.watch.when : "escalate"
        foreground: Commons.Color.popups.text
        focusable: false
        onChanged: function(value) { if (content.service) content.service.setWatch("when", value) }
      }
      Flow {
        width: parent.width
        visible: host.hasService && content.service.watchOn
        spacing: Style.spacing.sm
        Label {
          height: watchTest.height
          verticalAlignment: Text.AlignVCenter
          wrapMode: Text.NoWrap
          text: !host.hasService ? ""
            : content.service.phoneState === "ok" ? strings.t("watch.phoneOk").arg(content.service.phone ? content.service.phone.name : "")
            : content.service.phoneState === "none" ? strings.t("watch.phoneNone")
            : content.service.phoneState === "missing" ? strings.t("watch.phoneMissing")
            : strings.t("watch.phoneUnknown")
          font.pixelSize: Style.font.bodySmall
        }
        Chip {
          id: watchTest
          text: strings.t("watch.test")
          iconText: "󰖉"
          visible: host.hasService && content.service.phoneState !== "missing"
          onClicked: if (content.service) content.service.sendTest()
        }
        Label {
          height: watchTest.height
          verticalAlignment: Text.AlignVCenter
          wrapMode: Text.NoWrap
          visible: host.hasService && content.service.sendResult !== ""
          text: !visible ? "" : strings.t("watch." + content.service.sendResult)
          color: content.service && content.service.sendResult === "failed" ? Commons.Color.urgent : Commons.Color.accent
          font.pixelSize: Style.font.bodySmall
        }
      }
      Label {
        width: parent.width
        visible: host.hasService && content.service.watchOn
        text: strings.t("watch.hint")
        color: Qt.darker(Commons.Color.popups.text, 1.35)
        font.pixelSize: Style.font.caption
      }

      PanelSectionHeader { text: strings.t("settings.equipment"); foreground: Commons.Color.popups.text }
      Flow {
        width: parent.width
        spacing: Style.spacing.sm
        Repeater {
          model: Model.EQUIPMENT
          Chip {
            required property string modelData
            text: strings.t("eq." + modelData)
            bordered: true
            selected: host.hasService && content.service.profile.equipment.indexOf(modelData) !== -1
            onClicked: if (content.service) content.service.toggleEquipment(modelData)
          }
        }
        Chip {
          text: strings.t("settings.floor")
          bordered: true
          selected: host.hasService && content.service.profile.floor
          onClicked: if (content.service) content.service.toggleFloor()
        }
      }

      Row {
        spacing: Style.spacing.md
        Chip {
          text: strings.t("settings.openFile")
          iconText: "󰈙"
          onClicked: {
            if (content.service) content.service.openSettingsFile()
            host.popupOpen = false
          }
        }
      }
      Label {
        width: parent.width
        text: strings.t("settings.fileHint")
        color: Qt.darker(Commons.Color.popups.text, 1.35)
        font.pixelSize: Style.font.caption
      }
    }
  }
}
