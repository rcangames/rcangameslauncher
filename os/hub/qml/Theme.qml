import QtQuick

// RCAN Games OS brand system: graphite foundation with three equal identity
// colours. Cyan is the interactive focus colour; yellow is the secondary
// highlight; red is reserved for brand accents and destructive/error states.
QtObject {
    id: theme

    property real u: 1
    property bool reduceMotion: false

    function px(value) {
        return Math.round(value * u)
    }

    readonly property color bg: "#0b0c10"
    readonly property color bgTop: "#12141a"
    readonly property color bgDeep: "#06070a"
    readonly property color surface: "#15171e"
    readonly property color surfaceRaised: "#1c1f28"
    readonly property color surfaceFocus: "#252936"
    readonly property color surfaceGlass: "#1a1d26"

    // Official RCAN Games identity palette.
    readonly property color brandYellow: "#F4C400"
    readonly property color brandBlue: "#12BDF2"
    readonly property color brandRed: "#F02D3A"

    // Existing screens consume these semantic aliases.
    readonly property color accent: brandBlue
    readonly property color accentSoft: "#07506A"
    readonly property color accentGlow: "#4012BDF2"
    readonly property color blue: brandBlue
    readonly property color blueSoft: "#123C50"
    readonly property color purple: "#8b5cf6"
    readonly property color purpleSoft: "#4c1d95"
    readonly property color neutral: "#6b7280"
    readonly property color text: "#f5f6f8"
    readonly property color textDim: "#a0a4b0"
    readonly property color textFaint: "#737987"
    readonly property color ok: "#3ddc84"
    readonly property color warn: brandYellow
    readonly property color danger: brandRed
    readonly property color divider: "#262a36"

    readonly property int displaySize: px(64)
    readonly property int titleSize: px(38)
    readonly property int headingSize: px(28)
    readonly property int bodySize: px(22)
    readonly property int smallSize: px(18)
    readonly property int hintSize: px(16)

    readonly property string fontFamily: "Noto Sans"
    readonly property string monoFamily: "DejaVu Sans Mono"

    readonly property int radius: px(18)
    readonly property int radiusSmall: px(10)
    readonly property int gap: px(24)
    readonly property int margin: px(56)
}
