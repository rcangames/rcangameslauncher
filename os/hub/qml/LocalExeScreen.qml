import QtQuick

// Local Windows EXE manager. Files are deliberately restricted to
// ~/Games/RCAN and run under Wine inside the game bubblewrap profile.
Item {
    id: screen
    property Theme theme
    property var window
    property string gameName: ""
    property string gamePath: ""
    property string prefixName: "system"

    onVisibleChanged: if (visible) nameField.forceActiveFocus()

    Column {
        anchors.fill: parent
        spacing: theme.px(18)

        Column {
            spacing: theme.px(5)
            Text {
                text: "EXE Oyun Yöneticisi"
                color: theme.text
                font.family: theme.fontFamily
                font.pixelSize: theme.displaySize
                font.bold: true
            }
            Text {
                text: "Windows EXE dosyalarını güvenli oyun klasöründen ekle; Wine veya mevcut Proton prefix ile başlat."
                color: theme.textDim
                font.family: theme.fontFamily
                font.pixelSize: theme.smallSize
            }
        }

        Rectangle {
            width: parent.width
            height: theme.px(238)
            radius: theme.radius
            color: theme.surface
            border.color: theme.divider
            Column {
                anchors.fill: parent
                anchors.margins: theme.px(18)
                spacing: theme.px(10)
                TextInput {
                    id: nameField
                    width: parent.width
                    height: theme.px(38)
                    text: screen.gameName
                    onTextChanged: screen.gameName = text
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                    clip: true
                    Text {
                        anchors.fill: parent
                        text: "Oyun adı"
                        color: theme.textFaint
                        visible: !nameField.text && !nameField.activeFocus
                        verticalAlignment: Text.AlignVCenter
                        font: nameField.font
                    }
                }
                Rectangle { width: parent.width; height: 1; color: theme.divider }
                TextInput {
                    id: pathField
                    width: parent.width
                    height: theme.px(38)
                    text: screen.gamePath
                    onTextChanged: screen.gamePath = text
                    color: theme.text
                    font.family: theme.monoFamily
                    font.pixelSize: theme.hintSize
                    clip: true
                    Text {
                        anchors.fill: parent
                        text: "~/Games/RCAN/oyun.exe yolu"
                        color: theme.textFaint
                        visible: !pathField.text && !pathField.activeFocus
                        verticalAlignment: Text.AlignVCenter
                        font: pathField.font
                    }
                }
                TextInput {
                    id: prefixField
                    width: parent.width
                    height: theme.px(30)
                    text: screen.prefixName
                    onTextChanged: screen.prefixName = text
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.hintSize
                    clip: true
                    Text {
                        anchors.fill: parent
                        text: "Prefix: system veya Uyumluluk ekranındaki ad"
                        color: theme.textFaint
                        visible: !prefixField.text && !prefixField.activeFocus
                        verticalAlignment: Text.AlignVCenter
                        font: prefixField.font
                    }
                }
                Rectangle {
                    width: theme.px(190)
                    height: theme.px(42)
                    radius: theme.radiusSmall
                    property bool hovered: false
                    color: hovered ? theme.surfaceFocus : theme.brandBlue
                    border.width: hovered ? 2 : 0
                    border.color: theme.accent
                    Text {
                        anchors.centerIn: parent
                        text: "Oyunu ekle"
                        color: theme.bg
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                        font.bold: true
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: parent.hovered = true
                        onExited: parent.hovered = false
                        onClicked: {
                            hub.addLocalExeGame(screen.gameName, screen.gamePath, screen.prefixName)
                            screen.gameName = ""
                            screen.gamePath = ""
                            nameField.text = ""
                            pathField.text = ""
                            screen.prefixName = "system"
                            prefixField.text = "system"
                        }
                    }
                }
            }
        }

        Text {
            text: "Eklenen oyunlar · " + hub.localExeGames.length
            color: theme.textDim
            font.family: theme.fontFamily
            font.pixelSize: theme.smallSize
            font.bold: true
        }

        ListView {
            width: parent.width
            height: parent.height - theme.px(270)
            clip: true
            spacing: theme.px(8)
            model: hub.localExeGames
            delegate: Rectangle {
                required property var modelData
                width: ListView.view.width
                height: theme.px(78)
                radius: theme.radiusSmall
                color: theme.surfaceRaised
                border.color: theme.divider
                Row {
                    anchors.fill: parent
                    anchors.margins: theme.px(14)
                    spacing: theme.px(12)
                    Column {
                        width: parent.width - theme.px(230)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: theme.px(3)
                        Text {
                            text: modelData.name
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.smallSize
                            font.bold: true
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Text {
                            text: "Uyumluluk: " + (modelData.prefix || "system")
                            color: theme.brandYellow
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                        }
                        Text {
                            text: modelData.path
                            color: theme.textFaint
                            font.family: theme.monoFamily
                            font.pixelSize: theme.hintSize
                            elide: Text.ElideMiddle
                            width: parent.width
                        }
                    }
                    Rectangle {
                        width: theme.px(92); height: theme.px(44)
                        anchors.verticalCenter: parent.verticalCenter
                        radius: theme.radiusSmall
                        property bool hovered: false
                        color: hovered ? theme.surfaceFocus : theme.brandBlue
                        border.width: hovered ? 2 : 0
                        border.color: theme.accent
                        Text { anchors.centerIn: parent; text: "Başlat"; color: hovered ? theme.text : theme.bg; font.bold: true; font.pixelSize: theme.hintSize }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: parent.hovered = true
                            onExited: parent.hovered = false
                            onClicked: hub.launchLocalExeGame(modelData.id)
                        }
                    }
                    Rectangle {
                        width: theme.px(92); height: theme.px(44)
                        anchors.verticalCenter: parent.verticalCenter
                        radius: theme.radiusSmall
                        property bool hovered: false
                        color: hovered ? theme.surfaceRaised : theme.surfaceFocus
                        border.width: hovered ? 2 : 0
                        border.color: theme.danger
                        Text { anchors.centerIn: parent; text: "Kaldır"; color: theme.danger; font.pixelSize: theme.hintSize }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: parent.hovered = true
                            onExited: parent.hovered = false
                            onClicked: hub.removeLocalExeGame(modelData.id)
                        }
                    }
                }
            }
        }
    }
    Keys.onEscapePressed: window.goBack()
}
