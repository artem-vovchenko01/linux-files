// Pomodoro plaque for the Omarchy bar: shows the Pulpit timer while it runs
// and hides when it is idle. Pulpit (~/Projects/pulpit) owns the
// timer and writes its state to ~/.local/state/pulpit/pomodoro.json. A click
// opens Pulpit; while the timer waits for the next step, a click starts it.
// Placed by shell.json: { "id": "pomodoro", "type": "qml", "source": <this file> }.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
  id: root
  property var bar
  property string moduleName
  property var settings

  property var pomo: null
  property real now: Date.now() / 1000
  readonly property bool waiting: pomo !== null && pomo.phase === "wait"
  readonly property bool active: pomo !== null && (pomo.phase === "focus" || pomo.phase === "break" || waiting)
  readonly property bool paused: active && pomo.left !== undefined
  readonly property real remaining: !active || waiting ? 0 : paused ? pomo.left : Math.max(0, pomo.ends - now)

  function clock(sec) {
    var s = Math.round(sec)
    var r = s % 60
    return Math.floor(s / 60) + ":" + (r < 10 ? "0" : "") + r
  }

  visible: active
  implicitWidth: active ? label.implicitWidth + 16 : 0
  implicitHeight: bar ? bar.barSize : 26

  FileView {
    id: file
    path: Quickshell.env("HOME") + "/.local/state/pulpit/pomodoro.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try { root.pomo = JSON.parse(String(text() || "")) } catch (e) { root.pomo = null }
    }
    onLoadFailed: root.pomo = null
  }

  // Pulpit replaces the file on each change, which can drop the watch.
  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: {
      root.now = Date.now() / 1000
      if (Math.round(root.now) % 5 === 0) file.reload()
    }
  }

  Text {
    id: label
    anchors.centerIn: parent
    text: !root.active ? ""
      : root.waiting ? (root.pomo.next === "break" ? "▶ break" : "▶ round " + root.pomo.round)
      : (root.pomo.phase === "focus" ? "◷ " : "↥ stand ") + root.clock(root.remaining) + (root.paused ? " ⏸" : "")
    color: bar ? bar.foreground : "white"
    font.bold: root.waiting
    opacity: root.paused ? 0.55 : 1
    font.family: bar ? bar.fontFamily : "monospace"
    font.pixelSize: 12
  }

  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    onClicked: if (root.bar) root.bar.run(root.waiting
      ? "curl -s -X POST http://127.0.0.1:8791/api/pomodoro/next"
      : Quickshell.env("HOME") + "/Projects/pulpit/pulpit-window")
    onEntered: if (root.bar && root.active) root.bar.showTooltip(root, root.waiting
      ? (root.pomo.next === "break" ? "Round done · click to start the break" : "Click to start round " + root.pomo.round)
      : (root.pomo.phase === "focus" ? "Focus, round " + root.pomo.round : "Break: stand up") + " · click for Pulpit")
    onExited: if (root.bar) root.bar.hideTooltip(root)
  }
}
