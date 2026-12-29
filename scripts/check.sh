#!/usr/bin/env bash
# Check every package's Opkgfile, without building what it packages.
#
#   scripts/check.sh
#
# scripts/due.sh checks what can be read from the files. Then `ops` evaluates
# each Opkgfile, by building it from an empty directory, and the name and the
# version it comes to must be the ones due.sh read: a release is decided by
# what due.sh reads, and made of what ops evaluates.
#
# Needs `ops` on PATH.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$here/lib.sh"
root="$(dirname "$here")"

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/empty"

failed=""
"$here/due.sh" --all > "$scratch/packages"
while read -r name version platforms; do
  for platform in $platforms; do
    out="$scratch/out/$name/$platform"
    mkdir -p "$out"
    if ! ops opkg build "$root/packages/$name/Opkgfile" --os "${platform%-*}" --arch "${platform#*-}" \
      --target-path "$scratch/empty" --output-path "$out" > /dev/null; then
      echo "error: packages/$name: ops cannot evaluate the Opkgfile for $platform" >&2
      failed=1
      continue
    fi
    if [ -z "$(find "$out" -name "$name@${version}_*-$platform.opkg")" ]; then
      echo "error: packages/$name: ops built $(ls "$out"), which is not $name@$version for $platform" >&2
      failed=1
    fi
  done
  [ -n "$failed" ] || echo "ok $name $version"
done < "$scratch/packages"
[ -z "$failed" ]
