#include "gamepadrouter.h"

#include <QCoreApplication>
#include <QDebug>
#include <QKeyEvent>
#include <QTimer>
#include <QWindow>

#include <SDL3/SDL.h>

namespace {

// SDL reports stick values in [-32768, 32767]; 16000 is a comfortable deadzone
// for consumer controllers without making small corrections impossible.
constexpr int kDeadzone = 16000;

// Navigation repeat: first repeat after kInitialDelayMs, then every kRepeatMs.
constexpr qint64 kInitialDelayMs = 380;
constexpr qint64 kRepeatMs = 140;

} // namespace

GamepadRouter::GamepadRouter(QObject *parent)
    : QObject(parent)
{
    m_clock.start();

    // Controllers must keep working when the game window has focus, and the
    // Hub must not open a video device: SDL is initialised for gamepads only.
    SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
    SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI, "1");
    SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_PS5, "1");
    SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_PS4, "1");
    SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI_XBOX, "1");

    if (!SDL_InitSubSystem(SDL_INIT_GAMEPAD)) {
        qWarning("rcan-hub: SDL gamepad subsystem unavailable: %s", SDL_GetError());
        return;
    }

    m_sdlReady = true;
    openFirstGamepad();

    m_timer = new QTimer(this);
    m_timer->setInterval(8); // ~120 Hz polling, negligible CPU for input only
    connect(m_timer, &QTimer::timeout, this, &GamepadRouter::pump);
}

GamepadRouter::~GamepadRouter()
{
    if (m_pad)
        SDL_CloseGamepad(m_pad);
    if (m_sdlReady)
        SDL_QuitSubSystem(SDL_INIT_GAMEPAD);
}

void GamepadRouter::setTargetWindow(QWindow *window)
{
    m_window = window;
}

void GamepadRouter::start()
{
    if (!m_sdlReady || m_started)
        return;
    m_started = true;
    m_timer->start();

    // Refresh battery/name once a second; the input path stays at 120 Hz.
    auto *statusTimer = new QTimer(this);
    statusTimer->setInterval(1000);
    connect(statusTimer, &QTimer::timeout, this, [this]() {
        if (!m_pad) {
            openFirstGamepad();
            return;
        }
        int percent = -1;
        if (SDL_GetGamepadPowerInfo(m_pad, &percent) && percent >= 0 && percent != m_battery) {
            m_battery = percent;
            emit gamepadChanged();
        }
    });
    statusTimer->start();
}

void GamepadRouter::openFirstGamepad()
{
    if (!m_sdlReady || m_pad)
        return;

    int count = 0;
    SDL_JoystickID *ids = SDL_GetGamepads(&count);
    if (!ids)
        return;

    for (int i = 0; i < count; ++i) {
        if (!SDL_IsGamepad(ids[i]))
            continue;
        m_pad = SDL_OpenGamepad(ids[i]);
        if (m_pad) {
            const char *name = SDL_GetGamepadName(m_pad);
            m_name = name ? QString::fromUtf8(name) : QStringLiteral("Kontrolcü");
            qInfo("rcan-hub: gamepad connected: %s", qPrintable(m_name));
            break;
        }
    }
    SDL_free(ids);

    if (m_pad) {
        int percent = -1;
        m_battery = SDL_GetGamepadPowerInfo(m_pad, &percent) ? percent : -1;
        emit gamepadChanged();
    }
}

void GamepadRouter::closeGamepad()
{
    if (!m_pad)
        return;
    SDL_CloseGamepad(m_pad);
    m_pad = nullptr;
    m_name.clear();
    m_battery = -1;
    m_lastHorizontal = 0;
    m_lastVertical = 0;
    emit gamepadChanged();
}

void GamepadRouter::pump()
{
    SDL_Event event;
    while (SDL_PollEvent(&event)) {
        switch (event.type) {
        case SDL_EVENT_GAMEPAD_ADDED:
            openFirstGamepad();
            break;
        case SDL_EVENT_GAMEPAD_REMOVED:
            if (m_pad && event.gdevice.which == SDL_GetGamepadID(m_pad))
                closeGamepad();
            break;
        case SDL_EVENT_GAMEPAD_BUTTON_DOWN:
            // Only the selected controller may drive the Hub. SDL can report
            // events from every connected gamepad, while this router currently
            // exposes one active device to the UI.
            if (m_pad && event.gbutton.which == SDL_GetGamepadID(m_pad))
                handleButton(event.gbutton.button, true);
            break;
        case SDL_EVENT_GAMEPAD_BUTTON_UP:
            if (m_pad && event.gbutton.which == SDL_GetGamepadID(m_pad))
                handleButton(event.gbutton.button, false);
            break;
        case SDL_EVENT_GAMEPAD_AXIS_MOTION: {
            if (!m_pad || event.gaxis.which != SDL_GetGamepadID(m_pad))
                break;
            const int horizontal = SDL_GetGamepadAxis(m_pad, SDL_GAMEPAD_AXIS_LEFTX);
            const int vertical = SDL_GetGamepadAxis(m_pad, SDL_GAMEPAD_AXIS_LEFTY);
            const auto direction = [](int value) {
                if (value <= -kDeadzone)
                    return -1;
                if (value >= kDeadzone)
                    return 1;
                return 0;
            };
            handleAxis(direction(horizontal), direction(vertical));
            break;
        }
        default:
            break;
        }
    }

    // Held stick: repeat while it stays deflected.
    if (m_pad && m_clock.elapsed() >= m_nextRepeat) {
        if (m_lastHorizontal != 0) {
            pressKey(m_lastHorizontal < 0 ? Qt::Key_Left : Qt::Key_Right);
            m_nextRepeat = m_clock.elapsed() + kRepeatMs;
        } else if (m_lastVertical != 0) {
            pressKey(m_lastVertical < 0 ? Qt::Key_Up : Qt::Key_Down);
            m_nextRepeat = m_clock.elapsed() + kRepeatMs;
        }
    }
}

void GamepadRouter::handleAxis(int horizontal, int vertical)
{
    if (horizontal == m_lastHorizontal && vertical == m_lastVertical)
        return;

    m_lastHorizontal = horizontal;
    m_lastVertical = vertical;

    if (horizontal != 0)
        pressKey(horizontal < 0 ? Qt::Key_Left : Qt::Key_Right);
    else if (vertical != 0)
        pressKey(vertical < 0 ? Qt::Key_Up : Qt::Key_Down);

    m_nextRepeat = m_clock.elapsed() + kInitialDelayMs;
}

void GamepadRouter::handleButton(int button, bool pressed)
{
    if (!pressed) {
        // Escape/Enter are delivered on press only; releasing would double-fire
        // in QML handlers that act on Keys.onPressed.
        return;
    }

    switch (button) {
    case SDL_GAMEPAD_BUTTON_SOUTH: // A / Cross
        pressKey(Qt::Key_Return);
        break;
    case SDL_GAMEPAD_BUTTON_EAST: // B / Circle
        pressKey(Qt::Key_Escape);
        break;
    case SDL_GAMEPAD_BUTTON_WEST: // X / Square: toggle selected game's favorite
        pressKey(Qt::Key_F);
        break;
    case SDL_GAMEPAD_BUTTON_START:
        pressKey(Qt::Key_M);
        break;
    case SDL_GAMEPAD_BUTTON_BACK:
        pressKey(Qt::Key_Backspace);
        break;
    case SDL_GAMEPAD_BUTTON_LEFT_SHOULDER:
        pressKey(Qt::Key_BracketLeft);
        break;
    case SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER:
        pressKey(Qt::Key_BracketRight);
        break;
    case SDL_GAMEPAD_BUTTON_DPAD_UP:
        pressKey(Qt::Key_Up);
        break;
    case SDL_GAMEPAD_BUTTON_DPAD_DOWN:
        pressKey(Qt::Key_Down);
        break;
    case SDL_GAMEPAD_BUTTON_DPAD_LEFT:
        pressKey(Qt::Key_Left);
        break;
    case SDL_GAMEPAD_BUTTON_DPAD_RIGHT:
        pressKey(Qt::Key_Right);
        break;
    default:
        break;
    }
}

void GamepadRouter::pressKey(Qt::Key key)
{
    if (!m_window)
        return;

    QKeyEvent press(QEvent::KeyPress, key, Qt::NoModifier);
    QCoreApplication::sendEvent(m_window, &press);

    QKeyEvent release(QEvent::KeyRelease, key, Qt::NoModifier);
    QCoreApplication::sendEvent(m_window, &release);
}
