#!/usr/bin/env bash
# Apply patches/<llvm-major>/*.patch to the fetched llvm-project tree (idempotent).
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

fetch_llvm "${LLVM_SHA:?}"
dir="$ROOT/patches/$(llvm_major)"
shopt -s nullglob
for p in "$dir"/*.patch; do
    if git -C "$SRC" apply --reverse --check "$p" 2>/dev/null; then
        echo "already applied: $(basename "$p")"
        continue
    fi
    git -C "$SRC" apply "$p" || die "patch $(basename "$p") does not apply"
    log "applied $(basename "$p")"
    mkdir -p "$WORK/patches"
    cp "$p" "$WORK/patches/"
done
