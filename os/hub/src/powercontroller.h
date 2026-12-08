// RCAN Games Hub - power actions through logind (Module 3)
//
// The Hub talks to org.freedesktop.login1 on the system bus. polkit allows the
// "gamer" user exactly these actions (see /etc/polkit-1/rules.d/
// 50-rcan-lockdown.rules); everything else is denied there, not here.

#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>

class PowerController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(QVariantMap capabilities READ capabilities NOTIFY capabilitiesChanged)

public:
    explicit PowerController(QObject *parent = nullptr);

    QString lastError() const { return m_lastError; }
    QVariantMap capabilities() const { return m_capabilities; }

    Q_INVOKABLE void powerOff();
    Q_INVOKABLE void reboot();
    Q_INVOKABLE void suspend();
    Q_INVOKABLE void refreshCapabilities();

signals:
    void lastErrorChanged();
    void capabilitiesChanged();
    // Emitted just before a successful call, so the UI can show a spinner.
    void actionRequested(const QString &action);

private:
    bool callManager(const QString &method, const QString &action);
    void setError(const QString &error);

    QString m_lastError;
    QVariantMap m_capabilities;
};
