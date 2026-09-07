pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// Where to rebind keys, for the key that opens the TUI's layout editor.
//
// That editor is a terminal screen this panel cannot draw, so the key says
// where rebinding does live instead of doing nothing at all.
Sheet {
    id: root

    heading: qsTr("Key bindings")
    keyHints: qsTr("any key closes")
    contentWidth: 400

    Keys.onPressed: event => {
        Tasks.answer(null);
        event.accepted = true;
    }

    StyledText {
        Layout.fillWidth: true

        text: qsTr("Rebind with `gtasks keys set <action> <key>`, in the TUI's own editor, or by hand in ~/.config/gtasks-tui/keymap.toml. The panel picks up a change the next time its board starts.")
        font: Tokens.font.body.medium
        wrapMode: Text.WordWrap
    }
}
