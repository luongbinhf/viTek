cmake_minimum_required(VERSION 3.16)
project(ibus-vitek VERSION 1.0.0 LANGUAGES CXX)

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

add_library(vitek_ibus_adapter STATIC
    src/vitek_ibus_adapter.cpp
)
target_include_directories(vitek_ibus_adapter
    PUBLIC
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
        "${VITEK_CORE_INCLUDE_DIR}"
)
target_link_libraries(vitek_ibus_adapter PUBLIC "${VITEK_CORE_LIBRARY}")
target_compile_options(vitek_ibus_adapter PRIVATE -Wall -Wextra -Werror)
set_target_properties(vitek_ibus_adapter PROPERTIES POSITION_INDEPENDENT_CODE ON)

enable_testing()
add_executable(ibus_adapter_test
    tests/ibus_adapter_test.cpp
)
target_link_libraries(ibus_adapter_test PRIVATE vitek_ibus_adapter)
set_target_properties(ibus_adapter_test PROPERTIES
    BUILD_RPATH "${VITEK_CORE_LIB_DIR}"
)
add_test(NAME ibus_adapter_test COMMAND ibus_adapter_test)

set(VITEK_BUILD_IBUS_ENGINE "AUTO" CACHE STRING "Build IBus engine binary: ON, OFF, or AUTO")
set_property(CACHE VITEK_BUILD_IBUS_ENGINE PROPERTY STRINGS AUTO ON OFF)

find_package(PkgConfig QUIET)
if(VITEK_BUILD_IBUS_ENGINE STREQUAL "ON")
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(IBUS REQUIRED ibus-1.0)
    set(_build_ibus TRUE)
elseif(VITEK_BUILD_IBUS_ENGINE STREQUAL "AUTO" AND PkgConfig_FOUND)
    pkg_check_modules(IBUS QUIET ibus-1.0)
    set(_build_ibus ${IBUS_FOUND})
else()
    set(_build_ibus FALSE)
endif()

if(_build_ibus)
    add_executable(ibus-engine-vitek
        src/ibus_engine_main.cpp
    )
    target_include_directories(ibus-engine-vitek SYSTEM PRIVATE ${IBUS_INCLUDE_DIRS})
    target_link_directories(ibus-engine-vitek PRIVATE ${IBUS_LIBRARY_DIRS})
    target_link_libraries(ibus-engine-vitek PRIVATE vitek_ibus_adapter ${IBUS_LIBRARIES})
    target_compile_options(ibus-engine-vitek PRIVATE -Wall -Wextra -Werror ${IBUS_CFLAGS_OTHER})
    set_target_properties(ibus-engine-vitek PROPERTIES
        BUILD_RPATH "${VITEK_CORE_LIB_DIR}"
        INSTALL_RPATH "${CMAKE_INSTALL_FULL_LIBDIR}"
    )

    configure_file(
        "${CMAKE_CURRENT_SOURCE_DIR}/data/vitek.xml.in"
        "${CMAKE_CURRENT_BINARY_DIR}/vitek.xml"
        @ONLY
    )

    install(TARGETS ibus-engine-vitek DESTINATION "${CMAKE_INSTALL_LIBEXECDIR}")
    install(FILES "${VITEK_CORE_LIBRARY}" DESTINATION "${CMAKE_INSTALL_LIBDIR}")
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/vitek.xml"
            DESTINATION "${CMAKE_INSTALL_DATADIR}/ibus/component")
    install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/data/ibus-vitek.svg"
            DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps")
endif()
