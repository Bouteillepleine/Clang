#!/usr/bin/env bash
# Final stage: the shipped toolchain, built by stage 1 with PGO + ThinLTO + MLGO models.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
source "$(dirname "${BASH_SOURCE[0]}")/mlgo.sh"

fetch_llvm "${LLVM_SHA:?}"
mlgo_setup

tags=()
if on "$PGO"; then
    [[ -s "$PROFDATA" ]] || die "PGO enabled but $PROFDATA is missing"
    tags+=(+pgo)
fi
on "$BOLT" && tags+=(+bolt)
[[ "$LTO" != none ]] && tags+=(+lto)
on "$MLGO" && tags+=(+mlgo)
tags+=(+polly)
vendor="$VENDOR"
((${#tags[@]})) && vendor="$VENDOR ($(IFS=,; echo "${tags[*]}" | sed 's/,/, /g'))"

tools=(
    clang clang-resource-headers clang-format clang-scan-deps libclang
    lld bolt runtimes
    llvm-ar llvm-ranlib llvm-nm llvm-objcopy llvm-strip llvm-objdump llvm-readobj llvm-readelf
    llvm-size llvm-strings llvm-symbolizer llvm-addr2line llvm-cxxfilt llvm-dwarfdump llvm-dwp
    llvm-profdata llvm-profgen llvm-cov llvm-as llvm-dis llvm-link llvm-mc llvm-bcanalyzer
    llvm-config opt llc
)

b="$BUILD/final"
mapfile -t common < <(common_cmake_args)
mapfile -t s1 < <(stage1_compiler_args)
args=(
    "${common[@]}" "${s1[@]}"
    -S "$SRC/llvm" -B "$b"
    -DCMAKE_INSTALL_PREFIX="$INSTALL_PREFIX"
    -DCLANG_VENDOR="$vendor"
    -DLLD_VENDOR="$VENDOR"
    -DLLVM_ENABLE_PROJECTS="clang;lld;polly;bolt"
    -DLLVM_ENABLE_RUNTIMES=compiler-rt
    -DLLVM_TARGETS_TO_BUILD="$TARGETS"
    -DLLVM_STATIC_LINK_CXX_STDLIB=ON
    -DLLVM_POLLY_LINK_INTO_TOOLS=ON
    -DLLVM_DISTRIBUTION_COMPONENTS="$(IFS=';'; echo "${tools[*]}")"
    "${MLGO_CMAKE_ARGS[@]}"
)
if on "$PGO"; then
    args+=(-DLLVM_PROFDATA_FILE="$PROFDATA")
fi
case "$LTO" in
    thin | full)
        args+=(-DLLVM_ENABLE_LTO="${LTO^}" -DLLVM_PARALLEL_LINK_JOBS="${LINK_JOBS:-1}")
        ;;
    none) args+=(-DLLVM_PARALLEL_LINK_JOBS="${LINK_JOBS:-2}") ;;
    *) die "LTO must be thin, full or none" ;;
esac
# Relocations are kept so BOLT can rewrite the binary afterwards.
on "$BOLT" && args+=("-DCMAKE_EXE_LINKER_FLAGS=-Wl,--emit-relocs")
if on "${FINAL_CCACHE:-0}"; then
    mapfile -t cc < <(ccache_args)
    args+=("${cc[@]}")
fi

log "Configuring final stage: $vendor"
cmake "${args[@]}"
grep -E '^(LLVM_HAVE_TF_AOT|LLVM_PROFDATA_FILE|LLVM_ENABLE_LTO|CLANG_VENDOR)[:=]' "$b/CMakeCache.txt" || true
if on "$MLGO"; then
    grep -q '^LLVM_HAVE_TF_AOT:BOOL=ON' "$b/CMakeCache.txt" || die "MLGO requested but LLVM_HAVE_TF_AOT is not ON"
fi
log "Building final stage"
ninja -C "$b" -j"$JOBS" distribution
rm -rf "$INSTALL_PREFIX"
ninja -C "$b" install-distribution >/dev/null

# Only the real clang keeps symbols and relocations, BOLT needs both.
keep="$(readlink -f "$INSTALL_PREFIX/bin/clang")"
on "$BOLT" || keep=
while IFS= read -r -d '' f; do
    [[ "$f" == "$keep" ]] && continue
    case "$(file -b "$f")" in
        ELF*executable* | ELF*shared\ object*) "$INSTALL_PREFIX/bin/llvm-strip" --strip-all "$f" ;;
    esac
done < <(find "$INSTALL_PREFIX" -type f -print0)
du -sh "$INSTALL_PREFIX"

mkdir -p "$INSTALL_PREFIX/share/zyc"
{
    echo "vendor: $vendor"
    echo "llvm: $(git -C "$SRC" rev-parse HEAD)"
    echo "targets: $TARGETS"
    echo "pgo: $(on "$PGO" && echo yes || echo no)"
    echo "lto: $LTO"
    echo "bolt: $(on "$BOLT" && echo pending || echo no)"
    [[ -s "$WORK/linux-version.txt" ]] && on "$PGO" && echo "pgo-training: Linux $(cat "$WORK/linux-version.txt")"
    [[ -f "$WORK/mlgo/info.txt" ]] && sed 's/^/mlgo-/' "$WORK/mlgo/info.txt"
    echo "built-on: $(. /etc/os-release && echo "$PRETTY_NAME"), $(ldd --version | head -n1)"
    echo "stage1: $("$STAGE1_PREFIX/bin/clang" --version | head -n1)"
} >"$INSTALL_PREFIX/share/zyc/build-info.txt"
cat "$INSTALL_PREFIX/share/zyc/build-info.txt"
"$INSTALL_PREFIX/bin/clang" --version
