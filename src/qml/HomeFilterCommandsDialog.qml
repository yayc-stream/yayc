/*
Copyright (C) 2023- YAYC team <info@yayc.stream>
CC BY-NC-SA 4.0 -- see MainYayc.qml header.
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import yayc 1.0

// The commands of the home review (HomeReview.h): one run per review, on a list
Dialog {
    id: hfDlg

    property Item host       // MainYayc root

    modal: true
    width: 910
    x: (parent ? (parent.width - width) * 0.5 : 0)
    y: (parent ? (parent.height - height) * 0.5 : 0)

    function update(index, changes) {
        if (!host)
            return
        var cmds = host.homeFilterCommands.slice()
        cmds[index] = Object.assign({}, cmds[index], changes)
        host.homeFilterCommands = cmds
    }
    function add() {
        if (!host)
            return
        var cmds = host.homeFilterCommands.slice()
        if (cmds.length && cmds[cmds.length - 1].name === "" && cmds[cmds.length - 1].command === "")
            return
        cmds.push({ name: "", command: "", takesPrompt: true })
        host.homeFilterCommands = cmds
    }
    function remove(index) {
        if (!host)
            return
        var cmds = host.homeFilterCommands.slice()
        cmds.splice(index, 1)
        host.homeFilterCommands = cmds
    }

    header: Item {
        width: hfDlg.width
        height: YaycProperties.fsH3 * 1.5
        Row {
            id: titleRow
            anchors.centerIn: parent
            spacing: 6
            Label {
                id: titleLabel
                text: "<b>" + uiTr("Home filter commands") + "</b>"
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
            text: uiTr("One run per review, on the suggestions of the YouTube home.")
                + "\n" + uiTr("Arguments: the path of items.json, then the prompt (if it takes one).")
                + "\n" + uiTr("It answers on the socket in YAYC_REPLY_SOCKET, with the token in YAYC_REPLY_TOKEN.")
                + "\n" + uiTr("Started directly, not through a shell, in a temporary directory.")
        }
    }
    footer: DialogButtonBox {
        standardButtons: DialogButtonBox.Close
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Label {
                text: uiTr("Suggestions per review") + ":"
                color: YaycProperties.textColor
                font.pixelSize: YaycProperties.fsP1
            }
            Slider {
                id: targetSlider
                objectName: "homeReviewTargetSlider"
                Layout.fillWidth: true
                from: 10
                to: 400
                stepSize: 10
                snapMode: Slider.SnapAlways
                value: hfDlg.host ? hfDlg.host.homeReviewTarget : 40
                onMoved: if (hfDlg.host) hfDlg.host.homeReviewTarget = value
            }
            Label {
                Layout.preferredWidth: 40
                text: Math.round(targetSlider.value)
                color: YaycProperties.textColor
                font.pixelSize: YaycProperties.fsP1
            }
        }

        Rectangle {
            Layout.fillWidth: true
            height: 1
            color: YaycProperties.viewBorderColor
            opacity: 0.4
        }

        ScrollView {
            id: cmdScroll
            Layout.fillWidth: true
            Layout.preferredHeight: 280
            clip: true
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

            ColumnLayout {
                width: cmdScroll.availableWidth
                spacing: 8

                Repeater {
                    id: cmdRepeater
                    model: hfDlg.host ? hfDlg.host.homeFilterCommands : []
                    delegate: RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        CheckBox {
                            checked: modelData.enabled !== false
                            onToggled: hfDlg.update(index, { enabled: checked })
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Offer this command for the home review")
                        }
                        TextField {
                            Layout.preferredWidth: 200
                            selectByMouse: true
                            font.pixelSize: YaycProperties.fsP1
                            color: YaycProperties.textColor
                            text: modelData.name || ""
                            Component.onCompleted: cursorPosition = 0
                            placeholderText: uiTr("Name")
                            onEditingFinished: hfDlg.update(index, { name: text })
                        }
                        TextField {
                            Layout.fillWidth: true
                            selectByMouse: true
                            font.pixelSize: YaycProperties.fsP1
                            color: utilities.executableExists(text) ? "#4caf50" : YaycProperties.textColor
                            text: modelData.command || ""
                            Component.onCompleted: cursorPosition = 0
                            placeholderText: uiTr("Command path")
                            onEditingFinished: hfDlg.update(index, { command: text })
                        }
                        CheckBox {
                            text: uiTr("Takes a prompt")
                            checked: modelData.takesPrompt === true
                            onToggled: hfDlg.update(index, { takesPrompt: checked })
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Ask for a prompt at each run and pass it as the second argument")
                        }
                        Button {
                            flat: true
                            display: Button.IconOnly
                            icon.source: "/icons/delete_forever.svg"
                            onClicked: hfDlg.remove(index)
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Remove this command")
                        }
                        Button {
                            flat: true
                            display: Button.IconOnly
                            icon.source: "/icons/add.svg"
                            visible: index === (cmdRepeater.count - 1)
                            onClicked: hfDlg.add()
                            hoverEnabled: true
                            ToolTip.visible: hovered
                            ToolTip.delay: 300
                            ToolTip.text: uiTr("Add another command")
                        }
                    }
                }

                Button {
                    Layout.alignment: Qt.AlignLeft
                    visible: cmdRepeater.count === 0
                    text: uiTr("Add command")
                    icon.source: "/icons/add.svg"
                    onClicked: hfDlg.add()
                }
            }
        }
    }
}
