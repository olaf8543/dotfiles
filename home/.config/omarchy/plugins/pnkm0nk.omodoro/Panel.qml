import QtQuick
import qs.Commons
import qs.Ui

// Per-monitor view of the shared Omodoro timer.
//
// omarchy-shell builds a bar per screen, so one of these is instantiated per
// monitor. They all render and drive the single pnkm0nk.omodoro service
// instance, which owns the countdown, tasks, stats and settings. Only the
// view toggles below stay local, so opening settings on one screen leaves the
// other screens on the timer.
Panel {
  id: root
  moduleName: "pnkm0nk.omodoro"
  ipcTarget: "pnkm0nk.omodoro"
  manageIpc: false

  readonly property string pluginId: "pnkm0nk.omodoro"

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  // The shell instantiates a plugin of kind "service" exactly once per
  // session; that instance is the timer every monitor shares.
  readonly property var service: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(pluginId) : null

  // Mirrors of the shared state, named as the view below already reads them.
  // Read-only on purpose: the view never assigns state, it calls the service
  // and the new value arrives back through these bindings.
  readonly property string currentMode: service ? service.currentMode : "work"
  readonly property int completedSessions: service ? service.completedSessions : 0

  readonly property int workTime: service ? service.workTime : 1500
  readonly property int shortBreakTime: service ? service.shortBreakTime : 300
  readonly property int longBreakTime: service ? service.longBreakTime : 900

  readonly property int longBreakInterval: service ? service.longBreakInterval : 4
  readonly property bool autoStartWork: service ? service.autoStartWork : false
  readonly property bool autoStartBreak: service ? service.autoStartBreak : true
  readonly property bool notificationsEnabled: service ? service.notificationsEnabled : true
  readonly property string selectedPreset: service ? service.selectedPreset : "classic"

  readonly property int timeLeft: service ? service.timeLeft : 0
  readonly property bool timerRunning: service ? service.timerRunning : false
  readonly property string label: service ? service.label : ""

  readonly property var taskModel: service ? service.taskModel : null
  readonly property var currentTask: service ? service.currentTask : null

  readonly property int totalPomodoros: service ? service.totalPomodoros : 0
  readonly property int totalFocusMinutes: service ? service.totalFocusMinutes : 0
  readonly property int todayPomodoros: service ? service.todayPomodoros : 0
  readonly property int todayFocusMinutes: service ? service.todayFocusMinutes : 0
  readonly property int streakDays: service ? service.streakDays : 0

  // panel views -- per monitor, unlike the timer state above
  property bool showSettings: false
  property bool showStats: false
  property bool showTasks: false
  property bool isDraggingTask: false

  // Formatting helpers stay with the state they format.
  function format_time(seconds) { return service ? service.format_time(seconds) : "" }
  function getLogoForMode(mode) { return service ? service.getLogoForMode(mode) : "" }
  function getMessageForMode(mode) { return service ? service.getMessageForMode(mode) : "" }
  function getTimeForMode(mode) { return service ? service.getTimeForMode(mode) : 0 }

  function open() { root.controller.show() }
  function openFromHotkey() { root.controller.show() }
  function close() { root.controller.hide() }
  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(mainColumn.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      blocked: taskNameField && taskNameField.activeFocus ? true : false
      onCloseRequested: root.close()
      onActivateRequested: if (root.service) root.service.toggleRunning()
      onTextKey: function(t) {
        if (!root.service) return
        if (t === "r" || t === "R") {
          root.service.resetSession()
        } else if (t === "n" || t === "N") {
          root.service.nextMode()
        } else if (t === "+" || t === "=") {
          root.service.addMinutes(1)
        } else if (t === "-" || t === "_") {
          root.service.addMinutes(-1)
        }
      }

      Flickable {
        id: mainScroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: mainColumn.implicitHeight
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        interactive: (contentHeight > height) && !root.isDraggingTask

        Column {
          id: mainColumn
          width: mainScroll.width
          spacing: Style.space(4)

          // header + stats and settings buttons
          Item {
            width: parent.width
            height: headerRow.implicitHeight + Style.space(8)

            Row {
              id: headerRow
              anchors.left: parent.left
              anchors.leftMargin: Style.space(16)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(8)

              Text {
                text: "\ue001"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.heading
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                text: "Omodoro"
                color: root.bar.foreground
                font.family: root.bar.fontFamily
                font.pixelSize: Style.font.heading
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(4)

              Button {
                iconText: root.showStats ? "\uf00d" : "\uebe2"
                tooltipText: root.showStats ? "Back to timer" : "Statistics"
                foreground: root.bar.foreground
                onClicked: {
                  if (root.showStats) {
                    root.showStats = false
                  } else {
                    root.showStats = true
                    root.showSettings = false
                  }
                }
              }

              Button {
                iconText: root.showSettings ? "\uf00d" : "\ueb52"
                tooltipText: root.showSettings ? "Back to timer" : "Settings"
                foreground: root.bar.foreground
                onClicked: {
                  if (root.showSettings) {
                    root.showSettings = false
                  } else {
                    root.showSettings = true
                    root.showStats = false
                  }
                }
              }
            }
          }

          PanelSeparator { foreground: root.bar.foreground }

          Column {
            id: timerView
            visible: !root.showSettings && !root.showStats
            width: parent.width
            spacing: Style.space(8)

            // the clock itself
            Column {
              width: parent.width

              Item {
                width: parent.width
                height: timerColumn.implicitHeight + Style.space(16)

                Column {
                  id: timerColumn
                  anchors.centerIn: parent

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.getLogoForMode(root.currentMode)
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.display
                  }

                  Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.format_time(root.timeLeft)
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: 48
                    font.bold: true
                  }
                }
              }

              Item {
                width: parent.width
                height: Style.space(8)

                Rectangle {
                  id: progressTrack
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: Style.space(24)
                  anchors.rightMargin: Style.space(24)
                  anchors.verticalCenter: parent.verticalCenter
                  height: Style.space(4)
                  radius: height / 2
                  color: Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.15)

                  Rectangle {
                    id: progressFill
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height
                    radius: parent.radius
                    color: root.bar.foreground
                    width: {
                      var total = root.getTimeForMode(root.currentMode)
                      if (total <= 0) return 0
                      return parent.width * (1.0 - root.timeLeft / total)
                    }

                    Behavior on width {
                      NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
                    }
                  }
                }
              }
            }
            // message about pomodoro(either task, or just a slogan)
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              horizontalAlignment: Text.AlignHCenter
              width: parent.width - Style.space(16)
              text: root.getMessageForMode(root.currentMode)
              color: Qt.darker(root.bar.foreground, 1.3)
              font.family: root.bar.fontFamily
              wrapMode: Text.WordWrap
              maximumLineCount: 2
              elide: Text.ElideRight
              font.pixelSize: Style.font.subtitle
              font.bold: true
            }
            // controls
            Item {
              width: parent.width
              height: controlsRow.implicitHeight

              Row {
                id: controlsRow
                anchors.centerIn: parent
                spacing: Style.space(6)

                Button {
                  iconText: "\uf1da"
                  tooltipText: "Reset"
                  foreground: root.bar.foreground
                  onClicked: if (root.service) root.service.resetSession()
                }
                Button {
                  iconText: root.timerRunning ? "\uead1" : "\ueb2c"
                  tooltipText: root.timerRunning ? "Pause" : "Start"
                  foreground: root.bar.foreground
                  onClicked: if (root.service) root.service.toggleRunning()
                }
                Button {
                  iconText: "\udb83\udf27"
                  tooltipText: "Skip"
                  foreground: root.bar.foreground
                  onClicked: if (root.service) root.service.nextMode()
                }
                Button {
                  text: "+1m"
                  tooltipText: "Add 1 minute"
                  foreground: root.bar.foreground
                  onClicked: if (root.service) root.service.addMinutes(1)
                }
              }
            }
            // dots: num of pomos until long break
            Item {
              width: parent.width
              height: dotsRow.implicitHeight

              Row {
                id: dotsRow
                anchors.centerIn: parent
                spacing: Style.space(6)

                Repeater {
                  model: root.longBreakInterval

                  Rectangle {
                    required property int index
                    width: Style.space(8)
                    height: Style.space(8)
                    radius: width / 2
                    color: index < (root.completedSessions % root.longBreakInterval)
                      ? root.bar.foreground
                      : "transparent"
                    border.color: root.bar.foreground
                    border.width: 1
                  }
                }
              }
            }

            PanelSeparator { foreground: root.bar.foreground }

            Item {
              width: parent.width
              height: taskHeaderRow.implicitHeight

              Row {
                id: taskHeaderRow
                anchors.left: parent.left
                anchors.leftMargin: Style.space(16)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                PanelSectionHeader {
                  text: "TASKS"
                  foreground: root.bar.foreground
                  fontFamily: root.bar.fontFamily
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              Button {
                anchors.right: parent.right
                anchors.rightMargin: Style.space(12)
                anchors.verticalCenter: parent.verticalCenter
                iconText: root.showTasks ? "\ueaa1" : "\uea9a"
                foreground: root.bar.foreground
                onClicked: root.showTasks = !root.showTasks
              }
            }
            Column {
              id: taskDrawerColumn
              width: parent.width
              visible: root.showTasks
              spacing: Style.space(8)

              ListView {
                id: taskDrawer
                width: parent.width
                height: Math.min(contentHeight, Style.space(150))
                clip: true
                interactive: !root.isDraggingTask
                model: root.taskModel

                delegate: Item {
                  id: delegateRoot
                  required property string name
                  required property int completed
                  required property int estimated
                  required property int index
                  width: taskDrawer.width
                  height: Math.max(taskRow.implicitHeight, Style.space(36))
                  z: dragArea.drag.active ? 100 : 1

                  Item {
                    id: taskRowWrapper
                    width: parent.width
                    height: parent.height

                    Rectangle {
                      anchors.fill: parent
                      color: dragArea.drag.active ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.15) : (dragArea.containsMouse ? Qt.rgba(root.bar.foreground.r, root.bar.foreground.g, root.bar.foreground.b, 0.05) : "transparent")
                      radius: Style.space(4)
                      border.color: dragArea.drag.active ? root.bar.foreground : "transparent"
                      border.width: dragArea.drag.active ? 1 : 0
                    }

                    MouseArea {
                      id: dragArea
                      anchors.fill: parent
                      anchors.rightMargin: Style.space(70)
                      hoverEnabled: true
                      cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                      drag.target: taskRowWrapper
                      drag.axis: Drag.YAxis

                      onPressed: {
                        root.isDraggingTask = true
                      }

                      onPositionChanged: {
                        if (drag.active) {
                          var currentY = delegateRoot.y + taskRowWrapper.y + delegateRoot.height / 2
                          var targetIdx = Math.floor(currentY / delegateRoot.height)
                          targetIdx = Math.max(0, Math.min(root.taskModel.count - 1, targetIdx))
                          if (targetIdx !== index && root.service) {
                            root.service.moveTask(index, targetIdx)
                          }
                        }
                      }

                      onReleased: {
                        root.isDraggingTask = false
                        taskRowWrapper.y = 0
                      }

                      onCanceled: {
                        root.isDraggingTask = false
                        taskRowWrapper.y = 0
                      }
                    }

                    Row {
                      id: taskRow
                      anchors.left: parent.left
                      anchors.leftMargin: Style.space(12)
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(12)
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(8)

                      Text {
                        text: "⠿"
                        color: Qt.darker(root.bar.foreground, 1.5)
                        font.family: root.bar.fontFamily
                        font.pixelSize: Style.font.body
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: Style.space(2)
                      }

                      Text {
                        text: name
                        color: root.bar.foreground
                        font.family: root.bar.fontFamily
                        font.pixelSize: Style.font.body
                        elide: Text.ElideRight
                        width: parent.width - taskProgress.width - taskIncBtn.width - taskDelBtn.width - Style.space(34) - parent.spacing * 4
                        anchors.verticalCenter: parent.verticalCenter
                      }
                      Item{
                        width: completedCheckmark.implicitWidth
                        height: completedCheckmark.implicitHeight

                        Text{
                          id: completedCheckmark
                          text: ("\uf00c")
                          visible: completed === estimated
                          color: Color.accent
                        }
                      }

                      Text {
                        id: taskProgress
                        text: completed + "/" + estimated
                        color: Qt.darker(root.bar.foreground, 1.4)
                        font.family: root.bar.fontFamily
                        font.pixelSize: Style.font.bodySmall
                        anchors.verticalCenter: parent.verticalCenter
                      }

                      PanelActionButton {
                        id: taskIncBtn
                        iconText: "\uf067"
                        foreground: root.bar.foreground
                        anchors.verticalCenter: parent.verticalCenter
                        enabled: completed < estimated
                        onClicked: if (root.service) root.service.incrementTask(index)
                      }

                      PanelActionButton {
                        id: taskDelBtn
                        iconText: "✕"
                        foreground: root.bar.foreground
                        hoverColor: Color.urgent
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: if (root.service) root.service.removeTask(index)
                      }
                    }
                  }
                }
              }

              Item {
                width: parent.width
                height: addTaskRow.implicitHeight + Style.space(8)

                Row {
                  id: addTaskRow
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(16)
                  anchors.right: parent.right
                  anchors.rightMargin: Style.space(12)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(8)

                  TextField {
                    id: taskNameField
                    width: parent.width - taskEstField.width - addTaskBtn.width - parent.spacing * 3
                    placeholderText: "New task..."
                    foreground: root.bar.foreground
                    Keys.onReturnPressed: {
                      if (root.service) root.service.addTask(taskNameField.text, taskEstField.value)
                      taskNameField.text = ""
                    }
                    Keys.onEnterPressed: {
                      if (root.service) root.service.addTask(taskNameField.text, taskEstField.value)
                      taskNameField.text = ""
                    }
                    Keys.onEscapePressed: function(event) {
                      taskNameField.focus = false
                      keyCatcher.forceActiveFocus()
                      if (event) event.accepted = true
                    }
                  }

                  NumberField {
                    id: taskEstField
                    label: ""
                    value: 4
                    from: 1
                    to: 20
                    foreground: root.bar.foreground
                    fieldWidth: Style.space(56)
                    onModified: function(v) { value = v }
                  }

                  Button {
                    id: addTaskBtn
                    iconText: "\uf067"
                    tooltipText: "Add task"
                    foreground: root.bar.foreground
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: {
                      if (root.service) root.service.addTask(taskNameField.text, taskEstField.value)
                      taskNameField.text = ""
                    }
                  }
                }
              }
            }
          }

          // ----------- STATISTICS VIEW -----------
          Column {
            id: statsView
            visible: root.showStats
            width: parent.width
            spacing: Style.space(12)

            PanelSectionHeader {
              text: "STATISTICS"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              leftPadding: Style.space(16)
            }

            Item {
              width: parent.width
              height: statsRow.implicitHeight

              Row {
                id: statsRow
                anchors.left: parent.left
                anchors.leftMargin: Style.space(16)
                anchors.right: parent.right
                anchors.rightMargin: Style.space(16)
                spacing: Style.space(20)

                Column {
                  spacing: Style.space(2)
                  Text {
                    text: "TODAY"
                    color: Qt.darker(root.bar.foreground, 1.5)
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                  Text {
                    text: root.todayPomodoros + " \ue001 (" + root.todayFocusMinutes + "m)"
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }
                }

                Column {
                  spacing: Style.space(2)
                  Text {
                    text: "ALL TIME"
                    color: Qt.darker(root.bar.foreground, 1.5)
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                  Text {
                    text: root.totalPomodoros + " (" + Math.round(root.totalFocusMinutes / 60) + "h)"
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }
                }

                Column {
                  spacing: Style.space(2)
                  Text {
                    text: "STREAK"
                    color: Qt.darker(root.bar.foreground, 1.5)
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                  Text {
                    text: root.streakDays + " \udb80\ude38"
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }
                }
              }
            }

            Item {
              width: parent.width
              height: resetStatsBtn.implicitHeight + Style.space(4)

              Button {
                id: resetStatsBtn
                anchors.left: parent.left
                anchors.leftMargin: Style.space(16)
                text: "Reset statistics"
                iconText: "\uf1da"
                foreground: root.bar.foreground
                onClicked: if (root.service) root.service.resetStats()
              }
            }
          }

          // ----------- SETTINGS VIEW -----------
          Column {
            id: settingsView
            visible: root.showSettings
            width: parent.width
            spacing: Style.space(12)

            PanelSectionHeader {
              text: "PRESET"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              leftPadding: Style.space(16)
            }

            Item {
              width: parent.width
              height: presetGroup.implicitHeight

              ButtonGroup {
                id: presetGroup
                anchors.horizontalCenter: parent.horizontalCenter
                foreground: root.bar.foreground
                value: root.selectedPreset
                options: [
                  { value: "classic", label: "25/5/15" },
                  { value: "long",    label: "50/10/30" },
                  { value: "short",   label: "15/3/10" },
                  { value: "custom",  label: "Custom" }
                ]
                onChanged: function(v) { if (root.service) root.service.applyPreset(v) }
              }
            }

            Column {
              visible: root.selectedPreset === "custom"
              width: parent.width
              spacing: Style.space(10)
              leftPadding: Style.space(16)

              PanelSectionHeader {
                text: "CUSTOM DURATIONS"
                foreground: root.bar.foreground
                fontFamily: root.bar.fontFamily
              }

              Row {
                spacing: Style.space(16)

                NumberField {
                  label: "Work (min)"
                  value: Math.round(root.workTime / 60)
                  from: 1
                  to: 120
                  foreground: root.bar.foreground
                  fieldWidth: Style.space(70)
                  onModified: function(v) {
                    if (root.service) root.service.setWorkTime(v * 60)
                  }
                }

                NumberField {
                  label: "Short (min)"
                  value: Math.round(root.shortBreakTime / 60)
                  from: 1
                  to: 30
                  foreground: root.bar.foreground
                  fieldWidth: Style.space(70)
                  onModified: function(v) {
                    if (root.service) root.service.setShortBreakTime(v * 60)
                  }
                }

                NumberField {
                  label: "Long (min)"
                  value: Math.round(root.longBreakTime / 60)
                  from: 1
                  to: 60
                  foreground: root.bar.foreground
                  fieldWidth: Style.space(70)
                  onModified: function(v) {
                    if (root.service) root.service.setLongBreakTime(v * 60)
                  }
                }
              }
            }

            PanelSeparator { foreground: root.bar.foreground }

            Item {
              width: parent.width
              height: intervalField.implicitHeight

              NumberField {
                id: intervalField
                anchors.left: parent.left
                anchors.leftMargin: Style.space(16)
                label: "Sessions before long break"
                value: root.longBreakInterval
                from: 1
                to: 10
                foreground: root.bar.foreground
                fieldWidth: Style.space(70)
                onModified: function(v) {
                  if (root.service) root.service.setLongBreakInterval(v)
                }
              }
            }

            PanelSeparator { foreground: root.bar.foreground }

            PanelSectionHeader {
              text: "AUTO-START"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              leftPadding: Style.space(16)
            }

            Column {
              width: parent.width - Style.space(32)
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(6)

              Toggle {
                width: parent.width
                label: "Auto-start work"
                description: "Automatically begin work sessions after breaks"
                checked: root.autoStartWork
                foreground: root.bar.foreground
                onClicked: if (root.service) root.service.setAutoStartWork(!root.autoStartWork)
              }

              Toggle {
                width: parent.width
                label: "Auto-start breaks"
                description: "Automatically begin breaks after work sessions"
                checked: root.autoStartBreak
                foreground: root.bar.foreground
                onClicked: if (root.service) root.service.setAutoStartBreak(!root.autoStartBreak)
              }

              Toggle {
                width: parent.width
                label: "Notifications"
                description: "Notify when work sessions and breaks finish"
                checked: root.notificationsEnabled
                foreground: root.bar.foreground
                onClicked: if (root.service) root.service.setNotificationsEnabled(!root.notificationsEnabled)
              }
            }

            PanelSeparator { foreground: root.bar.foreground }

            PanelSectionHeader {
              text: "KEYBOARD SHORTCUTS"
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              leftPadding: Style.space(8)
            }

            Column {
              width: parent.width - Style.space(32)
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: Style.space(6)

              Repeater {
                model: [
                  { key: "Space / Enter", desc: "Start / Pause timer" },
                  { key: "R", desc: "Reset current session" },
                  { key: "N", desc: "Skip to next session" },
                  { key: "+ / -", desc: "Add / subtract 1 minute" },
                  { key: "Esc", desc: "Close panel" }
                ]

                Item {
                  required property var modelData
                  width: parent.width
                  height: Style.space(12)

                  Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.key
                    color: root.bar.foreground
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    font.bold: true
                  }

                  Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.desc
                    color: Qt.darker(root.bar.foreground, 1.4)
                    font.family: root.bar.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }
              }
            }

            Item {
              width: parent.width
              height: Style.space(8)
            }
          }
        }
      }
    }
  }
}