#!/usr/bin/env bash
# takes the app's own crate out of a cargo target dir before it's cached: it's built again every time
# and is most of the size. the dependencies stay
#   tools/ci/cargo-trim.sh <dir>...
set -euo pipefail
[[ $# -gt 0 ]] || { echo "usage: cargo-trim.sh <dir>..." >&2; exit 1; }
for d in "$@"; do
    [[ -d "$d" ]] || continue
    find "$d" -depth \( -name 'noonix_core-*' -o -name 'libnoonix_core*' -o -name 'noonix_tv_cli-*' \
        -o -name 'noonix-tv-cli*' -o -name incremental \) -exec rm -rf {} +
    du -sh "$d"
done
