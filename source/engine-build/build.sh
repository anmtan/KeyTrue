#!/bin/sh
# Rebuilds ../../site/core.js from the C engine. Needs clang with wasm-ld (LLVM) and python3.
set -e
cd "$(dirname "$0")"
CORE=../xcode-project/KeyTrue/Core
clang --target=wasm32 -O3 -std=c11 -nostdlib -ffreestanding -fno-builtin-memcpy -fno-builtin-memset -fno-builtin-memmove -Iinc -I$CORE -Wl,--no-entry,--allow-undefined,-z,stack-size=262144 -o core.wasm web.c $CORE/tuning_core.c
python3 -c "import base64;open('../../site/core.js','w').write(\"const KEYTRUE_CORE = '\"+base64.b64encode(open('core.wasm','rb').read()).decode()+\"';\n\")"
rm core.wasm
