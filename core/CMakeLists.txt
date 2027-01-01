# The engine-independent core: readers of the game's storage and files. No Godot here.
#
#   cmake -S core -B core/build
#   cmake --build core/build --config Release
#   core/build/Release/swcore_tests          (tests on synthetic data)
#   core/build/Release/swprobe <game> info   (checks on a real game folder)
cmake_minimum_required(VERSION 3.17)
project(swcore LANGUAGES CXX)

set(SWCORE_SOURCES
    ${CMAKE_CURRENT_LIST_DIR}/src/heap.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/bytes.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/inflate.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/lz4.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/blte.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/config.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/local_storage.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/encoding.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/tvfs.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/storage.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/toc.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/sno_store.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/json.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/types.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/record.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/patch.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/bcn.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/png.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/texture.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/text.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/ui.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/balance.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/links.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/appearance.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/model_export.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/vat.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/animation.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/actor.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/scene.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/collision.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/navigation.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/pathfind.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/nav_build.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/nav_store.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/condition.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/ui_icons.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/wem_vorbis.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/vorbis_pcm.cpp
    ${CMAKE_CURRENT_LIST_DIR}/src/game/survey.cpp
)

add_library(swcore STATIC ${SWCORE_SOURCES})
target_include_directories(swcore PUBLIC ${CMAKE_CURRENT_LIST_DIR}/src)
set_target_properties(swcore PROPERTIES CXX_STANDARD 17 CXX_EXTENSIONS OFF POSITION_INDEPENDENT_CODE ON)
if(MSVC)
    target_compile_options(swcore PUBLIC /utf-8 /W4 /wd4100)
    target_compile_definitions(swcore PUBLIC _CRT_SECURE_NO_WARNINGS)
else()
    target_compile_options(swcore PRIVATE -Wall -Wextra)
endif()

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
    add_executable(swcore_tests tests/tests.cpp tests/fixture.cpp tests/ui_icons_test.cpp)
    target_link_libraries(swcore_tests PRIVATE swcore)
    set_target_properties(swcore_tests PROPERTIES CXX_STANDARD 17)

    add_executable(swprobe tools/swprobe.cpp)
    target_link_libraries(swprobe PRIVATE swcore)
    set_target_properties(swprobe PROPERTIES CXX_STANDARD 17)

    add_executable(swsurvey tools/swsurvey.cpp)
    target_link_libraries(swsurvey PRIVATE swcore)
    set_target_properties(swsurvey PROPERTIES CXX_STANDARD 17)

    enable_testing()
    add_test(NAME swcore_tests COMMAND swcore_tests)
endif()
