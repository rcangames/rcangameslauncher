// RCAN Games Hub - store launching and library state (Module 3)
//
// Every launch goes through /usr/local/bin/rcan-launch, the layer-2 allow-list
// gate. The Hub never executes a store client directly, so the policy lives in
// exactly one place.

#pragma once

#include <QObject>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

class HubController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVariantList stores READ stores NOTIFY storesChanged)
    Q_PROPERTY(QVariantList recent READ recent NOTIFY recentChanged)
    Q_PROPERTY(QVariantList steamGames READ steamGames NOTIFY steamGamesChanged)
    Q_PROPERTY(QVariantList localExeGames READ localExeGames NOTIFY localExeGamesChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool childRunning READ childRunning NOTIFY childRunningChanged)
    Q_PROPERTY(QString activeStore READ activeStore NOTIFY activeStoreChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(QString statusLine READ statusLine NOTIFY statusLineChanged)

public:
    explicit HubController(QObject *parent = nullptr);
    ~HubController() override;

    QVariantList stores() const { return m_stores; }
    QVariantList recent() const { return m_recent; }
    QVariantList steamGames() const { return m_steamGames; }
    QVariantList localExeGames() const { return m_localExeGames; }
    bool busy() const { return m_busy; }
    bool childRunning() const { return m_child != nullptr; }
    QString activeStore() const { return m_activeStore; }
    QString lastError() const { return m_lastError; }
    QString statusLine() const { return m_statusLine; }

    // Re-checks every allow-listed store with `rcan-launch --check`.
    Q_INVOKABLE void refresh();

    Q_INVOKABLE void launchStore(const QString &storeId);
    Q_INVOKABLE void launchSteamApp(const QString &appId);
    Q_INVOKABLE void launchBrowser(const QString &url);
    Q_INVOKABLE void refreshLocalExeGames();
    Q_INVOKABLE void addLocalExeGame(const QString &name, const QString &path, const QString &prefix);
    Q_INVOKABLE void removeLocalExeGame(const QString &id);
    Q_INVOKABLE void launchLocalExeGame(const QString &id);
    Q_INVOKABLE void launchRecent(int index);
    Q_INVOKABLE void stopChild();

signals:
    void storesChanged();
    void recentChanged();
    void steamGamesChanged();
    void localExeGamesChanged();
    void busyChanged();
    void childRunningChanged();
    void activeStoreChanged();
    void lastErrorChanged();
    void statusLineChanged();

private:
    struct StoreDescriptor {
        QString id;       // allow-list id
        QString title;
        QString subtitle;
        QString glyph;      // two letter monogram used when there is no artwork
        QString kind;       // "store" or "cloud"
        QString brandColor; // platform accent, shown even without a logo file
        QString logoFile;   // optional SVG in /usr/local/share/rcan/logos
    };

    static QList<StoreDescriptor> descriptors();

    void setBusy(bool busy);
    void setStatus(const QString &line);
    void setError(const QString &error);
    void checkAvailability();
    void runNextCheck();
    void loadRecent();
    void saveRecent();
    void loadSteamLibrary();
    void recordRecent(const QString &storeId, const QString &title, const QString &appId = {});
    void startChild(const QStringList &arguments, const QString &label);

    QString recentFilePath() const;

    QVariantList m_stores;
    QVariantList m_recent;
    QVariantList m_steamGames;
    QVariantList m_localExeGames;
    QProcess *m_checkProcess = nullptr;
    QProcess *m_child = nullptr;
    int m_checkIndex = 0;
    bool m_busy = false;
    QString m_activeStore;
    QString m_lastError;
    QString m_statusLine;
};
