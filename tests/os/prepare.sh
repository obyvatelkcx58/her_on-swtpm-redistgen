#!/usr/bin/env bash
# Runs in an unprivileged container of test-os.sh with the repository in /src:
# installs the packages of out/dist with install.sh and its options (--tpm12),
# as on a host. The tests run afterwards in a container of the result, which may
# see the /dev of the host: the scripts of the packages (systemd-tmpfiles among
# them) never do.
set -euo pipefail

# systemd-analyze of the tests: the packages of Ubuntu depend on systemd,
# Fedora's container has none.
if command -v dnf >/dev/null; then
    dnf install -y -q --setopt=install_weak_deps=False systemd >/dev/null
fi
/src/scripts/install.sh "$@"
# swtpm_bios of the tests: the service only recommends swtpm-tools, which dnf
# leaves out when it would have to upgrade installed packages for it (gnutls of
# an image older than the updates of its release).
if command -v dnf >/dev/null && ! command -v swtpm_bios >/dev/null; then
    dnf install -y -q --setopt=install_weak_deps=False swtpm-tools >/dev/null
fi
