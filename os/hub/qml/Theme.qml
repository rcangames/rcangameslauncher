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

    function px(value) {
        return Math.round(value * u)
    }

    // Palette: near-black surfaces, one red accent, neutral greys.
    readonly property color bg: "#070709"
    readonly property color bgTop: "#0d0d12"
    readonly property color surface: "#13131a"
    readonly property color surfaceRaised: "#1b1b24"
    readonly property color surfaceFocus: "#262631"
    readonly property color accent: "#e31b23"
    readonly property color accentSoft: "#8e1116"
    readonly property color accentGlow: "#40e31b23"
    readonly property color surfaceGlass: "#1a1a24"
    readonly property color text: "#f4f4f7"
    readonly property color textDim: "#9c9caa"
    readonly property color textFaint: "#63636f"
    readonly property color ok: "#3ddc84"
    readonly property color warn: "#ffb020"
    readonly property color danger: "#ff4d4f"
    readonly property color divider: "#2a2a35"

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
