import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "chuche.workspaces"

  // Every monitor has workspaces 1-10 of its own, which Hyprland numbers in a
  // block of ten per monitor: 1-10, 11-20, and so on (see
  // default/hypr/monitor-workspaces.lua). Each bar shows its own monitor's block,
  // numbered 1-10, and the one that monitor shows, whichever monitor has focus.
  readonly property int slots: 10

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  // Connector -> block, from the file Hyprland keeps them in.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitor-workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  function slotOf(id) {
    return (id - 1) % root.slots + 1
  }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  // Until Hyprland has written the file, the workspace a monitor shows is in
  // its own block.
  readonly property int block: {
    var block = root.blocks[root.monitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.blockOf(active) : 0
  }

  function workspaceById(id) {
    var values = Hyprland.workspaces.values
    for (var i = 0; i < values.length; i++) {
      if (values[i].id === id) return values[i]
    }

    return null
  }

  // The first five of the monitor's own, and any of the rest that exist. After
  // them come workspaces that are only visiting: those of a monitor that is
  // unplugged, which had no room to join this one's.
  function workspaceIds() {
    var base = root.block * root.slots
    var ids = [base + 1, base + 2, base + 3, base + 4, base + 5]
    var guests = []
    var values = Hyprland.workspaces.values

    for (var i = 0; i < values.length; i++) {
      var id = values[i].id
      if (id <= 0) continue
      if (root.blockOf(id) === root.block) {
        if (ids.indexOf(id) === -1) ids.push(id)
      } else if (values[i].monitor && values[i].monitor.name === root.monitorName) {
        guests.push(id)
      }
    }

    ids.sort(function(left, right) { return left - right })
    guests.sort(function(left, right) { return left - right })
    return ids.concat(guests)
  }

  function dispatch(expression) {
    if (root.bar) root.bar.run("hyprctl dispatch " + Util.shellQuote(expression))
  }

  function focusWorkspace(id) {
    if (root.blockOf(id) === root.block) {
      root.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    } else {
      root.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  // Clicking an app icon brings that window up maximized, from any workspace
  // or monitor. Clicking the icon of the window that already has focus puts it
  // back to its normal size.
  function showWindow(address, focused) {
    if (!root.bar || !address) return
    // Quickshell keeps the address as Hyprland's events spell it, without the
    // 0x that Hyprland needs to find the window.
    var hex = String(address)
    if (hex.indexOf("0x") !== 0) hex = "0x" + hex
    var target = "window = \"address:" + hex + "\""
    console.log("chuche.workspaces: show window", hex, focused ? "(restore)" : "(maximize)")
    if (focused) {
      root.dispatch("hl.dsp.window.fullscreen({ mode = \"maximized\", action = \"toggle\", " + target + " })")
      return
    }
    // Focusing a window warps the pointer to its middle. The pointer is on the
    // bar, where it was clicked, so keep it there: warping is off just for this
    // focus and maximize, and back to the user's settings straight after.
    var lua = "local nw, ww = hl.get_config('cursor.no_warps'), hl.get_config('cursor.warp_on_change_workspace'); "
      + "hl.config({ cursor = { no_warps = true, warp_on_change_workspace = 0 } }); "
      + "hl.dispatch(hl.dsp.focus({ " + target + " })); "
      + "hl.dispatch(hl.dsp.window.fullscreen({ mode = 'maximized', action = 'set', " + target + " })); "
      + "hl.config({ cursor = { no_warps = nw, warp_on_change_workspace = ww } })"
    root.bar.run("hyprctl repl " + Util.shellQuote(lua))
  }

  // A wheel notch moves one entry along the row, and a touchpad adds up its
  // smaller deltas until they make a notch's worth.
  property real wheelAccumulator: 0

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return

    // Holds at either end rather than wrapping, so a touchpad swipe that runs
    // long stops on the last workspace.
    var ids = root.workspaceIds()
    var index = ids.indexOf(root.activeWorkspaceId())
    if (index === -1) return
    var target = ids[Util.clamp(index - wheel.steps, 0, ids.length - 1)]
    if (target !== ids[index]) root.focusWorkspace(target)
  }

  // The workspace each monitor shows carries its layout: a square tiles, a
  // circle scrolls, and a triangle floats. Clicking it cycles to the next one,
  // as Super + L does.
  property string activeMode: "dwindle"
  property bool modeStale: false

  function modeGlyph(mode) {
    if (mode === "scrolling") return "󰝥"
    if (mode === "floating") return "󰔶"
    return "󱓻"
  }

  // A layout only changes through the layout commands, which ask for a refresh,
  // or a config reload, so each workspace's mode is read once and cached rather
  // than running the script on every workspace switch.
  property var modeCache: ({})
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  function showActiveMode() {
    var mode = root.modeCache[root.activeWorkspaceId()]
    if (mode !== undefined) root.activeMode = mode
    else readMode()
  }

  function readMode() {
    if (modeProc.running) {
      root.modeStale = true
      return
    }
    var id = root.activeWorkspaceId()
    if (id === -1) return
    root.modeProcWorkspace = id
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["omarchy-hyprland-workspace-layout-current", String(id)]
    modeProc.running = true
  }

  function refresh() {
    root.modeCache = ({})
    root.modeGeneration++
    readMode()
  }

  // The layout commands act on the focused workspace, so a click on another
  // monitor's bar focuses that monitor first.
  function cycleLayout() {
    if (!root.bar) return
    var command = "omarchy-hyprland-workspace-layout-toggle"
    if (root.monitor && !root.monitor.focused) {
      command = "hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ monitor = \"" + root.monitorName + "\" })") + " >/dev/null && " + command
    }
    root.bar.run(command)
  }

  Component.onCompleted: {
    refresh()
    Hyprland.refreshToplevels()
  }
  onMonitorChanged: root.showActiveMode()

  Connections {
    target: root.monitor
    function onActiveWorkspaceChanged() { root.showActiveMode() }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") root.refresh()
      // Window classes feed the app icons; ask again when windows come and go.
      if (name === "openwindow" || name === "closewindow" || name === "movewindowv2" || name === "windowtitlev2")
        Hyprland.refreshToplevels()
      // Quickshell credits every workspace switch to the focused monitor, as
      // the event doesn't say which one switched, and misses the workspace a
      // monitor falls back to when its own is moved away. Moving workspaces
      // between monitors switches the others, so ask Hyprland for the truth.
      // A workspace that changes number is only learned by asking too. Every
      // bar shares what Hyprland answers, so one asks after a plain switch.
      var switched = name === "workspacev2" && root.monitor !== null && root.monitor.focused
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        // A read that started before a refresh may predate the change.
        if (!mode || root.modeProcGeneration !== root.modeGeneration) return
        root.modeCache[root.modeProcWorkspace] = mode
        if (root.modeProcWorkspace === root.activeWorkspaceId()) root.activeMode = mode
      }
    }
    onExited: {
      if (!root.modeStale) return
      root.modeStale = false
      // Deferred: the process still reports running while it signals exit.
      Qt.callLater(root.showActiveMode)
    }
  }

  // Super + L and the default layout change the mode without a focus change,
  // so they ask every bar to read it again.
  ShellIpc {
    target: "omarchy.workspaces"

    function refresh(): void { root.broadcast("refresh") }
  }

  // App icons shown beside each workspace number.
  readonly property int appIconSize: 14

  // The window that has focus, highlighted among the icons.
  readonly property string focusedAddress: Hyprland.activeToplevel ? String(Hyprland.activeToplevel.address) : ""

  // One icon per window on a workspace, in the order Hyprland lists them.
  function appIconsFor(workspace) {
    if (!workspace) return []
    var out = []
    var toplevels = workspace.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var wayland = toplevels[i].wayland
      var ipc = toplevels[i].lastIpcObject || {}
      var appId = wayland && wayland.appId ? String(wayland.appId) : String(ipc["class"] || ipc.initialClass || "")
      if (!appId || (wayland && wayland.parent)) continue
      var entry = DesktopEntries.heuristicLookup(appId)
      var name = entry && entry.icon ? entry.icon : appId
      var source = name.charAt(0) === "/" ? "file://" + name : Quickshell.iconPath(name, true)
      if (!source) source = Quickshell.iconPath("application-x-executable", true)
      out.push({ appId: appId, address: String(toplevels[i].address), source: source })
    }
    return out
  }

  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)

  implicitWidth: grid.implicitWidth + trailingGap
  implicitHeight: grid.implicitHeight

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : root.workspaceIds().length
    columnSpacing: root.vertical ? 0 : Style.space(1)
    rowSpacing: root.vertical ? Style.space(2) : 0

    Repeater {
      model: root.workspaceIds()

      Item {
        id: slotItem
        required property int modelData
        required property int index

        readonly property var workspace: root.workspaceById(modelData)
        readonly property bool occupied: workspace !== null && workspace.toplevels.values.length > 0
        readonly property bool shown: root.monitor !== null && root.monitor.activeWorkspace !== null && root.monitor.activeWorkspace.id === modelData
        readonly property int slot: root.slotOf(modelData)
        readonly property bool firstGuest: root.blockOf(modelData) !== root.block && index > 0 && root.blockOf(root.workspaceIds()[index - 1]) === root.block
        readonly property var apps: root.vertical ? [] : root.appIconsFor(workspace)

        // A gap sets visiting workspaces apart from the monitor's own.
        Layout.leftMargin: firstGuest && !root.vertical ? Style.space(6) : 0
        Layout.topMargin: firstGuest && root.vertical ? Style.space(6) : 0

        implicitWidth: button.implicitWidth + (icons.visible ? icons.implicitWidth + Style.space(4) : 0)
        implicitHeight: button.implicitHeight

        WidgetButton {
          id: button
          bar: root.bar
          text: slotItem.slot === root.slots ? "0" : String(slotItem.slot)
          opacity: slotItem.occupied || slotItem.shown ? 1 : 0.5
          horizontalMargin: 6
          verticalPadding: 6
          fixedWidth: root.vertical ? root.barSize : Style.space(20)
          fixedHeight: root.barSize
          onPressed: function() {
            if (slotItem.shown) root.cycleLayout()
            else root.focusWorkspace(slotItem.modelData)
          }
          onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }
        }

        Row {
          id: icons
          visible: slotItem.apps.length > 0
          anchors.left: button.right
          anchors.verticalCenter: button.verticalCenter
          spacing: Style.space(1)

          Repeater {
            model: slotItem.apps

            IconImage {
              id: appIcon
              required property var modelData
              readonly property bool focusedApp: slotItem.shown && modelData.address === root.focusedAddress
              implicitSize: root.appIconSize
              source: modelData.source
              asynchronous: true
              opacity: slotItem.shown ? (focusedApp || root.focusedAddress === "" ? 1 : 0.45) : 0.7
              Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

              // A thicker stretch of the underline under the focused app.
              Rectangle {
                visible: appIcon.focusedApp
                x: -1
                width: parent.width + 2
                height: 3
                radius: 1.5
                y: slotItem.height - Style.space(2) - height + 0.5 - icons.y - appIcon.y
                color: Commons.Color.accent
              }

              // A slightly larger hit area than the 14 px icon, so it is easy to click.
              MouseArea {
                anchors.fill: parent
                anchors.margins: -Style.space(1)
                cursorShape: Qt.PointingHandCursor
                onClicked: root.showWindow(appIcon.modelData.address, appIcon.focusedApp)
                onWheel: function(wheel) { root.scrollWorkspaces(wheel.angleDelta.y) }
              }
            }
          }
        }

        // Underline under the focused workspace's number and its icons.
        Rectangle {
          visible: slotItem.shown && !root.vertical
          readonly property real startX: button.width / 2 - Style.space(3)
          readonly property real endX: icons.visible ? icons.x + icons.width : button.width / 2 + Style.space(3)
          x: startX
          width: endX - startX
          height: 2
          radius: 1
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(2)
          color: Commons.Color.accent
        }

      }
    }
  }
}
