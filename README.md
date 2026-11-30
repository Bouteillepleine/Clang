# ZyC Clang (Bouteillepleine fork)

Kernel-oriented LLVM/Clang toolchains for x86_64 Linux hosts, built on the
latest LLVM release and on LLVM `main`, with:

| Feature | How |
|---|---|
| **MLGO** | Google's published release models ([inlining-Oz-v1.2], [regalloc-evict-v1.1]) AOT-compiled into LLVM (`-mllvm -regalloc-enable-advisor=release`, `-mllvm -enable-ml-inliner=release`) |
| **AutoFDO / Propeller ready** | clang ≥ 23 (`CONFIG_AUTOFDO_CLANG`, `CONFIG_PROPELLER_CLANG`), `llvm-profdata`, `llvm-profgen`, `-fsplit-machine-functions` on arm64 |
| **PGO** | IR instrumentation, trained on Linux kernel builds (arm64 defconfig, arm64 ThinLTO, arm multi_v7, x86_64) |
| **ThinLTO** | the toolchain itself is ThinLTO-linked |
| **BOLT** | `clang` re-laid out with an instrumented kernel-build profile; `llvm-bolt`, `perf2bolt`, `merge-fdata` shipped |
| **Polly** | linked into clang/opt (`-mllvm -polly`) |
| Targets | AArch64, ARM, X86 (`-mcpu=oryon-1` etc.) |
| Extras | `libclang.so` (bindgen), GNU binutils 2.47 for `aarch64-linux-gnu` / `arm-linux-gnueabi`, zstd in lld |
| Portability | libstdc++ linked statically, RUNPATH `$ORIGIN/../lib`, built on Ubuntu 22.04 (glibc 2.35) |

`clang --version` shows what a build carries, e.g.
`ZyC (+pgo, +bolt, +lto, +mlgo, +polly) clang version 23.1.6 (https://github.com/llvm/llvm-project …)`.
Every release is checked by [`scripts/verify.sh`](scripts/verify.sh) before it is published; the
results table is in the release notes.

[inlining-Oz-v1.2]: https://github.com/google/ml-compiler-opt/releases/tag/inlining-Oz-v1.2
[regalloc-evict-v1.1]: https://github.com/google/ml-compiler-opt/releases/tag/regalloc-evict-v1.1

## Download

The `Clang-<series>-link.txt` files always point at the newest build, same layout as upstream ZyC:

| Series | Link | LLVM commit | Date |
|---|---|---|---|
| latest release (`23`) | [`Clang-23-link.txt`](Clang-23-link.txt) | [`Clang-23-commit.txt`](Clang-23-commit.txt) | [`Clang-23-lastbuild.txt`](Clang-23-lastbuild.txt) |
| LLVM `main` | [`Clang-main-link.txt`](Clang-main-link.txt) | [`Clang-main-commit.txt`](Clang-main-commit.txt) | [`Clang-main-lastbuild.txt`](Clang-main-lastbuild.txt) |

```bash
mkdir -p clang && curl -fL "$(curl -fsSL https://raw.githubusercontent.com/Bouteillepleine/Clang/main/Clang-main-link.txt)" | tar -xz -C clang
export PATH="$PWD/clang/bin:$PATH"
```

The tarball has `bin/clang` at its root, so it is a drop-in for a `zyc_compiler` URL.
`Clang-10` … `Clang-16` still point at the original ZyCromerZ builds.

## Kernel usage

```bash
make ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- ...

# MLGO register allocation. Codegen runs where LTO runs:
KCFLAGS+=" -mllvm -regalloc-enable-advisor=release"        # CONFIG_LTO_NONE
KBUILD_LDFLAGS+=" --mllvm=-regalloc-enable-advisor=release" # CONFIG_LTO_CLANG_THIN

# AutoFDO with a profile (CONFIG_AUTOFDO_CLANG=y)
make ... CLANG_AUTOFDO_PROFILE=/path/to/kernel.afdo
```

The inliner model is trained for `-Oz`, the kernel builds at `-O2`, so only the regalloc advisor
is worth enabling there. MLGO changes register allocation, not exported-symbol types, so module CRCs
are unaffected.

## Building

[`.github/workflows/build.yml`](.github/workflows/build.yml) runs the pipeline on GitHub-hosted runners:

```
prep ─► stage1 + PGO ─► final (ThinLTO+PGO+MLGO) ─► BOLT ─► publish
   └──► binutils ────────────────────────────────────────────┘
```

- `Actions → Build Clang → Run workflow`, `llvm` = `stable`, `main`, or any llvm-project ref
  (`series` overrides which `Clang-<series>-*.txt` a pinned ref updates, e.g. `main` for a main SHA).
  Turning `pgo`/`lto`/`bolt` off gives a ~1 h build; the banner always says which features a build has.
- Scheduled: latest release on Saturdays, `main` on Wednesdays. A commit that is already the
  published build is skipped unless `force` is set.
- Each stage is cached under a key derived from the LLVM commit and the scripts it depends on, so a
  re-run after a timeout or a fix resumes at the first stage that changed.

Locally (Ubuntu 22.04+, clang, lld, cmake ≥ 3.31, ninja, python3-venv):

```bash
export LLVM_SHA=$(git ls-remote https://github.com/llvm/llvm-project refs/heads/main | cut -f1)
./scripts/stage1.sh && ./scripts/pgo.sh && ./scripts/final.sh && ./scripts/bolt.sh
./scripts/verify.sh work/install
```

Knobs (env): `PGO`, `LTO` (`thin`/`full`/`none`), `MLGO`, `BOLT`, `TARGETS`, `VENDOR`, `JOBS`, `WORK`.
Run `./scripts/patch-llvm.sh` before `final.sh` to apply `patches/<llvm-major>/` (23.x: MLGO eviction
advisor fixes backported from `main`; 24: revert of the FP8 builtin change that breaks kernel NEON code).

See [AUDIT.md](AUDIT.md) for what changed against the upstream ZyC builder and why.

Original toolchains and builder by [ZyCromerZ](https://github.com/ZyCromerZ/Clang).
