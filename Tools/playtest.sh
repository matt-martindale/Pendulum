#!/bin/bash
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
bin="$(mktemp -d "${TMPDIR:-/tmp}/PendulumTrials.XXXXXX")"
trap 'rm -f "$bin/bench"; rmdir "$bin"' EXIT
swiftc -O -D SURVIVAL_BENCHMARK "$root"/Pendulum/{GameConfiguration,GameModel,SurvivalLevel,ArenaScene}.swift "$root/Tools/SurvivalBench.swift" -o "$bin/bench"
"$bin/bench" "$@"
