cmake_minimum_required(VERSION 3.5.0)
project(mnnllm)

# 懂你 Life 第一版：不含本地 MNN/HiAI/NPU 推理，libentry.so 仅为兼容旧调用点的空实现。
add_library(entry SHARED napi_stub.cpp)

target_link_libraries(entry PUBLIC
    libace_napi.z.so
    libhilog_ndk.z.so
)
