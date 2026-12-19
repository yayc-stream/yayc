/*
Copyright (C) 2023- YAYC team <info@yayc.stream>
CC BY-NC-SA 4.0 -- see MainYayc.qml header.
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import yayc 1.0

Dialog {
    id: extDlg

    property Item host       // MainYayc root

    modal: true
    width: 910
    x: (parent ? (parent.width - width) * 0.5 : 0)
    y: (parent ? (parent.height - height) * 0.5 : 0)

    header: Item {
        width: extDlg.width
        height: YaycProperties.fsH3 * 1.5
        Row {
            id: titleRow
            anchors.centerIn: parent
            spacing: 6
            Label {
                id: titleLabel
                text: "<b>" + uiTr("External commands") + "</b>"
                font.pixelSize: YaycProperties.fsH3
            }
            Item {
                anchors.verticalCenter: titleLabel.verticalCenter
                width: YaycProperties.fsH3
                height: width
                Image {
                    id: infoImg
                    source: "/icons/info.svg"
                    visible: false
                    anchors.fill: parent
                }
                ColorOverlay {
                    source: infoImg
                    anchors.fill: infoImg
                    color: YaycProperties.iconColor
                }
            }
        }
        // Without it, a click on the title goes through to the WebEngineView below.
        MouseArea {
            id: titleArea
            anchors.fill: titleRow
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
        }
        ToolTip {
            parent: titleRow
            visible: titleArea.containsMouse
            delay: 300
            padding: 12
            font.pixelSize: YaycProperties.fsH4
            text: uiTr("Each command gets one argument: the video URL.")
                + "\n" + uiTr("Started directly, not through a shell: no extra arguments.")
                + "\n" + uiTr("Working dir") + ": "
                + (extDlg.host && extDlg.host.extWorkingDirExists
                   ? extDlg.host.extWorkingDirPath : uiTr("Working dir"))
                + "/VIDEO_ID " + uiTr("(created if missing)")
                + "\n" + uiTr("On a folder: one run per video, one after the other.")
                + "\n" + uiTr("Output is discarded.")
        }
    }
    footer: DialogButtonBox {
        standardButtons: DialogButtonBox.Close
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        // Read-only ext working dir info
        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Item {
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                Image {
                    id: wdirImg
                    source: "/icons/exit_to_app.svg"
                    visible: false
                    anchors.fill: parent
                }
                ColorOverlay {
                    source: wdirImg
                    anchors.fill: wdirImg
                    color: YaycProperties.iconColor
                }
            }
            Label {
                text: uiTr("Working dir") + ":"
                color: YaycProperties.textColor
                font.pixelSize: YaycProperties.fsP2
            }
            Label {
                Layout.fillWidth: true
                text: extDlg.host && extDlg.host.extWorkingDirExists
                      ? extDlg.host.extWorkingDirPath
                      : "<" + uiTr("undefined — set from hamburger menu") + ">"
                color: extDlg.host && extDlg.host.extWorkingDirExists
                       ? "#4caf50"
                       : YaycProperties.disabledTextColor
                font.pixelSize: YaycProperties.fsP2
                elide: Label.ElideMiddle
            }
        }

        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: YaycProperties.viewBorderColor
            opacity: 0.4
        }

        // Commands list
        ScrollView {
            id: cmdScroll
            Layout.fillWidth: true
            Layout.preferredHeight: 280
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

            ColumnLayout {
                // parent.width is the Flickable content width, sized by this layout itself.
                width: cmdScroll.availableWidth
                spacing: 8

                Repeater {
                    id: extCommandsRepeater
                    model: extDlg.host ? extDlg.host.externalCommands : []
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        CheckBox {
                            checked: modelData.enabled !== false
                            onToggled: {
                                if (!extDlg.host) return
                                var cmds = extDlg.host.externalCommands.slice()
                                cmds[index] = Object.assign({}, cmds[index], {enabled: checked})
                                extDlg.host.externalCommands = cmds
                            }
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Show in the context menu")
                        }
                        Button {
                            flat: true
                            display: Button.IconOnly
                            icon.source: "/icons/extension.svg"
                            icon.width: 28
                            icon.height: 28
                            icon.color: YaycProperties.iconColor
                            enabled: extDlg.host && extDlg.host.extWorkingDirExists
                                     && modelData.command !== ""
                            onClicked: {
                                runDlg.cmdName = modelData.name
                                runDlg.cmdPath = modelData.command
                                runDlg.open()
                            }
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Run this command with a video URL")
                        }
                        TextField {
                            id: extCmdName
                            // Both fields: show the text start, not its end.
                            Layout.preferredWidth: 200
                            selectByMouse: true
                            font.pixelSize: YaycProperties.fsP1
                            color: YaycProperties.textColor
                            text: modelData.name
                            Component.onCompleted: cursorPosition = 0
                            placeholderText: uiTr("Name")
                            onEditingFinished: {
                                if (!extDlg.host) return
                                var cmds = extDlg.host.externalCommands.slice()
                                cmds[index] = Object.assign({}, cmds[index], {name: text})
                                extDlg.host.externalCommands = cmds
                            }
                        }
                        TextField {
                            id: extCmdCmd
                            Layout.fillWidth: true
                            selectByMouse: true
                            font.pixelSize: YaycProperties.fsP1
                            color: utilities.executableExists(text)
                                   ? "#4caf50"
                                   : YaycProperties.textColor
                            text: modelData.command
                            Component.onCompleted: cursorPosition = 0
                            placeholderText: uiTr("Command path")
                            onEditingFinished: {
                                if (!extDlg.host) return
                                var cmds = extDlg.host.externalCommands.slice()
                                cmds[index] = Object.assign({}, cmds[index], {command: text})
                                extDlg.host.externalCommands = cmds
                            }
                        }
                        Button {
                            flat: true
                            display: Button.IconOnly
                            icon.source: "/icons/delete_forever.svg"
                            onClicked: if (extDlg.host) extDlg.host.removeCommand(index)
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Remove this command")
                        }
                        Button {
                            flat: true
                            display: Button.IconOnly
                            icon.source: "/icons/add.svg"
                            visible: index === (extCommandsRepeater.count - 1)
                            enabled: extDlg.host && extDlg.host.extWorkingDirExists
                            onClicked: if (extDlg.host) extDlg.host.pushEmptyCommand()
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Add another command")
                        }
                    }
                }

                Button {
                    Layout.alignment: Qt.AlignLeft
                    visible: extCommandsRepeater.count === 0
                    enabled: extDlg.host && extDlg.host.extWorkingDirExists
                    text: uiTr("Add command")
                    icon.source: "/icons/add.svg"
                    onClicked: if (extDlg.host) extDlg.host.pushEmptyCommand()
                }
            }
        }
    }

    // Manual run: same queue and working dir (root/VIDEO_ID) as "Launch in".
    Dialog {
        id: runDlg
        property string cmdName
        property string cmdPath
        // isYoutubeVideoUrl first: getVideoID warns on non-video URLs.
        readonly property string videoId: utilities.isYoutubeVideoUrl(argField.text.trim())
                                          ? utilities.getVideoID(argField.text.trim()) : ""

        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: 600
        title: uiTr("Run") + " " + cmdName
        onOpened: { argField.text = ""; argField.forceActiveFocus() }

        function run() {
            if (videoId === "" || !extDlg.host) return
            fileSystemModel.enqueueExternalApp(
                        videoId,
                        utilities.normalizeVideoUrl(argField.text.trim()),
                        cmdPath,
                        extDlg.host.extWorkingDirPath)
            close()
        }

        TextField {
            id: argField
            anchors.left: parent.left
            anchors.right: parent.right
            selectByMouse: true
            font.pixelSize: YaycProperties.fsP1
            color: YaycProperties.textColor
            placeholderText: uiTr("Video URL")
            onAccepted: runDlg.run()
        }

        // Fixed layout: Cancel left of Run on every platform.
        footer: DialogButtonBox {
            buttonLayout: DialogButtonBox.GnomeLayout
            Button {
                text: uiTr("Run")
                enabled: runDlg.videoId !== ""
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
                onClicked: runDlg.run()
            }
            Button {
                text: uiTr("Cancel")
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            }
        }
    }
}
