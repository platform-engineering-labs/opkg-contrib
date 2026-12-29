#!/usr/bin/env bash
# Build one package for one platform.
#
#   scripts/package.sh NAME PLATFORM
#   scripts/package.sh xh linux-arm64
#
# The package's build.sh lays out what goes into it in dist/NAME/PLATFORM, as
# it is in a tree, and `ops opkg build` makes the package of that, in out/.
# It is not signed: `ops opkg sign` does that, where the publisher's key is.
#
# Needs `ops` on PATH, and whatever the package's build.sh needs.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$here/lib.sh"
root="$(dirname "$here")"

[ $# -eq 2 ] || die "usage: scripts/package.sh NAME PLATFORM"
name="$1"
platform="$2"
package="$root/packages/$name"
[ -f "$package/Opkgfile" ] || die "there is no package $name"
case " $PLATFORMS " in
  *" $platform "*) ;;
  *) die "'$platform' is not a platform: $PLATFORMS" ;;
esac
os="${platform%-*}"
arch="${platform#*-}"

VERSION="$(opkgfile_version "$package/Opkgfile")"
[ -n "$VERSION" ] || die "packages/$name/Opkgfile has no version: see scripts/due.sh"
export VERSION

dist="$root/dist/$name/$platform"
work="$root/work/$name/$platform"
out="$root/out"
rm -rf "$dist" "$work"
mkdir -p "$dist" "$work" "$out"
# an earlier build of the same package is not left beside this one
find "$out" -maxdepth 1 -name "$name@${VERSION}_*-$platform.opkg" -exec rm -f {} +

"$package/build.sh" "$os" "$arch" "$dist" "$work"

ops opkg build "$package/Opkgfile" --os "$os" --arch "$arch" --target-path "$dist" --output-path "$out"

archive="$(find "$out" -maxdepth 1 -name "$name@${VERSION}_*-$platform.opkg")"
[ -f "$archive" ] || die "ops did not build $name@$VERSION for $platform"
ops opkg info "$archive"
ops opkg contents "$archive"
