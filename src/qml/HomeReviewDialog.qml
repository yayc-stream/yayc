/*
Copyright (C) 2023- YAYC team <info@yayc.stream>
CC BY-NC-SA 4.0 -- see MainYayc.qml header.
*/

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import yayc 1.0

// The videos the home filter command picked: the user checks them against the prompt,
// then Run sends YouTube's feedback for the checked ones (HomeReview.h)
Dialog {
    id: reviewDlg

    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    // Only Run or Cancel ends the review: a stray click must not drop the picks
    closePolicy: Popup.CloseOnEscape
    width: parent ? Math.min(parent.width - 40, 1040) : 1040
    height: parent ? Math.min(parent.height - 40, 800) : 800
    title: uiTr("Home review")

    // Counted by hand: a binding over ListModel.get() does not see setProperty()
    property int checkedCount: 0
    function recount() {
        let n = 0
        for (let i = 0; i < picksModel.count; ++i) {
            const p = picksModel.get(i)
            if (p.notInterested || p.noChannel)
                ++n
        }
        checkedCount = n
    }

    // "No channel" is never preset: it is the user's own choice
    function openReview() {
        picksModel.clear()
        for (const p of homeReview.picks)
            picksModel.append({ videoId: p.id, title: p.title, channel: p.channel, reason: p.reason,
                                image: p.image, notInterested: true, noChannel: false })
        recount()
        open()
    }
    function setAll(on) {
        for (let i = 0; i < picksModel.count; ++i)
            picksModel.setProperty(i, "notInterested", on)
        recount()
    }

    ListModel { id: picksModel }

    ColumnLayout {
        anchors.fill: parent
        spacing: 10

        Label {
            Layout.fillWidth: true
            visible: homeReview.prompt !== ""
            text: uiTr("Prompt") + ": " + homeReview.prompt
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            color: YaycProperties.textColor
            font.pixelSize: YaycProperties.fsP1
        }
        RowLayout {
            Layout.fillWidth: true
            Button {
                objectName: "homeReviewSelectAll"
                text: uiTr("Select all")
                onClicked: reviewDlg.setAll(true)
            }
            Button {
                objectName: "homeReviewSelectNone"
                text: uiTr("Select none")
                onClicked: reviewDlg.setAll(false)
            }
            Item { Layout.fillWidth: true }
            Label {
                text: reviewDlg.checkedCount + " / " + picksModel.count
                color: YaycProperties.textColor
                font.pixelSize: YaycProperties.fsP1
            }
        }

        GridView {
            id: grid
            objectName: "homeReviewGrid"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            cellWidth: 244
            // The tallest cell content seen: fonts and style set the rows' heights
            property real measured: 0
            cellHeight: Math.max(200, measured)
            model: picksModel
            ScrollBar.vertical: ScrollBar {}

            delegate: Item {
                id: cell
                required property int index
                required property string videoId
                required property string title
                required property string channel
                required property string reason
                required property string image
                required property bool notInterested
                required property bool noChannel
                width: grid.cellWidth
                height: grid.cellHeight
                implicitHeight: cellColumn.implicitHeight + 12 + 8
                onImplicitHeightChanged: if (implicitHeight > grid.measured) grid.measured = implicitHeight
                Component.onCompleted: if (implicitHeight > grid.measured) grid.measured = implicitHeight

                ColumnLayout {
                    id: cellColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 6
                    spacing: 2

                    Rectangle {
                        Layout.preferredWidth: 232
                        Layout.preferredHeight: 130
                        color: YaycProperties.viewBorderColor
                        Image {
                            anchors.fill: parent
                            source: cell.image
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            // One run's images: never from an earlier run's cache
                            cache: false
                        }
                        MouseArea {
                            id: imgArea
                            anchors.fill: parent
                            hoverEnabled: true
                        }
                        ToolTip.visible: imgArea.containsMouse && cell.reason !== ""
                        ToolTip.delay: 300
                        ToolTip.text: cell.reason
                    }
                    Label {
                        Layout.fillWidth: true
                        text: cell.title
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: YaycProperties.textColor
                        font.pixelSize: YaycProperties.fsP1
                    }
                    Label {
                        Layout.fillWidth: true
                        text: cell.channel
                        elide: Text.ElideRight
                        color: YaycProperties.disabledTextColor
                        font.pixelSize: YaycProperties.fsP2
                    }
                    CheckBox {
                        objectName: "homeReviewNotInterested_" + cell.videoId
                        text: uiTr("Not interested")
                        checked: cell.notInterested
                        onToggled: {
                            picksModel.setProperty(cell.index, "notInterested", checked)
                            reviewDlg.recount()
                        }
                        font.pixelSize: YaycProperties.fsP2
                        padding: 0
                    }
                    CheckBox {
                        objectName: "homeReviewNoChannel_" + cell.videoId
                        text: uiTr("No channel")
                        checked: cell.noChannel
                        onToggled: {
                            picksModel.setProperty(cell.index, "noChannel", checked)
                            reviewDlg.recount()
                        }
                        font.pixelSize: YaycProperties.fsP2
                        padding: 0
                        hoverEnabled: true
                        ToolTip.visible: hovered
                        ToolTip.delay: 300
                        ToolTip.text: uiTr("Don't recommend channel")
                    }
                }
            }
        }
    }

    // Fixed layout: Cancel left of Run on every platform.
    footer: DialogButtonBox {
        buttonLayout: DialogButtonBox.GnomeLayout
        Button {
            objectName: "homeReviewRun"
            text: uiTr("Run")
            enabled: reviewDlg.checkedCount > 0
            DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
        }
        Button {
            text: uiTr("Cancel")
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
        }
    }

    onAccepted: {
        const choices = []
        for (let i = 0; i < picksModel.count; ++i) {
            const p = picksModel.get(i)
            choices.push({ id: p.videoId, notInterested: p.notInterested, noChannel: p.noChannel })
        }
        homeReview.run(choices)
    }
    onRejected: homeReview.cancel()
}
