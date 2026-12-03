cmake_minimum_required(VERSION 3.22.1)
project(embyjav_view_pose LANGUAGES CXX)

# 只用 Khronos 的类型定义，通过 Spatial SDK 已有的会话取函数，避免再加载一份 OpenXR loader。
add_library(embyjav_view_pose SHARED view_pose.cpp)
target_include_directories(embyjav_view_pose PRIVATE third_party)
target_compile_features(embyjav_view_pose PRIVATE cxx_std_17)
