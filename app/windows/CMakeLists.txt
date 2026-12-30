# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(airclone LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "airclone")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# local_auth_windows pulls in <experimental/coroutine> (transitively via WIL /
# CppWinRT). Newer MSVC (VS 18 / MSVC 14.51, now on GitHub's windows-latest)
# turns that header into a HARD ERROR (STL1011) unless this is defined — it is
# Microsoft's own documented workaround. Directory-scope + set before the plugin
# subprojects are added (via generated_plugins.cmake below) so it reaches them.
add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Bundle the in-process rclone engine (librclone.dll) next to the executable, if
# it has been built (dev/desktop/build-librclone.ps1, or the CI librclone step).
# It is a self-contained, version-stamped, static-runtime dll — copying the one
# file is all that is needed; FfiRcloneClient loads it from <exeDir>/librclone.dll
# (see defaultLibrclonePath). OPTIONAL: a build without it simply ships the
# binary engine only, and the app auto-detects the engine at runtime.
set(LIBRCLONE_DLL "${CMAKE_CURRENT_SOURCE_DIR}/librclone/librclone.dll")
if(EXISTS "${LIBRCLONE_DLL}")
  install(FILES "${LIBRCLONE_DLL}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# The older librclone versions (engines/librclone-vX.Y.Z.dll) built by
# tool/build_desktop_libraries.py, into <app>/engines beside the app. The
# programs, engines.json and licences are added by tool/desktop_engines.py.
# Only the libraries are installed explicitly: a generated .h or any other
# stray file in the artifact folder must never reach the package.
set(LIBRCLONE_ENGINES "${CMAKE_CURRENT_SOURCE_DIR}/librclone/engines")
if(EXISTS "${LIBRCLONE_ENGINES}")
  file(GLOB LIBRCLONE_OLDER_DLLS "${LIBRCLONE_ENGINES}/librclone-*.dll")
  if(LIBRCLONE_OLDER_DLLS)
    install(FILES ${LIBRCLONE_OLDER_DLLS}
      DESTINATION "${INSTALL_BUNDLE_LIB_DIR}/engines"
      COMPONENT Runtime)
  endif()
endif()

# Bundle the Microsoft Visual C++ runtime NEXT TO the executable ("app-local
# deployment", which Microsoft supports and documents as an alternative to the
# central redistributable). airclone.exe, flutter_windows.dll and every plugin
# DLL are built against the dynamic MSVC runtime (msvcp140.dll, vcruntime140.dll,
# vcruntime140_1.dll), and that runtime is NOT part of Windows — it normally
# arrives with the "Visual C++ Redistributable". Without it bundled:
#   * on a clean machine the app fails to launch at all ("msvcp140.dll was not
#     found") — Microsoft Store certification hit exactly this, 2026-07-29; and
#   * the Store treats it as an undisclosed dependency on non-integrated
#     software (policy 10.2.4.1).
# Only the VC++ runtime is copied, NOT the Universal CRT — CMAKE_INSTALL_UCRT_LIBRARIES
# is deliberately left unset because ucrtbase.dll + the api-ms-win-crt-* set ship
# in-box from Windows 10, which is our MinVersion. _SKIP stops the module from
# emitting its own install() rules (they would land in bin/ under the default
# component); we install the list it resolves ourselves, beside the exe.
set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
include(InstallRequiredSystemLibraries)
if(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS)
  install(FILES ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS}
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
else()
  # A warning, not a FATAL_ERROR, so an unusual local VS layout can still build
  # and run (the dev machine has the runtime installed anyway). The gate that
  # matters is in CI: release.yml hard-fails a Release dir with no msvcp140.dll,
  # so no shippable artifact can regress to depending on the redistributable.
  message(WARNING "MSVC runtime redistributable not found - this build will "
                  "require the Visual C++ Redistributable to be installed separately.")
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
