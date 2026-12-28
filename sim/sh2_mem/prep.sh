#!/usr/bin/env bash
# Sim-only copies of the patched upstream sources (as sim/system uses) and the bench's boot program.
set -euo pipefail
repo=$(cd "$(dirname "$0")/../.." && pwd)
mkdir -p "$repo/build/sim/sh2_mem"
exec 9>"$repo/build/sim/.prepare_compile.lock"
flock 9
"$repo/tools/prepare_upstream.sh" >/dev/null
python3 "$repo/sim/system/gen_files.py" >/dev/null
"$repo/sim/sdram/prep.sh" >/dev/null
python3 "$repo/sim/sh2_mem/make_prog.py" "$repo/build/sim/sh2_mem/prog.hex"
