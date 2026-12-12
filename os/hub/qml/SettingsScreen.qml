import QtQuick

// Display and cursor appearance settings.
//
// The Hub does not write /etc/rcan/session.conf. It changes local selections
// and asks rcan-helper to persist them; the helper validates the same allow
// lists again and only then writes the file as root.
Item {
    id: screen

    property Theme theme
    property var window

    property int resIndex: 0
    property int refreshIndex: 0
    property int scalerIndex: 0
    property int cursorIndex: 0
    property int cursorSizeIndex: 0
    property int appearanceIndex: 0
    property bool vrr: true
    property bool hdr: false

    readonly property var resolutions: [
        [0, 0, "Otomatik (ekran)"],
        [1280, 720, "1280 × 720"],
        [1920, 1080, "1920 × 1080"],
        [2560, 1440, "2560 × 1440"],
        [3840, 2160, "3840 × 2160"]
    ]
    readonly property var refreshes: [0, 60, 120, 144, 165, 240]
    readonly property var scalers: ["fsr", "nis", "integer", "stretch", "none"]
    readonly property var cursorThemes: ["RCAN-Cyan", "RCAN-Red", "RCAN-Yellow"]
    readonly property var cursorThemeLabels: ["Deniz mavisi", "Kırmızı", "Sarı"]
    readonly property var cursorSizes: [32, 48, 64]
    readonly property var appearances: ["rcan", "black", "white"]
    readonly property var appearanceLabels: ["RCAN koyu", "Tam siyah", "Beyaz"]

    ListModel { id: rows }

    function syncFromBackend() {
        const width = rcanSettings.displayWidth
        const height = rcanSettings.displayHeight
        for (let i = 0; i < resolutions.length; ++i) {
            if (resolutions[i][0] === width && resolutions[i][1] === height) {
                resIndex = i
                break
            }
        }

        const refresh = rcanSettings.refreshRate
        for (let r = 0; r < refreshes.length; ++r) {
            if (refreshes[r] === refresh) {
                refreshIndex = r
                break
            }
        }

        scalerIndex = Math.max(0, scalers.indexOf(rcanSettings.scaler))
        cursorIndex = Math.max(0, cursorThemes.indexOf(rcanSettings.cursorTheme))
        cursorSizeIndex = Math.max(0, cursorSizes.indexOf(rcanSettings.cursorSize))
        appearanceIndex = Math.max(0, appearances.indexOf(rcanSettings.appearance))
        theme.appearance = appearances[appearanceIndex]
        vrr = rcanSettings.adaptiveSync
        hdr = rcanSettings.hdr
        rebuild()
    }

    function rebuild() {
        const current = rows.count > 0 ? list.currentIndex : 0
        rows.clear()
        rows.append({ "kind": "value", "label": "Çözünürlük", "value": resolutions[resIndex][2] })
        rows.append({ "kind": "value", "label": "Yenileme hızı", "value": refreshes[refreshIndex] === 0 ? "Ekran varsayılanı" : (refreshes[refreshIndex] + " Hz") })
        rows.append({ "kind": "value", "label": "Değişken yenileme (VRR)", "value": vrr ? "Açık" : "Kapalı" })
        rows.append({ "kind": "value", "label": "HDR", "value": hdr ? "Açık" : "Kapalı" })
        rows.append({ "kind": "value", "label": "Ölçekleyici", "value": scalers[scalerIndex].toUpperCase() })
        rows.append({ "kind": "value", "label": "Fare imleci rengi", "value": cursorThemeLabels[cursorIndex] })
        rows.append({ "kind": "value", "label": "Fare imleci boyutu", "value": cursorSizes[cursorSizeIndex] + " px" })
        rows.append({ "kind": "value", "label": "Görünüm", "value": appearanceLabels[appearanceIndex] })
        rows.append({ "kind": "action", "label": "Kaydet ve uygula", "value": "" })
        rows.append({ "kind": "action", "label": "Oturumu yeniden başlat", "value": "" })
        list.currentIndex = Math.min(current, rows.count - 1)
    }

    function adjust(delta) {
        if (list.currentIndex === 0) {
            resIndex = (resIndex + delta + resolutions.length) % resolutions.length
        } else if (list.currentIndex === 1) {
            refreshIndex = (refreshIndex + delta + refreshes.length) % refreshes.length
        } else if (list.currentIndex === 2) {
            vrr = !vrr
        } else if (list.currentIndex === 3) {
            hdr = !hdr
        } else if (list.currentIndex === 4) {
            scalerIndex = (scalerIndex + delta + scalers.length) % scalers.length
        } else if (list.currentIndex === 5) {
            cursorIndex = (cursorIndex + delta + cursorThemes.length) % cursorThemes.length
        } else if (list.currentIndex === 6) {
            cursorSizeIndex = (cursorSizeIndex + delta + cursorSizes.length) % cursorSizes.length
        } else if (list.currentIndex === 7) {
            appearanceIndex = (appearanceIndex + delta + appearances.length) % appearances.length
            theme.appearance = appearances[appearanceIndex]
        } else {
            return
        }
        rebuild()
    }

    function activateCurrent() {
        if (list.currentIndex === 8) {
            rcanSettings.apply(resolutions[resIndex][0], resolutions[resIndex][1],
                               refreshes[refreshIndex], vrr, hdr, scalers[scalerIndex],
                               cursorThemes[cursorIndex], appearances[appearanceIndex],
                               cursorSizes[cursorSizeIndex])
        } else if (list.currentIndex === 9) {
            rcanSettings.restartSession()
        }
    }

    Connections {
        target: rcanSettings
        function onSettingsChanged() { screen.syncFromBackend() }
    }

    Component.onCompleted: syncFromBackend()
    onVisibleChanged: if (visible) list.forceActiveFocus()

    Item {
        anchors.fill: parent
        focus: visible

        Column {
            anchors.fill: parent
            spacing: theme.px(18)

            Item {
                width: parent.width
                height: theme.px(96)

                Column {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    spacing: theme.px(4)

                    Text {
                        text: "Ayarlar"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.displaySize
                        font.bold: true
                    }
                    Text {
                        text: "Görüntü, görünüm ve fare imleci ayarları"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                    }
                }
            }

            Rectangle {
                id: notice
                width: parent.width
                height: theme.px(64)
                radius: theme.radiusSmall
                color: theme.surface
                border.color: rcanSettings.restartRequired ? theme.warn : theme.divider
                visible: rcanSettings.restartRequired || rcanSettings.message.length > 0

                Text {
                    anchors.left: parent.left
                    anchors.leftMargin: theme.px(20)
                    anchors.verticalCenter: parent.verticalCenter
                    text: rcanSettings.restartRequired
                          ? "Değişiklikler kaydedildi. Uygulamak için oturumu yeniden başlatın."
                          : rcanSettings.message
                    color: rcanSettings.restartRequired ? theme.warn : theme.textDim
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                }
            }

            ListView {
                id: list
                width: parent.width
                height: parent.height - theme.px(96)
                        - (notice.visible ? theme.px(64) + theme.px(36) : theme.px(18))
                clip: true
                model: rows
                spacing: theme.px(8)
                focus: visible
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    width: list.width
                    height: theme.px(72)
                    radius: theme.radiusSmall
                    color: ListView.isCurrentItem ? theme.surfaceFocus : theme.surface
                    border.width: ListView.isCurrentItem ? 2 : 1
                    border.color: ListView.isCurrentItem ? theme.accent : theme.divider

                    MouseArea {
                        anchors.fill: parent
                        z: 1
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: list.currentIndex = index
                        onClicked: {
                            list.currentIndex = index
                            if (model.kind === "action")
                                screen.activateCurrent()
                            else
                                screen.adjust(1)
                        }
                    }

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: theme.px(22)
                        anchors.verticalCenter: parent.verticalCenter
                        text: model.label
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.bodySize
                        font.bold: model.kind === "action"
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.rightMargin: theme.px(22)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: theme.px(10)

                        Text {
                            text: model.kind === "action" ? "" : "◀  " + model.value + "  ▶"
                            color: ListView.isCurrentItem ? theme.accent : theme.textDim
                            font.family: theme.fontFamily
                            font.pixelSize: theme.bodySize
                        }

                        Rectangle {
                            width: theme.px(14)
                            height: width
                            radius: width / 2
                            visible: model.label === "Fare imleci rengi"
                            color: screen.cursorIndex === 0 ? theme.brandBlue
                                 : (screen.cursorIndex === 1 ? theme.brandRed : theme.brandYellow)
                            border.color: theme.text
                            border.width: theme.px(1)
                        }
                    }
                }

                Keys.onLeftPressed: screen.adjust(-1)
                Keys.onRightPressed: screen.adjust(1)
                Keys.onReturnPressed: screen.activateCurrent()
                Keys.onEnterPressed: screen.activateCurrent()
                Keys.onEscapePressed: window.goBack()
            }
        }
    }
}
