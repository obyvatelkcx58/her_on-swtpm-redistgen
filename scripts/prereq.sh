#!/usr/bin/env bash
# Installs what is missing on this host with apt-get (Ubuntu, WSL) or dnf
# (Fedora), with sudo unless root, and checks the kernel for swtpm20. Nothing
# is installed when all is there.
#
# Usage: prereq.sh [build|test|install|all]
#   build    make build and make test-os: git, and podman unless docker or
#            podman is there
#   test     make test and make test-dist: shellcheck, python3, dpkg-deb and
#            rpm (each looks into the packages of the other distribution)
#   install  make install: the vTPM proxy of the kernel, from
#            linux-modules-extra of the running kernel on Ubuntu kernels that
#            keep it there; on WSL, whose kernel has none, CUSE; systemd
#   all      everything (default), with pre-commit for work on the repository
set -euo pipefail

# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

what=${1:-all}
case "$what" in
    build | test | install | all) ;;
    *)
        echo "Usage: ${0##*/} [build|test|install|all]" >&2
        exit 2
        ;;
esac

# Succeeds when the group asked for is all or one of the arguments.
want() {
    local group

    for group in all "$@"; do
        [[ $what == "$group" ]] && return 0
    done
    return 1
}

if command -v apt-get >/dev/null; then
    manager=apt
elif command -v dnf >/dev/null; then
    manager=dnf
else
    die "neither apt-get nor dnf: install the packages of README.md by hand"
fi

missing=()
notes=()
# need <command> <apt package> <dnf package>
need() {
    command -v "$1" >/dev/null && return 0
    if [[ $manager == apt ]]; then missing+=("$2"); else missing+=("$3"); fi
}

if want build; then
    need git git git
    if ! command -v docker >/dev/null && ! command -v podman >/dev/null; then
        missing+=(podman)
    elif ! container_engine >/dev/null; then
        notes+=("docker does not answer: sudo usermod -aG docker \"\$USER\", then log in again; or install podman")
    fi
fi
if want test; then
    need git git git
    need shellcheck shellcheck ShellCheck
    need python3 python3 python3
    need dpkg-deb dpkg dpkg
    need rpm rpm rpm
fi
if want install; then
    release=$(uname -r)
    dev=${SWTPM_DEV_DIR:-/dev}
    if [[ -e $dev/vtpmx ]] || modinfo tpm_vtpm_proxy >/dev/null 2>&1; then
        notes+=("vTPM proxy: tpm_vtpm_proxy of the kernel $release")
    elif [[ $release == *microsoft* ]]; then
        if [[ -e $dev/cuse ]] || modinfo cuse >/dev/null 2>&1; then
            notes+=("vTPM proxy: none, the WSL kernel $release has no tpm_vtpm_proxy; swtpm20 uses CUSE: /dev/swtpm20-tpm and /dev/swtpm20-tpmrm point to /dev/swtpm20-cuse")
        else
            notes+=("vTPM proxy: none, the WSL kernel $release has no tpm_vtpm_proxy and no cuse either: swtpm20 offers the TPM on TCP only, 127.0.0.1:2321")
        fi
    elif [[ $manager == apt ]] && apt-cache show "linux-modules-extra-$release" >/dev/null 2>&1; then
        missing+=("linux-modules-extra-$release")
    else
        notes+=("vTPM proxy: no tpm_vtpm_proxy for the kernel $release: swtpm20 uses CUSE or TCP (see README.md)")
    fi
    if [[ ! -d /run/systemd/system ]]; then
        if [[ $release == *microsoft* ]]; then
            notes+=("systemd does not run: [boot] systemd=true in /etc/wsl.conf, then wsl --shutdown in Windows, for swtpm20.service")
        else
            notes+=("systemd does not run: swtpm20.service will not start (a container?)")
        fi
    fi
fi
if want all; then
    need pre-commit pre-commit pre-commit
fi

if ((${#missing[@]})); then
    mapfile -t missing < <(printf '%s\n' "${missing[@]}" | LC_ALL=C sort -u)
    echo "Installing: ${missing[*]}"
    if [[ $manager == apt ]]; then
        as_root apt-get update -qq
        as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${missing[@]}"
    else
        as_root dnf install -y -q "${missing[@]}"
    fi
fi
for note in "${notes[@]}"; do
    echo "Note: $note"
done
