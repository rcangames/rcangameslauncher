#include "installercontroller.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>

#include <algorithm>

InstallerController::InstallerController(QObject *parent) : QObject(parent)
{
    connect(&m_process, &QProcess::readyReadStandardOutput, this, [this] {
        appendOutput(QString::fromLocal8Bit(m_process.readAllStandardOutput()));
    });
    connect(&m_process, &QProcess::readyReadStandardError, this, [this] {
        appendOutput(QString::fromLocal8Bit(m_process.readAllStandardError()));
    });
    connect(&m_process, &QProcess::stateChanged, this, [this] {
        emit runningChanged();
    });
    connect(&m_process, qOverload<int, QProcess::ExitStatus>(&QProcess::finished),
            this, [this](int code, QProcess::ExitStatus status) {
        appendOutput(QString::fromLocal8Bit(m_process.readAllStandardOutput()));
        appendOutput(QString::fromLocal8Bit(m_process.readAllStandardError()));
        m_succeeded = status == QProcess::NormalExit && code == 0;
        m_finished = true;
        if (!m_succeeded)
            m_error = QStringLiteral("Kurulum tamamlanamadı. Ayrıntılar günlükte gösteriliyor.");
        emit errorChanged();
        emit finishedChanged();
        emit runningChanged();
    });
}

void InstallerController::reboot()
{
    if (!m_finished || !m_succeeded || running())
        return;
    if (!QProcess::startDetached(QStringLiteral("/usr/bin/systemctl"),
                                 {QStringLiteral("reboot")})) {
        m_error = QStringLiteral("Yeniden başlatma komutu başlatılamadı. Kurulum tamamlandı; sistemi elle yeniden başlatabilirsin.");
        emit errorChanged();
    }
}

void InstallerController::setFailure(const QString &message)
{
    m_error = message;
    m_succeeded = false;
    m_finished = true;
    emit errorChanged();
    emit finishedChanged();
}

void InstallerController::appendOutput(const QString &text)
{
    if (text.isEmpty())
        return;
    m_output += text;
    if (m_output.size() > 24000)
        m_output.remove(0, m_output.size() - 24000);
    emit outputChanged();
}

void InstallerController::refreshDisks()
{
    QProcess probe;
    probe.start(QStringLiteral("/usr/bin/lsblk"),
                {QStringLiteral("--json"), QStringLiteral("--bytes"),
                 QStringLiteral("--output"), QStringLiteral("NAME,PATH,TYPE,SIZE,MODEL,TRAN,RM,MOUNTPOINTS")});
    if (!probe.waitForFinished(5000) || probe.exitCode() != 0) {
        m_disks.clear();
        emit disksChanged();
        m_error = QStringLiteral("Diskler okunamadı. lsblk çalıştırılamadı.");
        emit errorChanged();
        return;
    }

    const QJsonDocument document = QJsonDocument::fromJson(probe.readAllStandardOutput());
    const QJsonArray devices = document.object().value(QStringLiteral("blockdevices")).toArray();
    QVariantList found;
    for (const QJsonValue &value : devices) {
        const QJsonObject item = value.toObject();
        if (item.value(QStringLiteral("type")).toString() != QLatin1String("disk"))
            continue;
        const QString path = item.value(QStringLiteral("path")).toString();
        if (!path.startsWith(QLatin1String("/dev/")))
            continue;
        const qint64 bytes = item.value(QStringLiteral("size")).toVariant().toLongLong();
        const double gib = static_cast<double>(bytes) / (1024.0 * 1024.0 * 1024.0);
        const QString model = item.value(QStringLiteral("model")).toString().trimmed();
        const QString transport = item.value(QStringLiteral("tran")).toString().toUpper();
        const QString label = QStringLiteral("%1  •  %2 GiB  •  %3%4")
            .arg(path).arg(gib, 0, 'f', 1)
            .arg(model.isEmpty() ? QStringLiteral("Model bilinmiyor") : model)
            .arg(transport.isEmpty() ? QString() : QStringLiteral("  •  ") + transport);
        found.append(QVariantMap{{QStringLiteral("path"), path},
                                 {QStringLiteral("label"), label},
                                 {QStringLiteral("sizeBytes"), bytes}});
    }
    m_disks = found;
    emit disksChanged();
    if (found.isEmpty()) {
        m_error = QStringLiteral("Kuruluma uygun disk bulunamadı.");
        emit errorChanged();
    } else {
        m_error.clear();
        emit errorChanged();
    }
}

void InstallerController::install(const QString &device, const QString &filesystem,
                                  bool gamesPartition, const QString &swapMode,
                                  const QString &hostName)
{
    if (running())
        return;
    if (!device.startsWith(QLatin1String("/dev/"))
        || device.contains(QLatin1Char(' '))) {
        setFailure(QStringLiteral("Geçersiz disk seçimi."));
        return;
    }

    const bool listedDisk = std::any_of(m_disks.cbegin(), m_disks.cend(),
                                        [&device](const QVariant &entry) {
        return entry.toMap().value(QStringLiteral("path")).toString() == device;
    });
    if (!listedDisk) {
        setFailure(QStringLiteral("Seçilen disk listelenen fiziksel diskler arasında değil. Diskleri yeniden tara."));
        return;
    }
    if (filesystem != QLatin1String("btrfs") && filesystem != QLatin1String("ext4")) {
        setFailure(QStringLiteral("Dosya sistemi seçimi geçersiz."));
        return;
    }
    if (swapMode != QLatin1String("zram") && swapMode != QLatin1String("partition")
        && swapMode != QLatin1String("none")) {
        setFailure(QStringLiteral("Swap seçimi geçersiz."));
        return;
    }
    static const QRegularExpression hostPattern(
        QStringLiteral("^[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?$"));
    if (!hostPattern.match(hostName).hasMatch()) {
        setFailure(QStringLiteral("Bilgisayar adı 1-32 karakter, küçük harf/rakam ve tire içermeli."));
        return;
    }

    m_output.clear();
    m_error.clear();
    m_finished = false;
    m_succeeded = false;
    emit outputChanged();
    emit errorChanged();
    emit finishedChanged();

    QStringList args{QStringLiteral("--disk"), device,
                     QStringLiteral("--filesystem"), filesystem,
                     QStringLiteral("--swap"), swapMode,
                     QStringLiteral("--hostname"), hostName,
                     QStringLiteral("--yes")};
    if (gamesPartition)
        args.append(QStringLiteral("--games"));
    m_process.setProgram(QStringLiteral("/usr/local/bin/rcan-install"));
    m_process.setArguments(args);
    m_process.start();
    if (!m_process.waitForStarted(5000)) {
        // A timeout can leave QProcess in Starting state. Stop it before
        // reporting failure so the UI can never say "failed" while a delayed
        // installer process continues toward destructive disk operations.
        if (m_process.state() != QProcess::NotRunning) {
            m_process.kill();
            m_process.waitForFinished(3000);
        }
        setFailure(QStringLiteral("Kurulum programı başlatılamadı."));
    }
}
