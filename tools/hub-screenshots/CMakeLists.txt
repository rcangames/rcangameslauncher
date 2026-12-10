cmake_minimum_required(VERSION 3.21)

# Headless screenshot tool for the RCAN Games Hub.
#
# Builds the real Hub sources (os/hub/src) with the real QML (os/hub/qml), so a
# capture is the application itself, not a mock-up. Test-only: nothing here is
# installed into the OS image.
project(rcan-hub-screenshots VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 6.4 REQUIRED COMPONENTS Core Gui Qml Quick DBus)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SDL3 REQUIRED IMPORTED_TARGET sdl3)

set(RCAN_HUB_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../os/hub" CACHE PATH "Hub source root")

add_executable(rcan-hub-screenshots
    main.cpp
    ${RCAN_HUB_DIR}/src/hubcontroller.cpp
    ${RCAN_HUB_DIR}/src/powercontroller.cpp
    ${RCAN_HUB_DIR}/src/networkcontroller.cpp
    ${RCAN_HUB_DIR}/src/settingscontroller.cpp
    ${RCAN_HUB_DIR}/src/compatcontroller.cpp
    ${RCAN_HUB_DIR}/src/unifiedgamingcontroller.cpp
    ${RCAN_HUB_DIR}/src/systeminfo.cpp
    ${RCAN_HUB_DIR}/src/gamepadrouter.cpp
)

target_include_directories(rcan-hub-screenshots PRIVATE ${RCAN_HUB_DIR}/src)

target_compile_definitions(rcan-hub-screenshots PRIVATE
    RCAN_VERSION="${PROJECT_VERSION}"
    RCAN_QML_DIR="${RCAN_HUB_DIR}/qml"
)

target_link_libraries(rcan-hub-screenshots PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Qml
    Qt6::Quick
    Qt6::DBus
    PkgConfig::SDL3
)
