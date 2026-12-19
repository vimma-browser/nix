#!/bin/bash
# Tests scripts/check-lock.sh and scripts/push-lock.sh, offline, with local git repositories.
#   tests/lock-test.sh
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
# expect_ok <name> <command…> / expect_fail <name> <pattern> <command…>
expect_ok() {
  local name=$1
  shift
  if "$@" > "$work/out" 2>&1; then pass "$name"; else bad "$name: $(cat "$work/out")"; fi
}
expect_fail() {
  local name=$1 pattern=$2
  shift 2
  if "$@" > "$work/out" 2>&1; then
    bad "$name: succeeded"
  elif grep -q -- "$pattern" "$work/out"; then
    pass "$name"
  else
    bad "$name: failed without '$pattern': $(cat "$work/out")"
  fi
}

old_rev=1111111111111111111111111111111111111111
new_rev=2222222222222222222222222222222222222222
hash=sha256-NxW4dvb9hbBje56jymYsBWiG0ychvcbDJknuLDnO7zE=
lock() { # lock <file> <rev> [jq filter applied after]
  jq --arg rev "$2" --arg hash "$hash" "(.nodes.nixpkgs.locked.rev = \$rev | .nodes.nixpkgs.locked.narHash = \$hash) | ${3:-.}" \
    "$root/flake.lock" > "$1"
}
lock "$work/old.lock" "$old_rev"
lock "$work/new.lock" "$new_rev" '.nodes.nixpkgs.locked.lastModified += 600'
check() { "$root/scripts/check-lock.sh" "$work/old.lock" "$1"; }

# check-lock.sh
expect_ok "check-lock: a new revision of nixos-unstable passes" check "$work/new.lock"
[ "$(check "$work/new.lock")" = "$old_rev $new_rev" ] && pass "check-lock: prints both revisions" \
  || bad "check-lock: prints both revisions"
expect_fail "check-lock: refuses the same revision" "old revision" check "$work/old.lock"
variant() { lock "$work/$1.lock" "$new_rev" "$2"; }
variant owner '.nodes.nixpkgs.locked.owner = "evil" | .nodes.nixpkgs.original.owner = "evil"'
expect_fail "check-lock: refuses another owner" "more than" check "$work/owner.lock"
variant repo '.nodes.nixpkgs.original.repo = "nixpkgs-evil"'
expect_fail "check-lock: refuses another repository" "more than" check "$work/repo.lock"
variant ref '.nodes.nixpkgs.original.ref = "nixos-24.05"'
expect_fail "check-lock: refuses another ref" "more than" check "$work/ref.lock"
variant type '.nodes.nixpkgs.locked.type = "tarball"'
expect_fail "check-lock: refuses another fetcher" "more than" check "$work/type.lock"
variant url '.nodes.nixpkgs.locked.url = "https://example.com/nixpkgs.tar.gz"'
expect_fail "check-lock: refuses an added url" "more than" check "$work/url.lock"
variant input '.nodes.evil = {"locked": {}} | .nodes.root.inputs.evil = "evil"'
expect_fail "check-lock: refuses an added input" "more than" check "$work/input.lock"
variant rev '.nodes.nixpkgs.locked.rev = "main"'
expect_fail "check-lock: refuses a revision that is not a commit" "not NixOS/nixpkgs" check "$work/rev.lock"
variant narhash '.nodes.nixpkgs.locked.narHash = "sha1-x"'
expect_fail "check-lock: refuses a malformed narHash" "not NixOS/nixpkgs" check "$work/narhash.lock"
variant float '.nodes.nixpkgs.locked.lastModified += 0.5'
expect_fail "check-lock: refuses a lastModified that is not a whole number" "not NixOS/nixpkgs" check "$work/float.lock"
variant earlier '.nodes.nixpkgs.locked.lastModified -= 1200'
expect_fail "check-lock: refuses a lastModified before the old one" "before the old" check "$work/earlier.lock"
echo '[]' > "$work/array.lock"
expect_fail "check-lock: refuses a lock that is not an object" "not a JSON object" check "$work/array.lock"

# write-lock.sh: main's lock at the verified values, only when the tested lock is that lock.
lm=$(jq .nodes.nixpkgs.locked.lastModified "$work/new.lock")
write() { "$root/scripts/write-lock.sh" "$work/old.lock" "$1" "${2:-$new_rev}" "${3:-$hash}" "${4:-$lm}"; }
b64() { base64 -w0 "$1"; }
expect_ok "write-lock: writes the tested lock" write "$(b64 "$work/new.lock")"
cmp -s <(write "$(b64 "$work/new.lock")") <(jq . "$work/new.lock") \
  && pass "write-lock: writes main's lock with the three values" || bad "write-lock: writes main's lock with the three values"
l() { jq -r ".nodes.nixpkgs.locked.$1" "$root/flake.lock"; }
cmp -s "$root/flake.lock" <("$root/scripts/write-lock.sh" "$root/flake.lock" "$(b64 "$root/flake.lock")" \
  "$(l rev)" "$(l narHash)" "$(l lastModified)") \
  && pass "write-lock: keeps the lock's bytes as Nix writes them" || bad "write-lock: keeps the lock's bytes as Nix writes them"
other=3333333333333333333333333333333333333333
expect_fail "write-lock: refuses a tested lock at another revision" "not main's lock" write "$(b64 "$work/new.lock")" "$other"
expect_fail "write-lock: refuses a tested lock with another narHash" "not main's lock" \
  write "$(b64 "$work/new.lock")" "$new_rev" "sha256-L+QR2/Mrnz3s/osFfYnHwhWvRuLm4gRwi0CdcWtnN8Y="
expect_fail "write-lock: refuses a tested lock with another lastModified" "not main's lock" \
  write "$(b64 "$work/new.lock")" "$new_rev" "$hash" $((lm + 1))
variant extra '.nodes.nixpkgs.locked.url = "https://example.com/x.tar.gz"'
expect_fail "write-lock: refuses a tested lock with anything else changed" "not main's lock" write "$(b64 "$work/extra.lock")"
cat "$work/new.lock" "$work/new.lock" > "$work/two.lock"
expect_fail "write-lock: refuses two JSON documents" "not one JSON object" write "$(b64 "$work/two.lock")"
expect_fail "write-lock: refuses a lock that is not base64" "not base64" write 'not base64!'
expect_fail "write-lock: refuses a revision that is not a commit" "not a commit" write "$(b64 "$work/new.lock")" "$new_rev
main"
expect_fail "write-lock: refuses a malformed narHash" "not a narHash" write "$(b64 "$work/new.lock")" "$new_rev" "sha256-x"
expect_fail "write-lock: refuses a lastModified that is not a number" "not a lastModified" \
  write "$(b64 "$work/new.lock")" "$new_rev" "$hash" "1e3"

# push-lock.sh, against a bare repository standing for this one.
git init --quiet --bare --initial-branch=main "$work/remote.git"
git clone --quiet "$work/remote.git" "$work/seed" 2> /dev/null
(
  cd "$work/seed"
  cp "$work/old.lock" flake.lock
  echo '{ }' > package.nix
  git add flake.lock package.nix
  git -c user.name=t -c user.email=t@t commit --quiet -m seed
  git push --quiet origin HEAD:main
  # Commits main moves to while push-lock.sh runs: a release push, and a lock someone changed.
  echo '{ release = 2; }' > package.nix
  git -c user.name=t -c user.email=t@t commit --quiet -am release
  git push --quiet origin HEAD:refs/heads/release
  git reset --quiet --hard HEAD~1
  jq '.nodes.nixpkgs.locked.lastModified += 1' "$work/old.lock" > flake.lock
  git -c user.name=t -c user.email=t@t commit --quiet -am other-lock
  git push --quiet origin HEAD:refs/heads/other-lock
)
reset_remote() { git -C "$work/remote.git" update-ref refs/heads/main "$(git -C "$work/remote.git" rev-parse "$1")"; }
seed=$(git -C "$work/remote.git" rev-parse main)
push() { "$root/scripts/push-lock.sh" "$work/remote.git" "$work/old.lock" "$work/new.lock"; }
changed() { git -C "$work/remote.git" diff --name-only "$1" main | tr '\n' ' '; }
# A pre-receive hook that, on the first push only, moves main to <ref> and refuses the push, as a
# push that lands between push-lock.sh's clone and its push would.
move_on_first_push() {
  rm -f "$work/moved"
  cat > "$work/remote.git/hooks/pre-receive" <<EOF
#!/bin/bash
[ -e "$work/moved" ] && exit 0
touch "$work/moved"
unset GIT_QUARANTINE_PATH GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
git update-ref refs/heads/main "\$(git rev-parse $1)"
exit 1
EOF
  chmod +x "$work/remote.git/hooks/pre-receive"
}

expect_ok "push-lock: pushes the new lock" push
[ "$(changed "$seed")" = "flake.lock " ] && cmp -s "$work/new.lock" <(git -C "$work/remote.git" show main:flake.lock) \
  && pass "push-lock: the commit changes flake.lock alone" || bad "push-lock: the commit changes flake.lock alone"
git -C "$work/remote.git" log -1 --format=%s main | grep -qx "flake.lock: nixpkgs nixos-unstable at ${new_rev:0:12}" \
  && pass "push-lock: names the revision in the commit" || bad "push-lock: names the revision in the commit"

reset_remote "$seed"
move_on_first_push release
expect_ok "push-lock: tries once more on a main that a release push moved" push
[ "$(git -C "$work/remote.git" rev-parse main~1)" = "$(git -C "$work/remote.git" rev-parse release)" ] \
  && [ "$(changed release)" = "flake.lock " ] \
  && pass "push-lock: the retry sits on the release push" || bad "push-lock: the retry sits on the release push"

reset_remote "$seed"
move_on_first_push other-lock
expect_fail "push-lock: refuses when main's flake.lock moved" "is not the one" push
[ "$(git -C "$work/remote.git" rev-parse main)" = "$(git -C "$work/remote.git" rev-parse other-lock)" ] \
  && pass "push-lock: leaves a moved lock alone" || bad "push-lock: leaves a moved lock alone"

reset_remote "$seed"
printf '#!/bin/sh\nexit 1\n' > "$work/remote.git/hooks/pre-receive"
expect_fail "push-lock: fails after one retry" "not retried" push
rm "$work/remote.git/hooks/pre-receive"

reset_remote "$seed"
lock "$work/stale.lock" "$old_rev" '.nodes.nixpkgs.locked.lastModified += 5'
expect_fail "push-lock: refuses a lock checked against another one" "is not the one" \
  "$root/scripts/push-lock.sh" "$work/remote.git" "$work/stale.lock" "$work/new.lock"
[ "$(git -C "$work/remote.git" rev-parse main)" = "$seed" ] && pass "push-lock: pushed nothing" \
  || bad "push-lock: pushed nothing"

if [ "$failures" != 0 ]; then
  echo "lock-test: $failures failed" >&2
  exit 1
fi
echo "lock-test: all passed"
