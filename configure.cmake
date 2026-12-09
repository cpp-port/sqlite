include("${SETTINGS_FILE}")

if(PHASE STREQUAL "configure")
    set(driver_dir "${BINARY_DIR}/driver")
    file(MAKE_DIRECTORY "${driver_dir}")
    file(WRITE "${driver_dir}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.24)
project(sqlite LANGUAGES C)
set(SQLITE_SRC "" CACHE PATH "Upstream SQLite amalgamation source directory")
add_library(sqlite SHARED "${SQLITE_SRC}/sqlite3.c")
target_include_directories(sqlite PUBLIC "${SQLITE_SRC}")
target_compile_definitions(sqlite PRIVATE
    "SQLITE_API=__declspec(dllexport)"
    SQLITE_THREADSAFE=1
    SQLITE_ENABLE_FTS5
    SQLITE_ENABLE_RTREE
    SQLITE_ENABLE_COLUMN_METADATA
    _CRT_SECURE_NO_WARNINGS)
set_target_properties(sqlite PROPERTIES
    OUTPUT_NAME "sqlite"
    RUNTIME_OUTPUT_NAME "sqlite"
    ARCHIVE_OUTPUT_NAME "sqlite"
    DEBUG_POSTFIX ""
    RELEASE_POSTFIX ""
    SUFFIX ".dll")
install(TARGETS sqlite RUNTIME DESTINATION bin ARCHIVE DESTINATION lib LIBRARY DESTINATION lib)
install(FILES "${SQLITE_SRC}/sqlite3.h" "${SQLITE_SRC}/sqlite3ext.h" DESTINATION include)
]=])
    set(configure_args
        -G Ninja
        "-DCMAKE_BUILD_TYPE=${CMAKE_BUILD_TYPE}"
        "-DCMAKE_INSTALL_PREFIX=${SQLITE_INSTALL_DIR}"
        "-DSQLITE_SRC=${SOURCE_DIR}")
    if(CMAKE_C_COMPILER)
        list(APPEND configure_args "-DCMAKE_C_COMPILER=${CMAKE_C_COMPILER}")
    endif()
    if(CMAKE_MAKE_PROGRAM)
        list(APPEND configure_args "-DCMAKE_MAKE_PROGRAM=${CMAKE_MAKE_PROGRAM}")
    endif()
    if(MSVC)
        if(CMAKE_BUILD_TYPE STREQUAL "Debug")
            list(APPEND configure_args "-DCMAKE_C_FLAGS_DEBUG=/MDd /Zi /Ob0 /Od /RTC1")
            list(APPEND configure_args "-DCMAKE_SHARED_LINKER_FLAGS_DEBUG=/DEBUG")
        else()
            list(APPEND configure_args "-DCMAKE_C_FLAGS_RELEASE=/MD /O2 /Ob2 /DNDEBUG")
        endif()
    endif()
    execute_process(
        COMMAND "${CMAKE_COMMAND}" -S "${driver_dir}" -B "${BINARY_DIR}/out" ${configure_args}
        RESULT_VARIABLE result)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "sqlite configure failed with exit code ${result}")
    endif()
elseif(PHASE STREQUAL "build")
    execute_process(
        COMMAND "${CMAKE_COMMAND}" --build "${BINARY_DIR}/out" --parallel "${SQLITE_JOBS}"
        RESULT_VARIABLE result)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "sqlite build failed with exit code ${result}")
    endif()
elseif(PHASE STREQUAL "install")
    execute_process(
        COMMAND "${CMAKE_COMMAND}" --install "${BINARY_DIR}/out"
        RESULT_VARIABLE result)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "sqlite install failed with exit code ${result}")
    endif()
    if(MSVC AND EXISTS "${BINARY_DIR}/out/sqlite.pdb")
        file(COPY_FILE "${BINARY_DIR}/out/sqlite.pdb" "${SQLITE_INSTALL_DIR}/bin/sqlite.pdb")
    endif()
else()
    message(FATAL_ERROR "Unknown PHASE: ${PHASE}")
endif()
