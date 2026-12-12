#include "helperservice.h"

#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusError>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStringList>
#include <QTextStream>
#include <QDebug>

namespace {

constexpr uint kPlayerUid = 1000;
constexpr const char *kSessionConf = "/etc/rcan/session.conf";
constexpr const char *kNmcli = "/usr/bin/nmcli";
constexpr const char *kSystemctl = "/usr/bin/systemctl";

bool isOneOf(int value, std::initializer_list<int> allowed)
{
    for (int candidate : allowed) {
        if (candidate == value)
            return true;
    }
    return false;
}

QString trimmedOutput(const QByteArray &data)
{
    QString text = QString::fromUtf8(data).trimmed();
    if (text.size() > 400)
        text = text.left(400) + QStringLiteral("…");
    return text;
}

} // namespace

HelperService::HelperService(QObject *parent)
    : QObject(parent)
{
}

// ---------------------------------------------------------------------------
// Authorisation
// ---------------------------------------------------------------------------
bool HelperService::authorize()
{
    if (!calledFromDBus())
        return true; // direct call (unit tests, `rcan-maintenance`)

    const QString sender = message().service();
    const uint uid = connection().interface()->serviceUid(sender);

    if (uid == 0 || uid == kPlayerUid)
        return true;

    sendErrorReply(QDBusError::AccessDenied,
                   QStringLiteral("RCAN Games OS: uid %1 may not call rcan-helper").arg(uid));
    qWarning("rcan-helper: rejected caller %s (uid %u)", qPrintable(sender), uid);
    return false;
}

// ---------------------------------------------------------------------------
// Session configuration
// ---------------------------------------------------------------------------
bool HelperService::validateConfig(const QVariantMap &config, QString *error) const
{
    const int width = config.value(QStringLiteral("width"), 0).toInt();
    const int height = config.value(QStringLiteral("height"), 0).toInt();
    const int refresh = config.value(QStringLiteral("refresh"), 0).toInt();
    const QString scaler = config.value(QStringLiteral("scaler"), QStringLiteral("none")).toString();

    const bool resolutionOk =
        (width == 0 && height == 0)
        || (width == 1280 && height == 720)
        || (width == 1920 && height == 1080)
        || (width == 2560 && height == 1440)
        || (width == 3840 && height == 2160);

    if (!resolutionOk) {
        *error = QStringLiteral("desteklenmeyen çözünürlük: %1x%2").arg(width).arg(height);
        return false;
    }

    if (!isOneOf(refresh, {0, 60, 120, 144, 165, 240})) {
        *error = QStringLiteral("desteklenmeyen yenileme hızı: %1").arg(refresh);
        return false;
    }

    static const QStringList scalers = {
        QStringLiteral("fsr"), QStringLiteral("nis"), QStringLiteral("integer"),
        QStringLiteral("stretch"), QStringLiteral("none")};
    if (!scalers.contains(scaler)) {
        *error = QStringLiteral("desteklenmeyen ölçekleyici: '%1'").arg(scaler);
        return false;
    }

    static const QStringList cursorThemes = {
        QStringLiteral("RCAN-Cyan"), QStringLiteral("RCAN-Red"), QStringLiteral("RCAN-Yellow")};
    const QString cursorTheme = config.value(QStringLiteral("cursorTheme"),
                                              QStringLiteral("RCAN-Cyan")).toString();
    if (!cursorThemes.contains(cursorTheme)) {
        *error = QStringLiteral("desteklenmeyen imleç teması: '%1'").arg(cursorTheme);
        return false;
    }

    const int cursorSize = config.value(QStringLiteral("cursorSize"), 32).toInt();
    if (!isOneOf(cursorSize, {32, 48, 64})) {
        *error = QStringLiteral("desteklenmeyen imleç boyutu: %1").arg(cursorSize);
        return false;
    }

    static const QStringList appearances = {
        QStringLiteral("rcan"), QStringLiteral("black"), QStringLiteral("white")};
    const int cursorSize = config.value(QStringLiteral("cursorSize"), 32).toInt();
    const QString appearance = config.value(QStringLiteral("appearance"),
                                             QStringLiteral("rcan")).toString();
    if (!appearances.contains(appearance)) {
        *error = QStringLiteral("desteklenmeyen görünüm: '%1'").arg(appearance);
        return false;
    }

    if (!config.contains(QStringLiteral("adaptiveSync"))
        || !config.contains(QStringLiteral("hdr"))) {
        *error = QStringLiteral("adaptiveSync ve hdr alanları zorunlu");
        return false;
    }

    return true;
}

QString HelperService::renderConfig(const QVariantMap &config) const
{
    const int width = config.value(QStringLiteral("width")).toInt();
    const int height = config.value(QStringLiteral("height")).toInt();
    const int refresh = config.value(QStringLiteral("refresh")).toInt();
    const bool adaptiveSync = config.value(QStringLiteral("adaptiveSync")).toBool();
    const bool hdr = config.value(QStringLiteral("hdr")).toBool();
    const QString scaler = config.value(QStringLiteral("scaler")).toString();
    const QString cursorTheme = config.value(QStringLiteral("cursorTheme"),
                                              QStringLiteral("RCAN-Cyan")).toString();
    const QString appearance = config.value(QStringLiteral("appearance"),
                                             QStringLiteral("rcan")).toString();

    QString text;
    QTextStream out(&text);
    out << "# /etc/rcan/session.conf - RCAN Games OS session configuration\n"
        << "#\n"
        << "# Written by rcan-helper (org.rcangames.Helper1). Do not edit by hand:\n"
        << "# RCAN Control Center is the supported editor, and the helper validates\n"
        << "# every value it writes. This file is root-owned and not writable by the\n"
        << "# player account.\n"
        << "\n"
        << "# Hub binary launched inside gamescope.\n"
        << "RCAN_HUB=\"/usr/local/bin/rcan-hub\"\n"
        << "\n"
        << "# Display configuration. 0 means \"let gamescope pick\" (display default).\n"
        << "# Supported: 1280x720, 1920x1080, 2560x1440, 3840x2160.\n"
        << "RCAN_DISPLAY_WIDTH=" << width << "\n"
        << "RCAN_DISPLAY_HEIGHT=" << height << "\n"
        << "\n"
        << "# Refresh rate: 0 = display default, otherwise 60/120/144/165/240.\n"
        << "RCAN_REFRESH_RATE=" << refresh << "\n"
        << "\n"
        << "# Variable refresh rate. auto/on/off. auto enables it when gamescope\n"
        << "# supports --adaptive-sync (the display decides whether it is used).\n"
        << "RCAN_ADAPTIVE_SYNC=\"" << (adaptiveSync ? "auto" : "off") << "\"\n"
        << "\n"
        << "# HDR output. Only enable after calibrating an HDR display.\n"
        << "RCAN_HDR=\"" << (hdr ? "on" : "auto") << "\"\n"
        << "\n"
        << "# Scaler for non-native resolutions: fsr, nis, integer, stretch, none.\n"
        << "RCAN_SCALER=\"" << scaler << "\"\n"
        << "RCAN_CURSOR_THEME=\"" << cursorTheme << "\"\n"
        << "RCAN_CURSOR_SIZE=" << cursorSize << "\n"
        << "RCAN_APPEARANCE=\"" << appearance << "\"\n"
        << "\n"
        << "# Gamescope backend: auto (DRM on a VT), drm, or wayland (nested).\n"
        << "RCAN_GAMESCOPE_BACKEND=\"auto\"\n"
        << "\n"
        << "# Crash-loop protection for the Hub.\n"
        << "RCAN_MAX_FAILURES=5\n"
        << "RCAN_QUICK_EXIT_SECONDS=15\n"
        << "RCAN_BACKOFF_MIN=2\n"
        << "RCAN_BACKOFF_MAX=30\n"
        << "\n"
        << "# Installed-system marker file used by status screens (written by Module 5).\n"
        << "RCAN_INSTALL_MARKER=\"/opt/rcan/installed\"\n";

    return text;
}

QVariantMap HelperService::GetSessionConfig()
{
    QVariantMap result;
    if (!authorize())
        return result;

    QFile file(QString::fromLatin1(kSessionConf));
    if (!file.open(QIODevice::ReadOnly))
        return result;

    const QString content = QString::fromUtf8(file.readAll());
    const QRegularExpression expression(
        QStringLiteral("^\\s*([A-Z_]+)\\s*=\\s*\"?([^\"\\n]*)\"?"),
        QRegularExpression::MultilineOption);

    auto it = expression.globalMatch(content);
    while (it.hasNext()) {
        const auto match = it.next();
        result.insert(match.captured(1), match.captured(2).trimmed());
    }
    return result;
}

bool HelperService::SetSessionConfig(const QVariantMap &config)
{
    if (!authorize())
        return false;

    QString error;
    if (!validateConfig(config, &error)) {
        qWarning("rcan-helper: rejected session config: %s", qPrintable(error));
        sendErrorReply(QDBusError::InvalidArgs, error);
        return false;
    }

    QSaveFile file(QString::fromLatin1(kSessionConf));
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text)) {
        sendErrorReply(QDBusError::Failed,
                       QStringLiteral("%1 yazmak için açılamadı").arg(QString::fromLatin1(kSessionConf)));
        return false;
    }

    const QByteArray payload = renderConfig(config).toUtf8();
    if (file.write(payload) != payload.size() || !file.commit()) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("oturum yapılandırması yazılamadı"));
        return false;
    }

    // The file must stay 0644 root-owned so the session can read it and the
    // player cannot change it.
    QFile::setPermissions(QString::fromLatin1(kSessionConf),
                          QFileDevice::ReadOwner | QFileDevice::WriteOwner
                              | QFileDevice::ReadGroup | QFileDevice::ReadOther);

    qInfo("rcan-helper: session configuration updated (%lld bytes)", static_cast<long long>(payload.size()));
    return true;
}

// ---------------------------------------------------------------------------
// Wi-Fi
// ---------------------------------------------------------------------------
QString HelperService::WifiConnect(const QString &ssid, const QString &passphrase)
{
    if (!authorize())
        return QStringLiteral("izin yok");

    // Validation happens before anything is handed to a process. nmcli is
    // started with an argument vector, never through a shell, so quotes and
    // semicolons in an SSID cannot become commands.
    if (ssid.isEmpty() || ssid.toUtf8().size() > 32)
        return QStringLiteral("geçersiz ağ adı");

    for (const QChar character : ssid) {
        if (character.unicode() < 0x20 || character == QLatin1Char('"'))
            return QStringLiteral("ağ adında geçersiz karakter");
    }

    if (!passphrase.isEmpty()) {
        if (passphrase.size() < 8 || passphrase.size() > 63)
            return QStringLiteral("şifre 8-63 karakter olmalı");
        for (const QChar character : passphrase) {
            if (character.unicode() < 0x20)
                return QStringLiteral("şifrede geçersiz karakter");
        }
    }

    if (!QFileInfo::exists(QLatin1String(kNmcli)))
        return QStringLiteral("nmcli kurulu değil");

    QStringList arguments = {QStringLiteral("--wait"), QStringLiteral("45"),
                             QStringLiteral("device"), QStringLiteral("wifi"),
                             QStringLiteral("connect"), ssid};
    if (!passphrase.isEmpty())
        arguments << QStringLiteral("password") << passphrase;

    QProcess process;
    process.start(QLatin1String(kNmcli), arguments);

    if (!process.waitForStarted(5000))
        return QStringLiteral("nmcli başlatılamadı");

    if (!process.waitForFinished(60000)) {
        process.kill();
        process.waitForFinished(2000);
        return QStringLiteral("bağlanırken zaman aşımı");
    }

    if (process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0) {
        const QString output = trimmedOutput(process.readAllStandardError() + process.readAllStandardOutput());
        return output.isEmpty() ? QStringLiteral("bağlantı başarısız") : output;
    }

    qInfo("rcan-helper: connected to '%s'", qPrintable(ssid));
    return QString();
}

// ---------------------------------------------------------------------------
// Session restart
// ---------------------------------------------------------------------------
bool HelperService::RestartSession()
{
    if (!authorize())
        return false;

    if (!QFileInfo::exists(QLatin1String(kSystemctl))) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("systemctl kullanılamıyor"));
        return false;
    }

    QProcess process;
    process.start(QLatin1String(kSystemctl), {QStringLiteral("restart"), QStringLiteral("greetd.service")});
    if (!process.waitForStarted(5000)) {
        sendErrorReply(QDBusError::Failed, QStringLiteral("systemctl başlatılamadı"));
        return false;
    }
    if (!process.waitForFinished(30000)) {
        process.kill();
        process.waitForFinished(2000);
        sendErrorReply(QDBusError::Failed, QStringLiteral("systemctl restart zaman aşımı"));
        return false;
    }
    if (process.exitCode() != 0) {
        sendErrorReply(QDBusError::Failed,
                       trimmedOutput(process.readAllStandardError()));
        return false;
    }

    qInfo("rcan-helper: greetd restarted (session will come back with new display settings)");
    return true;
}

QString HelperService::Version()
{
    if (!authorize())
        return {};
    return QStringLiteral(RCAN_VERSION);
}
