# shellcheck shell=bash
# What the scripts here and each package's build.sh share. It is sourced, not
# run, and is written for the bash that macOS has: 3.2.

# The platforms Orbital has. A package is built for all of them unless its
# directory has a `platforms` file that names fewer.
# shellcheck disable=SC2034
PLATFORMS="darwin-arm64 linux-arm64 linux-x8664"

# The Rust that packages built from source are built with: one version, so
# that the same commit is the same build tomorrow. RUST_TOOLCHAIN in the
# environment overrides it.
RUST_TOOLCHAIN="${RUST_TOOLCHAIN:-1.99.1}"

die() {
  echo "error: $*" >&2
  exit 1
}

# opkgfile_name FILE: the package's name, as the Opkgfile says it.
opkgfile_name() {
  sed -n 's/^name = "\(.*\)"$/\1/p' "$1"
}

# opkgfile_version FILE: the package's version, as the Opkgfile says it. The
# line is read as text, so it has to be written this way and no other:
#
#   version = semver.Version("1.2.3")
opkgfile_version() {
  sed -n 's/^version = semver\.Version("\(.*\)")$/\1/p' "$1"
}

# fetch_verified URL SUMS OUT: download URL to OUT, and stop unless its
# SHA-256 is the one SUMS has for the file the URL names. SUMS is what
# `shasum -a 256` prints: a digest, two spaces, and a name.
fetch_verified() {
  local url="$1" sums="$2" out="$3" file sum
  file="${url##*/}"
  sum="$(awk -v file="$file" '$2 == file { print $1 }' "$sums")"
  case "$sum" in
    *[!0-9a-f]* | "") die "$sums has no SHA-256 for $file" ;;
  esac
  [ "${#sum}" -eq 64 ] || die "$sums has no SHA-256 for $file"
  curl -fsSL --retry 3 -o "$out" "$url"
  echo "$sum  $out" | shasum -a 256 -c - >&2
}

# checkout URL COMMIT DIR: the tree of one commit of a git repository, in DIR.
# The commit is named by its whole hash, which is what pins the source.
checkout() {
  local url="$1" commit="$2" dir="$3"
  [ "${#commit}" -eq 40 ] || die "$commit is not a whole commit hash"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" fetch -q --depth 1 "$url" "$commit"
  git -C "$dir" -c advice.detachedHead=false checkout -q FETCH_HEAD
  [ "$(git -C "$dir" rev-parse HEAD)" = "$commit" ] || die "$url: what was fetched is not $commit"
}

# rust_target OS ARCH: the Rust target a platform is built for. On Linux it
# is musl, so that the program is linked statically and asks nothing of the
# C library of the machine it runs on.
rust_target() {
  case "$1-$2" in
    darwin-arm64) echo aarch64-apple-darwin ;;
    linux-arm64) echo aarch64-unknown-linux-musl ;;
    linux-x8664) echo x86_64-unknown-linux-musl ;;
    *) die "no Rust target for $1-$2" ;;
  esac
}

# native OS ARCH: stop unless this machine is that platform. What is built
# from source, or has to be run to be packaged, is built where it runs.
native() {
  local os arch
  case "$(uname -s)" in
    Darwin) os=darwin ;;
    Linux) os=linux ;;
    *) os=unknown ;;
  esac
  case "$(uname -m)" in
    arm64 | aarch64) arch=arm64 ;;
    x86_64 | amd64) arch=x8664 ;;
    *) arch=unknown ;;
  esac
  [ "$os-$arch" = "$1-$2" ] || die "this is built for $1-$2 on a $1-$2 machine: this one is $os-$arch"
}

# cargo_build DIR TARGET [ARGS...]: build the crate in DIR for TARGET, in
# release, with the dependencies its Cargo.lock names and the pinned Rust.
# The toolchain and the target are installed with rustup if they are missing.
cargo_build() {
  local dir="$1" target="$2"
  shift 2
  if ! rustup target list --toolchain "$RUST_TOOLCHAIN" --installed 2>/dev/null | grep -qx "$target"; then
    rustup toolchain install "$RUST_TOOLCHAIN" --profile minimal --no-self-update --target "$target" >&2
  fi
  (cd "$dir" && cargo "+$RUST_TOOLCHAIN" build --release --locked --target "$target" "$@")
}
