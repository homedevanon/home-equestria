#!/usr/bin/env bash
# Retain the original command for developer launchers.
exec bash "$(dirname -- "$0")/../../world/ai/route_mic.sh" "$@"
