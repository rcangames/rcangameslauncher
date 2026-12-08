import QtQuick

// Read-only system facts. Everything is sampled from /proc and /sys by
// SystemInfo; nothing here is estimated or invented.
Item {
    id: screen

    property Theme theme
    property var window

    readonly property var rows: {
        const stats = sysinfo.stats
        return [
            { "label": "CPU kullanımı", "value": (stats.cpuPercent !== undefined ? stats.cpuPercent : 0) + " %" },
            { "label": "Bellek", "value": (stats.memUsedMb !== undefined ? stats.memUsedMb : 0) + " / "
                                                + (stats.memTotalMb !== undefined ? stats.memTotalMb : 0) + " MB" },
            { "label": "Sıcaklık", "value": stats.temperature !== undefined && stats.temperature >= 0
                                                ? (stats.temperature + " °C") : "sensör yok" },
            { "label": "GPU sürücüsü", "value": stats.gpuDriver !== undefined ? stats.gpuDriver : "-" },
            { "label": "Çekirdek", "value": stats.kernel !== undefined ? stats.kernel : "-" },
            { "label": "Kontrolcü", "value": (stats.controllers !== undefined ? stats.controllers : 0) + " adet" },
            { "label": "Oturum", "value": stats.sessionType !== undefined ? stats.sessionType : "-" },
            { "label": "Güvenlik", "value": stats.security !== undefined ? stats.security : "-" },
            { "label": "Çalışma süresi", "value": stats.uptime !== undefined ? stats.uptime : "-" }
        ]
    }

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
                        text: "Performans"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.displaySize
                        font.bold: true
                    }
                    Text {
                        text: "Sistem durumu, 2 saniyede bir yenilenir"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                    }
                }
            }

            Grid {
                width: parent.width
                columns: 3
                spacing: theme.px(16)

                Repeater {
                    model: screen.rows

                    delegate: Rectangle {
                        width: (parent.width - theme.px(32)) / 3
                        height: theme.px(130)
                        radius: theme.radius
                        color: theme.surface
                        border.color: theme.divider

                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: theme.px(22)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: theme.px(8)

                            Text {
                                text: modelData.label
                                color: theme.textDim
                                font.family: theme.fontFamily
                                font.pixelSize: theme.hintSize
                            }
                            Text {
                                text: modelData.value
                                color: theme.text
                                font.family: theme.fontFamily
                                font.pixelSize: theme.headingSize
                                font.bold: true
                                elide: Text.ElideRight
                                width: parent.parent.width - theme.px(44)
                            }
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
                    anchors.leftMargin: theme.px(22)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: theme.px(6)

                    Text {
                        text: "Boşta bellek hedefi 1.5–2.5 GB"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }
                    Text {
                        text: sysinfo.stats.hubVersion !== undefined
                              ? ("Hub " + sysinfo.stats.hubVersion + " · sessions/settings Module 3")
                              : ""
                        color: theme.textFaint
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }
                }
            }
        }

        Keys.onEscapePressed: window.goBack()
    }
}
