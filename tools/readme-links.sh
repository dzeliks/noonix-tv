#!/usr/bin/env bash
# DOWNLOAD.md's buttons onto the latest release's files. a file that release doesn't have (a linux only
# one, say) keeps its link to the last release with it. release.yml runs this once a release is out
#   tools/readme-links.sh          (GH_REPO or this checkout's repo; gh)
set -euo pipefail
cd "$(dirname "$0")/.."
rel="$(gh api "repos/${GH_REPO:-dzeliks/noonix-tv}/releases/latest")"
v="$(jq -r .tag_name <<< "$rel")"; v="${v#v}"
files="$(jq -r '.assets[].name' <<< "$rel")"
base='https://github.com/dzeliks/noonix-tv/releases/download'
links="$(grep -oE "$base/v[0-9.]+/[^\"]+" DOWNLOAD.md | sort -u)"
[[ -n "$links" ]] || { echo "no download links in DOWNLOAD.md" >&2; exit 1; }
while IFS= read -r url; do
    old="${url#"$base"/v}"; old="${old%%/*}"; f="${url##*/}"; new="${f/-$old-/-$v-}"
    [[ "$old" != "$v" ]] || continue
    if grep -qxF -- "$new" <<< "$files"; then
        sed -i "s|\"$base/v$old/$f\"|\"$base/v$v/$new\"|" DOWNLOAD.md
        echo "$new"
    else
        echo "::warning::v$v has no $new: DOWNLOAD.md keeps v$old's"
    fi
done <<< "$links"
