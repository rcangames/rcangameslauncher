import QtQuick

// RCAN Games Hub design tokens.
//
// One instance is created in Main.qml and passed to every screen, so the whole
// UI changes from one place. "u" is the scale unit: Main sets it to
// window.height / 1080, which keeps a 4K television and a 1080p monitor looking
// identical instead of relying on DPI detection.
QtObject {
    id: theme

    property real u: 1
    // Motion reduction: when true, animations are disabled or shortened.
    property bool reduceMotion: false

    function px(value) {
        return Math.round(value * u)
    }

    // Palette: anthracite/graphite base, layered greys, RCAN red brand,
    // plus careful blue/purple/neutral accents. Red stays an identity mark,
    // not a dominant wash.
    readonly property color bg: "#0b0c10"
    readonly property color bgTop: "#12141a"
    readonly property color bgDeep: "#06070a"
    readonly property color surface: "#15171e"
    readonly property color surfaceRaised: "#1c1f28"
    readonly property color surfaceFocus: "#252936"
    readonly property color surfaceGlass: "#1a1d26"
    readonly property color accent: "#e31b23"
    readonly property color accentSoft: "#8e1116"
    readonly property color accentGlow: "#40e31b23"
    readonly property color blue: "#3b82f6"
    readonly property color blueSoft: "#1e3a8a"
    readonly property color purple: "#8b5cf6"
    readonly property color purpleSoft: "#4c1d95"
    readonly property color neutral: "#6b7280"
    readonly property color text: "#f5f6f8"
    readonly property color textDim: "#a0a4b0"
    readonly property color textFaint: "#63677a"
    readonly property color ok: "#3ddc84"
    readonly property color warn: "#ffb020"
    readonly property color danger: "#ff4d4f"
    readonly property color divider: "#262a36"

    // Type scale (1080p values, multiplied by u).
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
