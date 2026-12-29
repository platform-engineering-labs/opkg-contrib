#!/usr/bin/env bash
# Tests of scripts/due.sh, against a git history made for them.
#
#   scripts/test-due.sh
#
# Needs git, and nothing else.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
due="$here/due.sh"

repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT

g() {
  git -C "$repo" -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false -c tag.gpgsign=false "$@"
}

# package NAME VERSION: a package of that name at that version, committed.
package() {
  mkdir -p "$repo/packages/$1"
  cat > "$repo/packages/$1/Opkgfile" <<EOF
amends "orbital:/opkg.pkl"

import "pkl:semver"

name = "$1"
version = semver.Version("$2")
publisher = "example.com"
EOF
  [ -f "$repo/packages/$1/build.sh" ] || printf '#!/bin/sh\n' > "$repo/packages/$1/build.sh"
  chmod +x "$repo/packages/$1/build.sh"
  g add -A
  g commit -q -m "$1 $2"
}

tests=0
failures=0
# expect WHAT WANTED [ARGS...]: due.sh, given ARGS, prints WANTED.
expect() {
  local what="$1" wanted="$2" got
  shift 2
  tests=$((tests + 1))
  if ! got="$("$due" --root "$repo" "$@" 2>&1)"; then
    failures=$((failures + 1))
    printf 'FAILED %s\n  due.sh failed: %s\n' "$what" "$got"
  elif [ "$got" != "$wanted" ]; then
    failures=$((failures + 1))
    printf 'FAILED %s\n  wanted: %s\n  got:    %s\n' "$what" "$wanted" "$got"
  else
    printf 'ok     %s\n' "$what"
  fi
}
# refuse WHAT MESSAGE [ARGS...]: due.sh, given ARGS, fails and says MESSAGE.
refuse() {
  local what="$1" message="$2" got
  shift 2
  tests=$((tests + 1))
  if got="$("$due" --root "$repo" "$@" 2>&1)"; then
    failures=$((failures + 1))
    printf 'FAILED %s\n  due.sh did not fail: %s\n' "$what" "$got"
  else
    case "$got" in
      *"$message"*) printf 'ok     %s\n' "$what" ;;
      *)
        failures=$((failures + 1))
        printf 'FAILED %s\n  wanted to be told: %s\n  got: %s\n' "$what" "$message" "$got"
        ;;
    esac
  fi
}

# edit FILE: a change to a file that is not a change of version, committed.
edit() {
  echo "# $tests" >> "$repo/$1"
  g add -A
  g commit -q -m "edit $1"
}
# next WHAT WANTED DAY: the tag of the next release, on that day, is WANTED.
next() {
  local got
  tests=$((tests + 1))
  got="$(RELEASE_DAY="$3" "$due" --root "$repo" --next-tag 2>&1)" || true
  if [ "$got" = "$2" ]; then
    printf 'ok     %s\n' "$1"
  else
    failures=$((failures + 1))
    printf 'FAILED %s\n  wanted: %s\n  got:    %s\n' "$1" "$2" "$got"
  fi
}

every="darwin-arm64 linux-arm64 linux-x8664"

git init -q -b main "$repo"
mkdir "$repo/scripts" "$repo/packages"
echo one > "$repo/scripts/shared"

expect "no commit and no package: nothing is due" ""
package alpha 1.0.0
package beta 0.2.0
package gamma 3.1.4-rc.1

expect "no release yet: every package is due" \
  "alpha 1.0.0 $every
beta 0.2.0 $every
gamma 3.1.4-rc.1 $every"
next "the first release of a day" release-20261229.1 20261229

g tag alpha@1.0.0
g tag v1.0.0
g tag release
g tag release-candidate
g tag release-2026-12-29
g tag release-20261229
g tag release-20261229.0
g tag release-20261229.1-rc
g tag xrelease-20261229.1
expect "tags that are not a release's are not taken for one" \
  "alpha 1.0.0 $every
beta 0.2.0 $every
gamma 3.1.4-rc.1 $every"
next "tags that are not a release's are not counted" release-20261229.1 20261229

g tag release-20261229.1
first="$(g rev-parse HEAD)"
expect "nothing changed since the release: nothing is due" ""
expect "nothing due, as JSON" '{"since":"release-20261229.1","packages":[],"builds":[]}' --json
next "the second release of a day" release-20261229.2 20261229
next "the first release of the next day" release-20261230.1 20261230

package beta 0.3.0
expect "a version is raised after the release: that package is due, alone" "beta 0.3.0 $every"

package delta 0.1.0
expect "a package is added after the release: it is due too" \
  "beta 0.3.0 $every
delta 0.1.0 $every"
added="$(g rev-parse HEAD)"

package gamma 3.1.4
package gamma 3.1.4-rc.1
expect "a version that was changed and changed back is not due" \
  "beta 0.3.0 $every
delta 0.1.0 $every"

edit packages/alpha/Opkgfile
edit packages/alpha/build.sh
edit packages/gamma/build.sh
edit scripts/shared
expect "an edit that is not of the version makes nothing due" \
  "beta 0.3.0 $every
delta 0.1.0 $every"
expect "what is due, as JSON" \
  '{"since":"release-20261229.1","packages":[{"name":"beta","version":"0.3.0","platforms":["darwin-arm64","linux-arm64","linux-x8664"]},{"name":"delta","version":"0.1.0","platforms":["darwin-arm64","linux-arm64","linux-x8664"]}],"builds":[{"name":"beta","version":"0.3.0","platform":"darwin-arm64"},{"name":"beta","version":"0.3.0","platform":"linux-arm64"},{"name":"beta","version":"0.3.0","platform":"linux-x8664"},{"name":"delta","version":"0.1.0","platform":"darwin-arm64"},{"name":"delta","version":"0.1.0","platform":"linux-arm64"},{"name":"delta","version":"0.1.0","platform":"linux-x8664"}]}' \
  --json

# the release that failed is run again: the same packages, and the same tag
expect "a release that left no tag is taken again, whole" \
  "beta 0.3.0 $every
delta 0.1.0 $every"
next "a release that left no tag gives its tag to the next" release-20261229.2 20261229

g tag release-20261229.2
expect "the second release is tagged: nothing is due" ""
package alpha 1.1.0
expect "two releases: what is due is what changed since the newer" "alpha 1.1.0 $every"

# a release whose number has two digits
g tag release-20261229.10
package beta 0.4.0
expect "the tenth release of a day is newer than the second" "beta 0.4.0 $every"
next "the release after the tenth" release-20261229.11 20261229
g tag release-20261230.1
package gamma 4.0.0
expect "a release of a later day is newer than any of the day before" "gamma 4.0.0 $every"

# a release made from another branch says nothing of this one
g checkout -q -b side "$first"
package alpha 2.0.0
g tag release-20270101.1
g checkout -q main
expect "a release this history does not have is not its last" "gamma 4.0.0 $every"
next "a release this history does not have still has its number" release-20270101.2 20270101

echo "linux-x8664  # only there" > "$repo/packages/delta/platforms"
package delta 0.1.1
expect "a package is built for the platforms it names" \
  "delta 0.1.1 linux-x8664
gamma 4.0.0 $every"

expect "every package, whatever is released" \
  "alpha 1.1.0 $every
beta 0.4.0 $every
delta 0.1.1 linux-x8664
gamma 4.0.0 $every" --all

expect "changed since a commit: the packages whose directories are not as they were" \
  "alpha 1.1.0 $every
beta 0.4.0 $every
delta 0.1.1 linux-x8664
gamma 4.0.0 $every" --changed "$added"
package beta 0.5.0
expect "changed since the commit before: the one package" "beta 0.5.0 $every" --changed HEAD~1
expect "changed since the newest commit: nothing" "" --changed HEAD
edit packages/gamma/build.sh
expect "changed since a commit: an edit that is not of the version counts" "gamma 4.0.0 $every" --changed HEAD~1
edit scripts/shared
expect "changed since a commit: every package, when what builds them all is" \
  "alpha 1.1.0 $every
beta 0.5.0 $every
delta 0.1.1 linux-x8664
gamma 4.0.0 $every" --changed HEAD~1
refuse "changed since a commit that is not there" "is not a commit" --changed 0000000000000000000000000000000000000000

sed -i.bak 's/^name = .*/name = "other"/' "$repo/packages/alpha/Opkgfile"
refuse "an Opkgfile with another name than its directory" "the Opkgfile's name is 'other'"
g checkout -q -- packages/alpha/Opkgfile

sed -i.bak 's/^version = .*/version = semver.Version(read("env:VERSION"))/' "$repo/packages/alpha/Opkgfile"
refuse "a version that is not written in the Opkgfile" "the Opkgfile needs one line like"
g checkout -q -- packages/alpha/Opkgfile

sed -i.bak 's/^version = .*/version = semver.Version("1.0")/' "$repo/packages/alpha/Opkgfile"
refuse "a version that is not a semantic version" "'1.0' is not a semantic version"
sed -i.bak 's/^version = .*/version = semver.Version("1.0.0+build")/' "$repo/packages/alpha/Opkgfile"
refuse "a version with build metadata" "is not a semantic version"
g checkout -q -- packages/alpha/Opkgfile

chmod -x "$repo/packages/gamma/build.sh"
refuse "a package with no build.sh to run" "has no build.sh that can be run"
chmod +x "$repo/packages/gamma/build.sh"

echo "plan9-mips" > "$repo/packages/gamma/platforms"
refuse "a platform that Orbital does not have" "'plan9-mips' is not a platform"
rm "$repo/packages/gamma/platforms"

refuse "an argument that is not one" "unknown argument" --nothing

echo "$tests tests, $failures failed"
[ "$failures" -eq 0 ]
