cmake_minimum_required(VERSION 3.25)
project(WoWInCubase VERSION 0.1.0 DESCRIPTION "ChromieCraft World of Warcraft viewport for Cubase")

if(NOT DEFINED VST3_SDK_ROOT)
    message(FATAL_ERROR "Set VST3_SDK_ROOT to a recursive clone of https://github.com/steinbergmedia/vst3sdk")
endif()

set(SMTG_ENABLE_VST3_PLUGIN_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SMTG_ENABLE_VST3_HOSTING_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SMTG_ENABLE_VSTGUI_SUPPORT OFF CACHE BOOL "" FORCE)
set(SMTG_CREATE_PLUGIN_LINK OFF CACHE BOOL "" FORCE)
set(SMTG_RUN_VST_VALIDATOR ON CACHE BOOL "" FORCE)

add_subdirectory("${VST3_SDK_ROOT}" "${CMAKE_BINARY_DIR}/vst3sdk")

set(WOW_IN_CUBASE_SOURCES
    src/version.h
    src/workbench_identity.h
    src/wow_plugin.h
    src/wow_plugin.cpp
    src/wow_view.h
    src/wow_view.cpp
    ${VST3_SDK_ROOT}/public.sdk/source/vst/vstsinglecomponenteffect.cpp
    ${VST3_SDK_ROOT}/public.sdk/source/vst/vstsinglecomponenteffect.h
)

smtg_add_vst3plugin(WoWInCubase ${WOW_IN_CUBASE_SOURCES})
smtg_target_configure_version_file(WoWInCubase)

target_link_libraries(WoWInCubase PRIVATE sdk)
target_compile_features(WoWInCubase PUBLIC cxx_std_17)

target_compile_definitions(WoWInCubase PRIVATE UNICODE _UNICODE)

if(MSVC)
    target_compile_options(WoWInCubase PRIVATE /W4 /permissive-)
else()
    target_compile_options(WoWInCubase PRIVATE -Wall -Wextra -Wpedantic)
endif()

if(WIN32)
    target_link_libraries(WoWInCubase PRIVATE user32 advapi32)
endif()
