import QtQuick

Item {
    id: screen

    property Theme theme
    property var window

    property string mode: "cloud" // cloud | remote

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
                        text: "Xbox"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.displaySize
                        font.bold: true
                    }
                    Text {
                        text: "Cloud Gaming ve konsoldan Remote Play"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                    }
                }
            }

            Row {
                spacing: theme.px(12)

                Repeater {
                    model: [
                        { "id": "cloud", "label": "Cloud Gaming" },
                        { "id": "remote", "label": "Remote Play" }
                    ]

                    delegate: Rectangle {
                        required property var modelData
                        property bool hovered: false
                        width: theme.px(180)
                        height: theme.px(40)
                        radius: theme.radiusSmall
                        color: screen.mode === modelData.id || hovered ? theme.accentSoft : theme.surface
                        border.color: screen.mode === modelData.id || hovered ? theme.accent : theme.divider

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.smallSize
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: parent.hovered = true
                            onExited: parent.hovered = false
                            onClicked: screen.mode = modelData.id
                        }
                    }
                }
            }

            Rectangle {
                width: parent.width
                height: theme.px(220)
                radius: theme.radius
                color: theme.surface
                border.color: theme.divider

                Column {
                    anchors.left: parent.left
                    anchors.leftMargin: theme.px(28)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: theme.px(8)

                    Text {
                        text: screen.mode === "cloud"
                              ? "Xbox Cloud Gaming (tarayıcı tabanlı)"
                              : "Xbox konsolundan Remote Play"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.bodySize
                        font.bold: true
                    }
                    Text {
                        text: screen.mode === "cloud"
                              ? "Game Pass Ultimate ve desteklenen bölge gerekir. Microsoft hesabınız Chromium penceresinde açılır; RCAN oturum durumunu doğrulamaz."
                              : "Remote Play bu sürümde entegre değil. Konsol keşfi ve oyun akışı henüz kullanılamaz."
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                        wrapMode: Text.WordWrap
                        width: parent.width - theme.px(56)
                    }
                    Text {
                        text: screen.mode === "cloud"
                              ? "RCAN, xCloud'u Chromium üzerinden açar; Microsoft'un resmi masaüstü uygulaması değildir."
                              : "Bu seçenek arayüz taslağıdır; henüz çalışan bir Remote Play istemcisi içermez."
                        color: theme.warn
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }
                }
            }

            // Launch button
            Rectangle {
                width: theme.px(260)
                height: theme.px(52)
                radius: theme.radiusSmall
                color: screen.mode === "cloud" ? theme.accent : theme.surfaceRaised
                opacity: screen.mode === "cloud" ? 1.0 : 0.65
                Text {
                    anchors.centerIn: parent
                    text: screen.mode === "cloud" ? "Tarayıcıda Aç" : "Henüz Kullanılamıyor"
                    color: "#ffffff"
                    font.family: theme.fontFamily
                    font.pixelSize: theme.bodySize
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: screen.mode === "cloud"
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: hub.launchStore("chromium-xcloud")
                }
            }
        }

        Keys.onEscapePressed: window.goBack()
    }
}
