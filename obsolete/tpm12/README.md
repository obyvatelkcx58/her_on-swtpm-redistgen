# TPM 1.2 (obsolete)

A TPM 1.2 for hosts that still need one, kept apart from the TPM 2.0 of the
repository: hardware moved to TPM 2.0 around 2016, and services that provision
devices by their TPM take TPM 2.0 only.

It is the same as the TPM 2.0 of the [README](../../README.md), but:

| | TPM 2.0 | TPM 1.2 (here) |
| --- | --- | --- |
| Package, service | `swtpm20-service`, `swtpm20.service` | `swtpm12-service`, `swtpm12.service` |
| Program | `/usr/libexec/swtpm20/swtpm20` | `/usr/libexec/swtpm12/swtpm12`: the same program, its name picks the TPM |
| Devices | `/dev/swtpm20-tpm`, `/dev/swtpm20-tpmrm` | `/dev/swtpm12-tpm` only: the resource manager of the kernel is TPM 2.0 only |
| Control channel, socket mode | `127.0.0.1:2322`, `:2321` | `127.0.0.1:2323`, `:2324` |
| Settings, state | `/etc/default/swtpm20`, `/var/lib/swtpm/swtpm20` | `/etc/default/swtpm12`, `/var/lib/swtpm/swtpm12` (`tpm-00.permall`) |
| Packages | `out/dist/<target>` | `out/dist/obsolete-tpm12/<target>`, on libtpms and swtpm of `out/dist/<target>` |
| make | `build`, `install`, `test`, `test-dist`, `test-os`, `test-host` | `build-tpm12`, `install-tpm12`, `test-tpm12`, `test-dist-tpm12`, `test-os-tpm12`, `test-host-tpm12` |
| Workflows, releases | `ci`, `release` | none |

The modes (vtpm-proxy, cuse, socket) are those of TPM 2.0. Both services can run
on one host.

```bash
make build-tpm12        # swtpm12-service of each target (make build first for libtpms and swtpm)
make install-tpm12      # libtpms, swtpm and swtpm12-service on this host (sudo)
make test-tpm12         # with stand-ins
make test-dist-tpm12    # out/dist/obsolete-tpm12
make test-os-tpm12      # in Ubuntu and Fedora containers, as make test-os
```

In containers:

```yaml
    devices:
      - "/dev/swtpm12-tpm:/dev/tpm0"
```

TPM 1.2 software talks to `/dev/tpm0` directly or through tcsd of trousers,
which no longer develops.

## Layout

```text
swtpm12.service, swtpm12.default       the unit and settings of swtpm12-service
deb/control, rpm/swtpm12-service.spec  its packages; the program and the deb maintainer
                                       scripts are those of packaging/
tests/                                 swtpm12.bats, scripts.bats (make test-tpm12), dist.bats
                                       (make test-dist-tpm12), os.bats (make test-os-tpm12),
                                       host.bats (make test-host-tpm12)
```
