pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The board asking before something it cannot take back.
Sheet {
    id: root

    // Shape: {type: "confirm", question}
    required property var request

    heading: qsTr("Are you sure?")
    keyHints: qsTr("y confirm   n / esc cancel")
    contentWidth: 380

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Y || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            Tasks.answer(true);
        else if (event.key === Qt.Key_N || event.key === Qt.Key_Escape)
            Tasks.answer(false);
        else
            return;
        event.accepted = true;
    }

    StyledText {
        Layout.fillWidth: true

        // The board words the question, down to the task's own name.
        text: root.request.question
        font: Tokens.font.body.medium
        wrapMode: Text.WordWrap
    }

    RowLayout {
        Layout.alignment: Qt.AlignRight
        spacing: Tokens.spacing.small

        TextButton {
            // Backing out is the safe answer, so it is the quiet button.
            type: TextButton.Text
            text: qsTr("Cancel")
            onClicked: Tasks.answer(false)
        }

        TextButton {
            text: qsTr("Yes")
            onClicked: Tasks.answer(true)
        }
    }
}
