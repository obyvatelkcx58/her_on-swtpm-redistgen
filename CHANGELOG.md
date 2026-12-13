# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-13

The first release.

### Added

- Packages for Ubuntu 22.04, 24.04 and 26.04 LTS (and derivatives such as Linux Mint): libtpms and swtpm 0.10.2 built from the upstream tags, with CUSE, as `0.10.2+redist1`, and `swtpm20-service`.
- Fedora 42 and later: `swtpm20-service` as a noarch rpm, on top of Fedora's libtpms and swtpm.
- `swtpm20-service`: `swtpm20.service` with stable links to its TPM, `/dev/swtpm20-tpm` and `/dev/swtpm20-tpmrm`, whatever number the kernel gives it, started before docker. The TPM state lives in `/var/lib/swtpm/swtpm20` and stays when the package goes.
- Hosts without the vTPM proxy of the kernel: swtpm20 falls back to a CUSE device (WSL with Ubuntu), else to TCP on `127.0.0.1:2321`; `SWTPM_MODE` in `/etc/default/swtpm20` picks one.
- `make prereq` installs what the host misses, `linux-modules-extra` of the running kernel when it keeps the vTPM proxy there, and says what WSL offers; the other targets install their own part.
- `make build` builds the packages in containers of each distribution (docker or podman), `make install` and `make uninstall` on the host; `TARGETS` picks the targets of `make build`, `make test-dist` and `make test-os`.
- `make test`, `make test-dist` (the packages of `out/dist`), `make test-os` (the packages in Ubuntu and Fedora containers), `make test-host` (the service of the host), and the `ci` workflow running them, on the runner itself too.
- Releases: a tag `v<version>` attaches the packages of every target with their installer to a GitHub release, `swtpm-redist-<version>.tar.gz` (`make tarball`).
- TPM 1.2, obsolete and apart in `obsolete/tpm12`: `swtpm12-service` with `swtpm12.service` and `/dev/swtpm12-tpm`, the `*-tpm12` make targets and `out/dist/obsolete-tpm12`, in none of the workflows and releases.

[1.0.0]: https://github.com/obyvatelkcx58/her_on-swtpm-redistgen/releases/tag/v1.0.0
