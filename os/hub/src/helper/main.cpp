// RCAN Games OS - privileged helper entry point (Module 3)
//
// Started by rcan-helper.service as root, on the system bus, with a tight
// systemd sandbox. Exits non-zero if it cannot own its bus name; systemd then
// retries according to the unit's restart policy.

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusError>
#include <QDebug>

#include "helperservice.h"

namespace {
constexpr const char *kService = "org.rcangames.Helper1";
constexpr const char *kPath = "/org/rcangames/Helper";
}

int main(int argc, char *argv[])
{
    QCoreApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("rcan-helper"));
    app.setOrganizationName(QStringLiteral("RCAN Games"));
    app.setApplicationVersion(QStringLiteral(RCAN_VERSION));

    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        qCritical("rcan-helper: cannot connect to the system bus: %s",
                  qPrintable(bus.lastError().message()));
        return 1;
    }

    HelperService service;
    if (!bus.registerObject(QLatin1String(kPath), &service,
                            QDBusConnection::ExportAllSlots)) {
        qCritical("rcan-helper: cannot register %s: %s", kPath,
                  qPrintable(bus.lastError().message()));
        return 1;
    }

    if (!bus.registerService(QLatin1String(kService))) {
        qCritical("rcan-helper: cannot own %s: %s", kService,
                  qPrintable(bus.lastError().message()));
        return 1;
    }

    qInfo("rcan-helper %s: listening on %s%s", RCAN_VERSION, kService, kPath);
    return app.exec();
}
