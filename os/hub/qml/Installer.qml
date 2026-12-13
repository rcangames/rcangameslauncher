import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Window {
    id: window
    width: 1280
    height: 800
    visible: true
    visibility: Window.FullScreen
    color: "#0b1018"
    title: "RCAN Games OS Kurulumu"

    property int page: 0
    property int diskIndex: 0
    property string filesystem: "btrfs"
    property string swapMode: "zram"
    property bool gamesPartition: false
    property string hostName: "rcan-games"
    property bool acknowledgeErase: false
    readonly property int minimumDiskGiB: (gamesPartition ? 98 : 34) + (swapMode === "partition" ? 8 : 0)
    readonly property var eligibleDisks: installer.disks.filter(function(disk) {
        return Number(disk.sizeBytes) >= minimumDiskGiB * 1024 * 1024 * 1024
    })

    readonly property color cyan: "#29c9df"
    readonly property color red: "#ef4658"
    readonly property color yellow: "#f3c94f"
    readonly property color panel: "#151e2b"
    readonly property color muted: "#9aa9ba"

    function selectedDisk() {
        return diskIndex >= 0 && diskIndex < eligibleDisks.length
               ? eligibleDisks[diskIndex].path : ""
    }

    function selectedDiskLabel() {
        return diskIndex >= 0 && diskIndex < eligibleDisks.length
               ? eligibleDisks[diskIndex].label : "Disk seçilmedi"
    }

    onEligibleDisksChanged: {
        diskIndex = 0
        acknowledgeErase = false
    }
    onDiskIndexChanged: acknowledgeErase = false
    onFilesystemChanged: acknowledgeErase = false
    onGamesPartitionChanged: acknowledgeErase = false
    onSwapModeChanged: acknowledgeErase = false

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#111b29" }
            GradientStop { position: 1; color: "#080d14" }
        }
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: 56
        spacing: 44

        ColumnLayout {
            Layout.preferredWidth: 300
            Layout.fillHeight: true
            spacing: 18
            Text { text: "RG"; color: "white"; font.pixelSize: 76; font.bold: true }
            Text { text: "RCAN GAMES OS"; color: window.cyan; font.pixelSize: 19; font.bold: true; letterSpacing: 2 }
            Rectangle { Layout.fillWidth: true; height: 3; color: window.red }
            Text { text: "KURULUM"; color: "white"; font.pixelSize: 30; font.bold: true }
            Text {
                Layout.fillWidth: true
                text: "Oyun sistemin birkaç adımda hazır."
                color: window.muted; wrapMode: Text.WordWrap; font.pixelSize: 17
            }
            Item { Layout.fillHeight: true }
            Repeater {
                model: ["Hoş geldin", "Disk ve ayarlar", "Son kontrol", "Kurulum"]
                delegate: RowLayout {
                    required property int index
                    required property string modelData
                    spacing: 12
                    Rectangle {
                        width: 30; height: 30; radius: 15
                        color: window.page >= index ? window.cyan : "#293747"
                        Text { anchors.centerIn: parent; text: index + 1; color: "#07121b"; font.bold: true }
                    }
                    Text { text: modelData; color: window.page === index ? "white" : window.muted; font.pixelSize: 16 }
                }
            }
            Item { Layout.fillHeight: true }
            Text { text: "RCAN Games • x86_64"; color: "#65778b"; font.pixelSize: 13 }
        }

        Rectangle { Layout.fillHeight: true; width: 1; color: "#2a394a" }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 22

            Text {
                Layout.fillWidth: true
                text: ["RCAN Games'e hoş geldin", "Kurulum seçenekleri", "Son bir kontrol", "Sistem kuruluyor"][window.page]
                color: "white"; font.pixelSize: 36; font.bold: true
            }
            Text {
                Layout.fillWidth: true
                text: ["Hızlı, sade ve oyun için tasarlanmış bir sistem.",
                       "Kurulum yapılacak diski ve temel seçenekleri belirle.",
                       "Devam ettiğinde seçtiğin diskin tamamı silinecek.",
                       "Kurulum günlükleri aşağıda görüntülenir. İşlem bitene kadar bilgisayarı kapatma."][window.page]
                color: window.muted; font.pixelSize: 17; wrapMode: Text.WordWrap
            }

            Item {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: window.page === 0
                Column {
                    anchors.centerIn: parent
                    spacing: 18
                    Text { text: "Merhaba!"; color: "white"; font.pixelSize: 52; font.bold: true }
                    Text { text: "RCAN Games OS kurulum sihirbazına hoş geldin."; color: window.muted; font.pixelSize: 20 }
                    Text { text: "Bu sihirbaz mevcut sistemi seçtiğin diske kurar."; color: window.muted; font.pixelSize: 17 }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: window.page === 1
                spacing: 14
                Text { text: "Hedef disk"; color: "white"; font.pixelSize: 18; font.bold: true }
                ComboBox {
                    id: diskBox
                    Layout.fillWidth: true
                    model: window.eligibleDisks
                    textRole: "label"
                    currentIndex: window.diskIndex
                    onActivated: window.diskIndex = currentIndex
                }
                Button { text: "Diskleri yeniden tara"; onClicked: installer.refreshDisks() }
                Text {
                    Layout.fillWidth: true
                    text: window.eligibleDisks.length === 0
                          ? "Bu seçeneklerle en az " + window.minimumDiskGiB + " GiB kapasiteli uygun disk bulunamadı."
                          : "Bu kurulum düzeni için gereken en düşük kapasite: " + window.minimumDiskGiB + " GiB."
                    color: window.eligibleDisks.length === 0 ? window.red : window.muted
                    wrapMode: Text.WordWrap
                    font.pixelSize: 14
                }
                Text { text: "Dosya sistemi"; color: "white"; font.pixelSize: 18; font.bold: true }
                RowLayout {
                    RadioButton { text: "Btrfs (önerilen)"; checked: window.filesystem === "btrfs"; onClicked: window.filesystem = "btrfs" }
                    RadioButton { text: "Ext4"; checked: window.filesystem === "ext4"; onClicked: window.filesystem = "ext4" }
                }
                CheckBox { text: "Oyunlar için ayrı bölüm oluştur (en az 98 GiB disk; oyunlara en az 32 GiB)"; checked: window.gamesPartition; onToggled: window.gamesPartition = checked }
                Text { text: "Swap"; color: "white"; font.pixelSize: 18; font.bold: true }
                ComboBox {
                    Layout.preferredWidth: 360
                    model: ["ZRAM (önerilen)", "Swap bölümü (8 GiB)", "Kapalı"]
                    currentIndex: window.swapMode === "zram" ? 0 : window.swapMode === "partition" ? 1 : 2
                    onActivated: window.swapMode = index === 0 ? "zram" : index === 1 ? "partition" : "none"
                }
                Text { text: "Bilgisayar adı"; color: "white"; font.pixelSize: 18; font.bold: true }
                TextField { Layout.preferredWidth: 360; text: window.hostName; onTextChanged: window.hostName = text }
                Text { text: "Not: Şu an yalnızca UEFI disk kurulumu destekleniyor."; color: window.yellow; font.pixelSize: 15 }
                Text { text: installer.error; color: window.red; wrapMode: Text.WordWrap }
            }

            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: window.page === 2
                spacing: 14
                Rectangle {
                    Layout.fillWidth: true; radius: 14; color: window.panel; border.color: window.red
                    Layout.preferredHeight: 180
                    Column {
                        anchors.fill: parent; anchors.margins: 22; spacing: 10
                        Text { text: "SİLİNECEK HEDEF"; color: window.red; font.bold: true; font.pixelSize: 15 }
                        Text { text: window.selectedDiskLabel(); color: "white"; font.pixelSize: 22; font.bold: true; wrapMode: Text.WordWrap }
                        Text { text: "Bu diskteki tüm bölümler ve dosyalar kalıcı olarak silinecek."; color: window.muted; font.pixelSize: 17; wrapMode: Text.WordWrap }
                    }
                }
                CheckBox {
                    text: "Seçtiğim diskin tamamen silineceğini anladım."
                    checked: window.acknowledgeErase
                    onToggled: window.acknowledgeErase = checked
                }
                Text { text: "Hedef disk: " + window.selectedDisk(); color: window.muted; font.pixelSize: 16 }
            }

            ColumnLayout {
                Layout.fillWidth: true; Layout.fillHeight: true
                visible: window.page === 3
                Text {
                    text: installer.running ? "Kurulum devam ediyor…" : installer.finished
                          ? (installer.succeeded ? "Kurulum tamamlandı" : "Kurulum başarısız")
                          : "Kurulum başlatılıyor…"
                    color: installer.succeeded ? window.cyan : "white"; font.pixelSize: 24; font.bold: true
                }
                ScrollView {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    TextArea { text: installer.output; readOnly: true; color: "#d5e1ec"; font.family: "monospace"; wrapMode: TextEdit.Wrap }
                }
                Text {
                    visible: installer.finished && installer.succeeded
                    Layout.fillWidth: true
                    text: "Yeniden başlatmadan önce kurulum USB'sini çıkar. Kurtarma konsolu için root parolası varsayılan olarak kilitli kalır; gerekirse Güvenli Mod'da \"passwd root\" komutuyla parola belirle."
                    color: window.yellow
                    wrapMode: Text.WordWrap
                    font.pixelSize: 15
                }
                Text { text: installer.error; color: window.red; wrapMode: Text.WordWrap }
                RowLayout {
                    visible: installer.finished && !installer.succeeded
                    Button {
                        text: "Ayarlara dön"
                        onClicked: {
                            window.acknowledgeErase = false
                            window.page = 1
                        }
                    }
                    Button {
                        text: "Aynı ayarlarla yeniden dene"
                        onClicked: installer.install(window.selectedDisk(), window.filesystem,
                                                     window.gamesPartition, window.swapMode, window.hostName)
                    }
                }
                Button { visible: installer.finished && installer.succeeded; text: "USB'yi çıkar ve yeniden başlat"; onClicked: installer.reboot() }
            }

            Item { Layout.fillHeight: true }

            RowLayout {
                Layout.fillWidth: true
                Button {
                    text: "Geri"
                    enabled: window.page > 0 && window.page < 3
                    onClicked: {
                        if (window.page === 2)
                            window.acknowledgeErase = false
                        window.page--
                    }
                }
                Item { Layout.fillWidth: true }
                Button {
                    visible: window.page !== 3
                    text: window.page === 2 ? "Diski sil ve kur" : "Devam et"
                    highlighted: true
                    enabled: window.page === 0
                            || (window.page === 1 && window.selectedDisk().length > 0)
                            || (window.page === 2 && window.acknowledgeErase && window.selectedDisk().length > 0)
                    onClicked: {
                        if (window.page === 0) window.page = 1
                        else if (window.page === 1) window.page = 2
                        else if (window.page === 2) {
                            window.page = 3
                            installer.install(window.selectedDisk(), window.filesystem,
                                              window.gamesPartition, window.swapMode, window.hostName)
                        } else Qt.quit()
                    }
                }
            }
        }
    }

}
