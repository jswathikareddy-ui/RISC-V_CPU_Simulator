cmake_minimum_required(VERSION 3.10)

project(RISCV-Simulator CXX)

set(CMAKE_CXX_STANDARD 11)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -O2 -Wall")

include_directories(${CMAKE_SOURCE_DIR}/include)

add_executable(
    Simulator
    src/Main.cpp
    src/Simulator.cpp
    src/MemoryManager.cpp
    src/BranchPredictor.cpp
    src/Cache.cpp
)
