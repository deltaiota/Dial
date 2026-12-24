#!/bin/bash
set -euo pipefail

if [[ $# -ne 4 ]]; then
  echo "usage: $0 PRODUCT VERSION ARCHIVE GENERATE_APPCAST" >&2
  exit 64
fi
product=$1
version=$2
archive=$3
generator=$4
repo_root=$(cd "$(dirname "$0")/../.." && pwd)
plan=$(python3 "$repo_root/Scripts/release/release.py" plan --product "$product" --version "$version")
read_plan() { python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1" <<<"$plan"; }
filename=$(read_plan filename)
download_url=$(read_plan download_url)
feed_asset=$(read_plan feed_asset)
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

[[ -f $archive ]] || { echo "missing release archive: $archive" >&2; exit 66; }
[[ $(basename "$archive") == "$filename" ]] || { echo "archive name must be $filename" >&2; exit 65; }
[[ -x $generator ]] || { echo "generate_appcast is not executable: $generator" >&2; exit 69; }
[[ -n ${SPARKLE_PRIVATE_ED_KEY:-} ]] || { echo "SPARKLE_PRIVATE_ED_KEY is empty" >&2; exit 78; }

cp "$archive" "$work_dir/$filename"
prefix=${download_url%/$filename}/
printf '%s' "$SPARKLE_PRIVATE_ED_KEY" | "$generator" \
  --ed-key-file - \
  --download-url-prefix "$prefix" \
  --maximum-versions 1 \
  --maximum-deltas 0 \
  -o "$work_dir/$feed_asset" \
  "$work_dir"
printf '%s' "$SPARKLE_PRIVATE_ED_KEY" | "$(dirname "$generator")/sign_update" \
  --ed-key-file - --verify "$work_dir/$feed_asset"
cp "$work_dir/$feed_asset" "$(dirname "$archive")/$feed_asset"
python3 "$repo_root/Scripts/release/release.py" verify-appcast \
  "$(dirname "$archive")/$feed_asset" --product "$product" --version "$version"
