#!/usr/bin/env bash
# BOLT the installed clang: instrument, train on kernel builds, re-layout with the merged profile.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

bin="$INSTALL_PREFIX/bin"
real="$(readlink -f "$bin/clang")"
[[ -x "$real" ]] || die "no clang in $bin"
[[ -x "$bin/llvm-bolt" && -x "$bin/merge-fdata" ]] || die "llvm-bolt/merge-fdata not installed"
if readelf -S "$real" | grep -q '\.note\.bolt_info'; then
    log "$real is already BOLT-optimized"
    exit 0
fi
readelf -S "$real" | grep -q '\.rela\.text' || die "$real has no relocations, link it with --emit-relocs"

prof="$WORK/bolt/clang.fdata"
rm -rf "$WORK/bolt"
mkdir -p "$WORK/bolt"

log "Instrumenting $(basename "$real")"
"$bin/llvm-bolt" --instrument --instrumentation-file="$prof" --instrumentation-file-append-pid \
    -o "$real.inst" "$real"
mv "$real" "$real.orig"
cp "$real.inst" "$real"
trap '[[ -f "$real.orig" ]] && mv -f "$real.orig" "$real"' EXIT

TRAIN_SET="${BOLT_TRAIN_SET:-1}" TRAIN_EXTRA_PATH="$bin" "$(dirname "${BASH_SOURCE[0]}")/train-kernel.sh" "$bin" "${BOLT_BUDGET_MIN:-50}"

mv -f "$real.orig" "$real"
rm -f "$real.inst"
trap - EXIT

shopt -s nullglob
fd=("$prof".*.fdata)
((${#fd[@]})) || die "BOLT training produced no .fdata"
log "Merging ${#fd[@]} BOLT profiles"
# Merge in chunks to bound memory and argv size.
i=0
while ((${#fd[@]})); do
    "$bin/merge-fdata" "${fd[@]:0:200}" >"$WORK/bolt/part.$i.fdata" 2>>"$WORK/bolt/merge.log"
    rm -f "${fd[@]:0:200}"
    fd=("${fd[@]:200}")
    i=$((i + 1))
done
"$bin/merge-fdata" "$WORK/bolt"/part.*.fdata >"$prof" 2>>"$WORK/bolt/merge.log"
rm -f "$WORK/bolt"/part.*.fdata
ls -la "$prof"

icf=1
"$bin/llvm-bolt" --help-hidden 2>/dev/null | grep -q -- '--icf=<value>' && icf=all
log "Optimizing $(basename "$real") with BOLT"
"$bin/llvm-bolt" "$real" -o "$real.bolt" --data="$prof" \
    --dyno-stats --icf="$icf" --reorder-blocks=ext-tsp --reorder-functions=cdsort \
    --split-all-cold --split-functions --use-gnu-stack
mv -f "$real.bolt" "$real"
"$bin/clang" --version | head -n1
echo 'int main(void){return 0;}' | "$bin/clang" -x c -O2 -c - -o /dev/null
sed -i 's/^bolt: .*/bolt: yes (instrumented, kernel-trained)/' "$INSTALL_PREFIX/share/zyc/build-info.txt"
rm -rf "$WORK/bolt"
