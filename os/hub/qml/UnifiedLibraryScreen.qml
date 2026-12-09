import QtQuick

// Unified game library (Stage 2). Aggregates every connected provider.
// Providers that are not connected show an empty state instead of fake data.
Item {
    id: screen

    property Theme theme
    property var window

    property string filter: "all"   // all | installed | missing | recent | favorites | updates
    property string provider: "all" // all | steam | epic | gog | xbox

    readonly property var providers: [
        { "id": "steam", "title": "Steam", "connected": true },
        { "id": "epic", "title": "Epic Games", "connected": false },
        { "id": "gog", "title": "GOG", "connected": false },
        { "id": "xbox", "title": "Xbox", "connected": false }
    ]

    // Build a unified list from the providers that are actually connected.
    readonly property var games: {
        let out = []
        if (provider === "all" || provider === "steam") {
            const list = hub.steamGames
            for (let i = 0; i < list.length; ++i) {
                out.push({
                    "title": list[i].title,
                    "appId": list[i].appId,
                    "provider": "steam",
                    "installed": true,
                    "recent": false,
                    "favorite": false,
                    "update": false
                })
            }
        }
        // Epic/GOG/Xbox entries are only added when a real integration reports them.
        return out
    }

    readonly property var visibleGames: {
        let out = games
        if (provider !== "all")
            out = out.filter(g => g.provider === provider)
        if (filter === "installed") out = out.filter(g => g.installed)
        else if (filter === "missing") out = out.filter(g => !g.installed)
        else if (filter === "updates") out = out.filter(g => g.update)
        else if (filter === "favorites") out = out.filter(g => g.favorite)
        return out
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

                Text {
                    text: "Birleşik Kütüphane"
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.displaySize
                    font.bold: true
                }
                Text {
                    text: visibleGames.length + " oyun"
                    color: theme.textDim
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                }
            }

            // Provider chips
            Row {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                spacing: theme.px(8)

                Repeater {
                    model: screen.providers

                    delegate: Rectangle {
                        required property var modelData
                        width: theme.px(110)
                        height: theme.px(34)
                        radius: theme.radiusSmall
                        color: screen.provider === modelData.id ? theme.accentSoft : theme.surfaceRaised
                        border.color: screen.provider === modelData.id ? theme.accent : theme.divider
                        opacity: modelData.connected ? 1.0 : 0.45

                        Text {
                            anchors.centerIn: parent
                            text: modelData.title
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: modelData.connected
                            onClicked: screen.provider = modelData.id
                        }
                    }
                }
            }
        }

        // Filter row
        Row {
            width: parent.width
            spacing: theme.px(8)

            Repeater {
                model: [
                    { "id": "all", "label": "Tümü" },
                    { "id": "installed", "label": "Yüklü" },
                    { "id": "missing", "label": "Yüklü değil" },
                    { "id": "updates", "label": "Güncelleme" },
                    { "id": "favorites", "label": "Favoriler" }
                ]

                delegate: Rectangle {
                    required property var modelData
                    width: theme.px(118)
                    height: theme.px(32)
                    radius: theme.radiusSmall
                    color: screen.filter === modelData.id ? theme.surfaceFocus : theme.surface
                    border.color: screen.filter === modelData.id ? theme.accent : theme.divider

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }

                    MouseArea {
                        anchors.fill: parent
                        onClicked: screen.filter = modelData.id
                    }
                }
            }
        }

        Item {
            width: parent.width
            height: parent.height - theme.px(96) - theme.px(14) - theme.px(32) - theme.px(14)

            GridView {
                id: view
                anchors.fill: parent
                cellWidth: Math.floor(width / 5)
                cellHeight: Math.floor(cellWidth * 0.7)
                model: screen.visibleGames
                clip: true
                focus: visible

                delegate: Item {
                    width: view.cellWidth
                    height: view.cellHeight

                    Card {
                        anchors.fill: parent
                        anchors.margins: theme.px(6)
                        theme: screen.theme
                        focused: GridView.isCurrentItem
                        available: modelData.installed
                        title: modelData.title
                        subtitle: modelData.provider.toUpperCase()
                        glyph: modelData.provider.substring(0, 2).toUpperCase()
                        onActivated: hub.launchSteamApp(modelData.appId)
                    }
                }

                Keys.onEscapePressed: window.goBack()
            }

            Text {
                anchors.centerIn: parent
                visible: screen.visibleGames.length === 0
                text: "Bağlı sağlayıcı yok veya filtreyle eşleşen oyun yok."
                color: theme.textFaint
                font.family: theme.fontFamily
                font.pixelSize: theme.bodySize
                wrapMode: Text.WordWrap
                width: parent.width * 0.8
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }
}
