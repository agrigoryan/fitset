cmake_minimum_required(VERSION 3.20)
project(FitsetConsumer LANGUAGES C CXX)

set(CMAKE_C_STANDARD 17)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_C_EXTENSIONS OFF)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Fitset CONFIG REQUIRED)

add_executable(fitset_c ../model.c)
target_link_libraries(fitset_c PRIVATE fitset::fitset)

add_executable(fitset_cpp ../layout.cpp)
target_link_libraries(fitset_cpp PRIVATE fitset::fitset)

enable_testing()
add_test(NAME c_consumer COMMAND fitset_c)
add_test(NAME cpp_layout COMMAND fitset_cpp)

get_target_property(_fitset_type fitset::fitset TYPE)
if(WIN32 AND _fitset_type STREQUAL "SHARED_LIBRARY")
  target_compile_definitions(fitset_c PRIVATE FITSET_SHARED_IMPORT)
endif()
