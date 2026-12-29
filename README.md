# opkg-contrib

Other people's software, packaged for [Orbital](https://github.com/platform-engineering-labs/orbitalv3)
and signed by `platform.engineering`, for Linux on x86-64 and arm64 and macOS on arm64.

| Package | What it is | Where the program comes from |
| --- | --- | --- |
| `xh` | [xh](https://github.com/ducaale/xh), the HTTP client | its authors' release, on every platform |
| `coreutils` | the [uutils coreutils](https://github.com/uutils/coreutils), the GNU coreutils in Rust | its authors' release on Linux; built here on macOS, which they release nothing for |
| `ion` | the [Ion shell](https://gitlab.redox-os.org/redox-os/ion), from Redox OS | built here, from one commit: Ion has no releases |

```sh
ops install xh coreutils ion
```

The packages are published to the `platform.engineering/pel` repository, which a tree made by
Orbital's setup script already has. For another tree:

```sh
ops repo add https://hub.platform.engineering/ops/platform.engineering/pel --channel stable
```

## What a package holds

Every package has its program in `bin/` and its licence in `share/licenses/<name>/`. A program
that is downloaded is checked against a SHA-256 kept here, and one that is built is built from a
commit named by its whole hash, with the dependencies its `Cargo.lock` names and a pinned Rust.
On Linux every program is linked statically with musl, so it asks nothing of the machine's C
library.

- **xh** has `bin/xh`, `bin/xhs` (xh, taking a URL to be `https`), its man page, and its
  completions for bash, zsh and fish.
- **coreutils** has one program, `bin/coreutils`, which is every utility (`coreutils ls`), and
  a link to it for each under its own name: `bin/ls`, `bin/cat`, `bin/cp`. **With the tree's
  `bin` ahead of the system's on your `PATH`, these are the `ls` and the `cp` that run,** in the
  place of the system's own. It has no man pages or completions: every utility has `--help`.
- **ion** has `bin/ion`. Its version is Ion's own, `1.0.0-alpha`: Ion has had no release since
  2017, and is built here from one commit of its master branch.

## How a release works

Each package's version is in its `Opkgfile`, and it is the version of the software it packages.
**A package is released when its version changes**, and only then.

A release is one run of the Release workflow (Actions -> Release -> Run workflow), started by
hand, from `main`. It publishes every package that is due, together, and tags the commit it was
made from: one release and one tag, whatever the number of packages.

1. `scripts/due.sh` finds the last release, which is the newest release tag that `main` has, and
   the packages that are due: those whose `Opkgfile` has another version than it had at that
   tag, and those that were not there then. Before the first release, that is every package.
2. Each one is built for each of its platforms, on a machine of that platform, and signed.
3. If every build succeeded, they are all published to the Orbital repository.
4. The commit is tagged, and a GitHub release of that tag is created that holds the packages and
   lists them.

A release's tag is `release-`, the day in UTC, and which release of that day it is:
`release-20261229.1`. It names a run and not a package, it sorts by when it was made, and no
other tag looks like one.

The tag says that everything up to it is released, so it is created last, and a release is all
or nothing:

- If any package fails to build for any of its platforms, nothing is published and nothing is
  tagged.
- A run that fails leaves no tag, so the next run takes the same packages again. If the failed
  run had already published some of them, those are published again: the same version with a
  later build time, which Orbital takes for the newer build of it. Nothing is lost and nothing
  is skipped.
- If the packages are published and the tag is pushed but the GitHub release cannot be created,
  the versions are released and will not be taken again: create the GitHub release by hand, from
  the run's artifacts.

With nothing due, the run succeeds and does nothing. With "dry run", which is the default,
everything due is built and signed and kept as the run's artifacts, and nothing is published,
tagged or released.

Only a change of version makes a package due. A change to how a package is built, or to the
commit it is built from, that leaves its version as it was is not released, by this run or a
later one, until the version changes.

What the workflow uses:

| | |
| --- | --- |
| secrets `OPS_PKG_CRT`, `OPS_PKG_KEY` | the publisher's signing certificate and key |
| variables `AWS_RELEASE_ROLE_ARN`, `AWS_RELEASE_REGION` | the role that may write to the repository, assumed through OIDC |

## Packaging a new version

Change the version in the package's `Opkgfile`, and what pins the source to it:

- **xh**: the SHA-256 of the version's three archives, in `packages/xh/sources.sha256`.
- **coreutils**: the SHA-256 of the version's two Linux musl archives, in
  `packages/coreutils/sources.sha256`, and the commit of the version's tag, in `build.sh`.
- **ion**: the commit, in `build.sh`. Ion's own version has to have changed too: while it stays
  `1.0.0-alpha`, a newer commit is no new version, and is not released.

CI builds the package for every platform when the change is proposed. Once it is on `main`, run
the Release workflow.

## Adding a package

A package is a directory of `packages/`, named as the package is:

- `Opkgfile`, which says what the package is. Its `name` is the directory's, its `publisher` is
  `platform.engineering`, and its version is written out, on a line like
  `version = semver.Version("1.2.3")`: `scripts/due.sh` reads that line. A version is a
  [semantic version](https://semver.org) without build metadata.
  - Its `originator` is who wrote the software: the upstream's own domain where it has one, as
    `uutils.github.io` and `redox-os.org`, and otherwise where it is published from, as
    `github.com/ducaale`. A domain is not made up for an upstream that has none.
- `build.sh`, which is run as `build.sh OS ARCH DIST WORK` with `VERSION` in the environment, and
  lays out in `DIST` what goes into the package, as it is in a tree: `DIST/bin/tool` becomes
  `bin/tool`. `WORK` is an empty directory for it to use. `scripts/lib.sh` has what the others
  use to download a file and check it, to check out a commit, and to build with Cargo.
- `platforms`, if the package is not for every platform: the ones it is for, one to a line.

Take the program from its authors' release when they release one for the platform, linked
statically on Linux, and build it when they do not. Put the licence of the software in
`share/licenses/<name>/`. Do not put a program in `bin/` under a name the system already uses,
unless taking that name is what the package is for, as it is for `coreutils`: and then say so
where the package is described.

A package that is added is due, since it was not there at the last release: the next run of the
Release workflow publishes it.

## Building locally

With `ops` on `PATH`:

```sh
scripts/package.sh xh linux-arm64     # out/xh@0.26.3_<build time>-linux-arm64.opkg, unsigned
ops opkg sign out/xh@*.opkg           # with the publisher's key, if the key store has it
```

`xh` can be packaged for any platform from any machine. `coreutils` and `ion` are packaged
on a machine of the platform, since the program is built or run there, and need `rustup`; on
Linux, `ion` also needs `musl-gcc` (the `musl-tools` package).

```sh
scripts/due.sh            # the packages that are due a release
scripts/check.sh          # every Opkgfile, evaluated by ops
scripts/test-due.sh       # the tests of due.sh
```

## License

What is in this repository, the scripts and the Opkgfiles, is under the Apache License 2.0: see
[LICENSE](LICENSE). Each package is under the licence of the software in it, which the package
carries: xh, the uutils coreutils and Ion are all under the MIT License.
