#!/bin/bash
# Checks a new flake.lock against the one on main before update-lock.yml's push job pushes it.
# The job that wrote the new lock ran a nixpkgs closure, so the lock is untrusted: only the
# nixpkgs node's locked revision, narHash and lastModified may differ, and the input must still be
# NixOS/nixpkgs at nixos-unstable. Offline; the job checks the revisions' order on GitHub after it.
#
#   scripts/check-lock.sh <old flake.lock> <new flake.lock>
#       prints "<old rev> <new rev>", or fails with the reason.
set -euo pipefail

old=${1:?usage: check-lock.sh <old flake.lock> <new flake.lock>}
new=${2:?usage: check-lock.sh <old flake.lock> <new flake.lock>}

fail() {
  echo "check-lock: $*" >&2
  exit 1
}

for f in "$old" "$new"; do
  jq -e 'type == "object"' "$f" > /dev/null 2>&1 || fail "$f is not a JSON object"
done

keep='del(.nodes.nixpkgs.locked.rev, .nodes.nixpkgs.locked.narHash, .nodes.nixpkgs.locked.lastModified)'
[ "$(jq -S "$keep" "$old")" = "$(jq -S "$keep" "$new")" ] \
  || fail "the new lock changes more than the nixpkgs revision"

input='.nodes.nixpkgs.original == {"owner": "NixOS", "repo": "nixpkgs", "ref": "nixos-unstable", "type": "github"}
  and .nodes.nixpkgs.locked.type == "github" and .nodes.nixpkgs.locked.owner == "NixOS"
  and .nodes.nixpkgs.locked.repo == "nixpkgs"
  and (.nodes.nixpkgs.locked.rev | type == "string" and test("^[0-9a-f]{40}$"))
  and (.nodes.nixpkgs.locked.narHash | type == "string" and test("^sha256-[A-Za-z0-9+/]{43}=$"))
  and (.nodes.nixpkgs.locked.lastModified | type == "number" and . > 0 and . == floor)'
for f in "$old" "$new"; do
  jq -e "$input" "$f" > /dev/null || fail "$f: nixpkgs is not NixOS/nixpkgs at nixos-unstable"
done

o=$(jq -r .nodes.nixpkgs.locked.rev "$old")
n=$(jq -r .nodes.nixpkgs.locked.rev "$new")
[ "$o" != "$n" ] || fail "the new lock has the old revision"
jq -e --slurpfile old "$old" '.nodes.nixpkgs.locked.lastModified >= $old[0].nodes.nixpkgs.locked.lastModified' "$new" > /dev/null \
  || fail "the new revision's lastModified is before the old one's"
echo "$o $n"
