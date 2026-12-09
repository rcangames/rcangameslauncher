#include "compatcontroller.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <QTimer>
#include <QDebug>

namespace {
constexpr const char *kCompat = "/usr/local/bin/rcan-compat";

// Turkish labels for the keys rcan-compat versions prints.
QString labelForKey(const QString &key)
{
    if (key == QLatin1String("wine")) return QStringLiteral("Wine");
    if (key == QLatin1String("proton_ge")) return QStringLiteral("Proton-GE");
    if (key == QLatin1String("dxvk")) return QStringLiteral("DXVK");
    if (key == QLatin1String("vkd3d")) return QStringLiteral("VKD3D-Proton");
    if (key == QLatin1String("steam")) return QStringLiteral("Steam");
    if (key == QLatin1String("heroic")) return QStringLiteral("Heroic (Epic / GOG)");
    return key;
}
} // namespace

CompatController::CompatController(QObject *parent)
    : QObject(parent)
{
    // A short delay keeps the first frame free of process spawns.
    QTimer::singleShot(200, this, &CompatController::refresh);
}

void CompatController::setBusy(bool busy)
{
    if (m_busy == busy)
        return;
    m_busy = busy;
    emit busyChanged();
}

void CompatController::setError(const QString &error)
{
    m_lastError = error;
    emit lastErrorChanged();
    if (!error.isEmpty())
        qWarning("rcan-hub: compat: %s", qPrintable(error));
}

void CompatController::setMessage(const QString &message)
{
    m_lastMessage = message;
    emit lastMessageChanged();
}

void CompatController::applyList(const QString &json)
{
    const QJsonDocument document = QJsonDocument::fromJson(json.toUtf8());
    if (!document.isArray()) {
        setError(QStringLiteral("rcan-compat list returned unreadable data"));
        return;
    }

    QVariantList prefixes;
    for (const auto &value : document.array()) {
        const QJsonObject object = value.toObject();
        QVariantMap entry;
        entry.insert(QStringLiteral("name"), object.value(QStringLiteral("name")).toString());
        entry.insert(QStringLiteral("engine"), object.value(QStringLiteral("engine")).toString());
        entry.insert(QStringLiteral("version"), object.value(QStringLiteral("version")).toString());
        entry.insert(QStringLiteral("created"), object.value(QStringLiteral("created")).toString());
        prefixes.append(entry);
    }

    m_prefixes = prefixes;
    emit prefixesChanged();
}

void CompatController::applyComponentReport(const QString &text)
{
    QVariantList rows;
    QStringList tags;
    QSet<QString> seen;

    const QStringList lines = text.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
    for (const QString &line : lines) {
        const int separator = line.indexOf(QLatin1Char('='));
        if (separator <= 0)
            continue;
        const QString key = line.left(separator).trimmed();
        const QString value = line.mid(separator + 1).trimmed();

        if (key == QLatin1String("proton_tag")) {
            if (!value.isEmpty())
                tags.append(value);
            continue;
        }
        if (tags.isEmpty() && key == QLatin1String("proton_ge") && value != QLatin1String("none")) {
            tags = value.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        }
        if (seen.contains(key))
            continue;
        seen.insert(key);

        QVariantMap row;
        row.insert(QStringLiteral("label"), labelForKey(key));
        row.insert(QStringLiteral("value"), value.isEmpty() ? QStringLiteral("-") : value);
        row.insert(QStringLiteral("ok"), !(value.contains(QLatin1String("not installed"))
                                          || value.contains(QLatin1String("missing"))));
        rows.append(row);
    }

    m_componentRows = rows;
    emit componentRowsChanged();

    tags.removeDuplicates();
    if (tags != m_protonVersions) {
        m_protonVersions = tags;
        emit protonVersionsChanged();
    }
}

void CompatController::refresh()
{
    if (m_listProcess)
        return;

    auto *process = new QProcess(this);
    m_listProcess = process;

    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            setError(QStringLiteral("rcan-compat bulunamadı; uyumluluk katmanı kurulu değil"));
            process->deleteLater();
            m_listProcess = nullptr;
        }
    });

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process](int exitCode, QProcess::ExitStatus status) {
                const QString output = QString::fromUtf8(process->readAllStandardOutput());
                process->deleteLater();
                m_listProcess = nullptr;

                if (status != QProcess::NormalExit || exitCode != 0) {
                    setError(QStringLiteral("Uyumluluk listesi okunamadı"));
                } else {
                    applyList(output);
                }

                // Second step: component versions. Same process slot, so a
                // second refresh cannot race with this one.
                auto *versions = new QProcess(this);
                m_listProcess = versions;
                connect(versions, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
                        [this, versions](int code, QProcess::ExitStatus vstatus) {
                            const QString text = QString::fromUtf8(versions->readAllStandardOutput());
                            versions->deleteLater();
                            m_listProcess = nullptr;
                            if (vstatus == QProcess::NormalExit && code == 0)
                                applyComponentReport(text);
                        });
                versions->start(QLatin1String(kCompat), {QStringLiteral("versions")});
            });

    process->start(QLatin1String(kCompat), {QStringLiteral("list"), QStringLiteral("--json")});
}

void CompatController::run(const QStringList &arguments, const QString &successMessage)
{
    if (m_busy) {
        setMessage(QStringLiteral("Önceki işlem bitmedi"));
        return;
    }
    if (m_process) {
        m_process->deleteLater();
        m_process = nullptr;
    }

    setError(QString());
    setBusy(true);
    m_pendingSuccess = successMessage;

    auto *process = new QProcess(this);
    m_process = process;
    process->setProcessChannelMode(QProcess::MergedChannels);

    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            setBusy(false);
            setError(QStringLiteral("rcan-compat başlatılamadı"));
            process->deleteLater();
            m_process = nullptr;
        }
    });

    connect(process, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), this,
            [this, process](int exitCode, QProcess::ExitStatus status) {
                const QString output = QString::fromUtf8(process->readAll()).trimmed();
                process->deleteLater();
                m_process = nullptr;
                setBusy(false);
                handleFinished(status == QProcess::NormalExit ? exitCode : -1, output);
            });

    process->start(QLatin1String(kCompat), arguments);
}

void CompatController::handleFinished(int exitCode, const QString &output)
{
    if (exitCode != 0) {
        setError(output.isEmpty() ? QStringLiteral("İşlem başarısız") : output);
        return;
    }
    if (!m_pendingSuccess.isEmpty())
        setMessage(m_pendingSuccess);
    m_pendingSuccess.clear();
    refresh();
}

void CompatController::createPrefix(const QString &name, const QString &engine,
                                    const QString &version)
{
    if (name.trimmed().isEmpty() || engine.isEmpty() || version.isEmpty()) {
        setError(QStringLiteral("Prefix adı, motor ve sürüm gerekli"));
        return;
    }
    run({QStringLiteral("create"), name.trimmed(), engine, version},
        QStringLiteral("%1 prefix'i oluşturuldu").arg(name.trimmed()));
}

void CompatController::removePrefix(const QString &name)
{
    run({QStringLiteral("remove"), name, QStringLiteral("--yes")},
        QStringLiteral("%1 prefix'i silindi").arg(name));
}

void CompatController::backupPrefix(const QString &name)
{
    run({QStringLiteral("backup"), name},
        QStringLiteral("%1 yedeklendi").arg(name));
}

void CompatController::restorePrefix(const QString &name)
{
    run({QStringLiteral("restore"), name, QStringLiteral("--yes")},
        QStringLiteral("%1 geri yüklendi").arg(name));
}

void CompatController::setLaunchArgs(const QString &name, const QString &arguments)
{
    QStringList parts = arguments.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    run(QStringList{QStringLiteral("args"), name} + parts,
        QStringLiteral("%1 başlatma parametreleri kaydedildi").arg(name));
}

void CompatController::installProton(const QString &tag)
{
    if (tag.trimmed().isEmpty()) {
        setError(QStringLiteral("Proton sürümü gerekli"));
        return;
    }
    run({QStringLiteral("proton-install"), tag.trimmed()},
        QStringLiteral("Proton-GE %1 kuruldu").arg(tag.trimmed()));
}

void CompatController::installHeroic()
{
    run({QStringLiteral("store-install"), QStringLiteral("heroic")},
        QStringLiteral("Heroic kuruldu"));
}
