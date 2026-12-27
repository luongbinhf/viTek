cmake_minimum_required(VERSION 3.22.1)
project(vitek_jni C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)

set(VITEK_CORE_INCLUDE_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../Sources/CVitekCoreHeaders/include"
)
set(VITEK_RUST_JNI_DIR
    "${CMAKE_CURRENT_SOURCE_DIR}/../app/src/main/jniLibs/${ANDROID_ABI}"
)

add_library(vitek_core SHARED IMPORTED)
set_target_properties(vitek_core PROPERTIES
    IMPORTED_LOCATION "${VITEK_RUST_JNI_DIR}/libvitek_core.so"
)

add_library(vitek_jni SHARED vitek_jni.c)
target_include_directories(vitek_jni PRIVATE "${VITEK_CORE_INCLUDE_DIR}")
target_compile_options(vitek_jni PRIVATE -Wall -Wextra -Werror)
# Android 15+/16+ 16 KB memory page alignment compliance
target_link_options(vitek_jni PRIVATE -Wl,-z,max-page-size=16384)
target_link_libraries(vitek_jni vitek_core)
