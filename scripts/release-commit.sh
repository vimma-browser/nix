#!/bin/bash
# Prints the vimma-browser/vimma commit that package.nix records, the commit its release was built
# from, once the compare API shows it on vimma's main: GitHub serves a fork's commits through the
# parent repository too, and only main's commits are ones the project tested or released. Prints
# nothing, with a notice, while there is no package.nix. Needs gh, with GH_TOKEN set.
#
#   scripts/release-commit.sh [<package.nix>]
set -euo pipefail

pkg=${1:-package.nix}

if [ ! -e "$pkg" ]; then
  echo "release-commit: no package.nix yet" >&2
  exit 0
fi
commit=$(sed -nE 's/^  commit = "([0-9a-f]{40})";$/\1/p' "$pkg")
if [ -z "$commit" ] || [ "$(printf '%s\n' "$commit" | wc -l)" != 1 ]; then
  echo "release-commit: $pkg does not record one commit" >&2
  exit 1
fi
# The status is main's against the commit: ahead when main has the commit and more, identical when
# main is the commit, diverged for a commit main does not have.
status=$(gh api "repos/vimma-browser/vimma/compare/$commit...main?per_page=1" --jq .status)
case "$status" in
  ahead | identical) echo "$commit" ;;
  *)
    echo "release-commit: $commit is not on vimma-browser/vimma's main ($status)" >&2
    exit 1
    ;;
esac
