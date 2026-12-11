import QtQuick

// RCAN Games OS brand system: graphite foundation with three equal identity
// colours. Cyan is the interactive focus colour; yellow is the secondary
// highlight; red is reserved for brand accents and destructive/error states.
QtObject {
    id: theme

    property real u: 1
    property bool reduceMotion: false
    // rcan = graphite brand default; black/white are high-contrast options.
    property string appearance: "rcan"

    function px(value) {
        return Math.round(value * u)
    }

    readonly property bool lightAppearance: appearance === "white"
    readonly property bool pureBlackAppearance: appearance === "black"

    readonly property color bg: lightAppearance ? "#f1f3f6" : (pureBlackAppearance ? "#000000" : "#0b0c10")
    readonly property color bgTop: lightAppearance ? "#ffffff" : (pureBlackAppearance ? "#080808" : "#12141a")
    readonly property color bgDeep: lightAppearance ? "#e5e9ef" : (pureBlackAppearance ? "#000000" : "#06070a")
    readonly property color surface: lightAppearance ? "#ffffff" : (pureBlackAppearance ? "#0c0c0c" : "#15171e")
    readonly property color surfaceRaised: lightAppearance ? "#f8f9fb" : (pureBlackAppearance ? "#151515" : "#1c1f28")
    readonly property color surfaceFocus: lightAppearance ? "#e6edf4" : (pureBlackAppearance ? "#242424" : "#252936")
    readonly property color surfaceGlass: lightAppearance ? "#f7f9fc" : (pureBlackAppearance ? "#101010" : "#1a1d26")

    // The RCAN identity colours remain unchanged in every appearance mode.
    readonly property color brandYellow: "#F4C400"
    readonly property color brandBlue: "#12BDF2"
    readonly property color brandRed: "#F02D3A"

    // Semantic colours adapt to the selected contrast mode.
    readonly property color accent: lightAppearance ? "#007da6" : brandBlue
    readonly property color accentSoft: lightAppearance ? "#d8f2fa" : (pureBlackAppearance ? "#073b4b" : "#07506A")
    readonly property color accentGlow: "#4012BDF2"
    readonly property color blue: brandBlue
    readonly property color blueSoft: lightAppearance ? "#dcecf4" : (pureBlackAppearance ? "#102c38" : "#123C50")
    readonly property color purple: "#8b5cf6"
    readonly property color purpleSoft: lightAppearance ? "#eee7ff" : "#4c1d95"
    readonly property color neutral: "#6b7280"
    readonly property color text: lightAppearance ? "#171b22" : "#f5f6f8"
    readonly property color textDim: lightAppearance ? "#515b69" : "#a0a4b0"
    readonly property color textFaint: lightAppearance ? "#687383" : "#737987"
    readonly property color ok: lightAppearance ? "#167a45" : "#3ddc84"
    readonly property color warn: lightAppearance ? "#8a6500" : brandYellow
    readonly property color danger: lightAppearance ? "#c52230" : brandRed
    readonly property color divider: lightAppearance ? "#d3dae3" : (pureBlackAppearance ? "#303030" : "#262a36")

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
