# her_on-swtpm-redistgen

A software TPM 2.0 for Linux hosts, as packages: `swtpm20.service` runs
[swtpm](https://github.com/stefanberger/swtpm) with the vTPM proxy of the
kernel, and containers on the host, or any other software, take it as their TPM
through two links that stay the same on every host: `/dev/swtpm20-tpm` and
`/dev/swtpm20-tpmrm`.

`make build` builds the packages for it into `out/dist`, one directory per
target:

| Host | `out/dist/` | libtpms, swtpm | TPM of swtpm20 |
| --- | --- | --- | --- |
| Ubuntu 22.04, 24.04, 26.04 LTS and their derivatives (Linux Mint) | `ubuntu-22.04/`, `ubuntu-24.04/`, `ubuntu-26.04/`: `libtpms0`, `swtpm`, `swtpm-libs`, `swtpm-tools`, `swtpm20-service` | 0.10.2, built here from the upstream tags, with CUSE | vTPM proxy |
| Fedora 42 and later | `fedora/`: `swtpm20-service` (noarch) | Fedora's own, 0.10.x | vTPM proxy |
| WSL 2 with Ubuntu | as Ubuntu | as Ubuntu | CUSE: the WSL kernel has no vTPM proxy |
| WSL 2 with Fedora | as Fedora | Fedora's, without CUSE | TCP only |

Ubuntu 22.04 and 24.04 ship swtpm 0.6 and 0.7 with libtpms 0.9; the packages
here give every Ubuntu the same libtpms and swtpm. Fedora 42 and later ship
libtpms 0.10.2 and swtpm 0.10.1 or newer already, so Fedora gets
`swtpm20-service` only.

## Quick start

```bash
make prereq     # once: what this host misses (sudo); says what the kernel offers swtpm20
make build      # the packages of every target into out/dist, in containers (docker, else podman)
make install    # the packages of out/dist for this host (sudo), swtpm20.service starts
ls -l /dev/swtpm20-*
```

```text
lrwxrwxrwx 1 root root 9 Dec 13 12:30 /dev/swtpm20-tpm -> /dev/tpm1
lrwxrwxrwx 1 root root 11 Dec 13 12:30 /dev/swtpm20-tpmrm -> /dev/tpmrm1
```

`make uninstall` removes `swtpm20-service` and so the service; swtpm, libtpms
and the TPM state stay. Without a checkout, each
[release](https://github.com/obyvatelkcx58/her_on-swtpm-redistgen/releases)
has the packages of every target with their installer:

```bash
tar -xzf swtpm-redist-1.0.0.tar.gz
sudo swtpm-redist-1.0.0/scripts/install.sh    # --remove: as make uninstall
```

## As a git submodule

A repository that ships the service keeps this one as a git submodule and
passes its make targets on, with a Makefile like this one:

```make
# Every target is the target of the Makefile of the submodule her_on-swtpm-redistgen.
ENGINE := her_on-swtpm-redistgen

.DEFAULT_GOAL := help

Makefile: ;

$(ENGINE)/Makefile:
	git submodule update --init $(ENGINE)

%: | $(ENGINE)/Makefile
	@$(MAKE) --no-print-directory -C $(ENGINE) $@
```

Through it, `make build` builds into `her_on-swtpm-redistgen/out/dist` and
`make install` installs from there; variables such as `TARGETS` pass on. A new
version is a new commit of the submodule.

## In containers

docker resolves the links when a container starts, so the same mapping works
whether the host has a hardware TPM (`/dev/tpm0`, swtpm20 is then `tpm1`) or not:

```yaml
    devices:
      - "/dev/swtpm20-tpm:/dev/tpm0"
      - "/dev/swtpm20-tpmrm:/dev/tpmrm0"
```

`swtpm20.service` starts before `docker.service`, so containers started with
docker at boot find the links.

## The service

`swtpm20.service` runs `/usr/libexec/swtpm20/swtpm20`
([packaging/swtpm-service](packaging/swtpm-service)), which picks the mode of swtpm
(`SWTPM_MODE` in `/etc/default/swtpm20`, then `sudo systemctl restart swtpm20`).

### The three modes in plain words

swtpm is a program that pretends to be a TPM chip. The question is only how
the software that wants a TPM gets to talk to it:

- **vtpm-proxy: a fake chip the kernel believes is real.** The kernel module
  `tpm_vtpm_proxy` lets swtpm plug itself in as a TPM, so the kernel makes
  `/dev/tpm1` and `/dev/tpmrm1` for it, exactly as for the chip on a
  motherboard. Everything works as with that chip: tpm2-tools, software in a
  container, several programs at once (the kernel's resource manager, `tpmrm`,
  takes turns for them). The best mode, and the one every Ubuntu and Fedora
  machine gets.
- **cuse: a fake chip without the kernel's help.** When the kernel has no
  vTPM proxy (WSL), swtpm makes a device file by itself, `/dev/swtpm20-cuse`,
  through CUSE ("character device in user space"). Programs open it like
  `/dev/tpm0` and talk TPM to it. What is missing is the kernel's resource
  manager: fine for one program at a time; both links point to that one
  device.
- **socket: no device at all, the TPM over the network.** swtpm listens on
  `127.0.0.1:2321` and programs talk TPM to it over TCP, the way the TPM
  simulators do. Only software that can be told so finds it (tpm2-tss and
  tpm2-tools with `--tcti swtpm:port=2321`); anything that opens `/dev/tpm0`,
  a container given the device among them, does not. The last resort, for
  machines with neither vTPM proxy nor CUSE (Fedora on WSL).

`auto`, the default, takes the first that works, in this order:

| Mode | When (`auto`, the default) | The TPM |
| --- | --- | --- |
| `vtpm-proxy` | the kernel has the vTPM proxy (`tpm_vtpm_proxy`, loaded by the service) | `/dev/tpmN` and `/dev/tpmrmN` of the kernel, with its resource manager; the links point to them |
| `cuse` | no vTPM proxy, but CUSE in the kernel and in swtpm (WSL with Ubuntu) | `/dev/swtpm20-cuse`, a character device of swtpm itself without a resource manager: both links point to it |
| `socket` | neither | TCP on `127.0.0.1:2321`, for the TCTI `swtpm:port=2321` of tpm2-tss; no devices |

- The TPM state lives in `/var/lib/swtpm/swtpm20` (`tpm2-00.permall`); it stays
  when the package goes. Removing it gives the host a new TPM.
- The control channel of swtpm listens on `127.0.0.1:2322` (`swtpm_ioctl --tcp
  127.0.0.1:2322`); `SWTPM_CTRL_PORT=` turns it off. With CUSE the device is
  the control channel.
- `journalctl -u swtpm20` says which mode it took and why;
  `/run/swtpm20/ready` holds the mode and the devices.
- AppArmor (Ubuntu): the profile of the swtpm packages here allows the vTPM
  proxy, CUSE and `/var/lib/swtpm`, so it stays in enforce mode.
- SELinux (Fedora): swtpm started by the service runs unconfined
  (`unconfined_service_t`), the policy of swtpm covers libvirt only; not tried
  on an enforcing host yet.

### The vTPM proxy of the kernel: build it?

No, apart from WSL. Every kernel of Ubuntu and Fedora has it as a module
(`CONFIG_TCG_VTPM_PROXY=m`); only the package that carries it differs:

| Kernel | `tpm_vtpm_proxy` in |
| --- | --- |
| Ubuntu generic 7.0 (24.04 HWE, 26.04) | `linux-modules-<release>`, always installed |
| Ubuntu generic 5.15 (22.04), 6.8 (24.04) | `linux-modules-extra-<release>`: `make prereq` installs it |
| Ubuntu azure (Azure VMs, GitHub-hosted runners) | `linux-modules-<release>-azure` (7.0), `linux-modules-extra-<release>-azure` (6.8) |
| Fedora 42 and later | `kernel-modules-core`, always installed |
| WSL 2, Microsoft's kernel (6.6, 6.18) | not built: `CONFIG_TCG_VTPM_PROXY` is not set |

On WSL swtpm20 takes CUSE instead, no kernel work needed: the WSL kernel builds
`cuse` as a module (`CONFIG_CUSE=m`), which the WSL kernels with loadable
modules offer; not tried on a WSL host yet. A vTPM proxy on WSL needs a kernel of its own
(`kernel=` in `.wslconfig`) or the module built from Microsoft's sources of the
running kernel, whose `MODVERSIONS` need a full build of that kernel for each
WSL update; neither is done here (see [Next steps](#next-steps)). The service
needs systemd on WSL: `[boot] systemd=true` in `/etc/wsl.conf`, then
`wsl --shutdown` (`make prereq` says so when it is off).

## Build

```bash
make build                            # all targets, in containers (docker, else podman)
make build TARGETS="ubuntu-24.04 fedora"
make build REBUILD=1 NOCHECK=1        # libtpms and swtpm again, without their test suites
make tarball                          # out/swtpm-redist-<version>.tar.gz, as a release has it
```

- Each target builds in a container of its distribution (`ubuntu:22.04`, ...,
  `fedora:42`, the oldest Fedora for the noarch rpm).
- libtpms and swtpm come from the upstream tags pinned in
  [scripts/common.sh](scripts/common.sh), checked against their commits, with
  the upstream fixes of [packaging/patches](packaging/patches) (libtpms 0.10.2
  does not compile on Ubuntu 26.04 without one), and are packaged with their
  own `debian/` as `<version>+redist<REDIST_BUILD>`: newer than Ubuntu's of
  the same version. Three changes to it: swtpm with CUSE, its AppArmor profile
  allowing `/dev/cuse`, and `swtpm-tools` depending on `adduser`, which its
  postinst runs and minimal systems lack. They take about 4 minutes per target
  with their test suites, and are built only when `out/dist/<target>` does not
  have them yet: a new version of this repository rebuilds `swtpm20-service`
  alone.
- The packages land in `out/dist/<target>` with their `SHA256SUMS`, the logs
  and sources in `out/build`. git does not track `out/`: the releases carry the
  packages.

## Tests

```bash
make test        # lint, test-bats (stand-ins: no root, no containers)
make test-dist   # after make build: the packages of out/dist
make test-os     # after make build: out/dist installed in Ubuntu 22.04, 24.04, 26.04, Fedora 42 to 45 containers, swtpm20 run there
make test-host   # after make install: swtpm20.service of this host
```

`TARGETS` picks the targets of `make test-dist` and the images of
`make test-os` as it does for `make build`; `IMAGES` names the images instead.

`make test-os` installs the packages in an unprivileged container of each
image, then runs swtpm20 in a container of the result: in socket mode, and in
CUSE and vTPM proxy mode when the host has `/dev/cuse` and `/dev/vtpmx` and the
engine is docker. That second container runs privileged with the `/dev` of the
host, where swtpm makes its devices for the time of a test (links named
`swtpm20-test*`, apart from the service of the host); no package scripts run
there.

The workflow [ci](.github/workflows/ci.yml) runs `make test` and, on the runner
itself (Ubuntu with systemd, AppArmor and an Azure kernel), `make build`
without the test suites of libtpms and swtpm, `make test-dist`, `make test-os`,
`make install` and `make test-host`.

## Releases

A tag `v<version>`, the version of [version](version), runs the workflow
[release](.github/workflows/release.yml): `make test`, `make build` with the
test suites of libtpms and swtpm, `make test-dist` and `make tarball`, then a
GitHub release of `swtpm-redist-<version>.tar.gz` and its `SHA256SUMS`, with
the section of the version in [CHANGELOG.md](CHANGELOG.md) as its notes.

## TPM 1.2 (obsolete)

TPM 1.2 is obsolete: hardware moved to TPM 2.0 around 2016, and services that
provision devices by their TPM take TPM 2.0 only. For old software, a TPM 1.2
lives apart in [obsolete/tpm12](obsolete/tpm12/README.md): `swtpm12-service`
with `swtpm12.service` and `/dev/swtpm12-tpm`, on the same libtpms and swtpm,
built and tested by the `*-tpm12` targets only (`make build-tpm12`,
`make install-tpm12`, `make test-tpm12`, ...) into `out/dist/obsolete-tpm12`,
in none of the workflows and releases. It can run next to swtpm20.

## Layout

```text
packaging/       swtpm-service: the program of the services, installed as swtpm20 (TPM 2.0)
                 and swtpm12 (TPM 1.2); swtpm20-service: its unit and settings, deb/ (control,
                 maintainer script templates), rpm/ (spec); patches/ of upstream
obsolete/tpm12/  swtpm12-service, TPM 1.2: its unit, settings, deb/, rpm/, tests/; no workflow
scripts/         build.sh (+ build-in-container.sh), install.sh, prereq.sh, test-os.sh, common.sh
tests/           bats: the scripts with stand-ins; dist/ (out/dist), os/ (containers), host/
out/             what make build writes, not tracked: dist/ the packages, one directory per
                 target, obsolete-tpm12/ those of TPM 1.2; build/ the upstream sources, logs
```

## Next steps

- libtpms 0.10.3 and swtpm 0.10.3 once tagged: the `stable-0.10` branch of
  libtpms has fixes of CVE-2026-6726 and CVE-2026-6727 that 0.10.2 lacks.
  Bump [scripts/common.sh](scripts/common.sh), drop the patch, `make build
  REBUILD=1`.
- WSL: `make install` and `make test-host` on WSL with Ubuntu (CUSE) and with
  Fedora (TCP); the vTPM proxy module for the running WSL kernel, if CUSE turns
  out to be too far from a hardware TPM.
- Fedora: `make test-host` on a host with SELinux enforcing.
- arm64: the packages are amd64 only (`upstream_debs` of
  [scripts/common.sh](scripts/common.sh)).

## Contributing

The rules and the workflow of the repository live in
[CONTRIBUTING.md](CONTRIBUTING.md); AI agents read [AGENTS.md](AGENTS.md) as
well.

## Links

- [swtpm(8)](https://github.com/stefanberger/swtpm/blob/master/man/man8/swtpm.pod),
  [swtpm on mankier](https://www.mankier.com/8/swtpm)
- [libtpms](https://github.com/stefanberger/libtpms)
- [The vTPM proxy of the kernel](https://docs.kernel.org/security/tpm/tpm_vtpm_proxy.html)

## License

[Apache License 2.0](LICENSE)
