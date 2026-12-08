import QtQuick

// Power menu. Each entry maps to one logind method that polkit allows for the
// player; entries the system reports as unavailable are shown as disabled
// instead of failing silently.
Item {
    id: overlay

    property Theme theme
    property var window

    property int cursor: 0

    readonly property var actions: {
        const caps = power.capabilities
        return [
            { "id": "powerOff", "label": "Kapat", "detail": "Bilgisayarı kapat",
              "enabled": caps.powerOff === true },
            { "id": "reboot", "label": "Yeniden başlat", "detail": "Sistemi yeniden başlat",
              "enabled": caps.reboot === true },
            { "id": "suspend", "label": "Askıya al", "detail": "Uyku moduna geç",
              "enabled": caps.suspend === true },
            { "id": "cancel", "label": "Vazgeç", "detail": "Hub'a dön", "enabled": true }
        ]
    }

    function run(index) {
        if (index < 0 || index >= actions.length)
            return
        const action = actions[index]
        if (!action.enabled)
            return

        if (action.id === "powerOff")
            power.powerOff()
        else if (action.id === "reboot")
            power.reboot()
        else if (action.id === "suspend")
            power.suspend()
        else
            window.powerOpen = false
    }

    visible: false
    onVisibleChanged: if (visible) forceActiveFocus()

    // Dim everything behind the menu.
    Rectangle {
        anchors.fill: parent
        color: "#d9000000"
    }

    Rectangle {
        anchors.centerIn: parent
        width: theme.px(880)
        height: theme.px(560)
        radius: theme.radius
        color: theme.surface
        border.width: 2
        border.color: theme.accent

        Column {
            anchors.fill: parent
            anchors.margins: theme.px(40)
            spacing: theme.px(18)

            Text {
                text: "Güç"
                color: theme.text
                font.family: theme.fontFamily
                font.pixelSize: theme.titleSize
                font.bold: true
            }

            Text {
                text: power.lastError.length > 0 ? power.lastError : "Bir işlem seç"
                color: power.lastError.length > 0 ? theme.danger : theme.textDim
                font.family: theme.fontFamily
                font.pixelSize: theme.hintSize
                width: parent.width
                wrapMode: Text.WordWrap
            }

            Repeater {
                model: overlay.actions

                delegate: Rectangle {
                    required property int index
                    required property var modelData

                    width: parent.width
                    height: theme.px(84)
                    radius: theme.radiusSmall
                    color: overlay.cursor === index ? theme.surfaceFocus : theme.surfaceRaised
                    border.width: overlay.cursor === index ? 2 : 1
                    border.color: overlay.cursor === index ? theme.accent : theme.divider
                    opacity: modelData.enabled ? 1.0 : 0.4

                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: theme.px(24)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: theme.px(4)

                        Text {
                            text: modelData.label
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.bodySize
                            font.bold: true
                        }
                        Text {
                            text: modelData.enabled ? modelData.detail : "Bu sistemde kullanılamıyor"
                            color: theme.textDim
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            overlay.cursor = index
                            overlay.run(index)
                        }
                    }
                }
            }
        }
    }

    Keys.onUpPressed: cursor = (cursor + actions.length - 1) % actions.length
    Keys.onDownPressed: cursor = (cursor + 1) % actions.length
    Keys.onReturnPressed: run(cursor)
    Keys.onEnterPressed: run(cursor)
    Keys.onEscapePressed: window.powerOpen = false
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_M) {
            window.powerOpen = false
            event.accepted = true
        }
    }
}
