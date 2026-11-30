#!/usr/bin/env bash
# Feature checks on an installed toolchain. Prints a markdown table; exits non-zero if a required check fails.
# usage: verify.sh <prefix> [report.md]
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

p="$(cd "${1:?prefix}" && pwd)"
report="${2:-/dev/stdout}"
bin="$p/bin"
cc="$bin/clang"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
fail=0
rows=()

check() {
    local req=$1 name=$2
    shift 2
    if "$@" >"$t/out" 2>&1; then
        rows+=("| $name | ✅ |")
    else
        rows+=("| $name | ❌ $(head -c 160 "$t/out" | tr '\n|' '  ') |")
        [[ $req == req ]] && fail=1
        echo "---- $name failed:"
        cat "$t/out"
    fi
}

cp "$(dirname "${BASH_SOURCE[0]}")/probe.c" "$t/p.c"
cp "$(dirname "${BASH_SOURCE[0]}")/xor-8regs.c" "$t/x.c"
cp "$(dirname "${BASH_SOURCE[0]}")/kernel-neon.c" "$t/n.c"
a64=(--target=aarch64-linux-gnu)

mlgo_differs() {
    "$cc" "${a64[@]}" -O2 -c "$t/p.c" -o "$t/base.o" &&
        "$cc" "${a64[@]}" -O2 -mllvm -regalloc-enable-advisor=release -c "$t/p.c" -o "$t/ml.o" &&
        ! cmp -s "$t/base.o" "$t/ml.o"
}
afdo() {
    printf 'sha256_blocks:1000:10\n 1: 100\n 2: 1000\nh:200:10\n 1: 100\n' >"$t/s.prof"
    "$bin/llvm-profdata" merge --sample --extbinary "$t/s.prof" -o "$t/s.afdo" &&
        "$cc" "${a64[@]}" -O2 -fprofile-sample-use="$t/s.afdo" -fdebug-info-for-profiling \
            -mllvm -enable-fs-discriminator=true -mllvm -improved-fs-discriminator=true \
            -funique-internal-linkage-names -ffunction-sections -fsplit-machine-functions \
            -c "$t/p.c" -o /dev/null
}
thinlto_mlgo() {
    "$cc" "${a64[@]}" -O2 -flto=thin -fuse-ld=lld -nostdlib -shared -fPIC "$t/p.c" -o "$t/lto.so" \
        -Wl,-mllvm=-regalloc-enable-advisor=release
}
no_cxx_runtime_dep() {
    ! readelf -d "$(readlink -f "$cc")" | grep -E 'NEEDED.*(libstdc\+\+|libLLVM|libclang-cpp)'
}
portable_rpath() {
    ! readelf -d "$(readlink -f "$cc")" "$bin/ld.lld" | grep -E 'R(UN)?PATH' | grep -v '\$ORIGIN'
}
kernel_smoke() {
    [[ -f "$LINUX_SRC/Makefile" ]] || return 0
    local o="$t/k"
    PATH="$bin:$PATH" make -s -C "$LINUX_SRC" O="$o" ARCH=arm64 LLVM=1 LLVM_IAS=1 tinyconfig >/dev/null &&
        PATH="$bin:$PATH" make -s -C "$LINUX_SRC" O="$o" ARCH=arm64 LLVM=1 LLVM_IAS=1 -j"$JOBS" \
            KCFLAGS="-mllvm -regalloc-enable-advisor=release -mcpu=oryon-1" vmlinux
}

check req "clang runs" "$cc" --version
check req "MLGO regalloc eviction advisor (release)" "$cc" "${a64[@]}" -O2 -mllvm -regalloc-enable-advisor=release -c "$t/p.c" -o /dev/null
check req "MLGO regalloc changes allocation" mlgo_differs
check req "MLGO regalloc on kernel xor-8regs (oryon-1, general-regs-only)" "$cc" "${a64[@]}" -O2 -mcpu=oryon-1 \
    -mgeneral-regs-only -fno-omit-frame-pointer -mllvm -regalloc-enable-advisor=release -c "$t/x.c" -o /dev/null
check req "MLGO inliner (release, -Oz)" "$cc" "${a64[@]}" -Oz -mllvm -enable-ml-inliner=release -c "$t/p.c" -o /dev/null
check req "MLGO via ld.lld under ThinLTO" thinlto_mlgo
check req "AutoFDO: extbinary profile + -fprofile-sample-use + MFS" afdo
check req "Propeller: -fbasic-block-address-map (x86_64)" "$cc" --target=x86_64-linux-gnu -O2 -fbasic-block-address-map -c "$t/p.c" -o /dev/null
check req "arm_neon.h with the kernel's long long int64 (neon-intrinsics.h)" "$cc" "${a64[@]}" -O2 -ffreestanding \
    -nostdinc -isystem "$("$cc" -print-file-name=include)" -c "$t/n.c" -o /dev/null
check req "-mcpu=oryon-1" "$cc" "${a64[@]}" -mcpu=oryon-1 -O2 -c "$t/p.c" -o /dev/null
check req "Polly" "$cc" -O3 -mllvm -polly -c "$t/p.c" -o /dev/null
check req "ld.lld zstd debug compression" "$cc" "${a64[@]}" -g -fuse-ld=lld -nostdlib -shared -fPIC "$t/p.c" -o "$t/z.so" -Wl,--compress-debug-sections=zstd
check req "llvm-profgen present" "$bin/llvm-profgen" --version
check req "llvm-bolt present" "$bin/llvm-bolt" --version
check opt "clang is BOLT-optimized" bash -c "readelf -S '$(readlink -f "$cc")' | grep -q .note.bolt_info"
check req "no libstdc++/libLLVM runtime dependency" no_cxx_runtime_dep
check req "RUNPATH relative or absent" portable_rpath
check req "arm64 tinyconfig kernel (LLVM=1, MLGO, oryon-1)" kernel_smoke

glibc="$(objdump -T "$(readlink -f "$cc")" | grep -oE 'GLIBC_[0-9.]+' | sort -Vu | tail -n1)"
{
    echo "| Check | Result |"
    echo "|---|---|"
    printf '%s\n' "${rows[@]}"
    echo
    echo "Highest glibc symbol version required by clang: \`$glibc\`"
} >"$report"
[[ "$report" != /dev/stdout ]] && cat "$report"
exit "$fail"
