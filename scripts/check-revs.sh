#!/bin/bash
# Checks on GitHub that a new nixpkgs revision is newer than the old one and on nixos-unstable,
# before update-lock.yml's push job pushes a lock that names it. Needs gh, with GH_TOKEN set.
#
#   scripts/check-revs.sh <old rev> <new rev>
set -euo pipefail

old=${1:?usage: check-revs.sh <old rev> <new rev>}
new=${2:?usage: check-revs.sh <old rev> <new rev>}

fail() {
  echo "check-revs: $*" >&2
  exit 1
}

for rev in "$old" "$new"; do
  echo "$rev" | grep -Eqx '[0-9a-f]{40}' || fail "'$rev' is not a commit"
done
# The compare API's status is the second commit's against the first. per_page=1 keeps a week of
# nixpkgs commits out of the answer; the status covers the whole range.
status() { gh api "repos/NixOS/nixpkgs/compare/$1...$2?per_page=1" --jq .status; }
s=$(status "$old" "$new") || fail "the compare API failed for $old...$new"
[ "$s" = ahead ] || fail "$new is not newer than $old ($s)"
s=$(status "$new" nixos-unstable) || fail "the compare API failed for $new...nixos-unstable"
case "$s" in
  ahead | identical) ;;
  *) fail "$new is not on nixos-unstable ($s)" ;;
esac
echo "check-revs: nixpkgs $old -> $new, on nixos-unstable"
