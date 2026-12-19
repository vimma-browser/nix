#!/bin/bash
# Holds the workflows to the limits the README and their headers state: actions pinned by commit
# SHA, no Actions cache, and the lock refresh's key read only by its push job, in the lock-refresh
# environment, on main, in a job that runs no Nix. Needs yq and jq.
#   tests/workflows-test.sh
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
failures=0
pass() { echo "ok: $1"; }
bad() {
  echo "FAIL: $1" >&2
  failures=$((failures + 1))
}
# The runner's yq is mikefarah's; the jq wrapper of the same name, which some systems ship, reads
# YAML too.
json() {
  if yq --version 2>&1 | grep -q mikefarah; then yq eval -o=json "$1"; else yq . "$1"; fi
}
# check <name> <jq filter that is true> <workflow>
check() {
  if json "$root/.github/workflows/$3" | jq -e "$2" > /dev/null; then pass "$1"; else bad "$1"; fi
}

for wf in "$root"/.github/workflows/*.yml; do
  w=$(basename "$wf")
  check "$w: every action is pinned by a full commit SHA" \
    '[.jobs[].steps[]? | .uses // empty] | all(test("^[^@]+@[0-9a-f]{40}$"))' "$w"
  check "$w: uses actions/checkout and no other action" \
    '[.jobs[].steps[]? | .uses // empty | sub("@.*"; "")] | all(. == "actions/checkout")' "$w"
  check "$w: no step has a cache input" \
    '[.jobs[].steps[]? | .with // {} | keys[] | select(test("cache"))] | length == 0' "$w"
  check "$w: the workflow's token has no permission by default" '.permissions == {}' "$w"
  check "$w: no job calls a reusable workflow" '[.jobs[] | select(.uses != null)] | length == 0' "$w"
  check "$w: no trigger that runs with a fork's input and this repository's secrets" \
    '(.on // .[true]) | (if type == "object" then keys elif type == "array" then . else [.] end)
       | map(select(. == "pull_request_target" or . == "workflow_run")) | length == 0' "$w"
done

check "check.yml: every job's token reads contents only" \
  '[.jobs[] | .permissions] | all(. == {"contents": "read"})' check.yml
check "check.yml: no job has an environment or reads a secret" \
  '[.jobs[] | select(.environment != null or (tostring | test("\\bsecrets\\b")))] | length == 0' check.yml

u=update-lock.yml
check "$u: only the push job names an environment, lock-refresh" \
  '[.jobs | to_entries[] | select(.value.environment != null) | [.key, .value.environment]] == [["push", "lock-refresh"]]' $u
check "$u: only the push job's push step reads a secret, LOCK_SSH_KEY" \
  '[paths(type == "string" and test("\\bsecrets\\b")) as $p | getpath($p) as $v | [$p[1], $p[3], $v]]
     == [["push", 2, "${{ secrets.LOCK_SSH_KEY }}"]]' $u
check "$u: the push step is the one that pushes" '.jobs.push.steps[2].name == "Push flake.lock"' $u
check "$u: the push job runs only on main" \
  '.jobs.push.if | test("github.ref == '"'"'refs/heads/main'"'"'")' $u
check "$u: the push job runs no Nix and no smoke script" \
  '[.jobs.push.steps[] | .run // empty | select(test("\\bnix(-build|-store|-smoke|-instantiate)?\\b|install-nix"))] | length == 0' $u
check "$u: the push job runs only main's write-lock.sh, check-lock.sh, check-revs.sh and push-lock.sh" \
  '[.jobs.push.steps[] | .run // empty | scan("scripts/[a-z-]+\\.sh")] | unique == ["scripts/check-lock.sh", "scripts/check-revs.sh", "scripts/push-lock.sh", "scripts/write-lock.sh"]' $u
check "$u: the push job's token reads contents only" '.jobs.push.permissions == {"contents": "read"}' $u
check "$u: the update job, which runs Nix, holds a read-only token and no environment" \
  '.jobs.update.permissions == {"contents": "read"} and .jobs.update.environment == null' $u
check "$u: the verify job holds a read-only token and no environment" \
  '.jobs.verify.permissions == {"contents": "read"} and .jobs.verify.environment == null' $u
check "$u: the verify job evaluates nothing: it only prefetches the revision" \
  '[.jobs.verify.steps[] | .run // empty | select(test("nix(-build|-instantiate| build| eval|-smoke)"))] | length == 0' $u
check "$u: the verify job takes no value from the update job" \
  '[.jobs.verify | del(.if) | .. | strings | select(test("needs\\."))] | length == 0' $u
check "$u: the update job hands on its lock and nothing else" '.jobs.update.outputs | keys == ["lock"]' $u
check "$u: the push job takes only the lock from the update job" \
  '[.jobs.push | del(.if) | .. | strings | select(test("needs\\.update\\."))] == ["${{ needs.update.outputs.lock }}"]' $u
check "$u: the push job needs verify and writes the lock from its hash" \
  '(.jobs.push.needs | index("verify")) and (.jobs.push.steps[1].env.NARHASH == "${{ needs.verify.outputs.narhash }}")
     and (.jobs.push.steps[1].env.LASTMODIFIED == "${{ needs.verify.outputs.lastmodified }}")' $u
check "$u: the push job takes the lock from the update job only once every step passed" \
  '(.jobs.update.steps | last | .id == "done") and .jobs.update.outputs.lock == "${{ steps.done.outputs.lock }}"' $u
check "$u: the push step pins github.com's host key" \
  '.jobs.push.steps[2].env.GITHUB_HOST_KEY | startswith("github.com ssh-ed25519 ")' $u
check "$u: nothing pushes with --force" '[.. | strings | select(test("--force|push -f|\\+HEAD"))] | length == 0' $u

if [ "$failures" != 0 ]; then
  echo "workflows-test: $failures failed" >&2
  exit 1
fi
echo "workflows-test: all passed"
