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
                        width: theme.px(180)
                        height: theme.px(40)
                        radius: theme.radiusSmall
                        color: screen.mode === modelData.id ? theme.accentSoft : theme.surface
                        border.color: screen.mode === modelData.id ? theme.accent : theme.divider

                        Text {
                            anchors.centerIn: parent
                            text: modelData.label
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.smallSize
                        }

                        MouseArea {
                            anchors.fill: parent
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
                              ? "Game Pass Ultimate ve desteklenen bölge gerekir. Bağlantı durumu RCAN üzerinden izlenir."
                              : "Aynı ağda Xbox konsolu gerekir. Kontrolcü ve ses desteği istemciye bağlıdır."
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                        wrapMode: Text.WordWrap
                        width: parent.width - theme.px(56)
                    }
                    Text {
                        text: "Microsoft'un resmi uygulaması değildir; açık kaynak istemci kullanılır."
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
                color: theme.accent
                Text {
                    anchors.centerIn: parent
                    text: "Başlat"
                    color: "#ffffff"
                    font.family: theme.fontFamily
                    font.pixelSize: theme.bodySize
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        if (screen.mode === "cloud")
                            hub.launchStore("chromium-xcloud")
                        else
                            window.showToast("Remote Play istemcisi bu sürümde henüz entegre değil", true)
                    }
                }
            }
        }

        Keys.onEscapePressed: window.goBack()
    }
}
