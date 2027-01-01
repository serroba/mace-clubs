#!/usr/bin/env bash
# Rafiki defaults to scanning the entire project, including ignored .mc
# files under tmp/, build/, or private-flows/. Those files are never compiled
# by monkey.jungle, but add probes and skew the coverage denominator.
# Instrument just the effective source paths of the selected device. Keep
# this shared by CI and all Makefile coverage targets.
set -euo pipefail

device=${1:?usage: rafiki-coverage.sh DEVICE RAFIKI instrument|test [args...]}
rafiki=${2:?missing RAFIKI}
subcommand=${3:?missing coverage subcommand}
shift 3

case "$subcommand" in
  instrument|test) ;;
  *) echo "unsupported coverage subcommand: $subcommand" >&2; exit 1 ;;
esac

# The shipping jungle declares a base sourcePath and literal device
# overrides. Match the keys exactly, not as regular expressions. An empty
# or missing selection must never fall back to Rafiki's whole-project scan.
paths=$(awk -F = -v device="$device" '
{
    key = $1
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
    value = substr($0, index($0, "=") + 1)
    if (key == "base.sourcePath") base = value
    if (key == device ".sourcePath") { override = value; found = 1 }
}
END {
    selected = (found ? override : base)
    gsub(/^[[:space:]]+|[[:space:]]+$/, "", selected)
    if (selected == "") exit 1
    print selected
}' monkey.jungle) || {
  echo "cannot determine the coverage sourcePath for $device from monkey.jungle" >&2
  exit 1
}
IFS=';' read -r -a scoped_paths <<< "$paths"
for i in "${!scoped_paths[@]}"; do
  path=${scoped_paths[$i]}
  # Permit surrounding whitespace in the jungle, and reject unsupported
  # entries rather than silently instrumenting an empty or unrelated tree.
  path=${path#"${path%%[![:space:]]*}"}
  path=${path%"${path##*[![:space:]]}"}
  if [[ -z "$path" || ! -d "$path" ]]; then
    echo "invalid coverage source directory for $device: $path" >&2
    exit 1
  fi
  scoped_paths[$i]=$path
done
if (( ${#scoped_paths[@]} == 0 )); then
  echo "no coverage source directories for $device" >&2
  exit 1
fi

# Use the same device for source selection and the actual test build.
# Callers do not need to repeat -d and risk choosing two different devices.
if [[ "$subcommand" == test ]]; then
  exec "$rafiki" coverage test "${scoped_paths[@]}" -d "$device" "$@"
fi
exec "$rafiki" coverage instrument "${scoped_paths[@]}" "$@"
