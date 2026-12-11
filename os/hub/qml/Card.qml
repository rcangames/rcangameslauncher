import QtQuick

// A console-style tile: large monogram, title, one line of context.
// Focus is drawn with an accent border and a slight lift, which is what the
// player sees move when using the D-pad or the left stick.
Item {
    id: card

    property Theme theme
    property bool focused: false
    property bool hovered: false
    property bool available: true
    property string title: ""
    property string subtitle: ""
    property string glyph: ""
    property url coverSource: ""
    property url fallbackSource: ""
    property color accent: theme ? theme.accent : "#12BDF2"

    signal activated()

    implicitWidth: theme ? theme.px(420) : 420
    implicitHeight: theme ? theme.px(240) : 240

    Rectangle {
        id: body
        anchors.fill: parent
        radius: card.theme ? card.theme.radius : 18
        gradient: Gradient {
            GradientStop { position: 0.0; color: card.focused
                ? (card.theme ? card.theme.surfaceFocus : "#262631")
                : (card.theme ? card.theme.surface : "#13131a") }
            GradientStop { position: 1.0; color: card.focused
                ? (card.theme ? card.theme.surfaceRaised : "#1b1b24")
                : (card.theme ? card.theme.bgTop : "#0d0d12") }
        }
        border.width: card.focused ? Math.round(3 * (card.theme ? card.theme.u : 1)) : 1
        border.color: card.focused ? card.accent : (card.theme ? card.theme.divider : "#2a2a35")
        opacity: card.available ? 1.0 : 0.55
        clip: true

        // Subtle full-card artwork gives cover-rich libraries a more
        // immersive storefront feel without sacrificing title contrast.
        Image {
            id: backdropArt
            anchors.top: parent.top
            anchors.right: parent.right
            width: parent.width * 0.62
            height: parent.height
            source: card.coverSource
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            opacity: card.focused ? 0.28 : 0.19
            visible: status === Image.Ready
        }

        Rectangle {
            anchors.top: backdropArt.top
            anchors.right: parent.right
            width: backdropArt.width
            height: backdropArt.height
            visible: backdropArt.visible
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "#f013151c" }
                GradientStop { position: 0.55; color: "#8013151c" }
                GradientStop { position: 1.0; color: "#3013151c" }
            }
        }

        Rectangle {
            width: card.theme ? card.theme.px(5) : 5
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            color: card.accent
            opacity: card.focused ? 1.0 : 0.55
        }

        Rectangle {
            width: card.theme ? card.theme.px(180) : 180
            height: width
            radius: width / 2
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: -(width * 0.42)
            anchors.topMargin: -(height * 0.48)
            color: card.accent
            opacity: card.focused ? 0.12 : 0.06
        }

        Behavior on scale {
            NumberAnimation { duration: 180; easing.type: Easing.OutBack }
        }

        scale: card.focused ? 1.05 : (card.hovered ? 1.025 : 1.0)

        // Prefer real game artwork when a provider supplies it. If it is
        // missing or unavailable, show that provider's installed brand mark.
        Rectangle {
            id: glyphBox
            width: card.theme ? card.theme.px(96) : 96
            height: width
            radius: card.theme ? card.theme.radiusSmall : 10
            color: card.focused ? card.accent : (card.theme ? card.theme.surfaceRaised : "#1b1b24")
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: card.theme ? card.theme.px(26) : 26

            Image {
                id: cover
                anchors.fill: parent
                source: card.coverSource
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: true
                visible: status === Image.Ready
            }

            Image {
                id: providerFallback
                anchors.fill: parent
                anchors.margins: card.theme ? card.theme.px(18) : 18
                source: card.fallbackSource
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                visible: cover.status !== Image.Ready && status === Image.Ready
            }

            Text {
                anchors.centerIn: parent
                text: card.glyph
                visible: cover.status !== Image.Ready && providerFallback.status !== Image.Ready
                color: card.focused ? "#0a0a0c" : (card.theme ? card.theme.text : "#f4f4f7")
                font.family: card.theme ? card.theme.fontFamily : "Noto Sans"
                font.pixelSize: card.theme ? card.theme.px(34) : 34
                font.bold: true
            }
        }

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: card.theme ? card.theme.px(26) : 26
            spacing: card.theme ? card.theme.px(6) : 6

            Text {
                width: parent.width
                text: card.title
                color: card.theme ? card.theme.text : "#f4f4f7"
                font.family: card.theme ? card.theme.fontFamily : "Noto Sans"
                font.pixelSize: card.theme ? card.theme.px(26) : 26
                font.bold: true
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.WordWrap
            }

            Text {
                width: parent.width
                text: card.subtitle
                color: card.focused
                       ? (card.theme ? card.theme.accent : "#12BDF2")
                       : (card.theme ? card.theme.textDim : "#9c9caa")
                font.family: card.theme ? card.theme.fontFamily : "Noto Sans"
                font.pixelSize: card.theme ? card.theme.px(18) : 18
                elide: Text.ElideRight
            }
        }
    }

    Rectangle {
        anchors.fill: body
        radius: body.radius
        color: "transparent"
        border.width: card.hovered && !card.focused ? Math.max(1, Math.round(2 * (card.theme ? card.theme.u : 1))) : 0
        border.color: card.theme ? card.theme.brandYellow : "#F4C400"
        opacity: card.hovered && !card.focused ? 0.9 : 0
        z: 1
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: card.available ? Qt.PointingHandCursor : Qt.ForbiddenCursor
        onEntered: card.hovered = true
        onExited: card.hovered = false
        onClicked: {
            if (!card.available)
                return
            card.activated()
        }
    }
}
