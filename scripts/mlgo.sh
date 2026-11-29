#!/usr/bin/env bash
# shellcheck shell=bash disable=SC2034
# MLGO release mode: AOT-compile Google's published models into LLVM via TensorFlow's saved_model_cli.
# Sourced by final.sh; fills MLGO_CMAKE_ARGS.

# TF >= 2.17 splits AOT output into extra objects LLVM's TensorFlowCompile.cmake does not link.
: "${MLGO_TF_VERSION:=2.16.2}"
MLGO_INLINER_URL="https://github.com/google/ml-compiler-opt/releases/download/inlining-Oz-v1.2/saved_model.zip"
MLGO_INLINER_SHA256="0fdcae0fb686149f72ad2438885978413e876e9b73c10f4f2c01bc26f97a3199"
MLGO_RAEVICT_URL="https://github.com/google/ml-compiler-opt/releases/download/regalloc-evict-v1.1/model.zip"
MLGO_RAEVICT_SHA256="d7f8e76afed514c42c203a7b614daf80d0059ccb495ac6349fc1c045fc327b12"

mlgo_fetch_model() {
    local name=$1 url=$2 sha=$3 dest="$WORK/mlgo/$1"
    local zip="$WORK/mlgo/$name.zip"
    if [[ ! -f "$zip" ]] || ! echo "$sha  $zip" | sha256sum -c --quiet - 2>/dev/null; then
        curl -fsSL --retry 3 -o "$zip" "$url"
    fi
    echo "$sha  $zip" | sha256sum -c --quiet - || die "MLGO model $name checksum mismatch"
    rm -rf "$dest"
    mkdir -p "$dest"
    python3 -I -m zipfile -e "$zip" "$dest"
    find "$dest" -name saved_model.pb -not -path '*__MACOSX*' -printf '%h\n' | head -n1
}

mlgo_setup() {
    MLGO_CMAKE_ARGS=()
    on "$MLGO" || return 0
    mkdir -p "$WORK/mlgo"
    local venv="$WORK/mlgo/venv" py="${MLGO_PYTHON:-python3}"
    if [[ ! -x "$venv/bin/saved_model_cli" ]]; then
        log "Installing TensorFlow $MLGO_TF_VERSION for MLGO AOT"
        rm -rf "$venv"
        "$py" -m venv "$venv"
        "$venv/bin/python3" -m pip install -q --upgrade pip
        "$venv/bin/python3" -m pip install -q "tensorflow-cpu==$MLGO_TF_VERSION" ||
            "$venv/bin/python3" -m pip install -q "tensorflow==$MLGO_TF_VERSION"
    fi
    local tf
    tf="$("$venv/bin/python3" -c 'import os, tensorflow as t; print(os.path.dirname(t.__file__))' 2>/dev/null | tail -n1)"
    [[ -d "$tf/xla_aot_runtime_src" ]] || die "TensorFlow at '$tf' has no xla_aot_runtime_src"
    [[ -x "$tf/../../../../bin/saved_model_cli" ]] || die "saved_model_cli not found next to $tf"

    local inl ra
    inl="$(mlgo_fetch_model inliner "$MLGO_INLINER_URL" "$MLGO_INLINER_SHA256")"
    ra="$(mlgo_fetch_model regalloc "$MLGO_RAEVICT_URL" "$MLGO_RAEVICT_SHA256")"
    [[ -f "$inl/saved_model.pb" && -f "$ra/saved_model.pb" ]] || die "MLGO models not extracted"

    # Fail fast instead of an hour into the build.
    local t="$WORK/mlgo/aot-check" dir cls
    rm -rf "$t"
    mkdir -p "$t"
    while read -r dir cls; do
        "$tf/../../../../bin/saved_model_cli" aot_compile_cpu --multithreading false --dir "$dir" \
            --tag_set serve --signature_def_key action --output_prefix "$t/$cls" \
            --cpp_class "llvm::$cls" --target_triple x86_64-unknown-linux-gnu >"$t/$cls.log" 2>&1 ||
            { tail -n 30 "$t/$cls.log"; die "saved_model_cli failed for $cls"; }
        [[ -s "$t/$cls.o" && -s "$t/$cls.h" ]] || die "saved_model_cli produced no object for $cls"
        if [[ -e "$t/${cls}_constants.o" ]]; then
            die "TensorFlow $MLGO_TF_VERSION emits split AOT objects, unsupported by LLVM's CMake"
        fi
    done <<<"$inl InlinerSizeModel
$ra RegAllocEvictModel"
    log "MLGO: TF $("$venv/bin/python3" -c 'import tensorflow as t; print(t.__version__)' 2>/dev/null | tail -n1), models AOT-compile cleanly"

    MLGO_CMAKE_ARGS=(
        -DTENSORFLOW_AOT_PATH="$tf"
        -DLLVM_INLINER_MODEL_PATH="$inl"
        -DLLVM_RAEVICT_MODEL_PATH="$ra"
    )
    {
        echo "inliner: $MLGO_INLINER_URL ($MLGO_INLINER_SHA256)"
        echo "regalloc-evict: $MLGO_RAEVICT_URL ($MLGO_RAEVICT_SHA256)"
        echo "tensorflow: $MLGO_TF_VERSION"
    } >"$WORK/mlgo/info.txt"
}
