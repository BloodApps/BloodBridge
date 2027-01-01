#!/usr/bin/env bash
# Runs every check, the same way in CI and by hand.
set -euo pipefail
cd "$(dirname "$0")"
PATH="$(./setup.sh):$PATH"
# `ui`, `theme` and `controls` of BloodTheme in build/, before the first blood command.
bash get-library.sh
# On Linux the window needs this wrapper of Clang, or the program cannot open one.
if [ -x build/cc/clang ]; then export BLOOD_CC="$PWD/build/cc/clang"; fi

# The workspace first: the checks of the single files below then reuse its results, which is much faster.
blood check
# Blood silently skips files outside the packages in `members`, unless they are named.
# probes/ holds throwaway experiments with their own toolchain, not product code.
while IFS= read -r file; do
  blood check "${file#./}" </dev/null >/dev/null || { echo "${file#./} has an error or is in no package of workspace.blood" >&2; exit 1; }
done < <(find . \( -path ./build -o -path ./probes \) -prune -o -name '*.blood' ! -name package.blood ! -name workspace.blood -print)
# A package without its own `caps` gets every right.
packages=()
while IFS= read -r manifest; do
  grep -q '^    caps:' "$manifest" || { echo "${manifest#./} has no caps" >&2; exit 1; }
  packages+=("$(sed -n 's/^    name: *"\([^"]*\)".*/\1/p' "$manifest")")
done < <(find . \( -path ./build -o -path ./probes \) -prune -o -name package.blood -print)
# Only the packages of this repository: the ones in build/deps are checked in BloodTheme.
blood lint "${packages[@]}"
blood test "${packages[@]}"
# Only a build links the code.
blood build bridge.main -o build/bloodbridge
# The service, next to the window program, which starts it from there.
blood build service.main -o build/bloodbridged
# A tool for the checks of the service only.
blood build servicectl.main -o build/servicectl
tests/service.sh build/bloodbridged build/servicectl
# The window loads the fonts of the theme from the folder `fonts` next to it.
rm -rf build/fonts
cp -R build/deps/theme/fonts build/fonts
# Draws every page without a window and fails on a layout finding.
blood build bridge.render.main -o build/bridge-render
build/bridge-render
# The window program starts the service, which outlives it. Needs Xvfb.
tests/window.sh build/bloodbridge build/bloodbridged
echo "All checks passed"
