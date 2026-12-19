#!/bin/bash
# Pushes a checked flake.lock to main as a commit that changes flake.lock alone, over the lock
# scripts/check-lock.sh compared it with. When main has moved since the clone (the release push
# changes package.nix), it fetches and tries once more on main's new tip; a moved flake.lock, or a
# second refusal, fails. Never --force.
#
#   scripts/push-lock.sh <remote> <old flake.lock> <new flake.lock>
#       update-lock.yml's push job gives the SSH remote, with GIT_SSH_COMMAND set to the key.
set -euo pipefail

remote=${1:?usage: push-lock.sh <remote> <old flake.lock> <new flake.lock>}
old=$(realpath "${2:?}")
new=$(realpath "${3:?}")

fail() {
  echo "push-lock: $*" >&2
  exit 1
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git clone --quiet --branch main "$remote" "$work/repo"
cd "$work/repo"

rev=$(jq -r .nodes.nixpkgs.locked.rev "$new")
commit() {
  cmp -s flake.lock "$old" || fail "main's flake.lock is not the one the new lock was checked against"
  cp "$new" flake.lock
  [ "$(git status --porcelain)" = " M flake.lock" ] || fail "the commit would change more than flake.lock"
  git -c user.name='github-actions[bot]' \
    -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
    commit --quiet -m "flake.lock: nixpkgs nixos-unstable at ${rev:0:12}" -- flake.lock
}

commit
if git push --quiet origin HEAD:main; then
  echo "push-lock: pushed nixpkgs $rev"
  exit 0
fi
echo "push-lock: main moved; trying once more on its new tip"
git fetch --quiet origin main
git reset --quiet --hard FETCH_HEAD
commit
git push --quiet origin HEAD:main || fail "main moved again; not retried"
echo "push-lock: pushed nixpkgs $rev"
