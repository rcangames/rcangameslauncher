#include "powercontroller.h"

#include <QDBusConnection>
#include <QDBusError>
#include <QDBusInterface>
#include <QDBusMessage>
#include <QDebug>

namespace {
constexpr const char *kService = "org.freedesktop.login1";
constexpr const char *kPath = "/org/freedesktop/login1";
constexpr const char *kInterface = "org.freedesktop.login1.Manager";
}

PowerController::PowerController(QObject *parent)
    : QObject(parent)
{
    refreshCapabilities();
}

void PowerController::setError(const QString &error)
{
    m_lastError = error;
    emit lastErrorChanged();
    qWarning("rcan-hub: power: %s", qPrintable(error));
}

void PowerController::refreshCapabilities()
{
    QVariantMap caps;
    const QDBusConnection bus = QDBusConnection::systemBus();

    if (!bus.isConnected()) {
        setError(QStringLiteral("Sistem veri yolu kullanılamıyor"));
        return;
    }

    QDBusInterface manager(QLatin1String(kService), QLatin1String(kPath),
                           QLatin1String(kInterface), bus);
    if (!manager.isValid()) {
        setError(QStringLiteral("logind'e ulaşılamıyor: %1").arg(manager.lastError().message()));
        return;
    }

    const auto yes = [&manager](const char *name) {
        return manager.property(name).toString() == QLatin1String("yes");
    };

    caps.insert(QStringLiteral("powerOff"), yes("CanPowerOff"));
    caps.insert(QStringLiteral("reboot"), yes("CanReboot"));
    caps.insert(QStringLiteral("suspend"), yes("CanSuspend"));

    m_capabilities = caps;
    emit capabilitiesChanged();
}

void PowerController::powerOff()
{
    callManager(QStringLiteral("PowerOff"), QStringLiteral("powerOff"));
}

void PowerController::reboot()
{
    callManager(QStringLiteral("Reboot"), QStringLiteral("reboot"));
}

void PowerController::suspend()
{
    callManager(QStringLiteral("Suspend"), QStringLiteral("suspend"));
}

bool PowerController::callManager(const QString &method, const QString &action)
{
    const QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        setError(QStringLiteral("Sistem veri yolu kullanılamıyor"));
        return false;
    }

    QDBusInterface manager(QLatin1String(kService), QLatin1String(kPath),
                           QLatin1String(kInterface), bus);
    if (!manager.isValid()) {
        setError(QStringLiteral("logind'e ulaşılamıyor: %1").arg(manager.lastError().message()));
        return false;
    }

    setError(QString());

    // interactive=false: logind performs the action without prompting, which is
    // what the polkit YES rule for the player intends.
    const QDBusMessage reply = manager.call(method, false);
    if (reply.type() == QDBusMessage::ErrorMessage) {
        setError(QStringLiteral("İşlem başarısız (%1): %2").arg(method, reply.errorMessage()));
        return false;
    }

    emit actionRequested(action);
    return true;
}
