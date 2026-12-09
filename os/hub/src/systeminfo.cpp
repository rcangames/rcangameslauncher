#include "systeminfo.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSysInfo>
#include <QTimer>
#include <QtMath>
#include <QDebug>

namespace {

QString readFirstLine(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    return QString::fromUtf8(file.readLine()).trimmed();
}

qint64 memInfoValueKb(const QString &key)
{
    QFile file(QStringLiteral("/proc/meminfo"));
    if (!file.open(QIODevice::ReadOnly))
        return 0;

    // /proc files report size 0, so a QTextStream over them stops at once and
    // every value reads as zero. Read the whole file and split it instead.
    const QStringList lines =
        QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        if (!line.startsWith(key))
            continue;
        const QStringList parts = line.split(QRegularExpression(QStringLiteral("\\s+")),
                                             Qt::SkipEmptyParts);
        if (parts.size() >= 2)
            return parts.at(1).toLongLong();
    }
    return 0;
}

// Highest temperature reported by any hwmon sensor, in degrees Celsius.
int maxTemperature()
{
    int maximum = -1;
    const QStringList sensors = QDir(QStringLiteral("/sys/class/hwmon"))
                                    .entryList({QStringLiteral("hwmon*")}, QDir::Dirs);
    for (const QString &sensor : sensors) {
        const QDir dir(QStringLiteral("/sys/class/hwmon/") + sensor);
        const QStringList inputs = dir.entryList({QStringLiteral("temp*_input")}, QDir::Files);
        for (const QString &input : inputs) {
            bool ok = false;
            const int milli = readFirstLine(dir.filePath(input)).toInt(&ok);
            if (!ok)
                continue;
            const int celsius = milli / 1000;
            if (celsius > maximum && celsius < 150)
                maximum = celsius;
        }
    }
    return maximum;
}

QString gpuDriver()
{
    const QStringList cards = QDir(QStringLiteral("/sys/class/drm"))
                                  .entryList({QStringLiteral("card[0-9]*")}, QDir::Dirs);
    for (const QString &card : cards) {
        if (card.contains(QLatin1Char('-')))
            continue; // connectors like card0-DP-1
        QFile file(QStringLiteral("/sys/class/drm/%1/device/uevent").arg(card));
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString content = QString::fromUtf8(file.readAll());
        const QRegularExpression driver(QStringLiteral("DRIVER=(\\S+)"));
        const auto match = driver.match(content);
        if (match.hasMatch())
            return match.captured(1);
    }
    return QStringLiteral("bilinmiyor");
}

int controllerCount()
{
    int count = 0;
    const QStringList nodes = QDir(QStringLiteral("/dev/input"))
                                  .entryList({QStringLiteral("js*")}, QDir::System | QDir::Files);
    count = nodes.size();
    return count;
}

QString readSecurityState()
{
    QFile file(QStringLiteral("/run/rcan/security.state"));
    if (!file.open(QIODevice::ReadOnly))
        return QStringLiteral("kullanılamıyor");

    QString status;
    QString failures;
    while (!file.atEnd()) {
        const QString line = QString::fromUtf8(file.readLine()).trimmed();
        if (line.startsWith(QLatin1String("status=")))
            status = line.mid(7);
        else if (line.startsWith(QLatin1String("failures=")))
            failures = line.mid(9);
    }

    if (status == QLatin1String("pass"))
        return QStringLiteral("tüm kontroller geçti");
    if (status == QLatin1String("fail"))
        return QStringLiteral("%1 kontrol başarısız")
            .arg(failures.isEmpty() ? QStringLiteral("?") : failures);
    return QStringLiteral("bilinmiyor");
}

QString rcanVersion()
{
    const QString line = readFirstLine(QStringLiteral("/usr/local/share/rcan/version"));
    return line.isEmpty() ? QStringLiteral("RCAN Games OS") : line;
}

} // namespace

SystemInfo::SystemInfo(QObject *parent)
    : QObject(parent)
{
    m_timer = new QTimer(this);
    m_timer->setInterval(2000);
    connect(m_timer, &QTimer::timeout, this, &SystemInfo::refresh);
    m_timer->start();

    sampleCpu(); // prime the delta
    refresh();
}

void SystemInfo::sampleCpu()
{
    QFile file(QStringLiteral("/proc/stat"));
    if (!file.open(QIODevice::ReadOnly))
        return;

    const QString line = QString::fromUtf8(file.readLine());
    const QStringList parts = line.split(QRegularExpression(QStringLiteral("\\s+")),
                                         Qt::SkipEmptyParts);
    if (parts.size() < 5)
        return;

    qint64 total = 0;
    for (int i = 1; i < parts.size(); ++i)
        total += parts.at(i).toLongLong();

    // idle + iowait (fields 4 and 5 in /proc/stat, after the "cpu" label)
    const qint64 idle = parts.at(4).toLongLong() + (parts.size() > 5 ? parts.at(5).toLongLong() : 0);

    if (m_lastCpuTotal > 0 && total > m_lastCpuTotal) {
        const qint64 totalDelta = total - m_lastCpuTotal;
        const qint64 idleDelta = idle - m_lastCpuIdle;
        m_cpuPercent = 100.0 * double(totalDelta - idleDelta) / double(totalDelta);
    }

    m_lastCpuTotal = total;
    m_lastCpuIdle = idle;
}

void SystemInfo::refresh()
{
    sampleCpu();

    const qint64 memTotalKb = memInfoValueKb(QStringLiteral("MemTotal:"));
    const qint64 memAvailableKb = memInfoValueKb(QStringLiteral("MemAvailable:"));
    const qint64 swapTotalKb = memInfoValueKb(QStringLiteral("SwapTotal:"));

    double uptimeSeconds = 0;
    {
        QFile file(QStringLiteral("/proc/uptime"));
        if (file.open(QIODevice::ReadOnly)) {
            const QStringList parts = QString::fromUtf8(file.readLine())
                                          .split(QLatin1Char(' '), Qt::SkipEmptyParts);
            if (!parts.isEmpty())
                uptimeSeconds = parts.first().toDouble();
        }
    }

    QVariantMap stats;
    stats.insert(QStringLiteral("cpuPercent"), qRound(m_cpuPercent));
    stats.insert(QStringLiteral("memUsedMb"), (memTotalKb - memAvailableKb) / 1024);
    stats.insert(QStringLiteral("memTotalMb"), memTotalKb / 1024);
    stats.insert(QStringLiteral("swapTotalMb"), swapTotalKb / 1024);
    stats.insert(QStringLiteral("uptime"), QStringLiteral("%1 sa %2 dk")
                                               .arg(int(uptimeSeconds) / 3600)
                                               .arg((int(uptimeSeconds) % 3600) / 60));
    stats.insert(QStringLiteral("temperature"), maxTemperature());
    stats.insert(QStringLiteral("gpuDriver"), gpuDriver());
    stats.insert(QStringLiteral("kernel"), QSysInfo::kernelVersion());
    stats.insert(QStringLiteral("arch"), QSysInfo::currentCpuArchitecture());
    stats.insert(QStringLiteral("controllers"), controllerCount());
    stats.insert(QStringLiteral("security"), readSecurityState());
    stats.insert(QStringLiteral("version"), rcanVersion());
    stats.insert(QStringLiteral("sessionType"), qEnvironmentVariable("XDG_SESSION_TYPE",
                                                                    QStringLiteral("bilinmiyor")));
    stats.insert(QStringLiteral("desktop"), qEnvironmentVariable("XDG_CURRENT_DESKTOP",
                                                                 QStringLiteral("bilinmiyor")));
    stats.insert(QStringLiteral("hubVersion"), QStringLiteral(RCAN_VERSION));

    m_stats = stats;
    emit statsChanged();
}

QString SystemInfo::sessionReport() const
{
    QString report;
    const auto append = [&report](const QString &key, const QVariant &value) {
        report += key + QLatin1Char('=') + value.toString() + QLatin1Char('\n');
    };

    for (auto it = m_stats.cbegin(); it != m_stats.cend(); ++it)
        append(it.key(), it.value());

    return report;
}
