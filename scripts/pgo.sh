#!/usr/bin/env bash
# IR-PGO: build an instrumented clang/lld with stage 1, train it on Linux kernel builds, merge the profile.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

fetch_llvm "${LLVM_SHA:?}"

b="$BUILD/instrumented"
mapfile -t common < <(common_cmake_args)
mapfile -t s1 < <(stage1_compiler_args)
mapfile -t cc < <(ccache_args)
args=(
    "${common[@]}" "${s1[@]}" "${cc[@]}"
    -S "$SRC/llvm" -B "$b"
    -DLLVM_ENABLE_PROJECTS="clang;lld"
    -DLLVM_TARGETS_TO_BUILD="$TARGETS"
    -DLLVM_BUILD_INSTRUMENTED=IR
    -DLLVM_BUILD_RUNTIME=OFF
    -DLLVM_LINK_LLVM_DYLIB=ON
    -DLLVM_VP_COUNTERS_PER_SITE=6
    -DLLVM_BUILD_UTILS=OFF
)

log "Configuring instrumented stage"
cmake "${args[@]}"
log "Building instrumented clang + lld"
ninja -C "$b" -j"$JOBS" clang lld llvm-ar llvm-nm

rm -rf "$b/profiles"
mkdir -p "$b/profiles"
# ld.lld _Exit()s unless LLD_IN_TEST is set, which drops its profile
LLD_IN_TEST=1 "$(dirname "${BASH_SOURCE[0]}")/train-kernel.sh" "$b/bin" "${TRAIN_BUDGET_MIN:-150}"

shopt -s nullglob
raw=("$b"/profiles/*.profraw)
((${#raw[@]})) || die "training produced no .profraw files"
log "Merging ${#raw[@]} raw profiles"
"$STAGE1_PREFIX/bin/llvm-profdata" merge -output="$PROFDATA" "${raw[@]}"
"$STAGE1_PREFIX/bin/llvm-profdata" show "$PROFDATA" | tail -n 6
ls -la "$PROFDATA"
