#include "unifiedgamingcontroller.h"
#include "hubcontroller.h"

#include <QVariantMap>
#include <QFileInfo>
#include <QProcess>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QDir>
#include <QFile>
#include <QSet>
#include <QUrl>

UnifiedGamingController::UnifiedGamingController(HubController *hub, QObject *parent)
    : QObject(parent), m_hub(hub), m_settings(QStringLiteral("RCAN"), QStringLiteral("UnifiedGaming"))
{
    loadAccounts();
    if (m_hub) {
        connect(m_hub, &HubController::recentChanged,
                this, &UnifiedGamingController::rebuildGames);
        connect(m_hub, &HubController::steamGamesChanged,
                this, &UnifiedGamingController::rebuildGames);
    }
    rebuildProviders();
    rebuildGames();
}

void UnifiedGamingController::loadAccounts()
{
    for (const QString &id : { QStringLiteral("steam"), QStringLiteral("epic"),
                               QStringLiteral("gog"), QStringLiteral("xbox") }) {
        m_enabled[id] = m_settings.value(QStringLiteral("enabled/") + id,
            m_settings.value(QStringLiteral("connected/") + id, false)).toBool();
    }
}

void UnifiedGamingController::saveAccounts()
{
    for (auto it = m_enabled.cbegin(); it != m_enabled.cend(); ++it)
        m_settings.setValue(QStringLiteral("enabled/") + it.key(), it.value());
    m_settings.sync();
}

QString UnifiedGamingController::clientPath(const QString &id) const
{
    if (id == QStringLiteral("steam")) {
        const QString binary = QStringLiteral("/usr/bin/steam");
        return QFileInfo(binary).isExecutable() ? binary : QString();
    }
    if (id == QStringLiteral("epic") || id == QStringLiteral("gog")) {
        // Epic/GOG launches are routed through the fixed allow-list wrapper.
        // Report availability only when that exact wrapper target exists.
        const QString wrapper = QStringLiteral("/usr/local/bin/heroic");
        return QFileInfo(wrapper).isExecutable() ? wrapper : QString();
    }
    if (id == QStringLiteral("xbox")) {
        const QString launcher = QStringLiteral("/usr/local/bin/rcan-xcloud");
        return QFileInfo(launcher).isExecutable() ? launcher : QString();
    }
    return QString();
}

void UnifiedGamingController::openProviderClient(const QString &id)
{
    const QString path = clientPath(id);
    if (path.isEmpty()) {
        emit message(QStringLiteral("%1 istemcisi kurulu değil").arg(id));
        return;
    }

    // Never launch a provider binary directly from the UI process. The
    // root-owned allow-list launcher is the single policy gate.
    QString launchId = id;
    if (id == QStringLiteral("epic") || id == QStringLiteral("gog"))
        launchId = QStringLiteral("heroic");
    else if (id == QStringLiteral("xbox"))
        launchId = QStringLiteral("chromium-xcloud");

    if (!QProcess::startDetached(QStringLiteral("/usr/local/bin/rcan-launch"),
                                 {launchId})) {
        emit message(QStringLiteral("%1 başlatılamadı").arg(id));
        return;
    }
    emit message(QStringLiteral("%1 istemcisi açıldı").arg(id));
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
        m[QStringLiteral("enabled")] = m_enabled.value(p.id, false);
        m[QStringLiteral("clientInstalled")] = !clientPath(p.id).isEmpty();
        m_providers.append(m);
    }
    emit providersChanged();
}

void UnifiedGamingController::rebuildGames()
{
    m_games.clear();
    QSet<QString> recentSteamIds;
    if (m_hub) {
        for (const QVariant &recentValue : m_hub->recent()) {
            const QVariantMap recent = recentValue.toMap();
            if (recent.value(QStringLiteral("id")).toString() == QStringLiteral("steam")) {
                const QString recentId = recent.value(QStringLiteral("appId")).toString();
                if (!recentId.isEmpty())
                    recentSteamIds.insert(recentId);
            }
        }
    }
    // Steam
    if (m_enabled.value(QStringLiteral("steam"), false) && m_hub) {
        const QVariantList list = m_hub->steamGames();
        for (const auto &v : list) {
            const QVariantMap g = v.toMap();
            QVariantMap m;
            m[QStringLiteral("title")] = g.value(QStringLiteral("title"));
            m[QStringLiteral("gameId")] = g.value(QStringLiteral("appId"));
            m[QStringLiteral("provider")] = QStringLiteral("steam");
            m[QStringLiteral("installed")] = true;
            m[QStringLiteral("available")] = !clientPath(QStringLiteral("steam")).isEmpty();
            m[QStringLiteral("recent")] = recentSteamIds.contains(g.value(QStringLiteral("appId")).toString());
            m[QStringLiteral("favorite")] = m_settings.value(
                QStringLiteral("favorites/steam/") + g.value(QStringLiteral("appId")).toString(), false).toBool();
            m[QStringLiteral("update")] = false;
            m_games.append(m);
        }
    }
    // Epic/GOG from Heroic library (best effort)
    if (m_enabled.value(QStringLiteral("epic"), false) || m_enabled.value(QStringLiteral("gog"), false)) {
        const QString heroicConfig = QDir::homePath() + QStringLiteral("/.config/heroic");
        // Heroic stores game metadata under store/ or library/
        const QString flatpakHeroicConfig = QDir::homePath()
            + QStringLiteral("/.var/app/com.heroicgameslauncher.hgl/config/heroic");
        QStringList candidateFiles = {
            flatpakHeroicConfig + QStringLiteral("/store/library.json"),
            flatpakHeroicConfig + QStringLiteral("/library.json"),
            heroicConfig + QStringLiteral("/store/library.json"),
            heroicConfig + QStringLiteral("/library.json"),
            QDir::homePath() + QStringLiteral("/.var/app/com.heroicgameslauncher.hgl/data/heroic/store/library.json"),
            QDir::homePath() + QStringLiteral("/.local/share/heroic/store/library.json")
        };
        // Some Heroic layouts keep store exports in separate candidate files.
        // Merge all readable libraries and deduplicate by provider + app_name.
        QSet<QString> seenHeroicGames;
        for (const QString &path : candidateFiles) {
            QFile f(path);
            if (!f.exists()) continue;
            if (!f.open(QIODevice::ReadOnly)) continue;
            QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
            f.close();
            QJsonArray arr;
            if (doc.isArray()) arr = doc.array();
            else if (doc.isObject()) {
                QJsonObject o = doc.object();
                if (o.contains(QStringLiteral("games"))) arr = o.value(QStringLiteral("games")).toArray();
            }
            if (arr.isEmpty()) continue;
            for (const auto &val : arr) {
                QJsonObject g = val.toObject();
                QString title = g.value(QStringLiteral("title")).toString();
                if (title.isEmpty()) title = g.value(QStringLiteral("app_name")).toString();
                if (title.isEmpty()) title = g.value(QStringLiteral("appName")).toString();
                if (title.isEmpty()) continue;
                // Heroic GameInfo uses runner/app_name/is_installed. Accept
                // camelCase aliases as well for older cached library exports.
                QString runner = g.value(QStringLiteral("runner")).toString().toLower();
                QString store = g.value(QStringLiteral("store")).toString().toLower();
                QString provider;
                if (runner == QStringLiteral("legendary") || store == QStringLiteral("epic"))
                    provider = QStringLiteral("epic");
                else if (runner == QStringLiteral("gog") || store == QStringLiteral("gog"))
                    provider = QStringLiteral("gog");
                else
                    continue;
                if (!m_enabled.value(provider, false)) continue;
                const QString appName = g.value(QStringLiteral("app_name")).toString(
                    g.value(QStringLiteral("appName")).toString());
                if (appName.isEmpty()) continue;
                const QString gameKey = provider + QLatin1Char('/') + appName;
                if (seenHeroicGames.contains(gameKey)) continue;
                seenHeroicGames.insert(gameKey);
                const bool installed = g.contains(QStringLiteral("is_installed"))
                    ? g.value(QStringLiteral("is_installed")).toBool()
                    : g.value(QStringLiteral("isInstalled")).toBool(false);

                // Heroic GameInfo exposes artwork as art_cover/art_square.
                // Prefer the cover; use square art as a fallback. Convert
                // filesystem paths to file URLs while preserving remote URLs.
                QString artwork = g.value(QStringLiteral("art_cover")).toString();
                if (artwork.isEmpty() || artwork == QStringLiteral("fallback"))
                    artwork = g.value(QStringLiteral("art_square")).toString();
                if (!artwork.isEmpty() && artwork != QStringLiteral("fallback")) {
                    const QUrl artworkUrl(artwork);
                    if (artworkUrl.scheme().isEmpty()) {
                        const QFileInfo artworkFile(artwork);
                        if (artworkFile.exists() && artworkFile.isFile())
                            artwork = QUrl::fromLocalFile(artworkFile.absoluteFilePath()).toString();
                        else
                            artwork.clear();
                    } else if (artworkUrl.scheme() != QStringLiteral("http")
                               && artworkUrl.scheme() != QStringLiteral("https")
                               && artworkUrl.scheme() != QStringLiteral("file")) {
                        artwork.clear();
                    }
                }

                QVariantMap m;
                m[QStringLiteral("title")] = title;
                m[QStringLiteral("gameId")] = appName;
                m[QStringLiteral("provider")] = provider;
                m[QStringLiteral("coverSource")] = artwork;
                m[QStringLiteral("installed")] = installed;
                // Heroic handles installation prompts for owned, uninstalled games.
                m[QStringLiteral("available")] = !clientPath(provider).isEmpty();
                m[QStringLiteral("recent")] = false;
                m[QStringLiteral("favorite")] = m_settings.value(
                    QStringLiteral("favorites/") + provider + QLatin1Char('/') +
                    appName, false).toBool();
                m[QStringLiteral("update")] = false;
                m_games.append(m);
            }
        }
    }
    emit gamesChanged();
}

void UnifiedGamingController::refresh()
{
    // Re-read Heroic metadata and current provider state without restarting
    // HubController's asynchronous store-availability probe chain.
    rebuildProviders();
    rebuildGames();
    m_status = QStringLiteral("Yenilendi");
    emit statusChanged();
}

void UnifiedGamingController::connectProvider(const QString &id)
{
    const bool ok = !clientPath(id).isEmpty();

    if (ok) {
        m_enabled[id] = true;
        saveAccounts();
        rebuildProviders();
        rebuildGames();
        emit message(QStringLiteral("%1 sağlayıcısı Birleşik Kütüphane'de etkinleştirildi. Hesap oturumu doğrulanmadı; girişinizi sağlayıcı istemcisinde kontrol edin.").arg(id));
        // Open the client so the user can sign in.
        openProviderClient(id);
    } else {
        emit message(QStringLiteral("%1 istemcisi kurulu değil").arg(id));
    }
}

void UnifiedGamingController::disconnectProvider(const QString &id)
{
    m_enabled[id] = false;
    saveAccounts();
    rebuildProviders();
    rebuildGames();
    emit message(QStringLiteral("%1 sağlayıcısı Birleşik Kütüphane görünümünde devre dışı bırakıldı.").arg(id));
}

bool UnifiedGamingController::isEnabled(const QString &id) const
{
    return m_enabled.value(id, false);
}

void UnifiedGamingController::toggleFavorite(const QString &provider, const QString &gameId)
{
    if (gameId.isEmpty() || (provider != QStringLiteral("steam")
        && provider != QStringLiteral("epic") && provider != QStringLiteral("gog")))
        return;
    const QString key = QStringLiteral("favorites/") + provider + QLatin1Char('/') + gameId;
    const bool next = !m_settings.value(key, false).toBool();
    m_settings.setValue(key, next);
    m_settings.sync();
    rebuildGames();
}

void UnifiedGamingController::launchGame(const QString &provider, const QString &gameId)
{
    if (provider == QStringLiteral("steam")) {
        emit message(QStringLiteral("Steam oyunu başlatılıyor: %1").arg(gameId));
        if (m_hub) m_hub->launchSteamApp(gameId);
    } else if (provider == QStringLiteral("epic") || provider == QStringLiteral("gog")) {
        if (gameId.trimmed().isEmpty() || gameId.size() > 256) {
            emit message(QStringLiteral("Heroic oyunu için geçerli bir uygulama kimliği bulunamadı."));
            return;
        }

        // Heroic's protocol handler expects heroic://launch/<app_name>.
        // It resolves the runner itself (Legendary, GOG or sideload) from
        // the registered game metadata. Encode the path so IDs cannot alter
        // the protocol command or add extra path segments.
        QUrl uri;
        uri.setScheme(QStringLiteral("heroic"));
        uri.setHost(QStringLiteral("launch"));
        uri.setPath(QLatin1Char('/') + gameId);
        const QString encodedUri = uri.toString(QUrl::FullyEncoded);
        if (!QProcess::startDetached(QStringLiteral("/usr/local/bin/rcan-launch"),
                                     {QStringLiteral("heroic"), QStringLiteral("--no-gui"), encodedUri})) {
            emit message(QStringLiteral("Heroic oyunu başlatılamadı: %1").arg(gameId));
            return;
        }
        emit message(QStringLiteral("Heroic üzerinden oyun başlatma isteği gönderildi: %1").arg(gameId));
    } else if (provider == QStringLiteral("xbox")) {
        emit message(QStringLiteral("Xbox istemcisi üzerinden başlatılıyor: %1").arg(gameId));
        openProviderClient(provider);
    } else {
        emit message(QStringLiteral("%1 için başlatma henüz desteklenmiyor").arg(provider));
    }
}
