import QtQuick

// Platform selection (Module 4).
//
// The carousel scrolls horizontally and stops at both ends: there is no wrap
// around, and the order is the fixed order of HubController::descriptors().
// Left/Right move one platform, A opens the selected one, B leaves the screen.
Item {
    id: screen

    property Theme theme
    property var window

    readonly property int count: hub.stores.length

    function move(delta) {
        const next = view.currentIndex + delta
        if (next < 0 || next >= view.count)
            return
        view.currentIndex = next
    }

    function open(index) {
        if (index < 0 || index >= hub.stores.length)
            return
        const store = hub.stores[index]
        if (!store.available) {
            window.showToast(store.title + " bu yapıda kurulu değil", true)
            return
        }
        hub.launchStore(store.id)
    }

    onVisibleChanged: if (visible) view.forceActiveFocus()

    Column {
        anchors.fill: parent
        spacing: theme.px(14)

        Item {
            width: parent.width
            height: theme.px(96)

            Column {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                spacing: theme.px(4)

                Row {
                    spacing: theme.px(7)
                    Text { text: "RCAN"; color: theme.text; font.family: theme.fontFamily; font.pixelSize: theme.hintSize; font.bold: true; font.letterSpacing: theme.px(1) }
                    Text { text: "GAMES"; color: theme.brandBlue; font.family: theme.fontFamily; font.pixelSize: theme.hintSize; font.bold: true; font.letterSpacing: theme.px(1) }
                    Text { text: "/"; color: theme.textFaint; font.family: theme.fontFamily; font.pixelSize: theme.hintSize }
                    Text { text: "OYUN MERKEZİ"; color: theme.brandYellow; font.family: theme.fontFamily; font.pixelSize: theme.hintSize; font.bold: true; font.letterSpacing: theme.px(1) }
                }

                Text {
                    text: "Platformlar"
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.displaySize
                    font.bold: true
                }

                Text {
                    text: "Bir platform seç · A ile aç"
                    color: theme.textDim
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                }
            }
        }

        Item {
            width: parent.width
            height: parent.height - theme.px(96) - theme.px(14) - theme.px(28)

            ListView {
                id: view
                anchors.fill: parent
                orientation: ListView.Horizontal
                clip: true
                spacing: theme.px(24)
                model: hub.stores
                currentIndex: 0
                focus: visible
                boundsBehavior: Flickable.StopAtBounds
                snapMode: ListView.SnapOneItem
                highlightMoveDuration: 220
                highlightRangeMode: ListView.ApplyRange
                preferredHighlightBegin: width / 2 - cellWidth / 2
                preferredHighlightEnd: width / 2 + cellWidth / 2
                highlightFollowsCurrentItem: true

                readonly property real cellWidth: Math.min(width * 0.62, theme.px(760))

                delegate: Item {
                    id: card

                    required property int index
                    required property var modelData

                    width: view.cellWidth
                    height: view.height
                    scale: view.currentIndex === index ? 1.0 : 0.94
                    opacity: view.currentIndex === index ? 1.0 : 0.55

                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 180 } }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width
                        height: Math.min(parent.height, theme.px(430))
                        radius: theme.radius
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: view.currentIndex === index ? theme.surfaceFocus : theme.surface }
                            GradientStop { position: 1.0; color: theme.bgDeep }
                        }
                        border.width: view.currentIndex === index ? 3 : 1
                        border.color: view.currentIndex === index ? theme.accent : theme.divider

                        Rectangle {
                            anchors.left: parent.left
                            anchors.top: parent.top
                            anchors.bottom: parent.bottom
                            width: theme.px(5)
                            radius: theme.radius
                            color: modelData.brandColor
                            opacity: view.currentIndex === index ? 1.0 : 0.45
                        }

                        Column {
                            anchors.fill: parent
                            anchors.margins: theme.px(34)
                            spacing: theme.px(16)

                            Row {
                                spacing: theme.px(20)

                                // Real logo file when the build ships one in
                                // /usr/local/share/rcan/logos; otherwise the
                                // two-letter monogram stays readable.
                                Item {
                                    width: theme.px(96)
                                    height: theme.px(96)

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: theme.radiusSmall
                                        color: Qt.rgba(1, 1, 1, 0.06)
                                    }

                                    Image {
                                        id: logo
                                        anchors.fill: parent
                                        anchors.margins: theme.px(14)
                                        source: modelData.logoFile
                                                ? ("file:///usr/local/share/rcan/logos/" + modelData.logoFile)
                                                : ""
                                        fillMode: Image.PreserveAspectFit
                                        visible: status === Image.Ready
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        visible: logo.status !== Image.Ready
                                        text: modelData.glyph
                                        color: modelData.brandColor
                                        font.family: theme.fontFamily
                                        font.pixelSize: theme.px(34)
                                        font.bold: true
                                    }
                                }

                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: theme.px(6)

                                    Text {
                                        text: modelData.title
                                        color: theme.text
                                        font.family: theme.fontFamily
                                        font.pixelSize: theme.titleSize
                                        font.bold: true
                                    }
                                    Text {
                                        text: modelData.subtitle
                                        color: theme.textDim
                                        font.family: theme.fontFamily
                                        font.pixelSize: theme.smallSize
                                    }
                                }
                            }

                            Row {
                                spacing: theme.px(8)

                                Rectangle {
                                    width: theme.px(10)
                                    height: width
                                    radius: width / 2
                                    color: modelData.available ? theme.ok : theme.warn
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    text: modelData.available ? "HAZIR" : "KURULU DEĞİL"
                                    color: modelData.available ? theme.ok : theme.warn
                                    font.family: theme.fontFamily
                                    font.pixelSize: theme.hintSize
                                    font.bold: true
                                    font.letterSpacing: theme.px(1)
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: theme.divider
                            }

                            Text {
                                text: modelData.kind === "cloud"
                                      ? "Xbox Cloud Gaming tarayıcıda çalışır. Game Pass Ultimate aboneliği ve desteklenen bir bölge gerekir."
                                      : (modelData.available
                                         ? "Kurulu. Oyunlar kendi mağaza istemcisinde listelenir."
                                         : "Bu yapıda kurulu değil.")
                                color: modelData.available ? theme.textDim : theme.warn
                                font.family: theme.fontFamily
                                font.pixelSize: theme.smallSize
                                wrapMode: Text.WordWrap
                                width: parent.width
                            }

                            Text {
                                width: parent.width
                                text: modelData.title === "Epic Games" || modelData.title === "GOG"
                                      ? "Heroic kurulu değilse Uyumluluk ekranından kur."
                                      : ""
                                color: theme.textFaint
                                font.family: theme.fontFamily
                                font.pixelSize: theme.hintSize
                                wrapMode: Text.WordWrap
                                visible: text.length > 0
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: view.currentIndex = card.index
                        onClicked: {
                            if (view.currentIndex !== card.index)
                                view.currentIndex = card.index
                            else
                                screen.open(card.index)
                        }
                    }
                }

                Keys.onLeftPressed: screen.move(-1)
                Keys.onRightPressed: screen.move(1)
                Keys.onReturnPressed: screen.open(currentIndex)
                Keys.onEnterPressed: screen.open(currentIndex)
                Keys.onEscapePressed: window.goBack()
            }
        }

        // Position dots: a plain indicator, not a control.
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: theme.px(10)

            Repeater {
                model: screen.count

                Rectangle {
                    required property int index
                    width: theme.px(10)
                    height: theme.px(10)
                    radius: theme.px(5)
                    color: view.currentIndex === index ? theme.accent : theme.divider
                }
            }
        }
    }

    Connections {
        target: hub
        function onStoresChanged() {
            if (view.currentIndex >= hub.stores.length)
                view.currentIndex = Math.max(0, hub.stores.length - 1)
        }
    }
}
