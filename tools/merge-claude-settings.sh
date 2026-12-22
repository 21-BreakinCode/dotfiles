#!/usr/bin/env bash
# usage: merge-claude-settings.sh <base settings> <live settings>
# Merges the synced keys into the live Claude settings, which Claude Code also writes.
# Keys of the base win. A key that left the base since the last merge also leaves the live file,
# unless this Mac changed its value. Every other key stays.
set -euo pipefail

base_file="$1" live_file="$2"
saved_base_file="${live_file%/*}/.settings.base.applied.json"
applied_base_file="$saved_base_file"

mkdir -p "$(dirname "$live_file")"
[[ -s "$live_file" ]] || echo '{}' >"$live_file"
[[ -s "$applied_base_file" ]] || applied_base_file="$base_file" # the first merge removes nothing

# The temp file is in the same folder, so mv replaces the live file in one step and no reader sees half a file.
merged_file="$(mktemp "$live_file.XXXXXX")"
trap 'rm -f "$merged_file"' EXIT
cp -p "$live_file" "$merged_file" # keeps the file mode
jq -n --slurpfile live "$live_file" --slurpfile base "$base_file" --slurpfile applied "$applied_base_file" '
  def setting_paths: paths(type != "object") | select(all(.[]; type == "string"));
  $live[0] as $live | $base[0] as $base | $applied[0] as $applied
  | [$applied | setting_paths] - [$base | setting_paths]
  | map(select(. as $path | (try ($live | getpath($path)) catch null) == ($applied | getpath($path))))
  | . as $removed_paths
  | ($live | delpaths($removed_paths)) * $base
' >"$merged_file"
mv "$merged_file" "$live_file"
cp "$base_file" "$saved_base_file"
