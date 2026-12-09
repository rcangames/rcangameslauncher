import QtQuick

// Performance overlay. Opens on top of a running game or the Hub.
// Shows only real measurements; unavailable sensors are marked "yok".
Item {
    id: overlay

    property Theme theme
    property var window

    property bool open: false
    visible: open
    focus: open

    onOpenChanged: if (open) forceActiveFocus()

    // Dim background.
    Rectangle {
        anchors.fill: parent
        color: "#cc000000"
    }

    Rectangle {
        anchors.centerIn: parent
        width: theme.px(720)
        height: theme.px(520)
        radius: theme.radius
        color: theme.surface
        border.color: theme.accent

        Column {
            anchors.fill: parent
            anchors.margins: theme.px(28)
            spacing: theme.px(12)

            Text {
                text: "Performans Merkezi"
                color: theme.text
                font.family: theme.fontFamily
                font.pixelSize: theme.titleSize
                font.bold: true
            }

            Text {
                text: "Kapatmak için M veya Esc"
                color: theme.textFaint
                font.family: theme.fontFamily
                font.pixelSize: theme.hintSize
            }

            Grid {
                width: parent.width
                columns: 2
                spacing: theme.px(12)

                Repeater {
                    model: [
                        { "k": "CPU", "v": (sysinfo.stats.cpuPercent !== undefined ? sysinfo.stats.cpuPercent : 0) + " %" },
                        { "k": "Bellek", "v": (sysinfo.stats.memUsedMb !== undefined ? sysinfo.stats.memUsedMb : 0) + " MB" },
                        { "k": "Sıcaklık", "v": sysinfo.stats.temperature !== undefined && sysinfo.stats.temperature >= 0 ? (sysinfo.stats.temperature + " °C") : "sensör yok" },
                        { "k": "GPU sürücüsü", "v": sysinfo.stats.gpuDriver !== undefined ? sysinfo.stats.gpuDriver : "yok" },
                        { "k": "Çekirdek", "v": sysinfo.stats.kernel !== undefined ? sysinfo.stats.kernel : "yok" },
                        { "k": "Oturum", "v": sysinfo.stats.sessionType !== undefined ? sysinfo.stats.sessionType : "yok" }
                    ]

                    delegate: Rectangle {
                        width: (parent.width - theme.px(12)) / 2
                        height: theme.px(64)
                        radius: theme.radiusSmall
                        color: theme.surfaceRaised
                        border.color: theme.divider

                        Row {
                            anchors.left: parent.left
                            anchors.leftMargin: theme.px(16)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: theme.px(12)

                            Text {
                                text: modelData.k
                                color: theme.textDim
                                font.family: theme.fontFamily
                                font.pixelSize: theme.smallSize
                            }
                            Text {
                                text: modelData.v
                                color: theme.text
                                font.family: theme.fontFamily
                                font.pixelSize: theme.bodySize
                                font.bold: true
                            }
                        }
                    }
                }
            }

            Text {
                text: "FPS, kare süresi, VRAM ve fan hızı: sensör erişimi henüz bağlanmadı. Yok olarak gösterilir."
                color: theme.warn
                font.family: theme.fontFamily
                font.pixelSize: theme.hintSize
                wrapMode: Text.WordWrap
                width: parent.width
            }
        }
    }

    Keys.onEscapePressed: overlay.open = false
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_M) {
            overlay.open = false
            event.accepted = true
        }
    }
}
