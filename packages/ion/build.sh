#!/usr/bin/env bash
# What goes into the ion package: build.sh OS ARCH DIST WORK, with VERSION in
# the environment. scripts/package.sh runs it.
#
# Ion's authors release no programs, so it is built here, from one commit of
# its master branch, with the dependencies its Cargo.lock names. On Linux it
# is linked statically with musl, which needs musl-gcc: one of Ion's
# dependencies is written in C.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/lib.sh
. "$here/../../scripts/lib.sh"

# The commit of https://gitlab.redox-os.org/redox-os/ion that is built. It
# is fetched from Redox's mirror of it at GitHub: their own GitLab refuses
# what GitHub's runners ask of it. Which commit it is is checked whichever it
# comes from, since a commit is named by what is in it.
COMMIT=18a62a16329a59a4a12a542f4211eb1ecad83a91
SOURCE=https://github.com/redox-os/ion.git

os="$1" arch="$2" dist="$3" work="$4"
native "$os" "$arch"
target="$(rust_target "$os" "$arch")"

src="$work/src"
checkout "$SOURCE" "$COMMIT" "$src"

# the version is Ion's own: see the Opkgfile
crate="$(sed -n 's/^version = "\(.*\)"$/\1/p' "$src/Cargo.toml" | head -n 1)"
[ "$VERSION" = "$crate" ] || die "$COMMIT is Ion $crate: the Opkgfile's version is to be $crate, not $VERSION"

# what `ion --version` says it was built from
echo "$COMMIT" > "$src/git_revision.txt"
cargo_build "$src" "$target"

mkdir -p "$dist/bin" "$dist/share/licenses/ion"
install -m 755 "$src/target/$target/release/ion" "$dist/bin/ion"
install -m 644 "$src/LICENSE" "$dist/share/licenses/ion/LICENSE"

"$dist/bin/ion" --version | grep -q "^rev $COMMIT\$" || die "the program is not Ion at $COMMIT"
[ "$(echo 'echo it runs' | "$dist/bin/ion")" = "it runs" ] || die "the program does not run a command"
