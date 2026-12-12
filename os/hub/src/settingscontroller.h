// RCAN Games Hub - display and cursor settings client (Module 3)
//
// /etc/rcan/session.conf is root-owned and not writable by the player, so the
// Hub never touches the file: it reads it (0644) and asks rcan-helper to write
// a new one. The helper validates the same display and cursor values offered here.

#pragma once

#include <QObject>
#include <QString>
#include <QVariantMap>

class SettingsController : public QObject
{
    Q_OBJECT

    Q_PROPERTY(int displayWidth READ displayWidth NOTIFY settingsChanged)
    Q_PROPERTY(int displayHeight READ displayHeight NOTIFY settingsChanged)
    Q_PROPERTY(int refreshRate READ refreshRate NOTIFY settingsChanged)
    Q_PROPERTY(bool adaptiveSync READ adaptiveSync NOTIFY settingsChanged)
    Q_PROPERTY(bool hdr READ hdr NOTIFY settingsChanged)
    Q_PROPERTY(QString scaler READ scaler NOTIFY settingsChanged)
    Q_PROPERTY(QString cursorTheme READ cursorTheme NOTIFY settingsChanged)
    Q_PROPERTY(int cursorSize READ cursorSize NOTIFY settingsChanged)
    Q_PROPERTY(QString appearance READ appearance NOTIFY settingsChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(bool restartRequired READ restartRequired NOTIFY restartRequiredChanged)
    Q_PROPERTY(QString message READ message NOTIFY messageChanged)
    Q_PROPERTY(QString lastError READ lastError NOTIFY lastErrorChanged)

public:
    explicit SettingsController(QObject *parent = nullptr);

    int displayWidth() const { return m_displayWidth; }
    int displayHeight() const { return m_displayHeight; }
    int refreshRate() const { return m_refreshRate; }
    bool adaptiveSync() const { return m_adaptiveSync; }
    bool hdr() const { return m_hdr; }
    QString scaler() const { return m_scaler; }
    QString cursorTheme() const { return m_cursorTheme; }
    int cursorSize() const { return m_cursorSize; }
    QString appearance() const { return m_appearance; }
    bool busy() const { return m_busy; }
    bool restartRequired() const { return m_restartRequired; }
    QString message() const { return m_message; }
    QString lastError() const { return m_lastError; }

    Q_INVOKABLE void reload();
    Q_INVOKABLE void apply(int width, int height, int refresh, bool adaptiveSync,
                           bool hdr, const QString &scaler, const QString &cursorTheme,
                           const QString &appearance, int cursorSize);
    Q_INVOKABLE void restartSession();

signals:
    void settingsChanged();
    void busyChanged();
    void restartRequiredChanged();
    void messageChanged();
    void lastErrorChanged();

private:
    void setBusy(bool busy);
    void setMessage(const QString &message);
    void setError(const QString &error);

    int m_displayWidth = 0;
    int m_displayHeight = 0;
    int m_refreshRate = 0;
    bool m_adaptiveSync = true;
    bool m_hdr = false;
    QString m_scaler = QStringLiteral("fsr");
    QString m_cursorTheme = QStringLiteral("RCAN-Cyan");
    int m_cursorSize = 32;
    QString m_appearance = QStringLiteral("rcan");
    bool m_busy = false;
    bool m_restartRequired = false;
    QString m_message;
    QString m_lastError;
};
