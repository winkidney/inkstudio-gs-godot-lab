#!/usr/bin/env bash
# Clone pinned Ink Studio and GDGS sources into vendor/ (see tools/vendor.lock).
# godot/addons/gdgs is committed (patched copy of GDGS v3.3.0); vendor/gdgs is only the pristine reference.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p vendor
while read -r name url rev _; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  if [[ ! -d "vendor/$name/.git" ]]; then
    git init -q "vendor/$name"
    git -C "vendor/$name" remote add origin "$url"
  fi
  git -C "vendor/$name" fetch -q --depth 1 origin "$rev"
  git -C "vendor/$name" checkout -q --detach FETCH_HEAD
  echo "$name @ $(git -C "vendor/$name" rev-parse --short HEAD)"
done < tools/vendor.lock
