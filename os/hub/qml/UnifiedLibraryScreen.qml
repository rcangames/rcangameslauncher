import QtQuick

// Unified game library (Stage 2). Aggregates providers enabled by the player.
// Enabled means included in this view; it does NOT assert account authentication.
Item {
    id: screen

    property Theme theme
    property var window

    property string filter: "all"   // all | installed | missing | recent | favorites
    property string provider: "all" // all | steam | epic | gog | xbox
    property string searchQuery: ""
    property bool detailsOpen: false
    property var selectedGame: null

    function toggleSelectedFavorite() {
        if (!screen.selectedGame || !unified
                || screen.selectedGame.provider === "xbox")
            return
        const game = screen.selectedGame
        unified.toggleFavorite(game.provider, game.gameId)
        screen.selectedGame = Object.assign({}, game, { favorite: !game.favorite })
    }

    function openGameDetails(game) {
        if (!game)
            return
        const cover = game.provider === "steam"
                     ? "https://cdn.cloudflare.steamstatic.com/steam/apps/"
                       + game.gameId + "/library_600x900.jpg"
                     : (game.coverSource || "")
        screen.selectedGame = Object.assign({}, game, { coverSource: cover })
        screen.detailsOpen = true
    }

    readonly property var providers: unified ? unified.providers : []

    // Build a unified list from enabled providers (via unified backend).
    readonly property var games: {
        if (unified) return unified.games
        return []
    }

    readonly property var visibleGames: {
        let out = games
        if (provider !== "all")
            out = out.filter(g => g.provider === provider)
        if (filter === "installed") out = out.filter(g => g.installed)
        else if (filter === "missing") out = out.filter(g => !g.installed)
        else if (filter === "recent") out = out.filter(g => g.recent)
        else if (filter === "favorites") out = out.filter(g => g.favorite)
        const query = searchQuery.trim().toLowerCase()
        if (query.length > 0) {
            out = out.filter(g =>
                String(g.title || "").toLowerCase().includes(query)
                || String(g.provider || "").toLowerCase().includes(query)
                || String(g.gameId || "").toLowerCase().includes(query))
        }
        return out
    }

    onVisibleChanged: {
        if (visible) {
            const selectedProviderIndex = screen.provider === "all"
                ? 0 : Math.max(0, screen.providers.findIndex(p => p.id === screen.provider) + 1)
            const selectedProvider = providerRepeater.itemAt(selectedProviderIndex)
            if (selectedProvider)
                selectedProvider.forceActiveFocus()
            else
                view.forceActiveFocus()
            if (unified)
                unified.refresh()
        }
    }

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
                Text {
                    text: "Etkin = kütüphanede göster. Hesap girişi mağaza istemcisinde yapılır ve burada doğrulanmaz."
                    color: theme.textFaint
                    font.family: theme.fontFamily
                    font.pixelSize: theme.hintSize
                }
            }

            // Removing a provider here only hides it from the unified view;
            // it does not sign the player out of the provider's own client.
            Text {
                anchors.right: parent.right
                anchors.top: parent.top
                visible: screen.provider !== "all"
                text: "Görünümden çıkar"
                color: theme.textDim
                font.family: theme.fontFamily
                font.pixelSize: theme.hintSize
                font.underline: true

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -theme.px(6)
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (unified)
                            unified.disconnectProvider(screen.provider)
                        screen.provider = "all"
                    }
                }
            }

            // Provider chips
            Row {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                spacing: theme.px(8)

                Repeater {
                    id: providerRepeater
                    // Keep an explicit way back to the combined library after
                    // selecting an individual provider.
                    model: [{ "id": "all", "title": "Tümü", "enabled": true }].concat(screen.providers)

                    delegate: Rectangle {
                        required property var modelData
                        width: theme.px(110)
                        height: theme.px(34)
                        radius: theme.radiusSmall
                        color: (screen.provider === modelData.id || activeFocus)
                               ? theme.accentSoft : theme.surfaceRaised
                        border.color: (screen.provider === modelData.id || activeFocus)
                                      ? theme.accent : theme.divider
                        opacity: modelData.enabled ? 1.0 : 0.45
                        activeFocusOnTab: true

                        Keys.onLeftPressed: {
                            if (index > 0)
                                providerRepeater.itemAt(index - 1).forceActiveFocus()
                        }
                        Keys.onRightPressed: {
                            if (index < providerRepeater.count - 1)
                                providerRepeater.itemAt(index + 1).forceActiveFocus()
                        }
                        Keys.onDownPressed: filterRepeater.itemAt(0).forceActiveFocus()
                        Keys.onReturnPressed: {
                            if (modelData.enabled)
                                screen.provider = modelData.id
                            else if (unified)
                                unified.connectProvider(modelData.id)
                        }
                        Keys.onEnterPressed: {
                            if (modelData.enabled)
                                screen.provider = modelData.id
                            else if (unified)
                                unified.connectProvider(modelData.id)
                        }

                        Row {
                            anchors.centerIn: parent
                            spacing: theme.px(7)

                            Image {
                                width: theme.px(20)
                                height: width
                                source: modelData.id === "all" ? "" :
                                        "file:///usr/local/share/rcan/logos/" + modelData.id + ".svg"
                                fillMode: Image.PreserveAspectFit
                                asynchronous: true
                                visible: status === Image.Ready
                            }

                            Text {
                                text: modelData.title
                                color: theme.text
                                font.family: theme.fontFamily
                                font.pixelSize: theme.hintSize
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                parent.forceActiveFocus()
                                if (modelData.enabled)
                                    screen.provider = modelData.id
                                else if (unified)
                                    unified.connectProvider(modelData.id)
                            }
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
                id: filterRepeater
                model: [
                    { "id": "all", "label": "Tümü" },
                    { "id": "installed", "label": "Yüklü" },
                    { "id": "missing", "label": "Yüklü değil" },
                    { "id": "recent", "label": "Son Oynanan" },
                    { "id": "favorites", "label": "Favoriler" }
                ]

                delegate: Rectangle {
                    required property var modelData
                    width: theme.px(118)
                    height: theme.px(32)
                    radius: theme.radiusSmall
                    color: (screen.filter === modelData.id || activeFocus)
                           ? theme.surfaceFocus : theme.surface
                    border.color: (screen.filter === modelData.id || activeFocus)
                                  ? theme.accent : theme.divider
                    activeFocusOnTab: true

                    Keys.onLeftPressed: {
                        if (index > 0)
                            filterRepeater.itemAt(index - 1).forceActiveFocus()
                    }
                    Keys.onRightPressed: {
                        if (index < filterRepeater.count - 1)
                            filterRepeater.itemAt(index + 1).forceActiveFocus()
                    }
                    Keys.onUpPressed: {
                        const selected = providerRepeater.itemAt(
                            Math.max(0, screen.providers.findIndex(p => p.id === screen.provider) + 1))
                        if (selected)
                            selected.forceActiveFocus()
                    }
                    Keys.onDownPressed: searchInput.forceActiveFocus()
                    Keys.onReturnPressed: screen.filter = modelData.id
                    Keys.onEnterPressed: screen.filter = modelData.id

                    Text {
                        anchors.centerIn: parent
                        text: modelData.label
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            parent.forceActiveFocus()
                            screen.filter = modelData.id
                        }
                    }
                }
            }
        }

        // Search by game title, provider or provider-specific game ID.
        Rectangle {
            width: theme.px(360)
            height: theme.px(38)
            radius: theme.radiusSmall
            color: theme.surface
            border.color: searchInput.activeFocus ? theme.accent : theme.divider

            TextInput {
                id: searchInput
                anchors.fill: parent
                activeFocusOnTab: true
                Keys.onUpPressed: {
                    const selected = filterRepeater.itemAt(
                        Math.max(0, ["all", "installed", "missing", "recent", "favorites"].indexOf(screen.filter)))
                    if (selected)
                        selected.forceActiveFocus()
                }
                Keys.onDownPressed: view.forceActiveFocus()
                Keys.onEscapePressed: {
                    if (screen.searchQuery.length > 0)
                        screen.searchQuery = ""
                    else
                        window.goBack()
                }
                onAccepted: view.forceActiveFocus()
                anchors.margins: theme.px(10)
                verticalAlignment: TextInput.AlignVCenter
                text: screen.searchQuery
                onTextChanged: {
                    if (screen.searchQuery !== text)
                        screen.searchQuery = text
                }
                placeholderText: "Oyun, sağlayıcı veya kimlik ara..."
                color: theme.text
                selectionColor: theme.accent
                selectedTextColor: theme.bgTop
                font.family: theme.fontFamily
                font.pixelSize: theme.bodySize
                selectByMouse: true
            }
        }

        Item {
            width: parent.width
            height: parent.height - theme.px(96) - theme.px(14) - theme.px(32) - theme.px(14) - theme.px(38) - theme.px(14)

            GridView {
                id: view
                anchors.fill: parent
                // Keep cards readable on 720p/1080p TVs while using up
                // to five columns on wider displays.
                cellWidth: Math.floor(width / Math.max(1, Math.min(5,
                    Math.floor(width / theme.px(230)))))
                cellHeight: Math.floor(cellWidth * 0.7)
                model: screen.visibleGames
                clip: true
                focus: visible
                activeFocusOnTab: true
                keyNavigationEnabled: true
                keyNavigationWraps: false

                Component.onCompleted: currentIndex = count > 0 ? 0 : -1
                onCountChanged: {
                    if (count === 0)
                        currentIndex = -1
                    else if (currentIndex < 0 || currentIndex >= count)
                        currentIndex = 0
                }

                // GridView handles directional movement; these handlers make
                // the selected game activatable with a controller or keyboard.
                Keys.onReturnPressed: {
                    if (currentIndex >= 0 && currentIndex < screen.visibleGames.length) {
                        screen.openGameDetails(screen.visibleGames[currentIndex])
                    }
                }
                Keys.onEnterPressed: {
                    if (currentIndex >= 0 && currentIndex < screen.visibleGames.length)
                        screen.openGameDetails(screen.visibleGames[currentIndex])
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_F
                            && currentIndex >= 0
                            && currentIndex < screen.visibleGames.length) {
                        const game = screen.visibleGames[currentIndex]
                        if (unified)
                            unified.toggleFavorite(game.provider, game.gameId)
                        event.accepted = true
                    }
                }

                delegate: Item {
                    width: view.cellWidth
                    height: view.cellHeight

                    Card {
                        anchors.fill: parent
                        anchors.margins: theme.px(6)
                        theme: screen.theme
                        focused: GridView.isCurrentItem
                        // Backend verifies that the matching allow-list launcher exists.
                        available: modelData.available
                        title: modelData.title
                        coverSource: modelData.provider === "steam"
                                     ? "https://cdn.cloudflare.steamstatic.com/steam/apps/" + modelData.gameId + "/library_600x900.jpg"
                                     : (modelData.coverSource || "")
                        fallbackSource: "file:///usr/local/share/rcan/logos/" + modelData.provider + ".svg"
                        subtitle: modelData.provider.toUpperCase()
                                  + " • " + (modelData.installed ? "YÜKLÜ" : "YÜKLÜ DEĞİL")
                        glyph: modelData.provider.substring(0, 2).toUpperCase()
                        onActivated: {
                            view.currentIndex = index
                            screen.openGameDetails(modelData)
                        }
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: theme.px(12)
                        anchors.topMargin: theme.px(12)
                        width: theme.px(38)
                        height: theme.px(38)
                        radius: width / 2
                        color: theme.surfaceRaised
                        border.color: modelData.favorite ? theme.brandYellow : theme.divider
                        z: 3
                        Text {
                            anchors.centerIn: parent
                            text: modelData.favorite ? "★" : "☆"
                            color: modelData.favorite ? theme.brandYellow : theme.textDim
                            font.pixelSize: theme.px(23)
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                view.currentIndex = index
                                unified.toggleFavorite(modelData.provider, modelData.gameId)
                            }
                        }
                    }
                }

                Keys.onEscapePressed: window.goBack()
            }

            Text {
                anchors.centerIn: parent
                visible: screen.visibleGames.length === 0
                text: screen.providers.some(p => p.enabled)
                      ? "Bu görünümde eşleşen oyun bulunamadı."
                      : "Henüz bağlı bir oyun sağlayıcısı yok."
                color: theme.textFaint
                font.family: theme.fontFamily
                font.pixelSize: theme.bodySize
                wrapMode: Text.WordWrap
                width: parent.width * 0.8
                horizontalAlignment: Text.AlignHCenter
            }
        }
    }

    Rectangle {
        id: detailsOverlay
        anchors.fill: parent
        z: 20
        visible: (screen.detailsOpen || opacity > 0.01) && screen.selectedGame !== null
        opacity: screen.detailsOpen ? 1 : 0
        focus: screen.detailsOpen
        activeFocusOnTab: true
        color: "#e6000000"
        Behavior on opacity {
            NumberAnimation {
                duration: theme.reduceMotion ? 0 : 160
                easing.type: Easing.OutCubic
            }
        }
        onVisibleChanged: {
            if (visible && screen.detailsOpen) {
                if (screen.selectedGame && screen.selectedGame.provider !== "xbox")
                    favoriteButton.forceActiveFocus()
                else
                    launchButton.forceActiveFocus()
            }
        }
        Keys.onEscapePressed: screen.detailsOpen = false
        Keys.onPressed: event => {
            if (event.key === Qt.Key_F
                    && screen.selectedGame
                    && screen.selectedGame.provider !== "xbox") {
                screen.toggleSelectedFavorite()
                event.accepted = true
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width * 0.88, theme.px(1120))
            height: Math.min(parent.height * 0.86, theme.px(650))
            radius: theme.radius
            color: theme.surfaceRaised
            border.color: theme.accent
            clip: true
            scale: screen.detailsOpen ? 1 : 0.975
            Behavior on scale {
                NumberAnimation {
                    duration: theme.reduceMotion ? 0 : 160
                    easing.type: Easing.OutCubic
                }
            }
            Row {
                anchors.fill: parent
                anchors.margins: theme.px(28)
                spacing: theme.px(28)
                Item {
                    width: parent.width * 0.43
                    height: parent.height
                    Image {
                        anchors.fill: parent
                        source: screen.selectedGame ? (screen.selectedGame.coverSource || "") : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        cache: true
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: !screen.selectedGame || !screen.selectedGame.coverSource
                        text: screen.selectedGame ? screen.selectedGame.provider.toUpperCase() : ""
                        color: theme.textDim
                        font.pixelSize: theme.px(30)
                        font.bold: true
                    }
                }
                Column {
                    width: parent.width * 0.57 - theme.px(28)
                    height: parent.height
                    spacing: theme.px(16)
                    Text {
                        width: parent.width
                        text: screen.selectedGame ? screen.selectedGame.title : ""
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.px(34)
                        font.bold: true
                        wrapMode: Text.WordWrap
                    }
                    Text {
                        text: screen.selectedGame ? screen.selectedGame.provider.toUpperCase() : ""
                        color: theme.accent
                        font.family: theme.fontFamily
                        font.pixelSize: theme.bodySize
                        font.bold: true
                    }
                    Text {
                        text: screen.selectedGame ? (screen.selectedGame.installed ? "Yüklü" : "Yüklü değil") : ""
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.bodySize
                    }
                    Text {
                        width: parent.width
                        text: screen.selectedGame && screen.selectedGame.available
                              ? "Bu oyun bağlı sağlayıcının istemcisi üzerinden açılır."
                              : "Oyunu başlatmak için ilgili sağlayıcı istemcisinin kurulu olması gerekir."
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                        wrapMode: Text.WordWrap
                    }
                    Rectangle {
                        id: favoriteButton
                        width: theme.px(220)
                        height: theme.px(44)
                        radius: theme.radiusSmall
                        color: favoriteButton.activeFocus ? theme.surfaceFocus : theme.surface
                        border.color: favoriteButton.activeFocus ? theme.accent : theme.divider
                        opacity: screen.selectedGame && screen.selectedGame.provider !== "xbox" ? 1 : 0.45
                        activeFocusOnTab: true
                        Keys.onDownPressed: launchButton.forceActiveFocus()
                        Keys.onReturnPressed: screen.toggleSelectedFavorite()
                        Keys.onEnterPressed: screen.toggleSelectedFavorite()
                        Text {
                            anchors.centerIn: parent
                            text: screen.selectedGame && screen.selectedGame.favorite
                                  ? "★ FAVORİLERDEN ÇIKAR" : "☆ FAVORİLERE EKLE"
                            color: theme.brandYellow
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: screen.selectedGame && screen.selectedGame.provider !== "xbox"
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                            onClicked: {
                                favoriteButton.forceActiveFocus()
                                screen.toggleSelectedFavorite()
                            }
                        }
                    }
                    Rectangle {
                        id: launchButton
                        width: theme.px(220)
                        height: theme.px(48)
                        activeFocusOnTab: true
                        Keys.onUpPressed: favoriteButton.forceActiveFocus()
                        Keys.onDownPressed: closeButton.forceActiveFocus()
                        Keys.onReturnPressed: {
                            if (screen.selectedGame && screen.selectedGame.available) {
                                unified.launchGame(screen.selectedGame.provider, screen.selectedGame.gameId)
                                screen.detailsOpen = false
                            }
                        }
                        Keys.onEnterPressed: {
                            if (screen.selectedGame && screen.selectedGame.available) {
                                unified.launchGame(screen.selectedGame.provider, screen.selectedGame.gameId)
                                screen.detailsOpen = false
                            }
                        }
                        radius: theme.radiusSmall
                        color: launchButton.activeFocus
                               ? theme.accent
                               : (screen.selectedGame && screen.selectedGame.available ? theme.accent : theme.surface)
                        border.width: launchButton.activeFocus ? theme.px(2) : 1
                        border.color: launchButton.activeFocus ? theme.brandYellow : theme.divider
                        opacity: screen.selectedGame && screen.selectedGame.available ? 1 : 0.5
                        Text {
                            anchors.centerIn: parent
                            text: "OYUNU BAŞLAT"
                            color: theme.bgTop
                            font.family: theme.fontFamily
                            font.pixelSize: theme.bodySize
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: screen.selectedGame && screen.selectedGame.available
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ForbiddenCursor
                            onClicked: {
                                unified.launchGame(screen.selectedGame.provider, screen.selectedGame.gameId)
                                screen.detailsOpen = false
                            }
                        }
                    }
                    Rectangle {
                        id: closeButton
                        width: theme.px(220)
                        height: theme.px(42)
                        activeFocusOnTab: true
                        Keys.onUpPressed: launchButton.forceActiveFocus()
                        Keys.onReturnPressed: screen.detailsOpen = false
                        Keys.onEnterPressed: screen.detailsOpen = false
                        radius: theme.radiusSmall
                        color: closeButton.activeFocus ? theme.surfaceFocus : theme.surface
                        border.width: closeButton.activeFocus ? theme.px(2) : 1
                        border.color: closeButton.activeFocus ? theme.accent : theme.divider
                        Text {
                            anchors.centerIn: parent
                            text: "KAPAT"
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: screen.detailsOpen = false
                        }
                    }
                }
            }
        }
    }

}
