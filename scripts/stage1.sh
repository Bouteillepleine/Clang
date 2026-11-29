#!/usr/bin/env bash
# Stage 1: minimal host-only clang + lld + profile runtime, built with the host compiler.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

fetch_llvm "${LLVM_SHA:?}"

b="$BUILD/stage1"
mapfile -t common < <(common_cmake_args)
args=(
    "${common[@]}"
    -S "$SRC/llvm" -B "$b"
    -DCMAKE_INSTALL_PREFIX="$STAGE1_PREFIX"
    -DCMAKE_C_COMPILER="$HOST_CC"
    -DCMAKE_CXX_COMPILER="$HOST_CXX"
    -DLLVM_ENABLE_PROJECTS="clang;lld"
    -DLLVM_ENABLE_RUNTIMES=compiler-rt
    -DLLVM_TARGETS_TO_BUILD=Native
    -DLLVM_BUILD_UTILS=OFF
    -DLLVM_ENABLE_BACKTRACES=OFF
    -DCOMPILER_RT_BUILD_SANITIZERS=OFF
    -DCOMPILER_RT_BUILD_CRT=OFF
    -DLLVM_DISTRIBUTION_COMPONENTS="clang;clang-resource-headers;lld;llvm-ar;llvm-ranlib;llvm-nm;llvm-objcopy;llvm-strip;llvm-objdump;llvm-readelf;llvm-readobj;llvm-profdata;runtimes"
)
command -v ld.lld >/dev/null && args+=(-DLLVM_USE_LINKER=lld)
mapfile -t cc < <(ccache_args)
args+=("${cc[@]}")

log "Configuring stage 1"
cmake "${args[@]}"
log "Building stage 1"
ninja -C "$b" -j"$JOBS" distribution
rm -rf "$STAGE1_PREFIX"
ninja -C "$b" install-distribution-stripped >/dev/null
"$STAGE1_PREFIX/bin/clang" --version
command -v ccache >/dev/null && ccache -s || true
