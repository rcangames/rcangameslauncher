import QtQuick

// RCAN Browser launcher surface. The actual browser is Chromium in a separate
// gamescope child session; Chromium provides tabs, address bar, bookmarks,
// history, downloads and its maintained web-security implementation.
Item {
    id: screen
    property Theme theme
    property var window
    property string address: "https://www.google.com"

    function openAddress() {
        if (address.trim().length === 0) {
            window.showToast("Bir web adresi girin", true)
            return
        }
        hub.launchBrowser(address)
    }

    onVisibleChanged: if (visible) addressField.forceActiveFocus()

    Column {
        anchors.fill: parent
        spacing: theme.px(22)

        Column {
            spacing: theme.px(6)
            Text {
                text: "RCAN Browser"
                color: theme.text
                font.family: theme.fontFamily
                font.pixelSize: theme.displaySize
                font.bold: true
            }
            Text {
                text: "Web'e güvenli ve tam ekran erişim"
                color: theme.textDim
                font.family: theme.fontFamily
                font.pixelSize: theme.smallSize
            }
        }

        Rectangle {
            width: parent.width
            height: theme.px(76)
            radius: theme.radius
            color: theme.surface
            border.width: addressField.activeFocus ? 2 : 1
            border.color: addressField.activeFocus ? theme.brandBlue : theme.divider

            TextInput {
                id: addressField
                anchors.left: parent.left
                anchors.leftMargin: theme.px(24)
                anchors.right: openButton.left
                anchors.rightMargin: theme.px(16)
                anchors.verticalCenter: parent.verticalCenter
                text: screen.address
                onTextChanged: screen.address = text
                color: theme.text
                selectionColor: theme.brandBlue
                selectedTextColor: "#071018"
                font.family: theme.fontFamily
                font.pixelSize: theme.bodySize
                clip: true
                Keys.onReturnPressed: screen.openAddress()
                Keys.onEnterPressed: screen.openAddress()
            }

            Rectangle {
                id: openButton
                anchors.right: parent.right
                anchors.rightMargin: theme.px(10)
                anchors.verticalCenter: parent.verticalCenter
                width: theme.px(150)
                height: theme.px(54)
                radius: theme.radiusSmall
                property bool hovered: false
                color: hovered ? theme.surfaceFocus : theme.brandBlue
                border.width: hovered ? 2 : 0
                border.color: theme.accent
                Text {
                    anchors.centerIn: parent
                    text: "Aç"
                    color: hovered ? theme.text : theme.bg
                    font.family: theme.fontFamily
                    font.pixelSize: theme.bodySize
                    font.bold: true
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: openButton.hovered = true
                    onExited: openButton.hovered = false
                    onClicked: screen.openAddress()
                }
            }
        }

        Text {
            text: "Hızlı erişim"
            color: theme.textDim
            font.family: theme.fontFamily
            font.pixelSize: theme.smallSize
            font.bold: true
        }

        Grid {
            columns: 3
            spacing: theme.px(14)
            Repeater {
                model: [
                    { title: "Steam", url: "https://store.steampowered.com" },
                    { title: "Epic Games", url: "https://store.epicgames.com" },
                    { title: "GOG", url: "https://www.gog.com" },
                    { title: "Xbox Cloud", url: "https://www.xbox.com/play" },
                    { title: "GitHub", url: "https://github.com" },
                    { title: "YouTube", url: "https://www.youtube.com" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    property bool hovered: false
                    width: theme.px(250)
                    height: theme.px(92)
                    radius: theme.radius
                    color: hovered ? theme.surfaceFocus : theme.surfaceRaised
                    border.width: hovered ? 2 : 1
                    border.color: hovered ? theme.accent : theme.divider
                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: theme.px(20)
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.title
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.bodySize
                        font.bold: true
                    }
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: theme.px(18)
                        anchors.verticalCenter: parent.verticalCenter
                        width: theme.px(9)
                        height: theme.px(9)
                        radius: width / 2
                        color: theme.brandYellow
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: parent.hovered = true
                        onExited: parent.hovered = false
                        onClicked: {
                            screen.address = modelData.url
                            addressField.text = modelData.url
                            screen.openAddress()
                        }
                    }
                }
            }
        }

        Rectangle {
            width: parent.width
            height: theme.px(108)
            radius: theme.radius
            color: theme.surface
            border.color: theme.divider
            Column {
                anchors.left: parent.left
                anchors.leftMargin: theme.px(22)
                anchors.verticalCenter: parent.verticalCenter
                spacing: theme.px(6)
                Text {
                    text: "Tarayıcı özellikleri"
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                    font.bold: true
                }
                Text {
                    text: "Sekmeler, yer imleri, geçmiş ve indirmeler Chromium'un yerel arayüzünde yönetilir."
                    color: theme.textDim
                    font.family: theme.fontFamily
                    font.pixelSize: theme.hintSize
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    Keys.onEscapePressed: window.goBack()
}
