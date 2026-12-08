// RCAN Games OS - privileged helper (Module 3)
//
// Deliberately minimal. The Hub runs as the unprivileged "gamer" user and can
// only do three privileged things, all of them here:
//
//   1. write /etc/rcan/session.conf (display settings) with strict validation
//   2. hand a Wi-Fi passphrase to NetworkManager (nmcli) after validating it
//   3. restart greetd so display settings take effect
//
// Every call is authorised by checking the caller's uid on the system bus:
// root or the player account (1000). Nothing else is accepted.

#pragma once

#include <QDBusContext>
#include <QObject>
#include <QString>
#include <QVariantMap>

class HelperService : public QObject, protected QDBusContext
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.rcangames.Helper1")

public:
    explicit HelperService(QObject *parent = nullptr);

public slots:
    QVariantMap GetSessionConfig();
    bool SetSessionConfig(const QVariantMap &config);
    QString WifiConnect(const QString &ssid, const QString &passphrase);
    bool RestartSession();
    QString Version();

private:
    bool authorize();
    bool validateConfig(const QVariantMap &config, QString *error) const;
    QString renderConfig(const QVariantMap &config) const;
};
