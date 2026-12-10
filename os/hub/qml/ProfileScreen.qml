import QtQuick

Item {
    id: screen

    property Theme theme
    property var window

    property string displayName: "Oyuncu"
    property string avatarGlyph: "O"
    property string themePref: "dark"

    onVisibleChanged: if (visible) root.forceActiveFocus()

    Item {
        id: root
        anchors.fill: parent
        focus: visible

        Column {
            anchors.fill: parent
            spacing: theme.px(20)

            Item {
                width: parent.width
                height: theme.px(96)

                Column {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    spacing: theme.px(4)

                    Text {
                        text: "Profil"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.displaySize
                        font.bold: true
                    }
                    Text {
                        text: "RCAN kullanıcı profili (hafif, root gerektirmez)"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: theme.px(160)
                radius: theme.radius
                color: theme.surface
                border.color: theme.divider

                Row {
                    anchors.left: parent.left
                    anchors.leftMargin: theme.px(28)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: theme.px(24)

                    Rectangle {
                        width: theme.px(96)
                        height: theme.px(96)
                        radius: theme.px(48)
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: theme.brandBlue }
                            GradientStop { position: 0.52; color: theme.brandYellow }
                            GradientStop { position: 1.0; color: theme.brandRed }
                        }
                        border.width: theme.px(2)
                        border.color: theme.text
                        Text {
                            anchors.centerIn: parent
                            text: screen.avatarGlyph
                            color: "#ffffff"
                            font.family: theme.fontFamily
                            font.pixelSize: theme.px(40)
                            font.bold: true
                        }
                    }

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: theme.px(6)

                        Text {
                            text: screen.displayName
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.titleSize
                            font.bold: true
                        }
                        Text {
                            text: "Tema: " + screen.themePref
                            color: theme.textDim
                            font.family: theme.fontFamily
                            font.pixelSize: theme.smallSize
                        }
                        Text {
                            text: "Kalıcı kayıt: henüz bağlı değil (kullanıcı alanında saklanacak)"
                            color: theme.warn
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: theme.px(96)
                radius: theme.radius
                color: theme.surface
                border.color: theme.divider

                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: theme.px(28)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: theme.px(6)

                    Text {
                        text: "Son oynananlar"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.bodySize
                        font.bold: true
                    }
                    Text {
                        text: "Henüz kayıt yok."
                        color: theme.textFaint
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                    }
                }
            }
        }

        Keys.onEscapePressed: window.goBack()
    }
}
