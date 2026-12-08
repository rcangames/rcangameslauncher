// RCAN Games Hub - gamepad to keyboard bridge (Module 3)
//
// Qt Quick has no gamepad API, and a console UI must work with a controller as
// the primary input. SDL3 knows the controller database (Xbox, DualSense,
// DualShock, Switch Pro, generic XInput) and reads evdev directly, so no video
// subsystem and no Wayland seat is involved.
//
// Events are translated into synthetic Qt key events and sent to the Hub
// window. That way the QML only implements one navigation model (arrow keys +
// Enter/Escape) and keyboard and gamepad behave identically.

#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>

#include <Qt>

struct SDL_Gamepad;
class QTimer;
class QWindow;

class GamepadRouter : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool connected READ connected NOTIFY gamepadChanged)
    Q_PROPERTY(QString name READ name NOTIFY gamepadChanged)
    Q_PROPERTY(int battery READ battery NOTIFY gamepadChanged)
    Q_PROPERTY(bool available READ available NOTIFY gamepadChanged)

public:
    explicit GamepadRouter(QObject *parent = nullptr);
    ~GamepadRouter() override;

    void setTargetWindow(QWindow *window);
    void start();

    bool connected() const { return m_pad != nullptr; }
    bool available() const { return m_sdlReady; }
    QString name() const { return m_name; }
    int battery() const { return m_battery; }

signals:
    void gamepadChanged();

private:
    void pump();
    void openFirstGamepad();
    void closeGamepad();
    void pressKey(Qt::Key key);
    void handleAxis(int horizontal, int vertical);
    void handleButton(int button, bool pressed);

    QWindow *m_window = nullptr;
    SDL_Gamepad *m_pad = nullptr;
    QTimer *m_timer = nullptr;
    bool m_sdlReady = false;
    bool m_started = false;
    QString m_name;
    int m_battery = -1;

    // Stick repeat state: 0 = centred, -1 = up/left, 1 = down/right.
    int m_lastHorizontal = 0;
    int m_lastVertical = 0;
    qint64 m_nextRepeat = 0;
    QElapsedTimer m_clock;
};
