#!/usr/bin/env bash
# Builds the Herdr mod helpers. They are per-machine binaries (gitignored).
# Builds a helper when its binary is missing or a source file is newer than the binary.
set -euo pipefail

HERDR_APP_DIR="${HERDR_APP_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/config/herdr-app}"

for helper_build in "branch-pr herdr-pr" "branch-jira herdr-jira"; do
  read -r helper_mod helper_bin <<<"$helper_build"
  helper_source="$HERDR_APP_DIR/helpers/$helper_mod"
  helper_out="$HERDR_APP_DIR/mods/$helper_mod/bin/$helper_bin"
  [[ -x "$helper_out" && -z "$(find "$helper_source" -type f -newer "$helper_out")" ]] && continue
  if ! command -v go &>/dev/null; then
    echo "  ! go not found — skipping the $helper_mod helper. Install Go, then rerun bootstrap.sh."
  elif go -C "$helper_source" build -o "$helper_out" .; then
    touch "$helper_out" # go keeps the old time when the build result is the same
    echo "  built $helper_mod helper"
  else
    echo "  ! could not build the $helper_mod helper"
  fi
done
