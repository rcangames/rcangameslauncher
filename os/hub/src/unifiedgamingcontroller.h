#pragma once

#include <QObject>
#include <QVariantList>
#include <QVariantMap>
#include <QString>
#include <QSettings>
#include <QMap>

class HubController;

// Provider ids: steam, epic, gog, xbox
class UnifiedGamingController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList providers READ providers NOTIFY providersChanged)
    Q_PROPERTY(QVariantList games READ games NOTIFY gamesChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)

public:
    explicit UnifiedGamingController(HubController *hub, QObject *parent = nullptr);

    QVariantList providers() const { return m_providers; }
    QVariantList games() const { return m_games; }
    QString status() const { return m_status; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void connectProvider(const QString &id);
    Q_INVOKABLE void disconnectProvider(const QString &id);
    Q_INVOKABLE void launchGame(const QString &provider, const QString &gameId);
    Q_INVOKABLE void toggleFavorite(const QString &provider, const QString &gameId);
    Q_INVOKABLE void openProviderClient(const QString &id);
    Q_INVOKABLE QString clientPath(const QString &id) const;
    Q_INVOKABLE bool isEnabled(const QString &id) const;

signals:
    void providersChanged();
    void gamesChanged();
    void statusChanged();
    void message(const QString &text);

private:
    void loadAccounts();
    void saveAccounts();
    void rebuildProviders();
    void rebuildGames();
    bool connectSteam();
    bool connectEpic();
    bool connectGog();
    bool connectXbox();

    HubController *m_hub;
    QSettings m_settings;
    QVariantList m_providers;
    QVariantList m_games;
    QString m_status;
    // Enabled state per provider (not an authenticated account session).
    QMap<QString, bool> m_enabled;
};
