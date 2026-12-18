#!/bin/bash
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
bin="$(mktemp -d "${TMPDIR:-/tmp}/VibeballTrials.XXXXXX")"
trap 'rm -f "$bin/bench"; rmdir "$bin"' EXIT
swiftc -O -D SURVIVAL_BENCHMARK "$root"/Vibeball/{GameConfiguration,GameModel,ColorWars,SurvivalLevel,ArenaScene}.swift "$root/Tools/SurvivalBench.swift" -o "$bin/bench"
"$bin/bench" "$@"
