# Audit of the upstream ZyC builder (2026-11-30)

Upstream ZyC Clang is produced by `clang-builder.sh` in
[Clurfe/clang-builder](https://github.com/Clurfe/clang-builder) (`clang/main` scheduled, `clang/main-b`
manual), a copy of ClangBuiltLinux tc-build frozen on 2023-02-07. This repo only stores the
`Clang-*-link.txt` pointers and releases. Findings, with evidence:

## Defects

| # | Finding | Evidence | Impact |
|---|---|---|---|
| 1 | `main` has not built since 2026-01-30 | Every run since fails at `CMakeLists.txt:2: CMake 3.31.0 or higher is required. You are running version 3.22.1` (`zycromerz/tcdocker:v2`, run 46243715762) | Newest ZyC is a 10-month-old 23.0.0git snapshot |
| 2 | Failed builds report success | `./build-llvm.py ... \|\| fail="y"` then the script ends with exit 0; the `Clang-main` job above is green | Breakage invisible for 10 months |
| 3 | `--defines` passed as one argv entry | cmake receives `-DLLVM_PARALLEL_COMPILE_JOBS=5 LLVM_PARALLEL_LINK_JOBS=5 CMAKE_C_FLAGS='-g0 -O3' LLVM_USE_LINKER=lld LLVM_ENABLE_LLD=ON` as a single define | None of `-O3`, `LLVM_USE_LINKER=lld`, `LLVM_ENABLE_LLD` ever applied; job limits are garbage |
| 4 | TLS verification disabled | `export GIT_SSL_NO_VERIFY=1`, `git config --global http.sslverify false`, and the push token on the git URL | LLVM source and release uploads open to MITM |
| 5 | No MLGO | ZyC 23.0.0git-20260130: `-mllvm -regalloc-enable-advisor=release` → `Requested regalloc eviction advisor analysis could not be created`; `-enable-ml-inliner=release` → `Could not setup Inlining Advisor` | MLGO unusable (same on 19.0.0git) |
| 6 | No PGO, LTO or BOLT | `disable pgo` (6dea67c), `--bolt` commented out, no `--lto` | Slower compiler than needed |
| 7 | No stable series after 16 | Matrix is 10–16 + main | No released clang that supports `CONFIG_AUTOFDO_CLANG` (≥17), Propeller (≥19), `-mcpu=oryon-1` (≥19.1) |
| 8 | RUNPATH points at the CI workspace | `readelf -d bin/clang-23` → `RUNPATH [/__w/clang-builder/clang-builder/clang-main/install/lib]` from `patchelf --set-rpath "$DIR/install/lib"` | Shared-lib lookups (libclang.so users) depend on luck |
| 9 | Transient apt failures kill 15/16 | `E: Failed to fetch http://archive.ubuntu.com/... Connection failed`, exit 100 | Random missed builds |
| 10 | Deprecated actions | `actions/checkout@v2` (Node 20 forced to 24) | Breaks when Node 20 shims go |

Also: 800 MB `.tar.gz` / 2.2 GB unpacked (every LLVM tool, gprofng, unprefixed host binutils that
shadow the system ones on `PATH`), dynamic libstdc++ (`NEEDED libstdc++.so.6`).

## What this fork does instead

| ZyC | This fork |
|---|---|
| tc-build 2023 fork in a 22.04 docker image with CMake 3.22 | Own staged scripts, CMake 3.31 pinned, host Ubuntu 22.04 runner |
| failures exit 0 | `set -Eeuo pipefail` everywhere, failures fail the job |
| no TLS checks | HTTPS + checksums for every download (Linux sha256sums, binutils sha512.sum, MLGO model sha256) |
| no MLGO | TensorFlow 2.16.2 AOT, Google's inliner v1.2 + regalloc-evict v1.1 models, checked by `verify.sh` |
| single stage, -O2 | stage 1 → IR-PGO trained on 4 kernel builds → ThinLTO+PGO final → BOLT |
| 10–16 + stale main | latest `llvmorg-*` release and `main`, weekly, skip if unchanged |
| absolute RUNPATH | LLVM's `$ORIGIN/../lib`, static libstdc++ |
| one 6 h job | 6 jobs with content-addressed caches; reruns resume |
| artifacts | releases only (account artifact quota is not touched) |

## Notes on the MLGO choice

- LLVM `main` also supports MLIR/EmitC-lowered models (`LLVM_MLGO_MODELS`), but those are only
  reachable with an extra `-mllvm -regalloc-mlgo-model=<name>` and are absent from `release/23.x`.
  The TensorFlow AOT path works on both and keeps `-regalloc-enable-advisor=release` working as-is.
- TensorFlow ≥ 2.17 splits AOT output into `*_constants.o` / `*_metadata.o` that LLVM's
  `TensorFlowCompile.cmake` does not link; 2.16.2 produces the classic single object. `mlgo.sh`
  refuses a TF that emits the split layout.
- `xla_aot_runtime_src` declares `cmake_minimum_required(3.4.3)`; CMake 4 rejects that, hence the
  3.31 pin and `CMAKE_POLICY_VERSION_MINIMUM=3.5`.
- **LLVM 23.x's release-mode eviction advisor can crash on kernel code.** Linux 7.3.6 arm64
  defconfig with `-mllvm -regalloc-enable-advisor=release -mcpu=oryon-1` segfaults in the Greedy
  Register Allocator on `lib/raid/xor/xor-8regs.c` (`xor_gen_8regs`); without MLGO, or with a generic
  CPU, it compiles. Reduced to [`scripts/xor-8regs.c`](scripts/xor-8regs.c), which `verify.sh` now
  builds on every release. LLVM `main` does not crash: it carries
  [9e01927](https://github.com/llvm/llvm-project/commit/9e01927d0a) (infinite spill weights turned
  normalized features into NaN) and [4e06ffe](https://github.com/llvm/llvm-project/commit/4e06ffe7db) +
  [38be85e](https://github.com/llvm/llvm-project/commit/38be85e2fa) (the advisor could pick evictions
  `RAGreedy::evictInterference` treats as illegal). None apply to 23.x as-is; the net change is ported
  in [`patches/23/`](patches/23) and applied before the final stage.
- **LLVM `main` (24.0.0git) cannot build arm64 kernels that use NEON intrinsics.**
  [22287cb](https://github.com/llvm/llvm-project/commit/22287cb048) turned the FP8 scale helpers in
  `arm_vector_types.h` into builtins typed with `uint64_t`; the kernel's `asm/neon-intrinsics.h`
  redefines `__UINT64_TYPE__` as `unsigned long long`, so `lib/crc/crc64-neon.c`, `lib/raid6/neon*`
  etc. fail with `conflicting types for '__arm_set_fpm_lscale'`. Linux fixed it on its side in 7.4-rc
  (ff049836f05f, 14e346032143, a041bdbe1f3a, [ClangBuiltLinux#2185](https://github.com/ClangBuiltLinux/linux/issues/2185));
  no Android GKI tree has those, so [`patches/24/`](patches/24) reverts 22287cb + 1ac17ec in the toolchain.
  [`scripts/kernel-neon.c`](scripts/kernel-neon.c) is the verify row for it.
- There is no released model for the regalloc *priority* advisor; `-regalloc-enable-priority-advisor=release`
  cannot work in any release-mode clang.
