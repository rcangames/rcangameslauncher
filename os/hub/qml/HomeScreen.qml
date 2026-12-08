import QtQuick

// Home: "Continue" for the last thing played, then one tile per store.
// Every tile's availability comes from `rcan-launch --check`, so a store that
// is not installed says so instead of pretending to work.
Item {
    id: screen

    property Theme theme
    property var window

    ListModel { id: tiles }

    function rebuild() {
        tiles.clear()

        if (hub.recent.length > 0) {
            const recent = hub.recent[0]
            tiles.append({
                "kind": "continue",
                "title": recent.title,
                "subtitle": "Devam Et",
                "glyph": "▶",
                "available": true,
                "id": recent.id,
                "appId": recent.appId
            })
        }

        const stores = hub.stores
        for (let i = 0; i < stores.length; ++i) {
            const store = stores[i]
            tiles.append({
                "kind": "store",
                "title": store.title,
                "subtitle": store.available ? store.subtitle : "Kurulu değil",
                "glyph": store.glyph,
                "available": store.available,
                "id": store.id,
                "appId": ""
            })
        }
    }

    function activate(index) {
        if (index < 0 || index >= tiles.count)
            return

        const tile = tiles.get(index)

        if (tile.kind === "continue") {
            if (tile.appId.length > 0)
                hub.launchSteamApp(tile.appId)
            else
                hub.launchStore(tile.id)
            return
        }

        if (!tile.available) {
            window.showToast(tile.title + " bu yapıda kurulu değil", true)
            return
        }

        hub.launchStore(tile.id)
    }

    Connections {
        target: hub
        function onStoresChanged() { screen.rebuild() }
        function onRecentChanged() { screen.rebuild() }
    }

    Component.onCompleted: rebuild()
    onVisibleChanged: if (visible) view.forceActiveFocus()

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
                    text: "Oyna"
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.displaySize
                    font.bold: true
                }

                Text {
                    text: hub.recent.length > 0
                          ? ("Son oynanan: " + hub.recent[0].title)
                          : "Bir mağaza seç ve kütüphaneni bağla"
                    color: theme.textDim
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                }
            }
        }

        GridView {
            id: view
            width: parent.width
            height: parent.height - theme.px(96) - theme.px(18)
            cellWidth: Math.floor(width / 3)
            cellHeight: Math.floor(cellWidth * 0.62)
            clip: true

            model: tiles
            boundsBehavior: Flickable.StopAtBounds
            focus: visible

            delegate: Item {
                width: view.cellWidth
                height: view.cellHeight

                Card {
                    anchors.fill: parent
                    anchors.margins: theme.px(9)
                    theme: screen.theme
                    focused: GridView.isCurrentItem
                    available: model.available
                    title: model.title
                    subtitle: model.subtitle
                    glyph: model.glyph
                    onActivated: {
                        view.currentIndex = index
                        screen.activate(index)
                    }
                }
            }

            Keys.onReturnPressed: screen.activate(currentIndex)
            Keys.onEnterPressed: screen.activate(currentIndex)
            Keys.onEscapePressed: window.goBack()
        }

        Text {
            width: parent.width
            visible: tiles.count === 0
            text: "Mağazalar denetleniyor…"
            color: theme.textFaint
            font.family: theme.fontFamily
            font.pixelSize: theme.bodySize
        }
    }
}
