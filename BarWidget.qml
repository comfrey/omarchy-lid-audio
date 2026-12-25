import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "io.github.comfrey.lid-audio"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string unitName: "omarchy-lid-audio.service"
  readonly property int silenceThresholdChecks: Model.DEFAULT_SILENCE_CHECKS
  readonly property int silenceGraceMinutes: Math.round(silenceThresholdChecks / 2)
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/lid-audio"
  readonly property string prefsPath: stateDir + "/prefs.json"

  // Only the first live instance runs background polls/timers so multi-monitor
  // setups never double-count silence or spawn duplicate subprocesses.
  readonly property bool isPrimary: {
    var items = bar && typeof bar.moduleWidgets === "function"
      ? bar.moduleWidgets(moduleName) : [root]
    return items.length === 0 || items[0] === root
  }

  property bool lidAudioOn: false
  property bool autoSleepOnSilence: true
  property bool audioPlaying: false
  property bool lidClosed: false
  property string playingApp: ""
  property int silentChecks: 0
  property int timerTotalMinutes: 0
  property int remainingMinutes: 0
  property bool popupOpen: false
  property bool busy: false

  function close() {
    popupOpen = false
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  function peers() {
    return bar && typeof bar.moduleWidgets === "function"
      ? bar.moduleWidgets(moduleName) : [root]
  }

  function syncPeers() {
    var items = peers()
    for (var i = 0; i < items.length; i++) {
      var peer = items[i]
      if (!peer || peer === root) continue
      peer.lidAudioOn = root.lidAudioOn
      peer.autoSleepOnSilence = root.autoSleepOnSilence
      peer.audioPlaying = root.audioPlaying
      peer.lidClosed = root.lidClosed
      peer.playingApp = root.playingApp
      peer.silentChecks = root.silentChecks
      peer.timerTotalMinutes = root.timerTotalMinutes
      peer.remainingMinutes = root.remainingMinutes
    }
  }

  function savePrefs() {
    var payload = Model.serializePrefs({
      autoSleepOnSilence: root.autoSleepOnSilence,
      timerTotalMinutes: root.timerTotalMinutes
    })
    savePrefsProc.command = [
      "bash", "-c",
      "mkdir -p \"$1\" && printf '%s' \"$2\" > \"$1/prefs.json.tmp\" && mv \"$1/prefs.json.tmp\" \"$1/prefs.json\"",
      "_", root.stateDir, payload
    ]
    savePrefsProc.running = true
  }

  function setLidAudio(enable) {
    if (busy) return
    busy = true
    if (enable) {
      lidAudioOn = true
      silentChecks = 0
      audioPlaying = true
      lidClosed = false
      if (timerTotalMinutes > 0) remainingMinutes = timerTotalMinutes
      syncPeers()
      startProc.running = true
    } else {
      lidAudioOn = false
      silentChecks = 0
      audioPlaying = false
      lidClosed = false
      playingApp = ""
      remainingMinutes = 0
      syncPeers()
      stopProc.running = true
    }
  }

  function toggleLidAudio() {
    setLidAudio(!lidAudioOn)
  }

  function selectTimer(minutes) {
    var safeMins = Model.clampTimerMinutes(minutes)
    timerTotalMinutes = safeMins
    if (lidAudioOn) {
      remainingMinutes = safeMins
    } else {
      remainingMinutes = 0
    }
    savePrefs()
    syncPeers()
  }

  function toggleAutoSleep() {
    autoSleepOnSilence = !autoSleepOnSilence
    silentChecks = 0
    savePrefs()
    syncPeers()
    if (isPrimary && lidAudioOn && autoSleepOnSilence && !pollProc.running) {
      pollProc.running = true
    }
  }

  function notifyStopped(key) {
    var title = Model.sanitizeLabel(strings.t("notify.title"), 64)
    var body = Model.sanitizeLabel(strings.t(key), 140)
    notifyProc.command = ["omarchy-notification-send", title, body]
    notifyProc.running = true
  }

  readonly property string barLabel: {
    if (lidAudioOn && remainingMinutes > 0 && !root.vertical) {
      return "󰋋 " + strings.t("timer.minutesShort").arg(Commons.I18n.formatNumber(remainingMinutes))
    }
    return "󰋋"
  }

  readonly property string barTooltip: {
    if (!lidAudioOn) return strings.t("tooltip.off")
    if (remainingMinutes > 0) {
      var left = strings.tn("timer.minutesLeft", remainingMinutes).arg(Commons.I18n.formatNumber(remainingMinutes))
      return strings.t("tooltip.onTimer").arg(left)
    }
    if (playingApp !== "") {
      return strings.t("tooltip.onPlaying").arg(Model.sanitizeLabel(playingApp, 36))
    }
    return strings.t("tooltip.on")
  }

  readonly property string statusLine: {
    if (!lidAudioOn) return strings.t("status.off")
    if (!autoSleepOnSilence) return strings.t("status.manual")
    if (audioPlaying) {
      if (playingApp !== "") {
        return strings.t("status.playing").arg(Model.sanitizeLabel(playingApp, 36))
      }
      return strings.t("status.playingGeneric")
    }
    if (!lidClosed) {
      return strings.t("status.armedOpen")
    }
    var silentMins = Math.max(1, Math.floor(silentChecks / 2))
    return strings.t("status.silentClosed")
      .arg(Commons.I18n.formatNumber(silentMins))
      .arg(Commons.I18n.formatNumber(silenceGraceMinutes))
  }

  FileView {
    id: prefsView
    path: root.prefsPath
    watchChanges: true
    printErrors: false
    onLoaded: {
      var prefs = Model.parsePrefs(text())
      root.autoSleepOnSilence = prefs.autoSleepOnSilence
      root.timerTotalMinutes = prefs.timerTotalMinutes
    }
    onFileChanged: reload()
  }

  // Sync with real systemd unit state once on load (in case shell reloaded while active).
  Component.onCompleted: {
    statusProc.running = true
  }

  Process {
    id: statusProc
    command: ["systemctl", "--user", "is-active", "--quiet", root.unitName]
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.lidAudioOn = true
        root.syncPeers()
        if (root.isPrimary && !pollProc.running) {
          pollProc.running = true
        }
      }
    }
  }

  Process {
    id: startProc
    command: [
      "bash", "-c",
      "systemctl --user is-active --quiet omarchy-lid-audio.service || " +
      "systemd-run --user --quiet --collect --unit=omarchy-lid-audio.service " +
      "--description='Lid Audio: keep audio playing with lid closed' " +
      "--property=PartOf=graphical-session.target " +
      "systemd-inhibit --no-ask-password " +
      "--what=handle-lid-switch:sleep:idle --mode=block " +
      "--who='Lid Audio' --why='Keep audio playing with lid closed' " +
      "sleep infinity"
    ]
    onExited: function(exitCode) {
      root.busy = false
      if (exitCode !== 0) {
        root.lidAudioOn = false
        root.syncPeers()
      } else if (root.isPrimary && !pollProc.running) {
        pollProc.running = true
      }
    }
  }

  Process {
    id: stopProc
    command: ["systemctl", "--user", "stop", root.unitName]
    onExited: function() {
      root.busy = false
      root.lidAudioOn = false
      root.syncPeers()
    }
  }

  Process {
    id: savePrefsProc
  }

  Process {
    id: notifyProc
  }

  // Checks both lid state and active PipeWire/PulseAudio playback in one pass.
  // Only runs on the primary widget instance while Lid Audio is active.
  Process {
    id: pollProc
    command: [
      "bash", "-c",
      "if command -v omarchy-hw-laptop-closed >/dev/null 2>&1 && omarchy-hw-laptop-closed; then echo '__LID__=closed'; else echo '__LID__=open'; fi; " +
      "pactl list sink-inputs 2>/dev/null || true"
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var raw = String(text || "")
        var firstNewline = raw.indexOf("\n")
        var lidLine = firstNewline === -1 ? raw : raw.slice(0, firstNewline)
        var pactlOut = firstNewline === -1 ? "" : raw.slice(firstNewline + 1)

        var closed = lidLine.trim() === "__LID__=closed"
        var apps = Model.parseActiveAudioApps(pactlOut)
        var playing = apps.length > 0

        root.lidClosed = closed
        root.audioPlaying = playing
        root.playingApp = Model.primaryAppLabel(apps)

        if (root.lidAudioOn && root.autoSleepOnSilence) {
          var next = Model.nextSilenceState(root.silentChecks, root.silenceThresholdChecks, closed, playing)
          root.silentChecks = next.checks
          root.syncPeers()
          if (next.shouldStop) {
            root.setLidAudio(false)
            root.notifyStopped("notify.stoppedSilence")
          }
        } else {
          root.silentChecks = 0
          root.syncPeers()
        }
      }
    }
  }

  Timer {
    id: silencePollTimer
    interval: 30000
    repeat: true
    running: root.isPrimary && root.lidAudioOn
    onTriggered: {
      if (!pollProc.running) pollProc.running = true
    }
  }

  Timer {
    id: countdownTimer
    interval: 60000
    repeat: true
    running: root.isPrimary && root.lidAudioOn && root.remainingMinutes > 0
    onTriggered: {
      if (root.remainingMinutes > 1) {
        root.remainingMinutes -= 1
        root.syncPeers()
      } else {
        root.remainingMinutes = 0
        root.setLidAudio(false)
        root.notifyStopped("notify.stoppedTimer")
      }
    }
  }

  ShellIpc {
    target: "io.github.comfrey.lid-audio"
    function toggle(): string {
      root.toggleLidAudio()
      return root.lidAudioOn ? "on" : "off"
    }
    function enable(): string {
      root.setLidAudio(true)
      return "on"
    }
    function disable(): string {
      root.setLidAudio(false)
      return "off"
    }
    function status(): string {
      return root.lidAudioOn ? "on" : "off"
    }
    function popup(): string {
      root.popupOpen = !root.popupOpen
      if (root.popupOpen && root.lidAudioOn && !pollProc.running) {
        pollProc.running = true
      }
      return root.popupOpen ? "open" : "closed"
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    active: root.lidAudioOn
    activeColor: Commons.Color.accent
    dimmed: !root.lidAudioOn
    tooltipText: root.barTooltip
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.toggleLidAudio()
      } else {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen && root.lidAudioOn && !pollProc.running) {
          pollProc.running = true
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      RowLayout {
        width: parent.width
        spacing: Style.space(8)

        Text {
          textFormat: Text.PlainText
          text: "󰋋"
          color: root.lidAudioOn ? Commons.Color.accent : Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.title
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: strings.t("title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Text {
          visible: root.lidAudioOn && root.remainingMinutes > 0
          textFormat: Text.PlainText
          text: strings.tn("timer.minutesLeft", root.remainingMinutes).arg(Commons.I18n.formatNumber(root.remainingMinutes))
          color: Commons.Color.accent
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }
      }

      Toggle {
        width: parent.width
        label: strings.t("toggle.main.label")
        description: root.lidAudioOn ? strings.t("toggle.main.descOn") : strings.t("toggle.main.descOff")
        checked: root.lidAudioOn
        onClicked: root.toggleLidAudio()
      }

      Toggle {
        width: parent.width
        label: strings.t("toggle.silence.label")
        description: strings.t("toggle.silence.desc")
        checked: root.autoSleepOnSilence
        onClicked: root.toggleAutoSleep()
      }

      PanelSeparator {
        width: parent.width
      }

      Column {
        width: parent.width
        spacing: Style.space(6)

        Text {
          textFormat: Text.PlainText
          text: strings.t("timer.label")
          color: Qt.darker(Commons.Color.popups.text, 1.35)
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
        }

        RowLayout {
          width: parent.width
          spacing: Style.space(6)

          Repeater {
            model: [
              { mins: 0, label: strings.t("timer.none") },
              { mins: 30, label: strings.t("timer.minutesShort").arg(Commons.I18n.formatNumber(30)) },
              { mins: 60, label: strings.t("timer.hoursShort").arg(Commons.I18n.formatNumber(1)) },
              { mins: 120, label: strings.t("timer.hoursShort").arg(Commons.I18n.formatNumber(2)) }
            ]

            Button {
              required property var modelData
              Layout.fillWidth: true
              Layout.preferredWidth: 1
              text: modelData.label
              bordered: true
              selected: root.timerTotalMinutes === modelData.mins
              onClicked: root.selectTimer(modelData.mins)
            }
          }
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.statusLine
        color: root.lidAudioOn ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.45)
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }
}
