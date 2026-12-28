#!/usr/bin/env bash
# the cache key of a cargo build's dependencies: core/Cargo.lock without the app's own version (a release
# only bumps that), the vendored crates, the compiler, and any files given (what else the build depends on)
#   tools/ci/cargo-key.sh [file...]
set -euo pipefail
root="$(cd "$(dirname "$0")/../.." && pwd)"
sum() { if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi; }
{
    awk '/^name = "noonix_core"$/ { own = 1 } own && /^version = / { own = 0; next } { print }' "$root/core/Cargo.lock"
    (cd "$root" && git ls-files -s core/vendor)
    rustc -V
    [[ $# == 0 ]] || cat "$@"
} | sum | cut -c1-32
