#!/usr/bin/env bash
# Desktop entry point: Mermaid has no native viewer, so render each diagram
# to PNG (merman paints labels itself, unlike SVG viewers lacking
# foreignObject support) and hand it to the user's preferred image viewer.
set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "usage: merman-view FILE.mmd..." >&2
  exit 64
fi

output_dir="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/merman-view"
[ -d "$output_dir" ] || mkdir -m 0700 "$output_dir"

status=0
for input in "$@"; do
  if [ ! -r "$input" ]; then
    echo "merman-view: cannot read '$input'" >&2
    status=1
    continue
  fi
  name="$(basename -- "$input")"
  output="$(mktemp -p "$output_dir" "${name%.*}.XXXXXX.png")"
  if merman-cli render "$input" --format png --background white --output "$output"; then
    xdg-open "$output"
  else
    rm -f -- "$output"
    status=1
  fi
done
exit "$status"
