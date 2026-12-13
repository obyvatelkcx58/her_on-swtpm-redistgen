# Contributing to her_on-swtpm-redistgen

See:
- https://contributing.md/
- https://contributing.md/generator/
- https://agents.md/
- https://agents.md/#examples

## Purpose

This repository gives Linux hosts a software TPM 2.0: `swtpm20.service` runs
swtpm with the vTPM proxy of the kernel, and containers on the host take it as
their TPM through `/dev/swtpm20-tpm` and `/dev/swtpm20-tpmrm` (see
[README.md](README.md)).

It provides:
- the packages of each supported host, built into `out/dist` and attached to
  the releases: libtpms and swtpm of pinned upstream versions for Ubuntu 22.04,
  24.04 and 26.04, and `swtpm20-service`, the service, for those and for Fedora
  42 and later;
- the service on WSL too, where the kernel has no vTPM proxy (CUSE, else TCP).

It is used from a checkout, from the tarball of a release, or as a git
submodule of a repository that passes the make targets on ("As a git
submodule" in [README.md](README.md)).

Plans for the future: see "Next steps" in [README.md](README.md).

## Repository Scope

- `packaging/`: `swtpm-service`, the program of both services (installed as `swtpm20` and
  `swtpm12`, its name picks the TPM), the unit and settings of `swtpm20-service`, `deb/` with
  the maintainer script templates of both, `rpm/`, and `patches/`, the upstream fixes applied
  to libtpms and swtpm
- `obsolete/tpm12/`: `swtpm12-service`, the TPM 1.2 kept for old software: its unit,
  settings, `deb/control`, `rpm/` spec and tests; built and tested by the `*-tpm12` make
  targets only, never by the workflows (see its README)
- `scripts/`: the build in containers, the installation on a host, the host
  prerequisites, the tests in containers; `common.sh` pins the upstream versions
  and lists the targets
- `tests/`: bats tests of the scripts with stand-ins, `dist/` of the packages,
  `os/` run in the containers of `make test-os`, `host/` of an installed service
- `.github/workflows/`: `ci` (the tests, and the packages built and tested on
  the runner) and `release` (the tarball of a tag)
- `out/`: what `make build` writes, not tracked: `dist/` the packages with their
  `SHA256SUMS` (`dist/obsolete-tpm12` those of `make build-tpm12`), `build/` the
  upstream sources and logs
- Keep it generic: nothing of a particular user of this repository (company or
  product names, their hosts, paths or users) in the code, the packages or the
  docs, and no copyright headers. A repository that ships the service keeps
  what is its own (its pipelines, its hosts) to itself.

## Documentation Discovery

Before making changes, familiarize yourself with the project documentation:

1. First, search the repository root for `README.md` and any other `*.md` files.
2. Then search recursively for project documentation files, including `*.drawio`, `*.md`, `*.pdf`, `*.png`, and `*.txt`.
3. Exclude root-level files already covered by step 1.
4. Skip files whose names indicate that they document an external protocol, framework, library, or third-party solution rather than this repository.
5. Treat docs in the repository root, `./docs`, and `./.man` as whole-repository documentation.
6. Treat docs elsewhere as documentation for the directory where they live and its subdirectories.

## Documentation Maintenance

- Keep setup details, development commands and examples in [README.md](README.md).
- Do not duplicate README content here. Link to the README instead.
- Usage of the scripts lives in their header comment.
- Update documentation in the same change when behavior, configuration or expected usage changes.
- Diagrams in Markdown are mermaid.
- Say "target" for a directory of `out/dist` (`ubuntu-24.04`, `fedora`), "host" for the machine the packages go to, "mode" for how swtpm20 offers the TPM (`vtpm-proxy`, `cuse`, `socket`).

## Development Principles

- CHANGELOG.md file maintenance:
  - simple sentences describing the change without complex technical details (exception would be that there is no other better place to put certain info for other dev-team members).
  - increment patch/minor/major according to semver recommendation (except docs modification since it doesnt provide any functional change; same rule applies to any file which doesn't change the packages or the service from the functional perspective).
- The same TPM on every host: the same libtpms and swtpm where the distribution has older ones, the same links, modes and state directory everywhere.
- TPM 2.0 is the product; TPM 1.2 is obsolete: what serves both stays shared (the program, the maintainer scripts, the scripts with `--tpm12`), what is TPM 1.2 alone goes to `obsolete/tpm12`, and nothing of it runs in the workflows. A change of the shared program needs `make test-tpm12` (and `make build-tpm12`, `make test-dist-tpm12`) too.
- Upstream sources stay as upstream tagged them: fixes come as upstream commits in `packaging/patches/<name>/`, dropped with the version that has them.
- Do not over-complicate the things. Take simplicity as prio and do not produce code which will be not used at all (KISS principle).
- Wherever you find similar code please try to re-use it instead of duplicating the same functionality (DRY principle): the helpers of `scripts/common.sh` first.
- Follow DRY, KISS, YAGNI, and SOLID where they apply, with judgment.
- Prefer existing repository patterns and helper APIs over new abstractions.
- Keep changes focused and avoid unrelated refactors.
- Preserve backward compatibility where possible.
- Always run relevant tests before finishing.
- Comments only in critical paths, key files and important scripts, where another developer could not easily infer the intent.

## Dev environment tips

- The Makefile streamlines the repetitive work (build, install, test); `make help` lists the targets.
- Ubuntu 22.04+ and Fedora 42+ are supported hosts, on WSL 2 too; `make prereq` installs what is missing, and the targets install their own part when it is missing. The builds need docker or podman.
- Once per clone: `make pre-commit-install` (the hooks of `.pre-commit-config.yaml`).

## Testing instructions

- See "Tests" in [README.md](README.md): `make test` before a pull request; `make build`, `make test-dist` and `make test-os` after a change of `packaging/` or of the build; `make test-host` after `make install`.
- A script change comes with its bats test in `tests/`, with stand-ins (`tests/test_helper.bash`) where it would need root, containers or the kernel. What needs them is covered by `tests/os` (`make test-os`) and `tests/host` (`make test-host`).
- WSL and SELinux cannot be tested in the workflows: say so in the pull request when you change what they depend on.

## Coding Guidelines

- Shell: bash with `set -euo pipefail`, clean under shellcheck (`make lint`); the maintainer scripts of the deb are POSIX sh.
- Settings of the scripts are environment variables (`SWTPM_*`), listed in the header comment of each script; those of the service in `/etc/default/swtpm20`.
- The versions of libtpms and swtpm, the targets and the Fedora releases live in `scripts/common.sh` only.

## Versioning and Changelog

The repository version lives in [version](version) (semver, e.g. `1.0.0` or
`1.1.0-rc.1`). Every change bumps it following semver, the patch number when
nothing breaks, and gets an entry in [CHANGELOG.md](CHANGELOG.md) under a new
section for that version when it is worth noting. It is the version of
`swtpm20-service` (`1.1.0~rc.1` for a pre-release); libtpms and swtpm keep
their upstream versions with `+redist<REDIST_BUILD>`, bumped in
`scripts/common.sh` when their build changes. A release is the tag
`v<version>` (see "Releases" in [README.md](README.md)).

[Unreleased] section is disallowed.

## Validation

`make build` rebuilds `swtpm20-service` in a minute or two; the first time, with
`REBUILD=1`, or a new upstream version, libtpms and swtpm take about 4 minutes
per Ubuntu target with their test suites. Run `make test`, `make test-dist` and
`make test-os` before pushing a change of the packages; for shell scripts
`make t` is enough.
