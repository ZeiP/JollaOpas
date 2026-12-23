import QtQuick 2.1
import Sailfish.Silica 1.0

Dialog {
    id: dialog

    property string initialName: ""
    property var existingNames: []
    readonly property string boardName: nameField.text.trim()
    readonly property bool duplicate: existingNames.indexOf(boardName.toLowerCase()) !== -1
    canAccept: boardName.length > 0 && !duplicate

    Column {
        width: parent.width

        DialogHeader {
            acceptText: qsTr("Save")
            title: qsTr("Board name")
        }

        TextField {
            id: nameField
            width: parent.width
            label: qsTr("Board name")
            placeholderText: qsTr("Board name")
            text: dialog.initialName
            errorHighlight: dialog.duplicate
            EnterKey.enabled: dialog.canAccept
            EnterKey.onClicked: dialog.accept()
        }

        Label {
            x: Theme.horizontalPageMargin
            width: parent.width - 2 * x
            visible: dialog.duplicate
            wrapMode: Text.Wrap
            color: Theme.highlightColor
            text: qsTr("A board with this name already exists")
        }
    }

    onStatusChanged: {
        if (status === PageStatus.Active)
            nameField.forceActiveFocus()
    }
}
