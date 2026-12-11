import QtQuick

// Wine / Proton compatibility screen (Module 4).
//
// Everything shown here is read from rcan-compat: the component versions, the
// prefix list and the result of the last action. No value is invented or
// cached from a previous boot.
//
// Controls:
//   Up/Down     select a row
//   Left/Right  change the action of the selected prefix
//   A           run the action (destructive actions need a second press)
//   B           back
Item {
    id: screen

    property Theme theme
    property var window

    property int actionIndex: 0
    property string pendingName: ""
    property int pendingAction: -1
    property bool dialogOpen: false
    property string dialogMode: ""
    property string dialogHint: ""

    readonly property var actions: ["Yedekle", "Geri yükle", "Sil", "Parametre gir"]

    function rebuild() {
        const model = []
        const prefixes = compat.prefixes
        for (let i = 0; i < prefixes.length; ++i) {
            model.push({
                "kind": "prefix",
                "name": prefixes[i].name,
                "detail": prefixes[i].engine + " · " + prefixes[i].version
            })
        }
        model.push({ "kind": "action", "id": "create",
                     "name": "Yeni prefix oluştur",
                     "detail": "Ad, motor ve sürüm gir" })
        model.push({ "kind": "action", "id": "heroic",
                     "name": "Heroic kur",
                     "detail": "Epic Games ve GOG istemcisi (Flatpak)" })
        model.push({ "kind": "action", "id": "proton",
                     "name": "Proton-GE kur",
                     "detail": "Sürüm etiketi gir · sha512 doğrulanır" })
        rows.clear()
        for (let r = 0; r < model.length; ++r)
            rows.append(model[r])
    }

    function current() {
        if (list.currentIndex < 0 || list.currentIndex >= rows.count)
            return null
        return rows.get(list.currentIndex)
    }

    function runPrefixAction(entry, index) {
        const name = entry.name
        if (actionIndex === 0) {
            compat.backupPrefix(name)
            return
        }
        if (actionIndex === 1) {
            if (pendingAction === 1 && pendingName === name) {
                compat.restorePrefix(name)
                clearPending()
            } else {
                setPending(name, 1)
            }
            return
        }
        if (actionIndex === 2) {
            if (pendingAction === 2 && pendingName === name) {
                compat.removePrefix(name)
                clearPending()
            } else {
                setPending(name, 2)
            }
            return
        }
        dialogMode = "args"
        dialogHint = name + " için başlatma parametreleri"
        dialogField.text = ""
        dialogOpen = true
        dialogField.forceActiveFocus()
    }

    function setPending(name, action) {
        pendingName = name
        pendingAction = action
        confirmTimer.restart()
    }

    function clearPending() {
        pendingName = ""
        pendingAction = -1
        confirmTimer.stop()
    }

    function activate(index) {
        if (index < 0 || index >= rows.count)
            return
        const entry = rows.get(index)

        if (entry.kind === "prefix") {
            runPrefixAction(entry, index)
            return
        }

        if (entry.id === "create") {
            dialogMode = "create"
            dialogHint = "Yeni prefix adı (a-z, 0-9, _ , -)"
            dialogField.text = ""
            dialogOpen = true
            dialogField.forceActiveFocus()
        } else if (entry.id === "heroic") {
            compat.installHeroic()
        } else if (entry.id === "proton") {
            dialogMode = "proton"
            dialogHint = "Proton-GE sürüm etiketi (örn. GE-Proton9-20)"
            dialogField.text = ""
            dialogOpen = true
            dialogField.forceActiveFocus()
        }
    }

    function submitDialog() {
        const value = dialogField.text.trim()
        if (value.length === 0) {
            dialogOpen = false
            return
        }
        if (dialogMode === "args") {
            compat.setLaunchArgs(pendingName, value)
        } else if (dialogMode === "create") {
            // A new prefix always starts on the installed wine. Switch it to a
            // Proton-GE build later by creating a prefix with that engine.
            compat.createPrefix(value, "wine", "system")
        } else if (dialogMode === "proton") {
            compat.installProton(value)
        }
        dialogOpen = false
        dialogField.text = ""
        list.forceActiveFocus()
    }

    ListModel { id: rows }

    Connections {
        target: compat
        function onPrefixesChanged() { screen.rebuild() }
    }

    Component.onCompleted: rebuild()
    onVisibleChanged: if (visible) list.forceActiveFocus()

    Timer {
        id: confirmTimer
        interval: 3000
        onTriggered: screen.clearPending()
    }

    Item {
        anchors.fill: parent
        focus: visible

        Column {
            anchors.fill: parent
            spacing: theme.px(16)

            Item {
                width: parent.width
                height: theme.px(96)

                Column {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    spacing: theme.px(4)

                    Text {
                        text: "Uyumluluk"
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.displaySize
                        font.bold: true
                    }
                    Text {
                        text: "Wine, Proton, DXVK ve prefix yönetimi"
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                    }
                }
            }

            Row {
                spacing: theme.px(12)

                Repeater {
                    model: compat.componentRows

                    Rectangle {
                        width: (screen.width - theme.px(48)) / 6
                        height: theme.px(96)
                        radius: theme.radiusSmall
                        color: theme.surface
                        border.color: modelData.ok ? theme.divider : theme.warn

                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: theme.px(16)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: theme.px(4)
                            width: parent.width - theme.px(28)

                            Text {
                                text: modelData.label
                                color: theme.textDim
                                font.family: theme.fontFamily
                                font.pixelSize: theme.hintSize
                            }
                            Text {
                                width: parent.width
                                text: modelData.value
                                color: modelData.ok ? theme.text : theme.warn
                                font.family: theme.fontFamily
                                font.pixelSize: theme.hintSize
                                font.bold: true
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            ListView {
                id: list
                width: parent.width
                height: parent.height - theme.px(96) - theme.px(96) - theme.px(16) * 2 - theme.px(40)
                clip: true
                model: rows
                spacing: theme.px(8)
                focus: visible
                boundsBehavior: Flickable.StopAtBounds

                delegate: Rectangle {
                    id: row

                    required property int index
                    required property string kind
                    required property string name
                    required property string detail

                    width: list.width
                    height: theme.px(72)
                    radius: theme.radiusSmall
                    color: ListView.isCurrentItem ? theme.surfaceFocus : theme.surface
                    border.width: ListView.isCurrentItem ? 2 : 1
                    border.color: screen.pendingName === row.name && screen.pendingAction >= 0
                                  ? theme.danger
                                  : (ListView.isCurrentItem ? theme.accent : theme.divider)

                    Text {
                        anchors.left: parent.left
                        anchors.leftMargin: theme.px(22)
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.name
                        color: theme.text
                        font.family: theme.fontFamily
                        font.pixelSize: theme.bodySize
                        font.bold: row.kind === "action"
                    }

                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: theme.px(22)
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.kind === "prefix"
                              ? "◀  " + screen.actions[screen.actionIndex] + "  ▶"
                              : row.detail
                        color: ListView.isCurrentItem ? theme.accent : theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onEntered: list.currentIndex = row.index
                        onClicked: {
                            list.currentIndex = row.index
                            screen.activate(row.index)
                        }
                    }
                }

                Keys.onLeftPressed: screen.actionIndex = (screen.actionIndex + screen.actions.length - 1) % screen.actions.length
                Keys.onRightPressed: screen.actionIndex = (screen.actionIndex + 1) % screen.actions.length
                Keys.onDownPressed: if (currentIndex < rows.count - 1) currentIndex += 1
                Keys.onUpPressed: if (currentIndex > 0) currentIndex -= 1
                Keys.onReturnPressed: screen.activate(currentIndex)
                Keys.onEnterPressed: screen.activate(currentIndex)
                Keys.onEscapePressed: window.goBack()
            }

            Text {
                width: parent.width
                text: screen.pendingAction >= 0
                      ? "Onaylamak için A tuşuna 3 saniye içinde tekrar bas."
                      : (compat.busy ? "İşlem sürüyor…" : "Prefix yoksa önce oluştur.")
                color: screen.pendingAction >= 0 ? theme.danger : theme.textFaint
                font.family: theme.fontFamily
                font.pixelSize: theme.hintSize
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: screen.dialogOpen
            color: "#cc000000"

            Rectangle {
                anchors.centerIn: parent
                width: theme.px(760)
                height: theme.px(260)
                radius: theme.radius
                color: theme.surfaceRaised
                border.width: 2
                border.color: theme.accent

                Column {
                    anchors.fill: parent
                    anchors.margins: theme.px(32)
                    spacing: theme.px(16)

                    Text {
                        text: screen.dialogHint
                        color: theme.textDim
                        font.family: theme.fontFamily
                        font.pixelSize: theme.smallSize
                        width: parent.width
                        wrapMode: Text.WordWrap
                    }

                    Rectangle {
                        width: parent.width
                        height: theme.px(64)
                        radius: theme.radiusSmall
                        color: theme.bg
                        border.color: theme.divider

                        TextInput {
                            id: dialogField
                            anchors.fill: parent
                            anchors.margins: theme.px(16)
                            color: theme.text
                            font.family: theme.fontFamily
                            font.pixelSize: theme.bodySize
                            clip: true
                            focus: screen.dialogOpen

                            Keys.onReturnPressed: screen.submitDialog()
                            Keys.onEnterPressed: screen.submitDialog()
                            Keys.onEscapePressed: {
                                screen.dialogOpen = false
                                screen.dialogField.text = ""
                                list.forceActiveFocus()
                            }
                        }
                    }

                    Text {
                        text: "Enter: onayla   ·   Esc: vazgeç (klavye gerekli)"
                        color: theme.textFaint
                        font.family: theme.fontFamily
                        font.pixelSize: theme.hintSize
                    }
                }
            }
        }
    }
}
