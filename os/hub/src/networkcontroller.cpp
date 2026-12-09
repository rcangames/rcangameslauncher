#include "networkcontroller.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusError>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusReply>
#include <QDBusVariant>
#include <QDebug>
#include <QTimer>

#include <algorithm>

namespace {

constexpr const char *kNmService = "org.freedesktop.NetworkManager";
constexpr const char *kNmPath = "/org/freedesktop/NetworkManager";
constexpr const char *kNmInterface = "org.freedesktop.NetworkManager";
constexpr const char *kNmDeviceInterface = "org.freedesktop.NetworkManager.Device";
constexpr const char *kNmWirelessInterface = "org.freedesktop.NetworkManager.Device.Wireless";
constexpr const char *kNmApInterface = "org.freedesktop.NetworkManager.AccessPoint";
constexpr const char *kPropsInterface = "org.freedesktop.DBus.Properties";

constexpr const char *kHelperService = "org.rcangames.Helper1";
constexpr const char *kHelperPath = "/org/rcangames/Helper";
constexpr const char *kHelperInterface = "org.rcangames.Helper1";

// NetworkManager enum values, from NetworkManager.h.
QString nmStateText(uint state)
{
    switch (state) {
    case 0: return QStringLiteral("bilinmiyor");
    case 10: return QStringLiteral("uykuda");
    case 20: return QStringLiteral("bağlı değil");
    case 30: return QStringLiteral("bağlantı kesiliyor");
    case 40: return QStringLiteral("bağlanıyor");
    case 50: return QStringLiteral("bağlı (yerel)");
    case 60: return QStringLiteral("yerel ağ");
    case 70: return QStringLiteral("bağlı");
    case 80: return QStringLiteral("devre dışı bırakılıyor");
    case 90: return QStringLiteral("başarısız");
    default: return QStringLiteral("durum %1").arg(state);
    }
}

QString nmConnectivityText(uint connectivity)
{
    switch (connectivity) {
    case 0: return QStringLiteral("çevrimdışı");
    case 1: return QStringLiteral("internet yok");
    case 2: return QStringLiteral("kısıtlı");
    case 3: return QStringLiteral("giriş portalı");
    case 4: return QStringLiteral("çevrimiçi");
    default: return QStringLiteral("bilinmiyor");
    }
}

// NM returns "Ssid" as an 'ay' (byte array); QVariant wrapping needs unwrapping.
QByteArray byteArrayFromArgument(const QVariant &value)
{
    if (value.canConvert<QDBusArgument>()) {
        const QDBusArgument argument = value.value<QDBusArgument>();
        QByteArray bytes;
        argument >> bytes;
        return bytes;
    }
    return value.toByteArray();
}

bool isSecured(uint flags, uint wpaFlags, uint rsnFlags)
{
    // NM_802_11_AP_FLAGS_PRIVACY = 0x1
    const bool privacy = (flags & 0x1) != 0;
    return privacy || wpaFlags != 0 || rsnFlags != 0;
}

} // namespace

NetworkController::NetworkController(QObject *parent)
    : QObject(parent)
{
    m_timer = new QTimer(this);
    m_timer->setInterval(8000);
    connect(m_timer, &QTimer::timeout, this, &NetworkController::refresh);

    refresh();
    m_timer->start();
}

void NetworkController::setError(const QString &error)
{
    m_lastError = error;
    emit lastErrorChanged();
    if (!error.isEmpty())
        qWarning("rcan-hub: network: %s", qPrintable(error));
}

void NetworkController::setMessage(const QString &message)
{
    m_lastMessage = message;
    emit lastMessageChanged();
}

void NetworkController::setBusy(bool busy)
{
    if (m_busy == busy)
        return;
    m_busy = busy;
    emit stateChanged();
}

QString NetworkController::wifiDevicePath() const
{
    return m_cachedWifiPath;
}

void NetworkController::refresh()
{
    loadState();

    if (m_wifiPresent) {
        loadAccessPoints(wifiDevicePath());
    } else if (!m_networks.isEmpty()) {
        m_networks.clear();
        emit networksChanged();
    }
}

void NetworkController::loadState()
{
    const QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        m_available = false;
        m_stateText = QStringLiteral("sistem veri yolu kullanılamıyor");
        emit stateChanged();
        return;
    }

    QDBusInterface manager(QLatin1String(kNmService), QLatin1String(kNmPath),
                           QLatin1String(kNmInterface), bus);
    if (!manager.isValid()) {
        m_available = false;
        m_stateText = QStringLiteral("NetworkManager çalışmıyor");
        m_connectivityText = QStringLiteral("bilinmiyor");
        emit stateChanged();
        return;
    }

    m_available = true;
    m_stateText = nmStateText(manager.property("State").toUInt());
    m_connectivityText = nmConnectivityText(manager.property("Connectivity").toUInt());
    m_wifiEnabled = manager.property("WirelessEnabled").toBool();

    // Primary connection name, for the header status line.
    m_primaryConnection.clear();
    const QVariant primary = manager.property("PrimaryConnection");
    if (primary.canConvert<QDBusObjectPath>()) {
        const QString path = primary.value<QDBusObjectPath>().path();
        if (path != QLatin1String("/"))
            m_primaryConnection = path.section(QLatin1Char('/'), -1);
    }

    // Find the first Wi-Fi device once and cache its object path.
    m_wifiPresent = false;
    m_cachedWifiPath.clear();

    const QDBusReply<QList<QDBusObjectPath>> devices = manager.call(QStringLiteral("GetDevices"));
    if (devices.isValid()) {
        for (const QDBusObjectPath &devicePath : devices.value()) {
            QDBusInterface device(QLatin1String(kNmService), devicePath.path(),
                                  QLatin1String(kNmDeviceInterface), bus);
            if (!device.isValid())
                continue;
            // NM_DEVICE_TYPE_WIFI = 2
            if (device.property("DeviceType").toUInt() == 2) {
                m_wifiPresent = true;
                m_cachedWifiPath = devicePath.path();
                break;
            }
        }
    }

    emit stateChanged();
}

void NetworkController::loadAccessPoints(const QString &devicePath)
{
    if (devicePath.isEmpty())
        return;

    const QDBusConnection bus = QDBusConnection::systemBus();
    QDBusInterface wireless(QLatin1String(kNmService), devicePath,
                            QLatin1String(kNmWirelessInterface), bus);
    if (!wireless.isValid())
        return;

    const QString activeAp = wireless.property("ActiveAccessPoint")
                                 .value<QDBusObjectPath>()
                                 .path();

    const QDBusReply<QList<QDBusObjectPath>> aps = wireless.call(QStringLiteral("GetAccessPoints"));
    if (!aps.isValid())
        return;

    QVariantList found;
    QStringList seen;

    for (const QDBusObjectPath &apPath : aps.value()) {
        QDBusInterface ap(QLatin1String(kNmService), apPath.path(),
                          QLatin1String(kNmApInterface), bus);
        if (!ap.isValid())
            continue;

        const QString ssid = QString::fromUtf8(byteArrayFromArgument(ap.property("Ssid")));
        if (ssid.isEmpty())
            continue; // hidden network: nothing selectable to show
        if (seen.contains(ssid))
            continue; // keep the strongest BSSID for a given SSID
        seen.append(ssid);

        const uint flags = ap.property("Flags").toUInt();
        const uint wpa = ap.property("WpaFlags").toUInt();
        const uint rsn = ap.property("RsnFlags").toUInt();

        QVariantMap entry;
        entry.insert(QStringLiteral("ssid"), ssid);
        entry.insert(QStringLiteral("strength"), static_cast<int>(ap.property("Strength").toUInt()));
        entry.insert(QStringLiteral("secured"), isSecured(flags, wpa, rsn));
        entry.insert(QStringLiteral("active"), apPath.path() == activeAp);
        found.append(entry);
    }

    std::sort(found.begin(), found.end(), [](const QVariant &a, const QVariant &b) {
        const auto left = a.toMap();
        const auto right = b.toMap();
        if (left.value(QStringLiteral("active")).toBool() != right.value(QStringLiteral("active")).toBool())
            return left.value(QStringLiteral("active")).toBool();
        return left.value(QStringLiteral("strength")).toInt()
               > right.value(QStringLiteral("strength")).toInt();
    });

    m_networks = found;
    emit networksChanged();
}

void NetworkController::scan()
{
    if (!m_wifiPresent || m_cachedWifiPath.isEmpty())
        return;

    const QDBusConnection bus = QDBusConnection::systemBus();
    QDBusInterface wireless(QLatin1String(kNmService), m_cachedWifiPath,
                            QLatin1String(kNmWirelessInterface), bus);
    if (!wireless.isValid()) {
        setError(QStringLiteral("Wi-Fi aygıtına ulaşılamıyor"));
        return;
    }

    setError(QString());
    setMessage(QStringLiteral("Ağlar aranıyor…"));

    // a{sv} with no options; NM scans asynchronously and updates the AP list.
    QDBusMessage reply = wireless.call(QStringLiteral("RequestScan"), QVariantMap());
    if (reply.type() == QDBusMessage::ErrorMessage) {
        setError(QStringLiteral("Arama başarısız: %1").arg(reply.errorMessage()));
        return;
    }

    QTimer::singleShot(2500, this, &NetworkController::refresh);
}

void NetworkController::setWifiEnabled(bool enabled)
{
    const QDBusConnection bus = QDBusConnection::systemBus();
    QDBusInterface properties(QLatin1String(kNmService), QLatin1String(kNmPath),
                              QLatin1String(kPropsInterface), bus);
    if (!properties.isValid()) {
        setError(QStringLiteral("NetworkManager'a ulaşılamıyor"));
        return;
    }

    setError(QString());
    const QDBusMessage reply = properties.call(
        QStringLiteral("Set"),
        QLatin1String(kNmInterface),
        QStringLiteral("WirelessEnabled"),
        QVariant::fromValue(QDBusVariant(enabled)));

    if (reply.type() == QDBusMessage::ErrorMessage) {
        setError(QStringLiteral("Wi-Fi durumu değiştirilemedi: %1").arg(reply.errorMessage()));
        return;
    }

    setMessage(enabled ? QStringLiteral("Wi-Fi açıldı") : QStringLiteral("Wi-Fi kapatıldı"));
    QTimer::singleShot(800, this, &NetworkController::refresh);
}

void NetworkController::connectTo(const QString &ssid, const QString &passphrase)
{
    if (ssid.isEmpty()) {
        setError(QStringLiteral("Ağ seçilmedi"));
        return;
    }

    // The helper is the only component that may hand a passphrase to
    // NetworkManager, and only after validating it.
    const QDBusConnection bus = QDBusConnection::systemBus();
    QDBusInterface helper(QLatin1String(kHelperService), QLatin1String(kHelperPath),
                          QLatin1String(kHelperInterface), bus);
    if (!helper.isValid()) {
        setError(QStringLiteral("rcan-helper çalışmıyor; yeni bir ağa bağlanılamıyor"));
        return;
    }

    setError(QString());
    setBusy(true);
    setMessage(QStringLiteral("%1 ağına bağlanılıyor…").arg(ssid));

    QDBusPendingCall call = helper.asyncCall(QStringLiteral("WifiConnect"), ssid, passphrase);
    auto *watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, watcher, ssid](QDBusPendingCallWatcher *) {
                QDBusPendingReply<QString> reply = *watcher;
                watcher->deleteLater();
                setBusy(false);

                if (reply.isError()) {
                    setError(QStringLiteral("Bağlantı başarısız: %1").arg(reply.error().message()));
                    return;
                }

                const QString error = reply.value();
                if (!error.isEmpty()) {
                    setError(error);
                    return;
                }

                setMessage(QStringLiteral("%1 ağına bağlandı").arg(ssid));
                QTimer::singleShot(1200, this, &NetworkController::refresh);
            });
}
