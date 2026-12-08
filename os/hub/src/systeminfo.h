// RCAN Games Hub - performance and system facts (Module 3)
//
// Everything here is read from /proc, /sys and two small files; no external
// tool is spawned, so the performance screen keeps working even when the
// network or a store client is broken.

#pragma once

#include <QObject>
#include <QVariantMap>

class QTimer;

class SystemInfo : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVariantMap stats READ stats NOTIFY statsChanged)

public:
    explicit SystemInfo(QObject *parent = nullptr);

    QVariantMap stats() const { return m_stats; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE QString sessionReport() const;

signals:
    void statsChanged();

private:
    void sampleCpu();

    QTimer *m_timer = nullptr;
    QVariantMap m_stats;

    qint64 m_lastCpuTotal = 0;
    qint64 m_lastCpuIdle = 0;
    double m_cpuPercent = 0.0;
};
