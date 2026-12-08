import QtQuick

// Network status and Wi-Fi.
//
// Status comes from NetworkManager over D-Bus. Joining a new network goes
// through rcan-helper because NetworkManager needs the passphrase and the
// player must not be given blanket network-control rights.
Item {
    id: screen

    property Theme theme
    property var window

    property bool passphraseOpen: false
    property string pendingSsid: ""

    ListModel { id: entries }

    function rebuild() {
        const current = list.currentIndex
        entries.clear()

        entries.append({
            "kind": "toggle",
            "title": network.wifiEnabled ? "Wi-Fi: Açık" : "Wi-Fi: Kapalı",
            "subtitle": "A seç → " + (network.wifiEnabled ? "kapat" : "aç")
        })
        entries.append({
            "kind": "scan",
            "title": "Ağları tara",
            "subtitle": network.busy ? "İşleniyor…" : "Yakındaki ağları yenile"
        })

        const list_ = network.networks
        for (let i = 0; i < list_.length; ++i) {
            const net = list_[i]
            entries.append({
                "kind": "network",
                "title": net.ssid,
                "subtitle": (net.active ? "Bağlı · " : "")
                            + (net.secured ? "Şifreli" : "Açık")
                            + " · sinyal " + net.strength + "%",
                "ssid": net.ssid,
                "secured": net.secured,
                "active": net.active
            })
        }

        list.currentIndex = Math.min(current, Math.max(0, entries.count - 1))
    }

    function activate(index) {
        if (index < 0 || index >= entries.count)
            return

        const entry = entries.get(index)

        if (entry.kind === "toggle") {
            network.setWifiEnabled(!network.wifiEnabled)
        } else if (entry.kind === "scan") {
            network.scan()
        } else if (entry.kind === "network") {
            if (entry.active)
                return
            if (entry.secured) {
                screen.pendingSsid = entry.ssid
                screen.passphraseOpen = true
                passphraseField.text = ""
                passphraseField.forceActiveFocus()
            } else {
                network.connectTo(entry.ssid, "")
            }
        }
    }

    Connections {
        target: network
        function onNetworksChanged() { screen.rebuild() }
        function onStateChanged() { screen.rebuild() }
    }

    Component.onCompleted: rebuild()
    onVisibleChanged: {
        if (visible)
            list.forceActiveFocus()
    }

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
                        text: "Ağ"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.displaySize
                        font.bold: true
                    }
                    Text {
                        text: network.available
                              ? (network.stateText + " · " + network.connectivityText
                                 + " · Wi-Fi " + (network.wifiEnabled ? "açık" : "kapalı"))
                              : "NetworkManager çalışmıyor"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                    }
                }
            }

            ListView {
                id: list
                width: parent.width
                height: parent.height - theme.px(96) - theme.px(18)
                clip: true
                model: entries
                spacing: theme.px(8)
                focus: visible
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    width: list.width
                    height: theme.px(76)
                    radius: theme.radiusSmall
                    color: ListView.isCurrentItem ? theme.surfaceFocus : theme.surface
                    border.width: ListView.isCurrentItem ? 2 : 1
                    border.color: ListView.isCurrentItem ? theme.accent : theme.divider

                    Column {
                        anchors.left: parent.left
                        anchors.leftMargin: theme.px(22)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: theme.px(4)

                        Text {
                            text: model.title
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.bodySize
                            font.bold: model.kind === "network" ? false : true
                        }
                        Text {
                            text: model.subtitle
                            color: theme.textDim
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                        }
                    }
                }

                Keys.onReturnPressed: screen.activate(currentIndex)
                Keys.onEnterPressed: screen.activate(currentIndex)
                Keys.onEscapePressed: window.goBack()
            }
        }

        // Passphrase entry needs a physical keyboard: the Hub ships no
        // on-screen keyboard in this module and does not pretend to.
        Rectangle {
            anchors.fill: parent
            visible: screen.passphraseOpen
            color: "#cc000000"

            Rectangle {
                anchors.centerIn: parent
                width: theme.px(760)
                height: theme.px(300)
                radius: theme.radius
                color: theme.surfaceRaised
                border.width: 2
                border.color: theme.accent

                Column {
                    anchors.fill: parent
                    anchors.margins: theme.px(32)
                    spacing: theme.px(16)

                    Text {
                        text: screen.pendingSsid
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.headingSize
                        font.bold: true
                    }
                    Text {
                        text: "Ağ şifresi (klavye gerekli)"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }

                    Rectangle {
                        width: parent.width
                        height: theme.px(64)
                        radius: theme.radiusSmall
                        color: theme.bg
                        border.color: theme.divider

                        TextInput {
                            id: passphraseField
                            anchors.fill: parent
                            anchors.margins: theme.px(16)
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.bodySize
                            echoMode: TextInput.Password
                            focus: screen.passphraseOpen
                            clip: true

                            Keys.onReturnPressed: screen.submitPassphrase()
                            Keys.onEnterPressed: screen.submitPassphrase()
                            Keys.onEscapePressed: screen.cancelPassphrase()
                        }
                    }

                    Row {
                        spacing: theme.px(16)

                        Text {
                            text: "Enter: bağlan   ·   Esc: vazgeç"
                            color: theme.textFaint
                            font.family: theme.fontFamily
                            font.pixelSize: theme.hintSize
                        }
                    }
                }
            }
        }
    }

    function submitPassphrase() {
        if (pendingSsid.length === 0)
            return
        const secret = passphraseField.text
        passphraseOpen = false
        passphraseField.text = ""
        network.connectTo(pendingSsid, secret)
        pendingSsid = ""
        list.forceActiveFocus()
    }

    function cancelPassphrase() {
        passphraseOpen = false
        passphraseField.text = ""
        pendingSsid = ""
        list.forceActiveFocus()
    }
}
