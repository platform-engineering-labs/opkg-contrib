#!/usr/bin/env bash
# Which packages are to be built.
#
#   scripts/due.sh                    the packages that are due a release
#   scripts/due.sh --changed BASE     the packages changed since the commit BASE
#   scripts/due.sh --all              every package
#   scripts/due.sh --next-tag         the tag the next release is given
#
# A package is a directory of packages/ with an Opkgfile.
#
# A release is one run of the Release workflow. It publishes every package
# that is due and then tags the commit it was made from: release-20261229.1,
# the day in UTC and which release of that day it is. The last release is the
# newest such tag among those the checked out commit comes after.
#
# A package is due a release when the version its Opkgfile says is not the
# version its Opkgfile said at the last release, or it was not there then.
# Before the first release every package is due. Nothing else makes one due:
# a change to how a package is built that leaves its version as it was does
# not.
#
# A package is changed since BASE when anything in its directory is, and every
# package is when scripts/ or .github/workflows/ are, since those build them
# all. That is what a pull request builds.
#
# Every package is checked first, whether it is selected or not: its Opkgfile
# has the name of its directory and a version written as
# `version = semver.Version("1.2.3")`, it has a build.sh that can be run, and
# its platforms are ones Orbital has. Nothing is selected if any check fails.
#
# What is printed is a line for each package selected: its name, its version,
# and the platforms it is built for. With --json it is one line of JSON, for a
# workflow's matrix, with the last release where that is what was asked:
#
#   {"since":"release-20261229.1",
#    "packages":[{"name":…,"version":…,"platforms":[…]}],
#    "builds":[{"name":…,"version":…,"platform":…}]}
#
# --root DIR reads another checkout than the one this script is in.
# RELEASE_DAY in the environment, as 20261229, is the day --next-tag takes it
# to be.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$here/lib.sh"

root="$(dirname "$here")"
mode=due
base=""
json=""

while [ $# -gt 0 ]; do
  case "$1" in
    --root) [ $# -ge 2 ] || die "--root requires a directory"; root="$2"; shift ;;
    --all) mode=all ;;
    --changed) [ $# -ge 2 ] || die "--changed requires a commit"; mode=changed; base="$2"; shift ;;
    --next-tag) mode=next-tag ;;
    --json) json=1 ;;
    -h | --help) sed -n '2,/^set -euo/p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done

[ -d "$root/packages" ] || die "$root has no packages directory"

# release_tags [ARGS...]: the tags of releases, the oldest first. A release's
# tag is release-, eight digits, a dot and a number, and no other tag is one.
release_tags() {
  git -C "$root" tag --list 'release-*' "$@" \
    | grep -E '^release-[0-9]{8}\.[1-9][0-9]*$' \
    | sort -t . -k 1,1 -k 2,2n || true
}

if [ "$mode" = next-tag ]; then
  day="${RELEASE_DAY:-$(date -u +%Y%m%d)}"
  [[ "$day" =~ ^[0-9]{8}$ ]] || die "RELEASE_DAY is a day like 20261229, not '$day'"
  # one more than the day's last, wherever in the history that one is
  last="$(release_tags | grep -F "release-$day." | tail -n 1)" || true
  echo "release-$day.$((${last##*.} + 1))"
  exit 0
fi

# a version as Orbital takes it: semantic, with no build metadata
semver='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(\.(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*)?$'

# platforms_of NAME: the platforms a package is built for, on one line.
platforms_of() {
  if [ -f "$root/packages/$1/platforms" ]; then
    sed -e 's/#.*$//' "$root/packages/$1/platforms" | xargs
  else
    echo "$PLATFORMS"
  fi
}

# Every package, checked.
names=""
failed=""
problem() {
  echo "error: packages/$1: $2" >&2
  failed=1
}
for dir in "$root"/packages/*/; do
  [ -d "$dir" ] || continue
  name="$(basename "$dir")"
  names="$names $name"
  [[ "$name" =~ ^[a-z0-9][a-z0-9-]*$ ]] || problem "$name" "a package's name is lowercase letters, digits and -"
  if [ ! -f "$dir/Opkgfile" ]; then
    problem "$name" "has no Opkgfile"
    continue
  fi
  said="$(opkgfile_name "$dir/Opkgfile")"
  [ "$said" = "$name" ] || problem "$name" "the Opkgfile's name is '$said', not the directory's"
  version="$(opkgfile_version "$dir/Opkgfile")"
  if [ "$(printf '%s\n' "$version" | grep -c .)" -ne 1 ]; then
    problem "$name" "the Opkgfile needs one line like: version = semver.Version(\"1.2.3\")"
  elif ! [[ "$version" =~ $semver ]]; then
    problem "$name" "'$version' is not a semantic version"
  fi
  [ -x "$dir/build.sh" ] || problem "$name" "has no build.sh that can be run"
  platforms="$(platforms_of "$name")"
  [ -n "$platforms" ] || problem "$name" "its platforms file names no platform"
  for platform in $platforms; do
    case " $PLATFORMS " in
      *" $platform "*) ;;
      *) problem "$name" "'$platform' is not a platform: $PLATFORMS" ;;
    esac
  done
done
[ -z "$failed" ] || exit 1

everything=""
since=""
case "$mode" in
  changed)
    since="$(git -C "$root" merge-base "$base" HEAD)" || die "--changed: $base is not a commit this history has"
    if ! git -C "$root" diff --quiet "$since" HEAD -- scripts .github/workflows; then
      everything=1
    fi
    ;;
  due)
    # the last release: none, before there is a commit or a release
    if git -C "$root" rev-parse -q --verify HEAD > /dev/null; then
      since="$(release_tags --merged HEAD | tail -n 1)"
    fi
    ;;
esac

# released NAME: the version the package's Opkgfile said at the last release,
# or nothing if it was not there.
released() {
  git -C "$root" show "$since:packages/$1/Opkgfile" 2> /dev/null | opkgfile_version /dev/stdin
}

# selected NAME VERSION: whether the package is one of those asked for.
selected() {
  case "$mode" in
    all) return 0 ;;
    changed)
      [ -z "$everything" ] || return 0
      ! git -C "$root" diff --quiet "$since" HEAD -- "packages/$1"
      ;;
    due)
      [ -n "$since" ] || return 0
      [ "$(released "$1")" != "$2" ]
      ;;
  esac
}

packages=""
builds=""
for name in $names; do
  version="$(opkgfile_version "$root/packages/$name/Opkgfile")"
  selected "$name" "$version" || continue
  platforms="$(platforms_of "$name")"
  if [ -z "$json" ]; then
    echo "$name $version $platforms"
    continue
  fi
  list=""
  for platform in $platforms; do
    list="$list${list:+,}\"$platform\""
    builds="$builds${builds:+,}{\"name\":\"$name\",\"version\":\"$version\",\"platform\":\"$platform\"}"
  done
  packages="$packages${packages:+,}{\"name\":\"$name\",\"version\":\"$version\",\"platforms\":[$list]}"
done
if [ -n "$json" ]; then
  last=""
  [ "$mode" != due ] || last="\"since\":\"$since\","
  echo "{$last\"packages\":[$packages],\"builds\":[$builds]}"
fi
