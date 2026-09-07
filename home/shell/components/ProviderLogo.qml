import QtQuick
import Caelestia.Config
import qs.components
import qs.services

// A provider's brand mark, as a Nerd Font glyph: the material icon font ships
// no brand marks, but the mono font is nerd patched (CaskaydiaCove NF by
// default), so the mark draws and colours exactly like any other glyph.
//
// A provider we ship no mark for reports `hasMark: false` and draws nothing;
// call sites fall back to the material glyph from AgentUsage.providerIcon.
StyledText {
    id: root

    // Provider id, as in AgentUsage.agentIds, e.g. "claude".
    required property string providerId

    // Sized off a font style like MaterialIcon, so a mark and a glyph take up
    // the same room in a row.
    property font fontStyle: Tokens.font.icon.small

    // Provider id -> mark, as a private use area codepoint. A mono family
    // without nerd patches has no such glyph and draws tofu.
    readonly property var marks: ({
            claude: "\uEC82",
            codex: "\uEC81"
        })

    readonly property bool hasMark: text.length > 0

    text: marks[providerId] ?? ""
    visible: hasMark
    color: Colours.palette.m3primary
    // A nerd font mark sits smaller in its em box than a material glyph, so it
    // needs a nudge to read at the same size beside one.
    font: Qt.font({
        family: Tokens.font.mono.small.family,
        pointSize: Math.round(root.fontStyle.pointSize * 1.2)
    })
}
