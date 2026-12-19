/*
Copyright (C) 2023- YAYC team <info@yayc.stream>
CC BY-NC-SA 4.0 -- see MainYayc.qml header.
*/

import QtQuick
import QtQuick.Controls
import yayc 1.0

// The prompt of one home review run, for a command that takes one
Dialog {
    id: promptDlg

    property var command: ({})   // an entry of homeFilterCommands
    signal runRequested(var command, string prompt)

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(700, parent ? parent.width - 40 : 700)
    title: uiTr("Home review") + ": " + (command.name || "")

    // A command without a prompt runs at once
    function ask(cmd) {
        command = cmd
        if (cmd.takesPrompt !== true) {
            runRequested(cmd, "")
            return
        }
        promptArea.text = cmd.lastPrompt || ""
        open()
    }

    onOpened: promptArea.forceActiveFocus()

    ScrollView {
        anchors.fill: parent
        implicitHeight: 160
        TextArea {
            id: promptArea
            objectName: "homeReviewPrompt"
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            font.pixelSize: YaycProperties.fsP1
            color: YaycProperties.textColor
            placeholderText: uiTr("What you do not want on your home, e.g. clickbait, gaming")
        }
    }

    // Fixed layout: Cancel left of Run on every platform.
    footer: DialogButtonBox {
        buttonLayout: DialogButtonBox.GnomeLayout
        Button {
            text: uiTr("Run")
            enabled: promptArea.text.trim() !== ""
            DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
        }
        Button {
            text: uiTr("Cancel")
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
        }
    }
    onAccepted: runRequested(command, promptArea.text.trim())
}
