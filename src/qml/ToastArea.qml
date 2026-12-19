/*
Copyright (C) 2023- YAYC team <info@yayc.stream>
CC BY-NC-SA 4.0 -- see MainYayc.qml header.
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import yayc 1.0

// Toasts stacked at the bottom right. Only the toasts take input.
Item {
    id: toastArea

    // Close button only, not timeout or action
    signal closed(string key)

    // opts: level ("info" | "warning"), actionText, action (function),
    // timeout (ms; 0 = until closed). The same key replaces the toast.
    function show(key, text, opts) {
        opts = opts || {}
        hide(key)
        d.actions[key] = opts.action
        toastModel.append({ key: key,
                            text: text,
                            level: opts.level || "info",
                            actionText: opts.actionText || "",
                            timeout: opts.timeout || 0 })
    }

    function hide(key) {
        for (let i = 0; i < toastModel.count; ++i) {
            if (toastModel.get(i).key === key) {
                toastModel.remove(i)
                delete d.actions[key]
                return
            }
        }
    }

    QtObject {
        id: d
        // A ListModel cannot hold functions
        property var actions: ({})
    }

    ListModel {
        id: toastModel
    }

    ListView {
        anchors {
            right: parent.right
            bottom: parent.bottom
            margins: 16
        }
        width: Math.min(420, parent.width - 32)
        height: Math.min(contentHeight, parent.height - 32)
        verticalLayoutDirection: ListView.BottomToTop
        spacing: 8
        interactive: false
        model: toastModel

        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 200 }
            NumberAnimation { property: "x"; from: 40; to: 0; duration: 200; easing.type: Easing.OutCubic }
        }
        remove: Transition {
            NumberAnimation { property: "opacity"; to: 0; duration: 200 }
        }
        displaced: Transition {
            NumberAnimation { property: "y"; duration: 200 }
        }

        delegate: Rectangle {
            id: toast
            required property string key
            required property string text
            required property string level
            required property string actionText
            required property int timeout

            width: ListView.view.width
            height: row.implicitHeight + 16
            radius: 6
            color: YaycProperties.paneColor
            border.color: YaycProperties.viewBorderColor

            Rectangle {
                visible: toast.level === "warning"
                anchors {
                    left: parent.left
                    top: parent.top
                    bottom: parent.bottom
                    margins: 1
                }
                width: 4
                radius: 2
                color: YaycProperties.warningColor
            }

            HoverHandler {
                id: hover
            }

            // Restarts when the pointer leaves: no toast vanishes while read
            Timer {
                interval: toast.timeout
                running: toast.timeout > 0 && !hover.hovered
                onTriggered: toastArea.hide(toast.key)
            }

            RowLayout {
                id: row
                anchors {
                    fill: parent
                    leftMargin: 14
                    rightMargin: 4
                    topMargin: 8
                    bottomMargin: 8
                }
                spacing: 8

                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: toast.text
                    color: YaycProperties.textColor
                    font.pixelSize: YaycProperties.fsP1
                }
                Button {
                    visible: toast.actionText !== ""
                    flat: true
                    text: toast.actionText
                    onClicked: {
                        const action = d.actions[toast.key]
                        toastArea.hide(toast.key)
                        if (action)
                            action()
                    }
                }
                ToolButton {
                    text: "✕"
                    hoverEnabled: true
                    ToolTip.visible: hovered
                    ToolTip.text: uiTr("Close")
                    onClicked: {
                        const key = toast.key
                        toastArea.hide(key)
                        toastArea.closed(key)
                    }
                }
            }
        }
    }
}
