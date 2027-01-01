#!/bin/sh
# Test a Linux export template without its adjacent game packs or any player data.
set -eu
src=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cp -- "${1:?Pass the Linux x86_64 Godot export template}" "$tmp/probe"
cd "$tmp"
unset HE_TEST_POOL_PHASE
mkdir .godot
printf 'list=[]\n' > .godot/global_script_class_cache.cfg
printf 'config_version=5\n[application]\nconfig/name="Pool probe"\n' > project.godot
cc -Wall -Wextra -shared -fPIC "$src/pool_layer.c" -o pool_layer.so
cat > layer.json <<'JSON'
{
  "file_format_version": "1.1.2",
  "layer": {
    "name": "VK_LAYER_HE_pool_probe",
    "type": "GLOBAL",
    "library_path": "./pool_layer.so",
    "api_version": "1.3.0",
    "implementation_version": "1",
    "description": "Simulate a fragmented descriptor pool in the test process"
  }
}
JSON
status=0
XDG_DATA_HOME="$tmp/data" VK_LAYER_PATH="$tmp" VK_INSTANCE_LAYERS=VK_LAYER_HE_pool_probe \
    timeout 45 ./probe --xr-mode off --audio-driver Dummy --rendering-driver vulkan \
    --resolution 320x200 --position 9000,9000 --script "$src/pool_probe.gd" > log 2>&1 || status=$?
cat log
grep -q 'POOL_PROBE injected' log
grep -q 'POOL_PROBE recovered=true' log
test "$status" = 0
