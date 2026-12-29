#!/usr/bin/env bash
# What goes into the xh package: build.sh OS ARCH DIST WORK, with VERSION in
# the environment. scripts/package.sh runs it.
#
# xh's authors release it for all three platforms, statically linked on
# Linux, so the program is theirs: the archive of the release is downloaded,
# checked against sources.sha256, and laid out as it is in a tree.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$here/../../scripts/lib.sh"

os="$1" arch="$2" dist="$3" work="$4"
target="$(rust_target "$os" "$arch")"
release="xh-v$VERSION-$target"

fetch_verified "https://github.com/ducaale/xh/releases/download/v$VERSION/$release.tar.gz" \
  "$here/sources.sha256" "$work/$release.tar.gz"
tar -xzf "$work/$release.tar.gz" -C "$work"
src="$work/$release"

mkdir -p "$dist/bin" "$dist/share/man/man1" "$dist/share/licenses/xh" \
  "$dist/share/bash-completion/completions" "$dist/share/zsh/site-functions" \
  "$dist/share/fish/vendor_completions.d"
install -m 755 "$src/xh" "$dist/bin/xh"
# run as xhs, xh takes a URL without a scheme to be https
ln -s xh "$dist/bin/xhs"
install -m 644 "$src/doc/xh.1" "$dist/share/man/man1/xh.1"
install -m 644 "$src/completions/xh.bash" "$dist/share/bash-completion/completions/xh"
install -m 644 "$src/completions/_xh" "$dist/share/zsh/site-functions/_xh"
install -m 644 "$src/completions/xh.fish" "$dist/share/fish/vendor_completions.d/xh.fish"
install -m 644 "$src/LICENSE" "$dist/share/licenses/xh/LICENSE"
