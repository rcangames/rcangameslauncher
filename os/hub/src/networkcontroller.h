// RCAN Games Hub - network status and Wi-Fi (Module 3)
//
// Reads go straight to NetworkManager over the system bus (no privileges
// needed). Operations that need a secret or a privileged change are sent to
// rcan-helper, which validates the arguments and runs nmcli as root.

#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

class QTimer;

class NetworkController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool available READ available NOTIFY stateChanged)
    Q_PROPERTY(QString stateText READ stateText NOTIFY stateChanged)
    Q_PROPERTY(QString connectivityText READ connectivityText NOTIFY stateChanged)
    Q_PROPERTY(QString primaryConnection READ primaryConnection NOTIFY stateChanged)
    Q_PROPERTY(bool wifiEnabled READ wifiEnabled NOTIFY stateChanged)
    Q_PROPERTY(bool wifiPresent READ wifiPresent NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
    Q_PROPERTY(QVariantList networks READ networks NOTIFY networksChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(QString lastMessage READ lastMessage NOTIFY lastMessageChanged)

public:
    explicit NetworkController(QObject *parent = nullptr);

    bool available() const { return m_available; }
    QString stateText() const { return m_stateText; }
    QString connectivityText() const { return m_connectivityText; }
    QString primaryConnection() const { return m_primaryConnection; }
    bool wifiEnabled() const { return m_wifiEnabled; }
    bool wifiPresent() const { return m_wifiPresent; }
    bool busy() const { return m_busy; }
    QVariantList networks() const { return m_networks; }
    QString lastError() const { return m_lastError; }
    QString lastMessage() const { return m_lastMessage; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void scan();
    Q_INVOKABLE void setWifiEnabled(bool enabled);
    Q_INVOKABLE void connectTo(const QString &ssid, const QString &passphrase);

signals:
    void stateChanged();
    void networksChanged();
    void lastErrorChanged();
    void lastMessageChanged();

private:
    void setError(const QString &error);
    void setMessage(const QString &message);
    void setBusy(bool busy);
    void loadState();
    void loadAccessPoints(const QString &wifiDevicePath);
    QString wifiDevicePath() const;

    QTimer *m_timer = nullptr;
    bool m_available = false;
    bool m_wifiPresent = false;
    bool m_wifiEnabled = false;
    bool m_busy = false;
    QString m_stateText = QStringLiteral("bilinmiyor");
    QString m_connectivityText = QStringLiteral("bilinmiyor");
    QString m_primaryConnection;
    QVariantList m_networks;
    QString m_lastError;
    QString m_lastMessage;
    QString m_cachedWifiPath;
};
