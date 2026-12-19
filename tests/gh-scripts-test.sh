#!/bin/bash
# Tests scripts/release-commit.sh and scripts/check-revs.sh against a stand-in for gh that answers
# the compare API from a table: lines of "<compare path> <status>", or "<compare path> error".
#   tests/gh-scripts-test.sh
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0
pass() { echo "ok: $1"; }
bad() {
  echo "FAIL: $1" >&2
  failures=$((failures + 1))
}
expect() { # expect <name> <exit status> <output pattern> <command…>
  local name=$1 want=$2 pattern=$3 got=0
  shift 3
  "$@" > "$work/out" 2>&1 || got=$?
  if { [ "$want" = 0 ] && [ "$got" = 0 ]; } || { [ "$want" != 0 ] && [ "$got" != 0 ]; }; then
    if grep -q -- "$pattern" "$work/out"; then pass "$name"; else bad "$name: no '$pattern' in: $(cat "$work/out")"; fi
  else
    bad "$name: exit $got: $(cat "$work/out")"
  fi
}

mkdir "$work/bin"
cat > "$work/bin/gh" <<'GH'
#!/bin/bash
# gh api <path> --jq .status
[ "$1" = api ] && [ "$3" = --jq ] && [ "$4" = .status ] || { echo "unexpected gh $*" >&2; exit 2; }
answer=$(awk -v p="$2" '$1 == p { print $2 }' "$GH_TABLE")
case "$answer" in
  "" | error) echo "gh: HTTP 404" >&2; exit 1 ;;
  *) echo "$answer" ;;
esac
GH
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH" GH_TABLE="$work/table"

a=1111111111111111111111111111111111111111
b=2222222222222222222222222222222222222222
c=3333333333333333333333333333333333333333
nixcmp() { echo "repos/NixOS/nixpkgs/compare/$1...$2?per_page=1 $3"; }
revs() { "$root/scripts/check-revs.sh" "$@"; }

{ nixcmp $a $b ahead; nixcmp $b nixos-unstable identical; nixcmp $c nixos-unstable ahead
  nixcmp $b $a behind; nixcmp $a $a identical; nixcmp $a nixos-unstable ahead; } > "$GH_TABLE"
expect "check-revs: takes a newer revision at the branch's tip" 0 "on nixos-unstable" revs $a $b
expect "check-revs: refuses an older revision" 1 "not newer" revs $b $a
expect "check-revs: refuses the same revision" 1 "not newer" revs $a $a
{ nixcmp $a $c ahead; nixcmp $c nixos-unstable diverged; } > "$GH_TABLE"
expect "check-revs: refuses a revision that is not on nixos-unstable" 1 "not on nixos-unstable" revs $a $c
{ nixcmp $a $c error; } > "$GH_TABLE"
expect "check-revs: fails when the compare API fails" 1 "compare API failed" revs $a $c
{ nixcmp $a $c ahead; nixcmp $c nixos-unstable error; } > "$GH_TABLE"
expect "check-revs: fails when the branch's compare fails" 1 "compare API failed" revs $a $c
expect "check-revs: refuses a revision that is not a commit" 1 "not a commit" revs $a 'main'

vcmp() { echo "repos/vimma-browser/vimma/compare/$1...main?per_page=1 $2"; }
commit() { (cd "$work" && "$root/scripts/release-commit.sh" "$@"); }
pkg() { printf '{ lib }:\nlet\n%s\nin\n{ }\n' "$1" > "$work/package.nix"; }
rm -f "$work/package.nix"
expect "release-commit: prints nothing, with a notice, without package.nix" 0 "no package.nix yet" commit
[ -z "$(commit 2> /dev/null)" ] && pass "release-commit: prints no commit without package.nix" \
  || bad "release-commit: prints no commit without package.nix"
pkg "  commit = \"$a\";"
vcmp $a ahead > "$GH_TABLE"
expect "release-commit: prints a commit that main has" 0 "^$a\$" commit
vcmp $a identical > "$GH_TABLE"
expect "release-commit: prints main's own commit" 0 "^$a\$" commit
vcmp $a diverged > "$GH_TABLE"
expect "release-commit: refuses a commit main does not have (a fork's)" 1 "not on vimma-browser/vimma's main" commit
vcmp $a behind > "$GH_TABLE"
expect "release-commit: refuses a commit ahead of main" 1 "not on vimma-browser/vimma's main" commit
vcmp $a error > "$GH_TABLE"
expect "release-commit: fails when the compare API fails" 1 "" commit
pkg "  commit = \"$a\";
  commit = \"$b\";"
expect "release-commit: refuses two commits" 1 "does not record one commit" commit
pkg "  commit = \"main\";"
expect "release-commit: refuses a commit that is not 40 hex digits" 1 "does not record one commit" commit

if [ "$failures" != 0 ]; then
  echo "gh-scripts-test: $failures failed" >&2
  exit 1
fi
echo "gh-scripts-test: all passed"
