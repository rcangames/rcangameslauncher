#include "settingscontroller.h"

#include <QDBusConnection>
#include <QDBusError>
#include <QDBusInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDebug>
#include <QFile>
#include <QRegularExpression>

namespace {
const char *kSessionConf = "/etc/rcan/session.conf";
constexpr const char *kHelperService = "org.rcangames.Helper1";
constexpr const char *kHelperPath = "/org/rcangames/Helper";
constexpr const char *kHelperInterface = "org.rcangames.Helper1";

// Reads KEY=value / KEY="value" from the shell-style config file.
QString readValue(const QString &content, const QString &key)
{
    const QRegularExpression expression(
        QStringLiteral("^\\s*%1\\s*=\\s*\"?([^\"\\n]*)\"?").arg(QRegularExpression::escape(key)),
        QRegularExpression::MultilineOption);
    const auto match = expression.match(content);
    if (!match.hasMatch())
        return {};
    return match.captured(1).trimmed();
}
} // namespace

SettingsController::SettingsController(QObject *parent)
    : QObject(parent)
{
    reload();
}

void SettingsController::setBusy(bool busy)
{
    if (m_busy == busy)
        return;
    m_busy = busy;
    emit busyChanged();
}

void SettingsController::setMessage(const QString &message)
{
    m_message = message;
    emit messageChanged();
}

void SettingsController::setError(const QString &error)
{
    m_lastError = error;
    emit lastErrorChanged();
    if (!error.isEmpty())
        qWarning("rcan-hub: settings: %s", qPrintable(error));
}

void SettingsController::reload()
{
    QFile file(QString::fromLatin1(kSessionConf));
    if (!file.open(QIODevice::ReadOnly)) {
        setError(QStringLiteral("%1 okunamadı").arg(QString::fromLatin1(kSessionConf)));
        return;
    }

    const QString content = QString::fromUtf8(file.readAll());

    const int width = readValue(content, QStringLiteral("RCAN_DISPLAY_WIDTH")).toInt();
    const int height = readValue(content, QStringLiteral("RCAN_DISPLAY_HEIGHT")).toInt();
    const int refresh = readValue(content, QStringLiteral("RCAN_REFRESH_RATE")).toInt();

    if (width != m_displayWidth || height != m_displayHeight || refresh != m_refreshRate) {
        m_displayWidth = width;
        m_displayHeight = height;
        m_refreshRate = refresh;
        emit settingsChanged();
    }

    const QString vrr = readValue(content, QStringLiteral("RCAN_ADAPTIVE_SYNC"));
    m_adaptiveSync = (vrr != QLatin1String("off") && vrr != QLatin1String("0"));
    emit settingsChanged();

    const QString hdrValue = readValue(content, QStringLiteral("RCAN_HDR"));
    m_hdr = (hdrValue == QLatin1String("on") || hdrValue == QLatin1String("1"));
    emit settingsChanged();

    const QString scalerValue = readValue(content, QStringLiteral("RCAN_SCALER"));
    if (!scalerValue.isEmpty() && scalerValue != QLatin1String("auto"))
        m_scaler = scalerValue;

    const QString cursorThemeValue = readValue(content, QStringLiteral("RCAN_CURSOR_THEME"));
    static const QStringList cursorThemes = {
        QStringLiteral("RCAN-Cyan"), QStringLiteral("RCAN-Red"), QStringLiteral("RCAN-Yellow")};
    m_cursorTheme = cursorThemes.contains(cursorThemeValue)
        ? cursorThemeValue : QStringLiteral("RCAN-Cyan");

    const int cursorSizeValue = readValue(content, QStringLiteral("RCAN_CURSOR_SIZE")).toInt();
    m_cursorSize = (cursorSizeValue == 32 || cursorSizeValue == 48 || cursorSizeValue == 64) ? cursorSizeValue : 32;

    const QString appearanceValue = readValue(content, QStringLiteral("RCAN_APPEARANCE"));
    static const QStringList appearances = {
        QStringLiteral("rcan"), QStringLiteral("black"), QStringLiteral("white")};
    m_appearance = appearances.contains(appearanceValue)
        ? appearanceValue : QStringLiteral("rcan");
    emit settingsChanged();
}

void SettingsController::apply(int width, int height, int refresh, bool adaptiveSync,
                               bool hdr, const QString &scaler, const QString &cursorTheme,
                               const QString &appearance, int cursorSize)
{
    // Mirror of the helper's validation, so an invalid combination never leaves
    // the UI: the helper is still the authority.
    const QList<QPair<int, int>> resolutions = {
        {0, 0}, {1280, 720}, {1920, 1080}, {2560, 1440}, {3840, 2160}};
    if (!resolutions.contains({width, height})) {
        setError(QStringLiteral("Desteklenmeyen çözünürlük: %1x%2").arg(width).arg(height));
        return;
    }

    if (!QList<int>{0, 60, 120, 144, 165, 240}.contains(refresh)) {
        setError(QStringLiteral("Desteklenmeyen yenileme hızı: %1 Hz").arg(refresh));
        return;
    }

    const QList<QString> scalers = {QStringLiteral("fsr"), QStringLiteral("nis"),
                                    QStringLiteral("integer"), QStringLiteral("stretch"),
                                    QStringLiteral("none")};
    if (!scalers.contains(scaler)) {
        setError(QStringLiteral("Desteklenmeyen ölçekleyici: '%1'").arg(scaler));
        return;
    }

    static const QStringList cursorThemes = {
        QStringLiteral("RCAN-Cyan"), QStringLiteral("RCAN-Red"), QStringLiteral("RCAN-Yellow")};
    if (!cursorThemes.contains(cursorTheme)) {
        setError(QStringLiteral("Desteklenmeyen imleç teması: '%1'").arg(cursorTheme));
        return;
    }

    if (cursorSize != 32 && cursorSize != 48 && cursorSize != 64) {
        setError(QStringLiteral("Desteklenmeyen imleç boyutu: %1").arg(cursorSize));
        return;
    }

    static const QStringList appearances = {
        QStringLiteral("rcan"), QStringLiteral("black"), QStringLiteral("white")};
    if (!appearances.contains(appearance)) {
        setError(QStringLiteral("Desteklenmeyen görünüm: '%1'").arg(appearance));
        return;
    }

    const QDBusConnection bus = QDBusConnection::systemBus();
    QDBusInterface helper(QLatin1String(kHelperService), QLatin1String(kHelperPath),
                          QLatin1String(kHelperInterface), bus);
    if (!helper.isValid()) {
        setError(QStringLiteral("rcan-helper çalışmıyor; ayarlar kaydedilemiyor"));
        return;
    }

    QVariantMap config;
    config.insert(QStringLiteral("width"), width);
    config.insert(QStringLiteral("height"), height);
    config.insert(QStringLiteral("refresh"), refresh);
    config.insert(QStringLiteral("adaptiveSync"), adaptiveSync);
    config.insert(QStringLiteral("hdr"), hdr);
    config.insert(QStringLiteral("scaler"), scaler);
    config.insert(QStringLiteral("cursorTheme"), cursorTheme);
    config.insert(QStringLiteral("cursorSize"), cursorSize);
    config.insert(QStringLiteral("appearance"), appearance);

    setError(QString());
    setBusy(true);
    setMessage(QStringLiteral("Kaydediliyor…"));

    QDBusPendingCall call = helper.asyncCall(QStringLiteral("SetSessionConfig"), config);
    auto *watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, watcher](QDBusPendingCallWatcher *) {
                const QDBusPendingReply<bool> reply = *watcher;
                watcher->deleteLater();
                setBusy(false);

                if (reply.isError()) {
                    setError(QStringLiteral("Ayarlar kaydedilemedi: %1")
                                 .arg(reply.error().message()));
                    return;
                }
                if (!reply.value()) {
                    setError(QStringLiteral("rcan-helper ayarları reddetti"));
                    return;
                }

                reload();
                m_restartRequired = true;
                emit restartRequiredChanged();
                setMessage(QStringLiteral("Kaydedildi. Uygulamak için oturumu yeniden başlatın."));
            });
}

void SettingsController::restartSession()
{
    const QDBusConnection bus = QDBusConnection::systemBus();
    QDBusInterface helper(QLatin1String(kHelperService), QLatin1String(kHelperPath),
                          QLatin1String(kHelperInterface), bus);
    if (!helper.isValid()) {
        setError(QStringLiteral("rcan-helper çalışmıyor; oturum yeniden başlatılamıyor"));
        return;
    }

    setError(QString());
    setMessage(QStringLiteral("Oturum yeniden başlatılıyor…"));

    QDBusPendingCall call = helper.asyncCall(QStringLiteral("RestartSession"));
    auto *watcher = new QDBusPendingCallWatcher(call, this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this,
            [this, watcher](QDBusPendingCallWatcher *) {
                const QDBusPendingReply<bool> reply = *watcher;
                watcher->deleteLater();

                if (reply.isError() || !reply.value()) {
                    setError(QStringLiteral("Oturum yeniden başlatılamadı"));
                    return;
                }
                setMessage(QStringLiteral("Oturum yeniden başlatma istendi"));
            });
}
