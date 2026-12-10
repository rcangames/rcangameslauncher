import QtQuick

// Steam library browser.
//
// The list is parsed from the appmanifest_*.acf files Steam writes, so it shows
// what is actually installed. Launching uses `rcan-launch steam -applaunch ID`,
// which keeps the allow-list gate in the loop.
Item {
    id: screen

    property Theme theme
    property var window

    ListModel { id: games }

    function rebuild() {
        games.clear()
        const list = hub.steamGames
        for (let i = 0; i < list.length; ++i) {
            games.append({
                "title": list[i].title,
                "appId": list[i].appId
            })
        }
    }

    function activate(index) {
        if (index < 0 || index >= games.count)
            return
        hub.launchSteamApp(games.get(index).appId)
    }

    Connections {
        target: hub
        function onSteamGamesChanged() { screen.rebuild() }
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
                    text: "Oyunlarım"
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.displaySize
                    font.bold: true
                }
                Text {
                    text: games.count > 0
                          ? (games.count + " kurulu Steam uygulaması")
                          : "Kurulu Steam oyunu bulunamadı"
                    color: theme.textDim
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                }
            }
        }

        // The grid and the empty state share one box, so the empty state stays
        // inside the screen instead of sliding under the hint bar.
        Item {
            width: parent.width
            height: parent.height - theme.px(96) - theme.px(18)

        GridView {
            id: view
            anchors.fill: parent
            visible: games.count > 0
            cellWidth: Math.floor(width / 4)
            cellHeight: Math.floor(cellWidth * 0.72)
            clip: true

            model: games
            boundsBehavior: Flickable.StopAtBounds
            focus: visible

            delegate: Item {
                width: view.cellWidth
                height: view.cellHeight

                Card {
                    anchors.fill: parent
                    anchors.margins: theme.px(8)
                    theme: screen.theme
                    focused: GridView.isCurrentItem
                    available: true
                    title: model.title
                    subtitle: "Steam · " + model.appId
                    glyph: "ST"
                    coverSource: "https://cdn.cloudflare.steamstatic.com/steam/apps/" + model.appId + "/library_600x900.jpg"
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

        // Empty state explains why there is nothing to launch; it is not a
        // disabled button.
        Text {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: theme.px(8)
            visible: games.count === 0
            wrapMode: Text.WordWrap
            text: "Steam kütüphanesi okunamadı.\nSteam'i bir kez açıp giriş yaptıktan sonra oyunlar burada listelenir."
            color: theme.textFaint
            font.family: theme.fontFamily
            font.pixelSize: theme.bodySize
            lineHeight: 1.3
        }
        }
    }
}
