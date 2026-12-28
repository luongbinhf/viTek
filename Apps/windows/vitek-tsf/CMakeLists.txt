cmake_minimum_required(VERSION 3.16)
project(vitek-tsf VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(VITEK_CORE_INCLUDE_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../Sources/CVitekCoreHeaders/include"
    CACHE PATH "Path to directory containing vitek_core.h"
)
set(VITEK_CORE_LIB_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../CoreRust/target/release"
    CACHE PATH "Path to directory containing vitek_core library"
)

if(WIN32)
    find_library(VITEK_CORE_LIBRARY
        NAMES vitek_core.dll vitek_core
        PATHS "${VITEK_CORE_LIB_DIR}"
        NO_DEFAULT_PATH
        REQUIRED
    )
else()
    find_library(VITEK_CORE_LIBRARY
        NAMES vitek_core
        PATHS "${VITEK_CORE_LIB_DIR}"
        NO_DEFAULT_PATH
        REQUIRED
    )
endif()

add_library(vitek_tsf_adapter STATIC
    src/vitek_tsf_adapter.cpp
    src/tsf_settings_store.cpp
)
target_include_directories(vitek_tsf_adapter
    PUBLIC
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
        "${VITEK_CORE_INCLUDE_DIR}"
)
target_link_libraries(vitek_tsf_adapter PUBLIC "${VITEK_CORE_LIBRARY}")

if(MSVC)
    target_compile_options(vitek_tsf_adapter PRIVATE /W4 /WX /utf-8)
else()
    target_compile_options(vitek_tsf_adapter PRIVATE -Wall -Wextra -Werror)
    set_target_properties(vitek_tsf_adapter PROPERTIES POSITION_INDEPENDENT_CODE ON)
endif()

enable_testing()
add_executable(tsf_adapter_test
    tests/tsf_adapter_test.cpp
)
target_link_libraries(tsf_adapter_test PRIVATE vitek_tsf_adapter)
if(NOT WIN32)
    set_target_properties(tsf_adapter_test PROPERTIES BUILD_RPATH "${VITEK_CORE_LIB_DIR}")
endif()
add_test(NAME tsf_adapter_test COMMAND tsf_adapter_test)

if(WIN32)
    add_custom_command(TARGET tsf_adapter_test POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${VITEK_CORE_LIB_DIR}/vitek_core.dll"
            "$<TARGET_FILE_DIR:tsf_adapter_test>"
    )
endif()

if(WIN32)
    add_library(vitek_tsf SHARED
        src/tsf_text_service.cpp
        src/candidate_overlay.cpp
        src/dll_main.cpp
        src/vitek_tsf.def
    )
    target_compile_definitions(vitek_tsf PRIVATE UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX)
    target_compile_options(vitek_tsf PRIVATE /W4 /utf-8)
    target_link_libraries(vitek_tsf PRIVATE
        vitek_tsf_adapter
        ole32
        oleaut32
        uuid
        advapi32
        user32
        gdi32
        dwmapi
    )
    add_custom_command(TARGET vitek_tsf POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${VITEK_CORE_LIB_DIR}/vitek_core.dll"
            "$<TARGET_FILE_DIR:vitek_tsf>"
    )

    add_executable(viTekSettings WIN32
        src/settings_app.cpp
        src/vitek_settings.manifest
    )
    target_compile_definitions(viTekSettings PRIVATE UNICODE _UNICODE WIN32_LEAN_AND_MEAN NOMINMAX)
    target_compile_options(viTekSettings PRIVATE /W4 /utf-8)
    target_link_libraries(viTekSettings PRIVATE
        vitek_tsf_adapter
        ole32
        uuid
        advapi32
        user32
        gdi32
        comctl32
        comdlg32
        shell32
        dwmapi
    )
    add_custom_command(TARGET viTekSettings POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${VITEK_CORE_LIB_DIR}/vitek_core.dll"
            "$<TARGET_FILE_DIR:viTekSettings>"
    )
    add_test(NAME vitek_settings_headless COMMAND viTekSettings --check-headless)
endif()
