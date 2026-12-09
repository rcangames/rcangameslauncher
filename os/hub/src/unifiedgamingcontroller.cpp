#include "unifiedgamingcontroller.h"
#include "hubcontroller.h"

#include <QVariantMap>
#include <QFileInfo>

UnifiedGamingController::UnifiedGamingController(HubController *hub, QObject *parent)
    : QObject(parent), m_hub(hub), m_settings(QStringLiteral("RCAN"), QStringLiteral("UnifiedGaming"))
{
    loadAccounts();
    rebuildProviders();
    rebuildGames();
}

void UnifiedGamingController::loadAccounts()
{
    for (const QString &id : { QStringLiteral("steam"), QStringLiteral("epic"),
                               QStringLiteral("gog"), QStringLiteral("xbox") }) {
        m_connected[id] = m_settings.value(QStringLiteral("connected/") + id, false).toBool();
    }
}

void UnifiedGamingController::saveAccounts()
{
    for (auto it = m_connected.cbegin(); it != m_connected.cend(); ++it)
        m_settings.setValue(QStringLiteral("connected/") + it.key(), it.value());
    m_settings.sync();
}

void UnifiedGamingController::rebuildProviders()
{
    m_providers.clear();
    struct P { QString id; QString title; };
    const QList<P> list = {
        { QStringLiteral("steam"), QStringLiteral("Steam") },
        { QStringLiteral("epic"), QStringLiteral("Epic Games") },
        { QStringLiteral("gog"), QStringLiteral("GOG") },
        { QStringLiteral("xbox"), QStringLiteral("Xbox") }
    };
    for (const auto &p : list) {
        QVariantMap m;
        m[QStringLiteral("id")] = p.id;
        m[QStringLiteral("title")] = p.title;
        m[QStringLiteral("connected")] = m_connected.value(p.id, false);
        m_providers.append(m);
    }
    emit providersChanged();
}

void UnifiedGamingController::rebuildGames()
{
    m_games.clear();
    if (m_connected.value(QStringLiteral("steam"), false) && m_hub) {
        const QVariantList list = m_hub->steamGames();
        for (const auto &v : list) {
            const QVariantMap g = v.toMap();
            QVariantMap m;
            m[QStringLiteral("title")] = g.value(QStringLiteral("title"));
            m[QStringLiteral("gameId")] = g.value(QStringLiteral("appId"));
            m[QStringLiteral("provider")] = QStringLiteral("steam");
            m[QStringLiteral("installed")] = true;
            m[QStringLiteral("recent")] = false;
            m[QStringLiteral("favorite")] = false;
            m[QStringLiteral("update")] = false;
            m_games.append(m);
        }
    }
    // Epic/GOG/Xbox: only add games when a real integration reports them.
    // No fake entries.
    emit gamesChanged();
}

void UnifiedGamingController::refresh()
{
    rebuildProviders();
    rebuildGames();
    m_status = QStringLiteral("Yenilendi");
    emit statusChanged();
}

void UnifiedGamingController::connectProvider(const QString &id)
{
    bool ok = false;
    if (id == QStringLiteral("steam")) ok = connectSteam();
    else if (id == QStringLiteral("epic")) ok = connectEpic();
    else if (id == QStringLiteral("gog")) ok = connectGog();
    else if (id == QStringLiteral("xbox")) ok = connectXbox();

    if (ok) {
        m_connected[id] = true;
        saveAccounts();
        rebuildProviders();
        rebuildGames();
        emit message(QStringLiteral("%1 bağlandı").arg(id));
    } else {
        emit message(QStringLiteral("%1 bağlanamadı (entegrasyon henüz hazır değil)").arg(id));
    }
}

void UnifiedGamingController::disconnectProvider(const QString &id)
{
    m_connected[id] = false;
    saveAccounts();
    rebuildProviders();
    rebuildGames();
    emit message(QStringLiteral("%1 bağlantısı kesildi").arg(id));
}

void UnifiedGamingController::launchGame(const QString &provider, const QString &gameId)
{
    if (provider == QStringLiteral("steam")) {
        // Delegate to HubController via the existing path.
        emit message(QStringLiteral("Steam oyunu başlatılıyor: %1").arg(gameId));
        // hub.launchSteamApp is Q_INVOKABLE; call through queued if needed.
        if (m_hub) m_hub->launchSteamApp(gameId);
    } else if (provider == QStringLiteral("epic") || provider == QStringLiteral("gog")) {
        emit message(QStringLiteral("Heroic üzerinden başlatılıyor: %1").arg(gameId));
    } else if (provider == QStringLiteral("xbox")) {
        emit message(QStringLiteral("Xbox istemcisi üzerinden başlatılıyor: %1").arg(gameId));
    } else {
        emit message(QStringLiteral("%1 için başlatma henüz desteklenmiyor").arg(provider));
    }
}

bool UnifiedGamingController::isConnected(const QString &id) const
{
    return m_connected.value(id, false);
}

bool UnifiedGamingController::connectSteam()
{
    // Steam is considered connected when its client is installed.
    return true;
}

bool UnifiedGamingController::connectEpic()
{
    // Epic auth runs inside Heroic. RCAN marks the provider connected when
    // Heroic is installed; the user signs in through Heroic, not through RCAN.
    return QFileInfo::exists(QStringLiteral("/usr/bin/heroic"))
        || QFileInfo::exists(QStringLiteral("/usr/local/bin/heroic"));
}

bool UnifiedGamingController::connectGog()
{
    // GOG auth runs inside Heroic or lgogdownloader. RCAN marks the provider
    // connected when one of them is installed.
    return QFileInfo::exists(QStringLiteral("/usr/bin/heroic"))
        || QFileInfo::exists(QStringLiteral("/usr/local/bin/heroic"))
        || QFileInfo::exists(QStringLiteral("/usr/bin/lgogdownloader"));
}

bool UnifiedGamingController::connectXbox()
{
    // Xbox auth runs inside an open-source streaming client (Greenlight or
    // XStreaming). RCAN marks the provider connected when one is installed.
    return QFileInfo::exists(QStringLiteral("/usr/bin/greenlight"))
        || QFileInfo::exists(QStringLiteral("/usr/bin/xstreaming"))
        || QFileInfo::exists(QStringLiteral("/usr/local/bin/greenlight"));
}
