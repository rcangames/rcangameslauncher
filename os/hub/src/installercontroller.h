#pragma once

#include <QObject>
#include <QProcess>
#include <QVariantList>

class InstallerController final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList disks READ disks NOTIFY disksChanged)
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(QString output READ output NOTIFY outputChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool finished READ finished NOTIFY finishedChanged)
    Q_PROPERTY(bool succeeded READ succeeded NOTIFY finishedChanged)

public:
    explicit InstallerController(QObject *parent = nullptr);
    QVariantList disks() const { return m_disks; }
    bool running() const { return m_process.state() != QProcess::NotRunning; }
    QString output() const { return m_output; }
    QString error() const { return m_error; }
    bool finished() const { return m_finished; }
    bool succeeded() const { return m_succeeded; }

    Q_INVOKABLE void refreshDisks();
    Q_INVOKABLE void reboot();
    Q_INVOKABLE void install(const QString &device, const QString &filesystem,
                             bool gamesPartition, const QString &swapMode,
                             const QString &hostName);

signals:
    void disksChanged();
    void runningChanged();
    void outputChanged();
    void errorChanged();
    void finishedChanged();

private:
    void appendOutput(const QString &text);
    void setFailure(const QString &message);
    QVariantList m_disks;
    QProcess m_process;
    QString m_output;
    QString m_error;
    bool m_finished = false;
    bool m_succeeded = false;
};
