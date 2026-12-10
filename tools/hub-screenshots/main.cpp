// RCAN Games Hub - headless screenshot tool.
//
// Test-only target: loads the real Main.qml with the real controllers and
// grabs every screen at 1920x1080. It runs on the Qt "offscreen" platform with
// the software renderer, so CI needs no GPU, display server or gamepad.
//
// Usage:
//   rcan-hub-screenshots <output-directory> [qml-directory]
//
// The QML directory defaults to RCAN_QML_DIR. QML warnings go to stderr, which
// the CI job saves as a log next to the images.

#include <QGuiApplication>
#include <QImage>
#include <QElapsedTimer>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QWindow>
#include <QUrl>
#include <QDir>
#include <QDebug>

#include "hubcontroller.h"
#include "powercontroller.h"
#include "networkcontroller.h"
#include "settingscontroller.h"
#include "compatcontroller.h"
#include "unifiedgamingcontroller.h"
#include "systeminfo.h"
#include "gamepadrouter.h"

namespace {

// Pump the event loop for a fixed time so layout, bindings and the first frame
// are complete before the grab.
void settle(int milliseconds)
{
    QElapsedTimer timer;
    timer.start();
    while (timer.elapsed() < milliseconds)
        QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
}

QString screenSlug(const QString &name)
{
    QString slug = name.toLower();
    static const QList<QPair<QChar, QString>> folds = {
        {QChar(0x0131), QStringLiteral("i")}, // dotless i
        {QChar(0x015F), QStringLiteral("s")}, // s-cedilla
        {QChar(0x011F), QStringLiteral("g")}, // g-breve
        {QChar(0x00FC), QStringLiteral("u")}, // u-diaeresis
        {QChar(0x00F6), QStringLiteral("o")}, // o-diaeresis
        {QChar(0x00E7), QStringLiteral("c")}, // c-cedilla
    };
    for (const auto &fold : folds)
        slug.replace(fold.first, fold.second);
    for (int i = 0; i < slug.size(); ++i) {
        if (!slug.at(i).isLetterOrNumber())
            slug[i] = QLatin1Char('_');
    }
    return slug;
}

bool grab(QQuickWindow *window, const QString &path)
{
    const QImage image = window->grabWindow();
    if (image.isNull()) {
        qCritical("screenshot: grabWindow returned no image for %s", qPrintable(path));
        return false;
    }
    if (!image.save(path, "PNG")) {
        qCritical("screenshot: cannot write %s", qPrintable(path));
        return false;
    }
    qInfo("screenshot: %s (%dx%d)", qPrintable(path), image.width(), image.height());
    return image.width() == 1920 && image.height() == 1080;
}

} // namespace

int main(int argc, char *argv[])
{
    // Offscreen platform plus the software Quick backend: deterministic output,
    // no GL driver, no compositor.
    qputenv("QT_QPA_PLATFORM", "offscreen");
    qputenv("QT_QUICK_BACKEND", "software");
    qputenv("QT_ENABLE_HIGHDPI_SCALING", "0");

    QGuiApplication app(argc, argv);
    app.setApplicationName(QStringLiteral("rcan-hub-screenshots"));
    app.setApplicationVersion(QStringLiteral(RCAN_VERSION));

    const QStringList args = app.arguments();
    if (args.size() < 2) {
        qCritical("usage: %s <output-directory> [qml-directory]", qPrintable(args.value(0)));
        return 2;
    }

    const QString outDir = args.at(1);
    QDir dir(outDir);
    if (!dir.exists() && !dir.mkpath(QStringLiteral("."))) {
        qCritical("screenshot: cannot create %s", qPrintable(outDir));
        return 2;
    }

    const QByteArray override = qgetenv("RCAN_HUB_QML_DIR");
    const QString qmlDir = args.size() > 2 ? args.at(2)
                          : (!override.isEmpty() ? QString::fromLocal8Bit(override)
                                                 : QStringLiteral(RCAN_QML_DIR));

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

    const QUrl rootUrl = QUrl::fromLocalFile(qmlDir + QStringLiteral("/Main.qml"));
    qInfo("screenshot: loading %s", qPrintable(rootUrl.toString()));
    engine.load(rootUrl);

    if (engine.rootObjects().isEmpty()) {
        qCritical("screenshot: no QML root object (RCAN_HUB_QML_DIR=%s)", qPrintable(qmlDir));
        return 1;
    }

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
    if (!window) {
        qCritical("screenshot: root object is not a QQuickWindow");
        return 1;
    }

    // The QML opens as a full-screen window, which the offscreen platform
    // reports as its default 800x800 screen. Switch to a plain window and set
    // the exact capture size before the first frame.
    window->setVisibility(QWindow::Windowed);
    window->resize(1920, 1080);
    settle(800);

    // The transient startup toast (missing rcan-compat on this host) must not
    // appear in the captures. It hides itself after 4.2 s.
    settle(4800);

    // Names must match Main.qml screenNames, in the same order.
    const QStringList names = {
        QStringLiteral("platforms"),
        QStringLiteral("library"),
        QStringLiteral("unified"),
        QStringLiteral("xbox"),
        QStringLiteral("settings"),
        QStringLiteral("performance"),
        QStringLiteral("network"),
        QStringLiteral("compatibility"),
        QStringLiteral("profile"),
    };

    // Warm-up pass: the carousel caches its scroll offset for the window size it
    // saw at load time (the offscreen screen is 800x800), so visit every screen
    // once at the final size before capturing.
    for (int index = 0; index < names.size(); ++index) {
        window->setProperty("screenIndex", index);
        settle(250);
    }
    window->setProperty("screenIndex", 0);
    settle(250);

    int failures = 0;
    for (int index = 0; index < names.size(); ++index) {
        window->setProperty("screenIndex", index);
        settle(450);
        const QString path = dir.filePath(QStringLiteral("s%1_%2_1920x1080.png")
                                              .arg(index)
                                              .arg(screenSlug(names.at(index))));
        if (!grab(window, path))
            ++failures;
    }

    // Overlays are part of the interface: capture both.
    window->setProperty("screenIndex", 0);
    window->setProperty("powerOpen", true);
    settle(450);
    if (!grab(window, dir.filePath(QStringLiteral("s9_power_1920x1080.png"))))
        ++failures;

    window->setProperty("powerOpen", false);
    window->setProperty("perfOpen", true);
    settle(450);
    if (!grab(window, dir.filePath(QStringLiteral("s10_performance_overlay_1920x1080.png"))))
        ++failures;

    window->setProperty("perfOpen", false);
    settle(150);

    qInfo("screenshot: done, %d failure(s)", failures);
    return failures == 0 ? 0 : 1;
}
