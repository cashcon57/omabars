import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import qs.Ui
import qs.Commons

// Settings for omabars.
//
// This writes ~/.config/omarchy/omabars.json and shells out to `omabars-apply`,
// which regenerates the hyprbars config from those settings plus the active
// Omarchy theme. The widget never writes Hyprland config directly: one
// generator means the widget, the CLI and the theme-set hook cannot drift into
// producing different results.
Panel {
  id: root
  moduleName: "cashcon57.omabars"
  ipcTarget: "cashcon57.omabars"

  readonly property string settingsPath: Quickshell.env("HOME") + "/.config/omarchy/omabars.json"

  // Mirrors DEFAULTS in omabars-apply. Kept in sync by writing whole objects.
  property var cfg: ({
    style: "macos",
    align: "left",
    order: ["close", "minimize", "fullscreen"],
    barHeight: 15,
    buttonSize: 10,
    buttonSpacing: 5,
    padding: 6,
    showTitle: true,
    titleAlign: "left",
    titleSize: 9,
    titleFont: "JetBrainsMono Nerd Font",
    iconOnHover: true
  })

  // Style presets. "macos" is deliberately opt-in and the only one carrying a
  // fixed palette; the others derive every colour from the OS theme so the bars
  // restyle with `omarchy theme set`.
  readonly property var styles: [
    { id: "macos",   label: "macOS",       hint: "Red/yellow/green traffic lights" },
    { id: "theme",   label: "Theme",       hint: "All colours from the OS theme" },
    { id: "minimal", label: "Minimal",     hint: "Theme colours, square, no title" }
  ]

  function set(key, value) {
    var next = {}
    for (var k in root.cfg) next[k] = root.cfg[k]
    next[key] = value
    root.cfg = next
    save()
  }

  function save() {
    settingsFile.setText(JSON.stringify(root.cfg, null, 2))
    applyDebounce.restart()
  }

  // Applying runs `hyprctl reload`, so coalesce: dragging a size slider should
  // regenerate once at the end, not on every step.
  Timer {
    id: applyDebounce
    interval: 250
    onTriggered: {
      applyProc.running = false
      applyProc.command = ["omabars-apply"]
      applyProc.running = true
    }
  }

  Process { id: applyProc }

  FileView {
    id: settingsFile
    path: root.settingsPath
    printErrors: false
    watchChanges: false
    onLoaded: {
      try {
        const d = JSON.parse(text())
        var merged = {}
        for (var k in root.cfg) merged[k] = (d[k] !== undefined) ? d[k] : root.cfg[k]
        root.cfg = merged
      } catch (e) {
        // Keep defaults rather than half-applying a corrupt file.
      }
    }
  }

  component ToggleRow: RowLayout {
    id: trow
    property string key: ""
    property string label: ""
    property var options: []
    Layout.fillWidth: true
    Layout.leftMargin: Style.space(10)
    Layout.rightMargin: Style.space(10)
    spacing: Style.space(8)

    Text {
      text: trow.label
      color: root.bar ? root.bar.foreground : Color.foreground
      font.family: root.bar ? root.bar.fontFamily : ""
      font.pixelSize: Style.font.caption
      Layout.preferredWidth: Style.space(70)
      Layout.maximumWidth: Style.space(70)
    }

    Repeater {
      model: trow.options
      delegate: Rectangle {
        required property string modelData
        implicitWidth: Style.space(66)
        implicitHeight: Style.space(24)
        radius: Style.cornerRadius || 6
        color: root.cfg[trow.key] === modelData
          ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.25)
          : "transparent"
        border.width: 1
        border.color: Qt.darker(Color.foreground, 2.2)

        Text {
          anchors.centerIn: parent
          text: modelData
          color: root.bar ? root.bar.foreground : Color.foreground
          font.family: root.bar ? root.bar.fontFamily : ""
          font.pixelSize: Math.max(9, Style.font.caption - 1)
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.set(trow.key, modelData)
        }
      }
    }
  }

  // 2 == true fullscreen. 1 is maximized, which keeps its hyprbar, so this
  // must not trigger there or there would be two sets of controls.
  property int fullscreenState: 0
  readonly property bool isFullscreen: fullscreenState === 2
  property bool expanded: false

  readonly property int peekHeight: 5
  readonly property int barHeight: 34

  // Geometry of the dot row, used to resolve which button the pointer is over
  // without giving each dot its own hover area.
  readonly property int dotSize: 14
  readonly property int dotGap: 8
  readonly property int dotLeft: 10
  readonly property var actions: [
    "hyprctl dispatch 'hl.dsp.window.close({})'",
    "hyprctl dispatch 'hl.dsp.window.move({ workspace = \"special:omarchy-minimized\", follow = false })'",
    "omarchy-fullscreen-space"
  ]
  property int hoveredDot: -1

  // Colours come from the same theme-set hook that drives hyprbars, so the two
  // sets of controls cannot drift apart. Defaults are only a fallback for a
  // first run before the hook has written anything.
  property color barColor: "#1e1e2e"
  property color textColor: "#cdd6f4"

  FileView {
    id: themeFile
    path: Quickshell.env("HOME") + "/.config/hypr/hyprbars-colors.json"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        const d = JSON.parse(text())
        if (d.bar) root.barColor = d.bar
        if (d.text) root.textColor = d.text
      } catch (e) {
        // Keep the fallback rather than render with a broken colour.
      }
    }
  }

  function refresh() {
    if (stateProc.running) return
    stateProc.running = true
  }

  Component.onCompleted: refresh()

  // Query rather than track: cheap, and only on events that can change it.
  Process {
    id: stateProc
    command: ["hyprctl", "activewindow", "-j"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          const d = JSON.parse(String(text || "{}"))
          root.fullscreenState = d.fullscreen || 0
        } catch (e) {
          root.fullscreenState = 0
        }
      }
    }
  }

  Process { id: actionProc }

  function run(cmd) {
    actionProc.running = false
    actionProc.command = ["bash", "-lc", cmd]
    actionProc.running = true
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      const n = String(event.name || "")
      if (n === "fullscreen" || n === "activewindowv2" || n === "activewindow"
          || n === "closewindow" || n === "openwindow" || n === "workspace")
        root.refresh()
    }
  }

  PanelWindow {
    id: win
    visible: root.isFullscreen

    WlrLayershell.namespace: "omarchy-fullscreen-bar"
    // Overlay, not Top: a fullscreen window sits above Top-layer surfaces, so
    // anything lower would be hidden behind the very window it controls.
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    anchors { top: true; left: true; right: true }
    implicitHeight: root.expanded ? root.barHeight : root.peekHeight

    Behavior on implicitHeight {
      NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
    }

    // Only the strip takes input, and only while fullscreen. Without the mask
    // this would sit across the top edge of every screen and swallow clicks
    // meant for the Omarchy bar.
    mask: Region { item: hitArea }

    Item {
      id: hitArea
      anchors.fill: parent

      // A single hover area for the whole strip. Child MouseAreas on each dot
      // steal hover from the parent, so the parent's containsMouse went false
      // the moment the pointer reached a button and the bar collapsed under it
      // -- the same nested-hover trap as the dock previews.
      MouseArea {
        id: strip
        anchors.fill: parent
        hoverEnabled: true
        z: 10
        cursorShape: root.hoveredDot >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
        onContainsMouseChanged: root.expanded = containsMouse
        onClicked: {
          const i = root.hoveredDot
          if (i >= 0 && i < root.actions.length) {
            root.run(root.actions[i])
            root.expanded = false
          }
        }
      }

      Binding {
        target: root
        property: "hoveredDot"
        value: {
          if (!strip.containsMouse) return -1
          const rel = strip.mouseX - root.dotLeft
          if (rel < 0) return -1
          const i = Math.floor(rel / (root.dotSize + root.dotGap))
          return (i >= 0 && i < 3 && (rel % (root.dotSize + root.dotGap)) <= root.dotSize) ? i : -1
        }
      }

      Rectangle {
        anchors.fill: parent
        color: root.barColor
        opacity: root.expanded ? 0.96 : 0.0
        Behavior on opacity { NumberAnimation { duration: 120 } }
      }

      Row {
        id: buttons
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        opacity: root.expanded ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 120 } }

        Repeater {
          // Same order, colours and actions as the hyprbars buttons, so
          // fullscreen does not feel like a different set of controls.
          model: [
            { c: "#ff5f56", g: "✖", a: "hyprctl dispatch 'hl.dsp.window.close({})'" },
            { c: "#ffbd2e", g: "━", a: "hyprctl dispatch 'hl.dsp.window.move({ workspace = \"special:omarchy-minimized\", follow = false })'" },
            { c: "#27c93f", g: "⛶", a: "omarchy-fullscreen-space" }
          ]

          delegate: Rectangle {
            required property var modelData
            required property int index
            width: 14
            height: 14
            radius: 7
            color: modelData.c

            Text {
              anchors.centerIn: parent
              text: root.hoveredDot === index ? modelData.g : ""
              color: "#1a1a1a"
              font.family: Style.font.family
              font.pixelSize: 9
            }
          }
        }
      }
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // 󰖯 renders as tofu in this font -- a missing glyph has zero width, which
    // makes the whole widget 0px wide and invisible in the bar. Verified 󱂬
    // actually renders before using it.
    text: "󱂬"
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    contentWidth: panel.fittedContentWidth(Style.space(360))
    contentHeight: panel.fittedContentHeight(col.implicitHeight, Style.space(620))

    // A ScrollView so the panel can actually scroll -- and therefore flick.
    // KeyboardPanel has no scroll container of its own, so without this there
    // is nothing for QT_QUICK_FLICKABLE_WHEEL_DECELERATION to decelerate and a
    // touchpad flick does nothing at all.
    ScrollView {
      id: scrollArea
      anchors.fill: parent
      clip: true
      ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
      ScrollBar.vertical.policy: col.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff
      Binding {
        target: scrollArea.contentItem
        property: "interactive"
        value: col.implicitHeight > scrollArea.height
      }

    ColumnLayout {
      id: col
      width: scrollArea.availableWidth
      spacing: Style.space(6)

      PanelSectionHeader {
        Layout.fillWidth: true
        text: "STYLE"
        foreground: root.bar ? root.bar.foreground : Color.foreground
        fontFamily: root.bar ? root.bar.fontFamily : ""
      }

      Repeater {
        model: root.styles
        delegate: Rectangle {
          required property var modelData
          Layout.fillWidth: true
          Layout.leftMargin: Style.space(10)
          Layout.rightMargin: Style.space(10)
          implicitHeight: Style.space(34)
          radius: Style.cornerRadius || 8
          color: styleMouse.containsMouse || root.cfg.style === modelData.id
            ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.18)
            : "transparent"
          border.width: root.cfg.style === modelData.id ? 1 : 0
          border.color: Color.accent

          ColumnLayout {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: 0
            Text {
              text: modelData.label
              color: root.bar ? root.bar.foreground : Color.foreground
              font.family: root.bar ? root.bar.fontFamily : ""
              font.pixelSize: Style.font.caption
            }
            Text {
              text: modelData.hint
              color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.6)
              font.family: root.bar ? root.bar.fontFamily : ""
              font.pixelSize: Math.max(9, Style.font.caption - 2)
            }
          }

          MouseArea {
            id: styleMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.set("style", modelData.id)
          }
        }
      }

      PanelSeparator { Layout.fillWidth: true }

      PanelSectionHeader {
        Layout.fillWidth: true
        text: "LAYOUT"
        foreground: root.bar ? root.bar.foreground : Color.foreground
        fontFamily: root.bar ? root.bar.fontFamily : ""
      }

      // Explicit rows rather than a Repeater of Repeaters: a nested delegate
      // cannot re-declare `modelData` as required, and reaching the outer row
      // via parent.parent is brittle.
      ToggleRow { key: "align";      label: "Buttons"; options: ["left", "right"] }
      ToggleRow { key: "titleAlign"; label: "Title";   options: ["left", "center"] }

      PanelSeparator { Layout.fillWidth: true }

      PanelSectionHeader {
        Layout.fillWidth: true
        text: "SIZE"
        foreground: root.bar ? root.bar.foreground : Color.foreground
        fontFamily: root.bar ? root.bar.fontFamily : ""
      }

      Repeater {
        model: [
          { key: "barHeight",     label: "Bar height", min: 8,  max: 40 },
          { key: "buttonSize",    label: "Button",     min: 4,  max: 20 },
          { key: "buttonSpacing", label: "Spacing",    min: 0,  max: 20 },
          { key: "padding",       label: "Padding",    min: 0,  max: 24 },
          { key: "titleSize",     label: "Title size", min: 6,  max: 18 }
        ]

        delegate: RowLayout {
          required property var modelData
          Layout.fillWidth: true
          Layout.leftMargin: Style.space(10)
          Layout.rightMargin: Style.space(10)
          spacing: Style.space(10)

          Text {
            text: modelData.label
            color: root.bar ? root.bar.foreground : Color.foreground
            font.family: root.bar ? root.bar.fontFamily : ""
            font.pixelSize: Style.font.caption
            Layout.preferredWidth: Style.space(80)
            Layout.maximumWidth: Style.space(80)
            elide: Text.ElideRight
          }

          Item {
            Layout.fillWidth: true
            Layout.minimumWidth: Style.space(120)
            implicitHeight: Style.spacing.controlHeight
            PanelSlider {
              anchors.fill: parent
              bar: root.bar
              minimum: modelData.min
              maximum: modelData.max
              step: 1
              integer: true
              value: root.cfg[modelData.key]
              onReleased: function(v) { root.set(modelData.key, Math.round(v)) }
            }
          }

          Text {
            text: String(root.cfg[modelData.key])
            color: Qt.darker(root.bar ? root.bar.foreground : Color.foreground, 1.3)
            font.family: root.bar ? root.bar.fontFamily : ""
            font.pixelSize: Style.font.caption
            Layout.preferredWidth: Style.space(28)
            horizontalAlignment: Text.AlignRight
          }
        }
      }

      Item { Layout.preferredHeight: Style.space(8) }
    }
    }
  }
}
