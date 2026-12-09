// RCAN Games Hub - entry point (Module 3)
//
// Runs as the "gamer" user inside gamescope. Nothing here needs privileges;
// the three operations that do (session config, Wi-Fi secrets, session restart)
// go through rcan-helper over the system bus.

#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QSurfaceFormat>
#include <QUrl>
#include <QDebug>

#include <cstdlib>

#include "hubcontroller.h"
#include "powercontroller.h"
#include "networkcontroller.h"
#include "settingscontroller.h"
#include "compatcontroller.h"
#include "unifiedgamingcontroller.h"
#include "systeminfo.h"
#include "gamepadrouter.h"

namespace {

QString qmlDirectory()
{
    const QByteArray override = qgetenv("RCAN_HUB_QML_DIR");
    if (!override.isEmpty())
        return QString::fromLocal8Bit(override);
    return QStringLiteral(RCAN_QML_DIR);
}

void configurePlatform()
{
    // gamescope is a Wayland compositor; xcb is only a fallback for running the
    // Hub on a developer machine. Qt accepts a semicolon separated list and
    // picks the first plugin that loads.
    if (qEnvironmentVariableIsEmpty("QT_QPA_PLATFORM"))
        qputenv("QT_QPA_PLATFORM", "wayland;xcb");

    // The Hub must scale with the television, never with disk-defined DPI.
    if (qEnvironmentVariableIsEmpty("QT_ENABLE_HIGHDPI_SCALING"))
        qputenv("QT_ENABLE_HIGHDPI_SCALING", "0");

    // Fractional scaling is handled by gamescope, not by the client.
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(
        Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);
}

} // namespace

int main(int argc, char *argv[])
{
    configurePlatform();

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("rcan-hub"));
    app.setApplicationDisplayName(QStringLiteral("RCAN Games Hub"));
    app.setOrganizationName(QStringLiteral("RCAN Games"));
    app.setApplicationVersion(QStringLiteral(RCAN_VERSION));

    // The Hub renders a lot of flat rectangles; an 8-bit framebuffer is enough
    // and saves bandwidth on 4K outputs.
    QSurfaceFormat format;
    format.setAlphaBufferSize(0);
    format.setSwapInterval(1);
    QSurfaceFormat::setDefaultFormat(format);

    HubController hub;
    PowerController power;
    NetworkController network;
    SettingsController settings;
    CompatController compat;
    UnifiedGamingController unified(&hub);
    SystemInfo system;
    GamepadRouter gamepad;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("hub"), &hub);
    engine.rootContext()->setContextProperty(QStringLiteral("power"), &power);
    engine.rootContext()->setContextProperty(QStringLiteral("network"), &network);
    engine.rootContext()->setContextProperty(QStringLiteral("rcanSettings"), &settings);
    engine.rootContext()->setContextProperty(QStringLiteral("compat"), &compat);
    engine.rootContext()->setContextProperty(QStringLiteral("unified"), &unified);
    engine.rootContext()->setContextProperty(QStringLiteral("sysinfo"), &system);
    engine.rootContext()->setContextProperty(QStringLiteral("gamepad"), &gamepad);
    engine.rootContext()->setContextProperty(QStringLiteral("appVersion"),
                                             QStringLiteral(RCAN_VERSION));

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     []() {
                         qCritical("rcan-hub: failed to create the QML root object");
                         QCoreApplication::exit(1);
                     },
                     Qt::QueuedConnection);

    const QString qmlDir = qmlDirectory();
    const QUrl rootUrl = QUrl::fromLocalFile(qmlDir + QStringLiteral("/Main.qml"));
    qInfo("rcan-hub %s: loading %s", RCAN_VERSION, qPrintable(rootUrl.toString()));

    engine.load(rootUrl);

    if (engine.rootObjects().isEmpty()) {
        qCritical("rcan-hub: no QML root object; check RCAN_HUB_QML_DIR (%s)",
                  qPrintable(qmlDir));
        return 1;
    }

    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst())) {
        gamepad.setTargetWindow(window);
        gamepad.start();
        window->requestActivate();
    } else {
        qWarning("rcan-hub: root object is not a Window; gamepad focus will not work");
    }

    return app.exec();
}
