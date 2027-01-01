#!/usr/bin/env bash
# Runs every check, the same way in CI and by hand.
set -euo pipefail
cd "$(dirname "$0")"
PATH="$(./setup.sh):$PATH"

# The workspace first: the checks of the single files below then reuse its results, which is much faster.
blood check
# Blood silently skips files outside the packages in `members`, unless they are named.
# probes/ holds throwaway experiments with their own toolchain, not product code.
while IFS= read -r file; do
  blood check "${file#./}" </dev/null >/dev/null || { echo "${file#./} has an error or is in no package of workspace.blood" >&2; exit 1; }
done < <(find . \( -path ./build -o -path ./probes \) -prune -o -name '*.blood' ! -name package.blood ! -name workspace.blood -print)
# A package without its own `caps` gets every right.
while IFS= read -r manifest; do
  grep -q '^    caps:' "$manifest" || { echo "${manifest#./} has no caps" >&2; exit 1; }
done < <(find . \( -path ./build -o -path ./probes \) -prune -o -name package.blood -print)
# Without a target these cover every package in `members`.
blood lint
blood test
# Only a build links the code.
blood build bridge.main -o build/bloodbridge
blood build service.main -o build/bloodbridged
# A tool for the checks of the service only.
blood build servicectl.main -o build/servicectl
tests/service.sh build/bloodbridged build/servicectl
echo "All checks passed"
