import QtQuick
import QtQuick.Window

// RCAN Games Hub - root window (Module 3)
//
// Full screen, no window decorations, no desktop. Everything the player can do
// is reachable from this window with a controller.
Window {
    id: window

    width: 1920
    height: 1080
    title: "RCAN Games Hub"

    // While a store or a game runs, the Hub hides itself so gamescope shows the
    // game. It comes back when the child exits, which is the "return to Hub"
    // behaviour of the console.
    visible: !hub.childRunning
    visibility: Window.FullScreen
    flags: Qt.FramelessWindowHint
    color: theme.bg

    Theme { id: theme }

    // Scale every dimension from the real window height.
    Binding {
        target: theme
        property: "u"
        value: Math.max(0.55, window.height / 1080)
    }

    property int screenIndex: 0
    property bool powerOpen: false
    property bool perfOpen: false
    property string toastText: ""
    property bool toastError: false
    readonly property var screenNames: ["Platformlar", "Oyunlarım", "Birleşik", "Xbox", "Ayarlar", "Performans", "Ağ",
                                      "Uyumluluk", "Profil", "Tarayıcı", "EXE Oyunları"]

    function showToast(text, isError) {
        if (!text || text.length === 0)
            return
        toastText = text
        toastError = isError === true
        toastTimer.restart()
    }

    function goBack() {
        if (powerOpen) {
            powerOpen = false
            return
        }
        if (screenIndex !== 0) {
            screenIndex = 0
            return
        }
        powerOpen = true
    }

    function cycleScreen(delta) {
        const next = screenIndex + delta
        if (next < 0)
            next = screenNames.length - 1
        if (next >= screenNames.length)
            next = 0
        screenIndex = next
    }

    Timer {
        id: toastTimer
        interval: 4200
        onTriggered: window.toastText = ""
    }

    Timer {
        id: clockTimer
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        property string clockText: ""
        property string dateText: ""
        onTriggered: {
            const now = new Date()
            clockText = Qt.formatTime(now, "HH:mm")
            dateText = Qt.formatDate(now, "dd MMM")
        }
    }

    Connections {
        target: hub
        function onLastErrorChanged() {
            if (hub.lastError.length > 0)
                window.showToast(hub.lastError, true)
        }
    }

    Connections {
        target: rcanSettings
        function onMessageChanged() {
            if (rcanSettings.message.length > 0)
                window.showToast(rcanSettings.message, false)
        }
        function onLastErrorChanged() {
            if (rcanSettings.lastError.length > 0)
                window.showToast(rcanSettings.lastError, true)
        }
    }

    Connections {
        target: compat
        function onLastMessageChanged() {
            if (compat.lastMessage.length > 0)
                window.showToast(compat.lastMessage, false)
        }
        function onLastErrorChanged() {
            if (compat.lastError.length > 0)
                window.showToast(compat.lastError, true)
        }
    }

    Connections {
        target: network
        function onLastMessageChanged() {
            if (network.lastMessage.length > 0)
                window.showToast(network.lastMessage, false)
        }
        function onLastErrorChanged() {
            if (network.lastError.length > 0)
                window.showToast(network.lastError, true)
        }
    }

    Connections {
        target: hub
        function onChildRunningChanged() {
            if (!hub.childRunning)
                window.requestActivate()
        }
    }

    // -----------------------------------------------------------------------
    // Root item
    //
    // Keys is an attached property of Item. Attaching it to Window does
    // nothing, so the handlers live here and key events from a focused child
    // bubble up to this item. Screens handle their own navigation first.
    // -----------------------------------------------------------------------
    Item {
        id: root
        anchors.fill: parent
        focus: true

        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_M) {
                window.powerOpen = true
                event.accepted = true
            } else if (event.key === Qt.Key_P) {
                window.perfOpen = !window.perfOpen
                event.accepted = true
            } else if (event.key === Qt.Key_BracketRight) {
                window.cycleScreen(1)
                event.accepted = true
            } else if (event.key === Qt.Key_BracketLeft) {
                window.cycleScreen(-1)
                event.accepted = true
            } else if (event.key === Qt.Key_Escape) {
                window.goBack()
                event.accepted = true
            }
        }

        // -----------------------------------------------------------------------
        // Background
        // -----------------------------------------------------------------------
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: theme.bgTop }
                GradientStop { position: 1.0; color: theme.bg }
            }
        }

        // -----------------------------------------------------------------------
        // Top bar
        // -----------------------------------------------------------------------
        Item {
            id: topBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: theme.px(110)

            Image {
                id: rcanBrand
                anchors.left: parent.left
                anchors.leftMargin: theme.margin
                anchors.verticalCenter: parent.verticalCenter
                width: theme.px(420)
                height: theme.px(84)
                source: "file:///usr/local/share/rcan/branding/rcan-games-os-horizontal.svg"
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
            }

            // Keep the brand legible on installations where SVG image loading
            // is unavailable; the fallback still follows the official palette.
            Row {
                anchors.left: rcanBrand.left
                anchors.verticalCenter: rcanBrand.verticalCenter
                spacing: theme.px(8)
                visible: rcanBrand.status !== Image.Ready
                Text { text: "RCAN"; color: theme.text; font.pixelSize: theme.px(34); font.bold: true; font.italic: true }
                Text { text: "GAMES"; color: theme.brandBlue; font.pixelSize: theme.px(34); font.bold: true; font.italic: true }
                Text { text: "OS"; color: theme.text; font.pixelSize: theme.px(34); font.bold: true; font.italic: true }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: theme.margin
                anchors.verticalCenter: parent.verticalCenter
                spacing: theme.px(30)

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: network.connectivityText
                    color: network.connectivityText === "çevrimiçi" ? theme.ok : theme.warn
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: gamepad.connected ? gamepad.name : "Kontrolcü yok"
                    color: gamepad.connected ? theme.textDim : theme.textFaint
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                    elide: Text.ElideRight
                    width: theme.px(320)
                    horizontalAlignment: Text.AlignRight
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: sysinfo.stats.security !== undefined ? ("Güvenlik: " + sysinfo.stats.security) : ""
                    color: theme.textDim
                    font.family: theme.fontFamily
                    font.pixelSize: theme.smallSize
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: theme.px(2)

                    Text {
                        text: clockTimer.clockText
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.px(24)
                        font.bold: true
                        horizontalAlignment: Text.AlignRight
                    }
                    Text {
                        text: clockTimer.dateText
                        color: theme.textFaint
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }

            // Three-colour brand rule carried through the shell chrome.
            Row {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: theme.margin
                anchors.rightMargin: theme.margin
                height: theme.px(3)
                spacing: 0
                Rectangle { width: parent.width / 3; height: parent.height; color: theme.brandRed }
                Rectangle { width: parent.width / 3; height: parent.height; color: theme.brandYellow }
                Rectangle { width: parent.width - (parent.width / 3) * 2; height: parent.height; color: theme.brandBlue }
            }
        }

        // -----------------------------------------------------------------------
        // Navigation rail
        // -----------------------------------------------------------------------
        Item {
            id: rail
            anchors.left: parent.left
            anchors.top: topBar.bottom
            anchors.bottom: hint.top
            width: theme.px(330)

            Column {
                anchors.left: parent.left
                anchors.leftMargin: theme.margin
                anchors.top: parent.top
                anchors.topMargin: theme.px(40)
                spacing: theme.px(10)

                Repeater {
                    model: window.screenNames

                    delegate: Rectangle {
                        id: navItem
                        required property int index
                        required property string modelData
                        property bool hovered: false

                        width: rail.width - theme.margin * 1.5
                        height: theme.px(64)
                        radius: theme.radiusSmall
                        color: window.screenIndex === index ? theme.surfaceFocus
                             : (hovered ? theme.surface : "transparent")
                        border.width: window.screenIndex === index ? 2 : (hovered ? 1 : 0)
                        border.color: window.screenIndex === index ? theme.accent : theme.brandYellow

                        Rectangle {
                            width: theme.px(5)
                            height: parent.height * 0.58
                            radius: width / 2
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            color: theme.brandYellow
                            visible: window.screenIndex === navItem.index
                        }

                        Text {
                            anchors.left: parent.left
                            anchors.leftMargin: theme.px(22)
                            anchors.verticalCenter: parent.verticalCenter
                            text: navItem.modelData
                            color: window.screenIndex === navItem.index ? theme.text : theme.textDim
                            font.family: theme.fontFamily
                            font.pixelSize: theme.bodySize
                            font.bold: window.screenIndex === navItem.index
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: navItem.hovered = true
                            onExited: navItem.hovered = false
                            onClicked: window.screenIndex = navItem.index
                        }
                    }
                }
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: theme.margin
                anchors.bottom: parent.bottom
                anchors.bottomMargin: theme.px(40)
                spacing: theme.px(4)

                Text {
                    text: "Sürüm " + appVersion
                    color: theme.textFaint
                    font.family: theme.fontFamily
                    font.pixelSize: theme.hintSize
                }
                Text {
                    text: sysinfo.stats.version !== undefined ? sysinfo.stats.version : ""
                    color: theme.textFaint
                    font.family: theme.fontFamily
                    font.pixelSize: theme.hintSize
                    elide: Text.ElideRight
                    width: theme.px(240)
                }
            }
        }

        // -----------------------------------------------------------------------
        // Screens
        // -----------------------------------------------------------------------
        Item {
            id: content
            anchors.left: rail.right
            anchors.right: parent.right
            anchors.rightMargin: theme.margin
            anchors.top: topBar.bottom
            anchors.bottom: hint.top

            HomeScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 0
            }

            LibraryScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 1
            }

            UnifiedLibraryScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 2
            }

            XboxScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 3
            }

            SettingsScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 4
            }

            PerformanceScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 5
            }

            NetworkScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 6
            }

            CompatibilityScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 7
            }

            ProfileScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 8
            }

            BrowserScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 9
            }

            LocalExeScreen {
                anchors.fill: parent
                theme: theme
                window: window
                visible: window.screenIndex === 10
            }

            // Busy indicator while rcan-launch prepares a store.
            Rectangle {
                anchors.centerIn: parent
                width: theme.px(360)
                height: theme.px(96)
                radius: theme.radius
                color: theme.surfaceRaised
                visible: hub.busy
                border.color: theme.accent

                Text {
                    anchors.centerIn: parent
                    text: hub.activeStore.length > 0
                          ? ("Başlatılıyor: " + hub.activeStore)
                          : "Başlatılıyor…"
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.bodySize
                }
            }
        }

        // -----------------------------------------------------------------------
        // Toast
        // -----------------------------------------------------------------------
        Rectangle {
            id: toast
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: hint.top
            anchors.bottomMargin: theme.px(16)
            width: Math.min(parent.width - theme.margin * 2, toastLabel.implicitWidth + theme.px(48))
            height: theme.px(64)
            radius: theme.radiusSmall
            color: theme.surfaceRaised
            border.width: 2
            border.color: window.toastError ? theme.danger : theme.accent
            visible: window.toastText.length > 0
            opacity: visible ? 1 : 0

            Behavior on opacity { NumberAnimation { duration: 150 } }

            Text {
                id: toastLabel
                anchors.centerIn: parent
                width: parent.width - theme.px(32)
                text: window.toastText
                color: theme.text
                font.family: theme.fontFamily
                font.pixelSize: theme.smallSize
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
            }
        }

        // -----------------------------------------------------------------------
        // Hint bar
        // -----------------------------------------------------------------------
        HintBar {
            id: hint
            theme: theme
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: theme.margin
            anchors.rightMargin: theme.margin
            anchors.bottomMargin: theme.px(18)
            extraHint: window.screenNames[window.screenIndex]
        }

        // -----------------------------------------------------------------------
        // Power overlay
        // -----------------------------------------------------------------------
        PowerOverlay {
            id: powerOverlay
            anchors.fill: parent
            theme: theme
            window: window
            visible: window.powerOpen
            focus: window.powerOpen
        }

        PerformanceOverlay {
            id: perfOverlay
            anchors.fill: parent
            theme: theme
            window: window
            open: window.perfOpen
        }
    }
}
