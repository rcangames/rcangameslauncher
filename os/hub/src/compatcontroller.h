// RCAN Games Hub - Wine/Proton prefix management (Module 4)
//
// The controller is a thin, argument-checked front end for /usr/local/bin/
// rcan-compat. Every action runs as the player; nothing here needs root, and
// nothing here guesses state: the prefix list comes from the files rcan-compat
// writes, and the component report comes from rcan-compat check.

#pragma once

#include <QObject>
#include <QProcess>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

class CompatController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QVariantList prefixes READ prefixes NOTIFY prefixesChanged)
    Q_PROPERTY(QVariantList componentRows READ componentRows NOTIFY componentRowsChanged)
    Q_PROPERTY(QStringList engines READ engines CONSTANT)
    Q_PROPERTY(QStringList protonVersions READ protonVersions NOTIFY protonVersionsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)
    Q_PROPERTY(QString lastMessage READ lastMessage NOTIFY lastMessageChanged)

public:
    explicit CompatController(QObject *parent = nullptr);

    QVariantList prefixes() const { return m_prefixes; }
    QVariantList componentRows() const { return m_componentRows; }
    QStringList engines() const { return {QStringLiteral("wine"), QStringLiteral("proton")}; }
    QStringList protonVersions() const { return m_protonVersions; }
    bool busy() const { return m_busy; }
    QString lastError() const { return m_lastError; }
    QString lastMessage() const { return m_lastMessage; }

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void createPrefix(const QString &name, const QString &engine, const QString &version);
    Q_INVOKABLE void removePrefix(const QString &name);
    Q_INVOKABLE void backupPrefix(const QString &name);
    Q_INVOKABLE void restorePrefix(const QString &name);
    Q_INVOKABLE void setLaunchArgs(const QString &name, const QString &arguments);
    Q_INVOKABLE void installProton(const QString &tag);
    Q_INVOKABLE void installHeroic();

signals:
    void prefixesChanged();
    void componentRowsChanged();
    void protonVersionsChanged();
    void busyChanged();
    void lastErrorChanged();
    void lastMessageChanged();

private:
    void run(const QStringList &arguments, const QString &successMessage = {});
    void handleFinished(int exitCode, const QString &output);
    void applyList(const QString &json);
    void applyComponentReport(const QString &text);
    void setBusy(bool busy);
    void setError(const QString &error);
    void setMessage(const QString &message);

    QVariantList m_prefixes;
    QVariantList m_componentRows;
    QStringList m_protonVersions;
    QProcess *m_process = nullptr;
    QProcess *m_listProcess = nullptr;
    QString m_pendingSuccess;
    QString m_lastError;
    QString m_lastMessage;
    bool m_busy = false;
};
