cmake_minimum_required(VERSION 3.16)
project(fcitx5-vitek VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

include(GNUInstallDirs)

set(VITEK_CORE_INCLUDE_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../Sources/CVitekCoreHeaders/include"
    CACHE PATH "Path to directory containing vitek_core.h"
)
set(VITEK_CORE_LIB_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../CoreRust/target/release"
    CACHE PATH "Path to directory containing libvitek_core"
)

find_library(VITEK_CORE_LIBRARY
    NAMES vitek_core
    PATHS "${VITEK_CORE_LIB_DIR}"
    NO_DEFAULT_PATH
    REQUIRED
)

add_library(vitek_fcitx5_adapter STATIC
    src/vitek_fcitx5_adapter.cpp
)
target_include_directories(vitek_fcitx5_adapter
    PUBLIC
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
        "${VITEK_CORE_INCLUDE_DIR}"
)
target_link_libraries(vitek_fcitx5_adapter PUBLIC "${VITEK_CORE_LIBRARY}")
set_target_properties(vitek_fcitx5_adapter PROPERTIES POSITION_INDEPENDENT_CODE ON)

enable_testing()
add_executable(fcitx5_adapter_test
    tests/fcitx5_adapter_test.cpp
)
target_link_libraries(fcitx5_adapter_test PRIVATE vitek_fcitx5_adapter)
set_target_properties(fcitx5_adapter_test PROPERTIES
    BUILD_RPATH "${VITEK_CORE_LIB_DIR}"
)
add_test(NAME fcitx5_adapter_test COMMAND fcitx5_adapter_test)

set(VITEK_BUILD_FCITX5_ADDON "AUTO" CACHE STRING "Build Fcitx5 plugin shared library: ON, OFF, or AUTO")
set_property(CACHE VITEK_BUILD_FCITX5_ADDON PROPERTY STRINGS AUTO ON OFF)

if(VITEK_BUILD_FCITX5_ADDON STREQUAL "ON")
    find_package(Fcitx5Core REQUIRED)
    set(_build_addon TRUE)
elseif(VITEK_BUILD_FCITX5_ADDON STREQUAL "AUTO")
    find_package(Fcitx5Core QUIET)
    set(_build_addon ${Fcitx5Core_FOUND})
else()
    set(_build_addon FALSE)
endif()

if(_build_addon)
    add_library(vitek MODULE
        src/vitek_engine.cpp
    )
    set_target_properties(vitek PROPERTIES
        PREFIX ""
        OUTPUT_NAME "vitek"
        INSTALL_RPATH "${CMAKE_INSTALL_FULL_LIBDIR}"
    )
    target_link_libraries(vitek PRIVATE vitek_fcitx5_adapter Fcitx5::Core)

    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/data/vitek.conf.in"
        "${CMAKE_CURRENT_BINARY_DIR}/vitek.conf"
        @ONLY
    )
    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/data/vitek-addon.conf.in"
        "${CMAKE_CURRENT_BINARY_DIR}/vitek-addon.conf"
        @ONLY
    )

    if(NOT DEFINED FCITX_INSTALL_PKGDATADIR)
        set(FCITX_INSTALL_PKGDATADIR "${CMAKE_INSTALL_DATADIR}/fcitx5")
    endif()

    install(TARGETS vitek DESTINATION "${CMAKE_INSTALL_LIBDIR}/fcitx5")
    install(FILES "${VITEK_CORE_LIBRARY}" DESTINATION "${CMAKE_INSTALL_LIBDIR}")
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/vitek.conf"
            DESTINATION "${FCITX_INSTALL_PKGDATADIR}/inputmethod")
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/vitek-addon.conf"
            RENAME "vitek.conf"
            DESTINATION "${FCITX_INSTALL_PKGDATADIR}/addon")
    install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/data/fcitx-vitek.svg"
            DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps")
endif()
