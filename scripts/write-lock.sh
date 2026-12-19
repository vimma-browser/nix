#!/bin/bash
# Writes the flake.lock that update-lock.yml's push job pushes: main's lock with the nixpkgs
# revision, narHash and lastModified that the verify job derived itself, and only when that equals
# the lock the update job tested (given base64-encoded, as that job hands it on). Nothing the
# update job wrote is pushed: its lock only has to match. check-lock.sh checks the result's form;
# the narHash's value is verify's, which no lock check could confirm.
#
#   scripts/write-lock.sh <main's flake.lock> <tested lock, base64> <rev> <narHash> <lastModified>
#       prints the new lock.
set -euo pipefail

old=${1:?usage: write-lock.sh <old> <tested base64> <rev> <narHash> <lastModified>}
tested_b64=${2?} rev=${3?} narhash=${4?} lastmodified=${5?}

fail() {
  echo "write-lock: $*" >&2
  exit 1
}

[[ $tested_b64 =~ ^[A-Za-z0-9+/]+={0,2}$ ]] || fail "the tested lock is not base64"
[[ $rev =~ ^[0-9a-f]{40}$ ]] || fail "'$rev' is not a commit"
[[ $narhash =~ ^sha256-[A-Za-z0-9+/]{43}=$ ]] || fail "'$narhash' is not a narHash"
[[ $lastmodified =~ ^[1-9][0-9]{0,11}$ ]] || fail "'$lastmodified' is not a lastModified"

tested=$(printf '%s' "$tested_b64" | base64 -d) || fail "the tested lock is not base64"
# One JSON object, not several documents in a row.
[ "$(jq -s 'length == 1 and (.[0] | type == "object")' <<< "$tested" 2> /dev/null)" = true ] \
  || fail "the tested lock is not one JSON object"
new=$(jq --arg rev "$rev" --arg narHash "$narhash" --argjson lastModified "$lastmodified" \
  '.nodes.nixpkgs.locked |= (.rev = $rev | .narHash = $narHash | .lastModified = $lastModified)' "$old")
[ "$(jq -S . <<< "$new")" = "$(jq -S . <<< "$tested")" ] \
  || fail "the lock the update job tested is not main's lock at the verified revision"
printf '%s\n' "$new"
