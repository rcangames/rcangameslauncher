#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QSurfaceFormat>
#include <QUrl>
#include <QDebug>

#include <unistd.h>

#include "installercontroller.h"

int main(int argc, char *argv[])
{
    if (::geteuid() != 0) {
        qCritical("rcan-installer must run as root from the live installer service");
        return 1;
    }
    qputenv("QT_ENABLE_HIGHDPI_SCALING", "0");
    if (qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM"))
        qputenv("QT_QPA_PLATFORM", "wayland;xcb");

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("rcan-installer"));
    app.setApplicationDisplayName(QStringLiteral("RCAN Games OS Kurulumu"));
    app.setOrganizationName(QStringLiteral("RCAN Games"));

    QSurfaceFormat format;
    format.setAlphaBufferSize(0);
    format.setSwapInterval(1);
    QSurfaceFormat::setDefaultFormat(format);

    InstallerController installer;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("installer"), &installer);
    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    const QUrl url = QUrl::fromLocalFile(
        QStringLiteral("/usr/local/share/rcan/hub/Installer.qml"));
    engine.load(url);
    if (engine.rootObjects().isEmpty()) {
        qCritical("rcan-installer: failed to load Installer.qml");
        return 1;
    }
    installer.refreshDisks();
    return app.exec();
}
