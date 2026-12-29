#!/usr/bin/env bash
# What goes into the coreutils package: build.sh OS ARCH DIST WORK,
# with VERSION in the environment. scripts/package.sh runs it.
#
# On Linux the program is the one uutils release, statically linked with
# musl: the archive of the release is downloaded and checked against
# sources.sha256. uutils release nothing for macOS, so there it is built from
# the commit of the release's tag, with the utilities of the `unix` feature,
# as uutils build it themselves.
#
# The package has the utilities under their own names:
#
#   bin/coreutils          the program: `coreutils ls`
#   bin/ls, bin/cat, ...   a link to it for each utility
#
# So where the tree's bin directory is ahead of the system's on PATH, these
# are the ls and the cat that run, in the place of the system's own.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$here/../../scripts/lib.sh"

# the commit that the tag $VERSION of uutils/coreutils names
COMMIT=07b76df463390fd56856725201ae52df5df0a063

os="$1" arch="$2" dist="$3" work="$4"
# the program is run below, to list its utilities
native "$os" "$arch"
target="$(rust_target "$os" "$arch")"

mkdir -p "$dist/bin" "$dist/share/licenses/coreutils"
case "$os" in
  linux)
    release="coreutils-$VERSION-$target"
    fetch_verified "https://github.com/uutils/coreutils/releases/download/$VERSION/$release.tar.gz" \
      "$here/sources.sha256" "$work/$release.tar.gz"
    tar -xzf "$work/$release.tar.gz" -C "$work"
    src="$work/$release"
    install -m 755 "$src/coreutils" "$dist/bin/coreutils"
    ;;
  darwin)
    src="$work/src"
    checkout https://github.com/uutils/coreutils.git "$COMMIT" "$src"
    grep -qx "version = \"$VERSION\"" "$src/Cargo.toml" || die "$COMMIT is not uutils coreutils $VERSION"
    cargo_build "$src" "$target" --features unix
    install -m 755 "$src/target/$target/release/coreutils" "$dist/bin/coreutils"
    ;;
esac
install -m 644 "$src/LICENSE" "$dist/share/licenses/coreutils/LICENSE"

"$dist/bin/coreutils" --version | grep -q "^coreutils $VERSION " || die "the program is not coreutils $VERSION"
"$dist/bin/coreutils" --list > "$work/utilities"
[ "$(grep -c . "$work/utilities")" -ge 90 ] || die "coreutils --list names too few utilities"
while read -r utility; do
  case "$utility" in
    "" | */* | .*) die "coreutils --list names '$utility'" ;;
  esac
  # the program is not a utility of its own name
  [ "$utility" != coreutils ] || die "coreutils --list names the program itself"
  ln -s coreutils "$dist/bin/$utility"
done < "$work/utilities"
