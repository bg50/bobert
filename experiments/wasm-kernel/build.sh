#!/bin/sh
# Build the kernel image: March -> LLVM IR -> wasm32, linked with the boot
# shim and March's freestanding runtime (with its tracing heap).
#
#   ./build.sh            build build/bobert.wasm
#   ./build.sh check      typecheck only
#
# Needs: march (https://march-lang.org) and a clang with a wasm32 backend.
# WASI_SDK_PATH picks the clang; wasi-sdk is the easiest source of one.
set -eu
cd "$(dirname "$0")"

MARCH="${MARCH:-$(command -v march || echo "$HOME/.march/bin/march")}"
[ -x "$MARCH" ] || { echo "error: march not found (set MARCH=)" >&2; exit 1; }

ENTRY=lib/bobert.march
export MARCH_LIB_PATH=lib

if [ "${1:-}" = "check" ]; then
  exec "$MARCH" --check "$ENTRY"
fi

if [ -z "${WASI_SDK_PATH:-}" ]; then
  for d in "$HOME"/.local/share/wasi-sdk-* /opt/wasi-sdk; do
    [ -x "$d/bin/clang" ] && WASI_SDK_PATH="$d"
  done
fi
CLANG="${WASI_SDK_PATH:-}/bin/clang"
[ -x "$CLANG" ] || { echo "error: no wasm clang; set WASI_SDK_PATH to a wasi-sdk" >&2; exit 1; }

# The runtime sources ship next to the compiler binary.
MARCH_REAL="$(sed -n 's/^exec "\(.*\)" "\$@"$/\1/p' "$MARCH" 2>/dev/null || true)"
[ -n "$MARCH_REAL" ] || MARCH_REAL="$MARCH"
RUNTIME="${MARCH_RUNTIME:-$(cd "$(dirname "$MARCH_REAL")/../runtime" && pwd -P)}"

mkdir -p build
"$MARCH" --emit-llvm --target wasm32-unknown-unknown "$ENTRY" >build/march.log 2>&1 || {
  cat build/march.log >&2; exit 1; }
mv lib/bobert.ll build/bobert.ll

"$CLANG" --target=wasm32-unknown-unknown -nostdlib -O2 \
  -DMARCH_WASM -DMARCH_WASM_TRACING_HEAP -I"$RUNTIME" \
  -Wl,--no-entry -Wl,--export=_start -Wl,-z,stack-size=8388608 \
  -Wno-unused-command-line-argument -Wno-override-module \
  "$RUNTIME/march_runtime_wasm.c" "$RUNTIME/march_wasm_heap.c" \
  boot/boot.c build/bobert.ll -o build/bobert.wasm

echo "build/bobert.wasm  $(wc -c <build/bobert.wasm | tr -d ' ') bytes"
