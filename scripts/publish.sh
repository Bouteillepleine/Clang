#!/usr/bin/env bash
# Create the GitHub release and point Clang-<series>-{link,commit,lastbuild}.txt at it.
# env: SERIES SHA DATE TARBALL GITHUB_REPOSITORY GH_TOKEN
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

: "${SERIES:?}" "${SHA:?}" "${DATE:?}" "${TARBALL:?}" "${GITHUB_REPOSITORY:?}"
name="$(basename "$TARBALL" .tar.gz)"
ver="${name#Clang-}"
ver="${ver%-"$DATE"}"
tag="$ver-$DATE-release"
if gh release view "$tag" -R "$GITHUB_REPOSITORY" >/dev/null 2>&1; then
    tag="$ver-$DATE-${GITHUB_RUN_NUMBER:-1}-release"
fi
url="https://github.com/$GITHUB_REPOSITORY/releases/download/$tag/$name.tar.gz"

notes="$(mktemp)"
{
    cat "$INSTALL_PREFIX/README.md"
    echo
    echo "## Verification"
    echo
    cat "${RUNNER_TEMP:-/tmp}/verify.md" 2>/dev/null || echo "not run"
    echo
    echo "## Use"
    echo
    echo '```bash'
    echo "curl -fL $url | tar -xz -C clang"
    echo 'make ARCH=arm64 LLVM=1 LLVM_IAS=1 CC=clang ...'
    echo '# MLGO register allocation (LTO=none: KCFLAGS, ThinLTO: KBUILD_LDFLAGS)'
    echo 'KCFLAGS="-mllvm -regalloc-enable-advisor=release"'
    echo 'KBUILD_LDFLAGS="--mllvm=-regalloc-enable-advisor=release"'
    echo '```'
} >"$notes"

log "Creating release $tag"
gh release create "$tag" "$TARBALL" "$TARBALL.sha256" -R "$GITHUB_REPOSITORY" \
    --title "$name-release" --notes-file "$notes" --target "${GITHUB_SHA:-main}"

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
for i in 1 2 3 4 5; do
    git fetch -q origin main
    git reset -q --hard origin/main
    echo "$DATE" >"Clang-$SERIES-lastbuild.txt"
    echo "$url" >"Clang-$SERIES-link.txt"
    echo "$SHA" >"Clang-$SERIES-commit.txt"
    git add "Clang-$SERIES-lastbuild.txt" "Clang-$SERIES-link.txt" "Clang-$SERIES-commit.txt"
    git diff --cached --quiet && break
    git commit -q -m "Upload $("$INSTALL_PREFIX/bin/clang" --version | head -n1)"
    git push -q origin HEAD:main && break
    [[ $i == 5 ]] && die "could not push pointer update"
    sleep $((i * 5))
done
echo "::notice::published $url"
