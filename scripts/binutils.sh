#!/usr/bin/env bash
# GNU binutils for aarch64-linux-gnu / arm-linux-gnueabi, for trees that still need GNU as/ld.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

: "${BINUTILS_VERSION:=2.47}"
: "${BINUTILS_PREFIX:=$WORK/binutils}"
: "${BINUTILS_TARGETS:=aarch64-linux-gnu arm-linux-gnueabi}"

tarball="binutils-$BINUTILS_VERSION.tar.xz"
base="https://sourceware.org/pub/binutils/releases"
mkdir -p "$WORK/dl"
[[ -f "$WORK/dl/$tarball" ]] || curl -fsSL --retry 3 -o "$WORK/dl/$tarball" "$base/$tarball"
want="$(curl -fsSL --retry 3 "$base/sha512.sum" | awk -v f="$tarball" '$2 == f {print $1}')"
[[ -n "$want" ]] || die "no sha512 for $tarball"
echo "$want  $WORK/dl/$tarball" | sha512sum -c --quiet - || die "checksum mismatch for $tarball"

rm -rf "$WORK/binutils-src" "$BINUTILS_PREFIX"
mkdir -p "$WORK/binutils-src"
tar -xf "$WORK/dl/$tarball" -C "$WORK/binutils-src" --strip-components=1

for t in $BINUTILS_TARGETS; do
    log "binutils $BINUTILS_VERSION for $t"
    b="$BUILD/binutils-$t"
    rm -rf "$b"
    mkdir -p "$b"
    (
        cd "$b" || exit 1
        CFLAGS="-O2 -g0" CXXFLAGS="-O2 -g0" LDFLAGS="-s" "$WORK/binutils-src/configure" \
            --prefix="$BINUTILS_PREFIX" --target="$t" --program-prefix="$t-" \
            --disable-nls --disable-werror --disable-gdb --disable-gdbserver --disable-sim \
            --disable-gprof --disable-gprofng --disable-gold --disable-multilib \
            --enable-deterministic-archives --enable-plugins --enable-threads \
            --with-system-zlib --quiet >/dev/null
        make -s -j"$JOBS" MAKEINFO=true >/dev/null
        make -s install-strip MAKEINFO=true >/dev/null
    )
done
rm -rf "${BINUTILS_PREFIX:?}/share" "${BINUTILS_PREFIX:?}/lib" "${BINUTILS_PREFIX:?}/include"
echo "$BINUTILS_VERSION" >"$BINUTILS_PREFIX/VERSION"
ls "$BINUTILS_PREFIX/bin"
