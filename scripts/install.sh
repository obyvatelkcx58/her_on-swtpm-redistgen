#!/usr/bin/env bash
# Installs the packages of out/dist for this host with apt-get (Ubuntu 22.04,
# 24.04, 26.04 and their derivatives such as Linux Mint) or dnf (Fedora 42 and
# later), which start the service, then shows it. Root or sudo.
#   TPM 2.0 (default): libtpms, swtpm and swtpm20-service, swtpm20.service
#   TPM 1.2 (--tpm12, obsolete): libtpms, swtpm and swtpm12-service of
#     out/dist/obsolete-tpm12, swtpm12.service
#
# Usage: install.sh [--tpm12] [--remove]
#   --remove  removes swtpm20-service (swtpm12-service) and so its service;
#             swtpm, libtpms and the TPM state in /var/lib/swtpm stay
#
# Environment:
#   SWTPM_DIST_DIR  the directory of the packages, default out/dist
#   SWTPM_TARGET    the target of this host, default from /etc/os-release
set -euo pipefail

# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

service=swtpm20
remove=
for arg in "$@"; do
    case "$arg" in
        --tpm12) service=swtpm12 ;;
        --remove) remove=1 ;;
        *)
            echo "Usage: ${0##*/} [--tpm12] [--remove]" >&2
            exit 2
            ;;
    esac
done
target=${SWTPM_TARGET:-$(host_target /etc/os-release)} ||
    die "this host is not Ubuntu 22.04, 24.04 or 26.04 (or a derivative) nor Fedora 42 or later"

if [[ -n $remove ]]; then
    case "$target" in
        ubuntu-*) as_root apt-get remove -y "$service-service" ;;
        # dnf would remove swtpm too when it came for swtpm20-service alone.
        fedora) as_root dnf remove -y --setopt=clean_requirements_on_remove=False "$service-service" ;;
    esac
    exit 0
fi

paths=()
# Adds the packages of directory $1 to paths, but those matching the glob $2,
# after checking them against its SHA256SUMS.
add_packages() {
    local dir=$1 file build=build

    [[ $service == swtpm12 ]] && build='build-tpm12'
    [[ -f $dir/SHA256SUMS ]] || die "no packages for $target in $dir: make $build"
    while read -r _ file; do
        # shellcheck disable=SC2053 # $2 is a glob
        [[ -n ${2:-} && $file == $2 ]] || paths+=("$dir/$file")
    done <"$dir/SHA256SUMS"
    (cd "$dir" && sha256sum --quiet -c SHA256SUMS) || die "the packages in $dir do not match their SHA256SUMS"
}

if [[ $service == swtpm20 ]]; then
    add_packages "$(dist_dir "$target")"
else
    # libtpms and swtpm of TPM 2.0, swtpm12-service instead of swtpm20-service.
    add_packages "$(dist_dir "$target")" 'swtpm20-service[_-]*'
    add_packages "$(dist_dir "$target" swtpm12)"
fi

echo "Installing the packages of $target: ${paths[*]##*/}"
case "$target" in
    ubuntu-*)
        as_root apt-get update -qq
        # confold: configuration files changed on this host (/etc/default of the
        # service, the AppArmor profile of swtpm) stay, without a question.
        as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
            -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "${paths[@]}"
        ;;
    fedora)
        as_root dnf install -y -q "${paths[@]}"
        ;;
esac

if [[ ! -d /run/systemd/system ]]; then
    echo "Note: systemd does not run here, $service.service did not start."
    echo "  WSL: [boot] systemd=true in /etc/wsl.conf, then wsl --shutdown in Windows."
    echo "  Elsewhere: /usr/libexec/$service/$service run (as root) starts it by hand."
    exit 0
fi
systemctl --no-pager --lines=5 status "$service.service" || true
systemctl is-active --quiet "$service.service" || die "$service.service is not active: journalctl -u $service"
ls -l "/dev/$service-tpm"* 2>/dev/null || true
