# The Godot side: a GDExtension over the core library (../core).
#
#   cmake -S native -B native/build
#   cmake --build native/build --config Release
#
# Needs godot-cpp in native/godot-cpp (setup.ps1 fetches it). The library goes to bin/.
cmake_minimum_required(VERSION 3.17)
project(swnative LANGUAGES CXX)

set(GODOTCPP_TARGET "template_release" CACHE STRING "")
# the readers report bad data with C++ exceptions; godot-cpp turns them off by default
set(GODOTCPP_DISABLE_EXCEPTIONS OFF CACHE BOOL "")
add_subdirectory(godot-cpp)
add_subdirectory(../core ${CMAKE_BINARY_DIR}/core)

add_library(swnative SHARED
    src/register_types.cpp
    src/sw_storage.cpp src/sw_storage.h
    src/sw_ui.cpp src/sw_ui.h
    src/sw_movie.cpp src/sw_movie.h
    src/sw_pose.cpp src/sw_pose.h
    src/sw_shade.cpp src/sw_shade.h
    src/sw_ground.cpp src/sw_ground.h
    src/sw_clip.cpp src/sw_clip.h
)
target_include_directories(swnative PRIVATE src)
target_link_libraries(swnative PRIVATE godot-cpp swcore)

get_target_property(GODOTCPP_SUFFIX godot-cpp GODOTCPP_SUFFIX)
set(OUTPUT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../bin/")
set_target_properties(swnative PROPERTIES
    CXX_STANDARD 17
    CXX_EXTENSIONS OFF
    POSITION_INDEPENDENT_CODE ON
    LIBRARY_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    RUNTIME_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    PDB_OUTPUT_DIRECTORY "$<1:${OUTPUT_DIR}>"
    PREFIX "lib"
    OUTPUT_NAME "swnative${GODOTCPP_SUFFIX}"
)
