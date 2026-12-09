import QtQuick

// Always-visible control legend. The text is literal: these are the only
// inputs the Hub accepts, and they are what the gamepad is mapped to.
Item {
    id: bar

    property Theme theme
    property string extraHint: ""

    implicitHeight: theme ? theme.px(52) : 52

    Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: bar.theme ? bar.theme.px(28) : 28

        Repeater {
            model: [
                { "key": "A", "label": "Seç" },
                { "key": "B", "label": "Geri" },
                { "key": "◀ ▶", "label": "Gezin" },
                { "key": "LB RB", "label": "Sekme" },
                { "key": "Start", "label": "Güç" }
            ]

            delegate: Row {
                spacing: bar.theme ? bar.theme.px(8) : 8

                Rectangle {
                    radius: bar.theme ? bar.theme.radiusSmall : 10
                    color: bar.theme ? bar.theme.surfaceRaised : "#1b1b24"
                    // Two-glyph keys ("◀ ▶") need room for both glyphs; a fixed
                    // width clips them into one block.
                    width: Math.max(bar.theme ? bar.theme.px(52) : 52,
                                    keyLabel.implicitWidth + (bar.theme ? bar.theme.px(20) : 20))
                    height: bar.theme ? bar.theme.px(30) : 30
                    border.color: bar.theme ? bar.theme.divider : "#2a2a35"

                    Text {
                        id: keyLabel
                        anchors.centerIn: parent
                        text: modelData.key
                        color: bar.theme ? bar.theme.text : "#f4f4f7"
                        font.family: bar.theme ? bar.theme.fontFamily : "Noto Sans"
                        font.pixelSize: bar.theme ? bar.theme.px(14) : 14
                        font.bold: true
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.label
                    color: bar.theme ? bar.theme.textDim : "#9c9caa"
                    font.family: bar.theme ? bar.theme.fontFamily : "Noto Sans"
                    font.pixelSize: bar.theme ? bar.theme.px(16) : 16
                }
            }
        }
    }

    Text {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: bar.extraHint
        color: bar.theme ? bar.theme.textFaint : "#63636f"
        font.family: bar.theme ? bar.theme.fontFamily : "Noto Sans"
        font.pixelSize: bar.theme ? bar.theme.px(16) : 16
    }
}
