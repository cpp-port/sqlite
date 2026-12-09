cmake_minimum_required(VERSION 3.24)
project(sqlite_external LANGUAGES C)
include(ExternalProject)
include(ProcessorCount)

if(NOT WIN32 OR CMAKE_CONFIGURATION_TYPES)
    message(FATAL_ERROR "Use Windows with a single-configuration generator (Ninja) and separate Debug/Release directories")
endif()
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "sqlite configuration" FORCE)
endif()
if(NOT CMAKE_BUILD_TYPE MATCHES "^(Debug|Release|RelWithDebInfo|MinSizeRel)$")
    message(FATAL_ERROR "Unsupported CMAKE_BUILD_TYPE: ${CMAKE_BUILD_TYPE}")
endif()

option(__REACTOS__ "Target Windows XP/ReactOS" OFF)
if(__REACTOS__)
    if(NOT MINGW OR NOT CMAKE_SIZEOF_VOID_P EQUAL 4)
        message(FATAL_ERROR "XP requires 32-bit MinGW targeting MSVCRT, without UCRT")
    endif()
    include(CheckCSourceCompiles)
    check_c_source_compiles("#include <_mingw.h>\n#ifdef _UCRT\n#error UCRT is unavailable on XP\n#endif\nint main(void) { return 0; }" SQLITE_XP_MSVCRT_TOOLCHAIN)
    if(NOT SQLITE_XP_MSVCRT_TOOLCHAIN)
        message(FATAL_ERROR "The XP toolchain must use MSVCRT, not UCRT")
    endif()
    set(profile xp)
else()
    if(NOT MSVC AND NOT MINGW)
        message(FATAL_ERROR "Supported Windows compilers: MSVC and MinGW")
    endif()
    set(profile windows)
endif()

set(SQLITE_VERSION "3480000" CACHE STRING "Pinned SQLite amalgamation version")
set(SQLITE_YEAR "2025" CACHE STRING "SQLite release year")
set(SQLITE_SHA256 "" CACHE STRING "SHA256 for a custom release")
set(SQLITE_URL "" CACHE STRING "Optional archive URL or local file")
set(SQLITE_SOURCE_DIR "" CACHE PATH "Optional existing unmodified sources")
set(SQLITE_INSTALL_DIR "${CMAKE_CURRENT_BINARY_DIR}/install" CACHE PATH "Installed sqlite SDK")

ProcessorCount(default_jobs)
if(NOT default_jobs)
    set(default_jobs 4)
endif()
set(SQLITE_JOBS "${default_jobs}" CACHE STRING "Parallel build jobs")
if(NOT SQLITE_JOBS MATCHES "^[1-9][0-9]*$")
    message(FATAL_ERROR "SQLITE_JOBS must be positive")
endif()

get_filename_component(SQLITE_INSTALL_DIR "${SQLITE_INSTALL_DIR}" ABSOLUTE)

set(hash_3480000 d9a15a42db7c78f88fe3d3c5945acce2f4bfe9e4da9f685cd19f6ea1d40aa884)
if(SQLITE_SHA256)
    set(archive_hash "${SQLITE_SHA256}")
else()
    set(archive_hash "${hash_${SQLITE_VERSION}}")
endif()
if(NOT archive_hash AND NOT SQLITE_SOURCE_DIR)
    message(FATAL_ERROR "Supply SQLITE_SHA256 for unlisted releases")
endif()

if(CMAKE_C_COMPILER_ARCHITECTURE_ID STREQUAL "ARM64")
    set(target_arch arm64)
elseif(CMAKE_SIZEOF_VOID_P EQUAL 8)
    set(target_arch x64)
else()
    set(target_arch Win32)
endif()

if(MSVC)
    set(toolchain_name msvc)
else()
    set(toolchain_name mingw)
endif()

get_filename_component(default_external_root
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../../operating_system/external_build" ABSOLUTE)
set(EXTERNAL_BUILD_ROOT "${default_external_root}" CACHE PATH "Shared external_build root")
get_filename_component(EXTERNAL_BUILD_ROOT "${EXTERNAL_BUILD_ROOT}" ABSOLUTE)

set(build_root "${EXTERNAL_BUILD_ROOT}/.build/sqlite/${toolchain_name}/${target_arch}/${CMAKE_BUILD_TYPE}")
set(settings "${CMAKE_CURRENT_BINARY_DIR}/sqlite-settings.cmake")
set(settings_content "# Generated sqlite settings\n")
foreach(name IN ITEMS CMAKE_C_COMPILER CMAKE_RC_COMPILER CMAKE_MAKE_PROGRAM
        CMAKE_SIZEOF_VOID_P CMAKE_C_COMPILER_ARCHITECTURE_ID CMAKE_BUILD_TYPE
        MSVC MINGW __REACTOS__ SQLITE_VERSION SQLITE_INSTALL_DIR SQLITE_JOBS)
    string(APPEND settings_content "set(${name} [==[${${name}}]==])\n")
endforeach()
file(CONFIGURE OUTPUT "${settings}" CONTENT "${settings_content}" @ONLY)

if(SQLITE_SOURCE_DIR)
    if(NOT EXISTS "${SQLITE_SOURCE_DIR}/sqlite3.c" OR NOT EXISTS "${SQLITE_SOURCE_DIR}/sqlite3.h")
        message(FATAL_ERROR "SQLITE_SOURCE_DIR must contain SQLite amalgamation sources")
    endif()
    set(source_arguments SOURCE_DIR "${SQLITE_SOURCE_DIR}" DOWNLOAD_COMMAND "")
else()
    if(SQLITE_URL)
        set(download_url "${SQLITE_URL}")
    else()
        set(download_url "https://www.sqlite.org/${SQLITE_YEAR}/sqlite-amalgamation-${SQLITE_VERSION}.zip")
    endif()
    set(source_arguments
        SOURCE_DIR "${EXTERNAL_BUILD_ROOT}/sqlite"
        DOWNLOAD_DIR "${EXTERNAL_BUILD_ROOT}/.downloads/sqlite"
        URL "${download_url}"
        URL_HASH "SHA256=${archive_hash}"
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
endif()

file(MAKE_DIRECTORY "${SQLITE_INSTALL_DIR}/include")
if(MSVC)
    set(implib "${SQLITE_INSTALL_DIR}/lib/sqlite.lib")
else()
    set(implib "${SQLITE_INSTALL_DIR}/lib/libsqlite.dll.a")
endif()
set(dll "${SQLITE_INSTALL_DIR}/bin/sqlite.dll")

add_library(sqlite SHARED IMPORTED GLOBAL)
set_target_properties(sqlite PROPERTIES
    IMPORTED_IMPLIB "${implib}"
    IMPORTED_LOCATION "${dll}"
    INTERFACE_INCLUDE_DIRECTORIES "${SQLITE_INSTALL_DIR}/include"
    IMPORTED_NO_SYSTEM TRUE)
add_library(SQLite::SQLite3 ALIAS sqlite)

ExternalProject_Add(sqlite_build ${source_arguments}
    PREFIX "${build_root}"
    BINARY_DIR "${build_root}/build"
    CONFIGURE_COMMAND "${CMAKE_COMMAND}" "-DSETTINGS_FILE=${settings}"
        "-DSOURCE_DIR=<SOURCE_DIR>" "-DBINARY_DIR=<BINARY_DIR>" -DPHASE=configure
        -P "${CMAKE_CURRENT_SOURCE_DIR}/configure.cmake"
    BUILD_COMMAND "${CMAKE_COMMAND}" "-DSETTINGS_FILE=${settings}"
        "-DBINARY_DIR=<BINARY_DIR>" -DPHASE=build
        -P "${CMAKE_CURRENT_SOURCE_DIR}/configure.cmake"
    INSTALL_COMMAND "${CMAKE_COMMAND}" "-DSETTINGS_FILE=${settings}"
        "-DBINARY_DIR=<BINARY_DIR>" -DPHASE=install
        -P "${CMAKE_CURRENT_SOURCE_DIR}/configure.cmake"
    BUILD_BYPRODUCTS "${implib}" "${dll}"
    LOG_DOWNLOAD ON LOG_CONFIGURE ON LOG_BUILD ON LOG_INSTALL ON LOG_OUTPUT_ON_FAILURE ON)

ExternalProject_Add_StepDependencies(sqlite_build configure "${settings}"
    "${CMAKE_CURRENT_SOURCE_DIR}/configure.cmake")

if(DEFINED EXTERNAL_BUILD_HEADER_STORAGE_ROOT)
    set(storage_root "${EXTERNAL_BUILD_HEADER_STORAGE_ROOT}")
else()
    get_filename_component(storage_root
        "${CMAKE_CURRENT_SOURCE_DIR}/../../../../operating_system/storage-windows" ABSOLUTE)
endif()

ExternalProject_Add_Step(sqlite_build stage_outputs
    COMMAND "${CMAKE_COMMAND}"
        "-DSDK_DIR=${SQLITE_INSTALL_DIR}"
        "-DSTORAGE_PROFILE_DIR=${storage_root}/${target_arch}/${CMAKE_BUILD_TYPE}"
        "-DMSVC=${MSVC}"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/stage-outputs.cmake"
    DEPENDEES install
    ALWAYS TRUE
    COMMENT "Staging sqlite outputs into ${storage_root}/${target_arch}/${CMAKE_BUILD_TYPE}")

add_dependencies(sqlite sqlite_build)
message(STATUS "sqlite ${SQLITE_VERSION}: ${profile}, ${target_arch}, ${CMAKE_BUILD_TYPE}, install=${SQLITE_INSTALL_DIR}")
