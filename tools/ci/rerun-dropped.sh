#!/usr/bin/env bash
# github gives up on a job no runner picked up within 15 minutes (macs, mostly): cancelled, without a single step.
# one whose runner died halfway ends as failed, with a step that never got a result. one that hung until its time
# limit is cancelled too, with its steps: that one gets a second try, not more.
# if that's all that went wrong in a run, those jobs go again. a job that really failed is left alone
#   tools/ci/rerun-dropped.sh <run id>          (GH_REPO, GH_TOKEN)
#   tools/ci/rerun-dropped.sh --check < jobs.json   says "rerun" or "leave"
set -euo pipefail
verdict() {
    jq -r '[.jobs[] | select(.conclusion | IN("success", "skipped", "neutral") | not)] as $bad
           | if ($bad | length) > 0 and all($bad[]; (.conclusion == "cancelled" and ((.steps | length) == 0 or .run_attempt == 1))
                or (.conclusion == "failure" and any(.steps[]; .conclusion == null)))
             then "rerun" else "leave" end'
}
if [[ "${1:?usage: rerun-dropped.sh <run id> | --check}" == --check ]]; then verdict; exit; fi
v="$(gh api "repos/$GH_REPO/actions/runs/$1/jobs?per_page=100" | verdict)"
echo "$v"
[[ "$v" == leave ]] || gh run rerun "$1" --failed
