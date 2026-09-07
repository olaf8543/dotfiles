pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The board asking for one line of text -- the name of a new list.
Sheet {
    id: root

    // Shape: {type: "prompt", label, initial}
    required property var request

    function save(): void {
        Tasks.answer(field.text);
    }

    heading: qsTr("New %1").arg(request.label)
    keyHints: qsTr("enter save   esc cancel")
    contentWidth: 380

    Keys.onEscapePressed: Tasks.answer(null)

    StyledTextField {
        id: field

        Layout.fillWidth: true

        text: root.request.initial
        placeholderText: qsTr("Name")
        focus: true

        onAccepted: root.save()
        Keys.onEscapePressed: Tasks.answer(null)

        Component.onCompleted: {
            forceActiveFocus();
            selectAll();
        }
    }
}
