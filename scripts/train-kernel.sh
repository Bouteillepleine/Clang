#!/usr/bin/env bash
# Training workload for PGO and BOLT: Linux kernel builds with the toolchain in $1.
# usage: train-kernel.sh <bin-dir> [budget-minutes]
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

bin="${1:?toolchain bin dir}"
budget=$((${2:-110} * 60))
fetch_linux

export PATH="$bin:${TRAIN_EXTRA_PATH:-$STAGE1_PREFIX/bin}:$PATH"
log "Training with $(command -v clang): $(clang --version | head -n1)"

start=$SECONDS
done_any=0
while IFS=: read -r arch config target extra; do
    if ((SECONDS - start > budget)); then
        warn "training budget reached, skipping $arch $config ${extra:-}"
        continue
    fi
    out="$WORK/kbuild/$arch-$config${extra:+-$extra}"
    rm -rf "$out"
    mk=(make -C "$LINUX_SRC" O="$out" ARCH="$arch" LLVM=1 LLVM_IAS=1 -j"$JOBS" -s)
    log "Kernel: ARCH=$arch $config $target ${extra:-}"
    t0=$SECONDS
    "${mk[@]}" "$config" >/dev/null
    "$LINUX_SRC/scripts/config" --file "$out/.config" -d WERROR
    if [[ -n "${extra:-}" ]]; then
        "$LINUX_SRC/scripts/config" --file "$out/.config" -d LTO_NONE -e "$extra"
    fi
    "${mk[@]}" olddefconfig >/dev/null
    if [[ -n "${extra:-}" ]] && ! grep -q "^CONFIG_$extra=y" "$out/.config"; then
        warn "CONFIG_$extra not enabled by olddefconfig, building without it"
    fi
    klog="$WORK/kbuild-$arch-$config${extra:+-$extra}.log"
    if "${mk[@]}" KCFLAGS=-Wno-error "$target" >"$klog" 2>&1; then
        done_any=1
        echo "   ok in $(((SECONDS - t0) / 60)) min, $(grep -c 'warning:' "$klog" || true) warnings"
    else
        tail -n 40 "$klog"
        warn "kernel build ARCH=$arch $config ${extra:-} failed (profile data so far is kept)"
    fi
    rm -rf "$out"
done < <(kernel_arch_jobs | head -n "${TRAIN_SET:-99}")

((done_any)) || die "no training kernel build succeeded"
log "Training finished in $(((SECONDS - start) / 60)) min"
