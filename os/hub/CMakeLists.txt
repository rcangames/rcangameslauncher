cmake_minimum_required(VERSION 3.21)

project(rcan-hub VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_INCLUDE_CURRENT_DIR ON)

if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

# ---------------------------------------------------------------------------
# Dependencies
#
# qt6-base      -> QtCore, QtGui, QtDBus
# qt6-declarative -> QtQml, QtQuick
# sdl3          -> gamepad database + evdev joystick driver (no video needed)
#
# SDL3 is looked up through pkg-config because the Arch package installs
# /usr/lib/pkgconfig/sdl3.pc; the CMake config package name has changed between
# SDL3 releases, pkg-config has not.
# ---------------------------------------------------------------------------
find_package(Qt6 6.4 REQUIRED COMPONENTS Core Gui Qml Quick DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SDL3 REQUIRED IMPORTED_TARGET sdl3)

qt_standard_project_setup()

set(RCAN_QML_DIR "/usr/local/share/rcan/hub" CACHE PATH "Install path of the Hub QML files")

# ---------------------------------------------------------------------------
# rcan-hub - the user facing shell (runs as "gamer")
# ---------------------------------------------------------------------------
add_executable(rcan-hub
    src/main.cpp
    src/hubcontroller.cpp
    src/powercontroller.cpp
    src/networkcontroller.cpp
    src/settingscontroller.cpp
    src/compatcontroller.cpp
    src/unifiedgamingcontroller.cpp
    src/systeminfo.cpp
    src/gamepadrouter.cpp
)

target_compile_definitions(rcan-hub PRIVATE
    RCAN_VERSION="${PROJECT_VERSION}"
    RCAN_QML_DIR="${RCAN_QML_DIR}"
)

target_link_libraries(rcan-hub PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::DBus
    PkgConfig::SDL3
)

# ---------------------------------------------------------------------------
# rcan-helper - privileged, minimal D-Bus service (runs as root)
#
# Only three things need root: writing /etc/rcan/session.conf, handing a Wi-Fi
# passphrase to NetworkManager, and restarting greetd. Everything else is done
# unprivileged. The helper validates every argument and checks the caller's uid.
# ---------------------------------------------------------------------------
add_executable(rcan-installer
    src/installer_main.cpp
    src/installercontroller.cpp
)
target_compile_definitions(rcan-installer PRIVATE
    RCAN_VERSION="${PROJECT_VERSION}"
)
target_link_libraries(rcan-installer PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
)

add_executable(rcan-helper
    src/helper/main.cpp
    src/helper/helperservice.cpp
)

target_compile_definitions(rcan-helper PRIVATE RCAN_VERSION="${PROJECT_VERSION}")
target_link_libraries(rcan-helper PRIVATE Qt6::Core Qt6::DBus)

# ---------------------------------------------------------------------------
# Install
# ---------------------------------------------------------------------------
include(GNUInstallDirs)

install(TARGETS rcan-hub RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(TARGETS rcan-helper RUNTIME DESTINATION lib/rcan)
install(TARGETS rcan-installer RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(DIRECTORY qml/ DESTINATION ${RCAN_QML_DIR}
        FILES_MATCHING PATTERN "*.qml" PATTERN "qmldir")

# Platform brand marks used by the Hub cards.
install(DIRECTORY assets/logos/ DESTINATION share/rcan/logos
        FILES_MATCHING PATTERN "*.svg")

# RCAN Games OS identity and editable cursor artwork. Cursor SVGs are source
# artwork; they are not Xcursor binaries and are not activated as a desktop
# pointer theme by this install rule.
install(DIRECTORY assets/branding/ DESTINATION share/rcan/branding
        FILES_MATCHING PATTERN "*.svg")
install(DIRECTORY assets/cursors/ DESTINATION share/rcan/cursor-source
        FILES_MATCHING PATTERN "*.svg" PATTERN "index.theme")
