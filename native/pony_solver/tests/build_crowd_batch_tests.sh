#!/bin/sh
# Builds the standalone crowd batch schedule tests (no Godot).
# Usage: build_crowd_batch_tests.sh OUTPUT_DIR   (then run OUTPUT_DIR/crowd_batch_tests)
set -e
here=$(cd "$(dirname "$0")" && pwd)
out=${1:?output directory}
mkdir -p "$out"
g++ -std=c++17 -fno-exceptions -O2 -g -Wall -Wextra -I"$here/../src" "$here/crowd_batch_tests.cpp" -o "$out/crowd_batch_tests"
