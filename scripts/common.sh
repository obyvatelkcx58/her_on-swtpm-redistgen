#!/usr/bin/env bash
# Sourced by the scripts: the pinned upstream sources, the targets and the
# helpers they share.
# shellcheck disable=SC2034 # used by the scripts that source it

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${SWTPM_DIST_DIR:-$REPO_ROOT/out/dist}"

# libtpms and swtpm of the Ubuntu targets, built from these upstream tags.
LIBTPMS_VERSION=0.10.2
LIBTPMS_COMMIT=03ff2481e133540be3b3ffe3daa1483d2a73d967
SWTPM_VERSION=0.10.2
SWTPM_COMMIT=32b5a0575991a73398de9749d63cafd847008af2
# Their packages are <version>+redist<REDIST_BUILD>: newer than the
# distribution's of the same version (0.10.2+ds-1). Bump it when the build of
# them changes.
REDIST_BUILD=1

# The targets, one directory of out/dist each.
ALL_TARGETS=(ubuntu-22.04 ubuntu-24.04 ubuntu-26.04 fedora)
# The targets of build.sh, test-os.sh and the tests of out/dist: SWTPM_TARGETS,
# default all.
read -ra TARGETS <<<"${SWTPM_TARGETS:-${ALL_TARGETS[*]}}"
# The Fedora releases of make test-os; the noarch rpm is built on the first.
FEDORA_RELEASES=(42 43 44 45)

die() {
    echo "ERROR: $*" >&2
    exit 1
}

repo_version() {
    tr -d '[:space:]' <"$REPO_ROOT/version"
}

# The version of swtpm20-service and swtpm12-service: 1.1.0-rc.1 becomes
# 1.1.0~rc.1, which dpkg and rpm sort before 1.1.0.
pkg_version() {
    local version
    version=$(repo_version)
    printf '%s\n' "${version/-/\~}"
}

# The upstream packages of target $1 (none for fedora), as build.sh names them.
upstream_debs() {
    local suffix="+redist$REDIST_BUILD"

    [[ $1 == ubuntu-* ]] || return 0
    printf '%s\n' \
        "libtpms0_${LIBTPMS_VERSION}${suffix}_amd64.deb" \
        "swtpm-libs_${SWTPM_VERSION}${suffix}_amd64.deb" \
        "swtpm_${SWTPM_VERSION}${suffix}_amd64.deb" \
        "swtpm-tools_${SWTPM_VERSION}${suffix}_amd64.deb"
}

# The services: swtpm20, the TPM 2.0 of packaging/, and swtpm12, the TPM 1.2 of
# obsolete/tpm12 (obsolete: make *-tpm12 only, not in the workflows).

# The package of service $2 (default swtpm20) of target $1.
service_pkg() {
    local service=${2:-swtpm20}

    case "$1" in
        ubuntu-*) echo "$service-service_$(pkg_version)_all.deb" ;;
        fedora) echo "$service-service-$(pkg_version)-1.noarch.rpm" ;;
        *) return 1 ;;
    esac
}

# The directory of the packages of service $2 (default swtpm20) of target $1.
dist_dir() {
    case "${2:-swtpm20}" in
        swtpm20) echo "$DIST_DIR/$1" ;;
        swtpm12) echo "$DIST_DIR/obsolete-tpm12/$1" ;;
        *) return 1 ;;
    esac
}

# The sources of service $1: its unit, settings, deb/control and rpm/ spec.
service_dir() {
    case "$1" in
        swtpm20) echo "$REPO_ROOT/packaging" ;;
        swtpm12) echo "$REPO_ROOT/obsolete/tpm12" ;;
        *) return 1 ;;
    esac
}

# Prints the deb maintainer script template $1 filled in for service $2.
render_template() {
    sed "s/@NAME@/$2/g" "$1"
}

# The container image that builds target $1.
target_image() {
    case "$1" in
        ubuntu-22.04 | ubuntu-24.04 | ubuntu-26.04) echo "docker.io/library/ubuntu:${1#ubuntu-}" ;;
        fedora) echo "registry.fedoraproject.org/fedora:${FEDORA_RELEASES[0]}" ;;
        *) return 1 ;;
    esac
}

# Fails unless each of the targets $@ is one of ALL_TARGETS.
check_targets() {
    local target

    for target in "$@"; do
        target_image "$target" >/dev/null || die "unknown target $target, not one of: ${ALL_TARGETS[*]}"
    done
}

# The target of image $1 of make test-os.
image_target() {
    case "$1" in
        *ubuntu:22.04) echo ubuntu-22.04 ;;
        *ubuntu:24.04) echo ubuntu-24.04 ;;
        *ubuntu:26.04) echo ubuntu-26.04 ;;
        *fedora:*) echo fedora ;;
        *) return 1 ;;
    esac
}

# The images of make test-os: of each Ubuntu target of TARGETS, each Fedora
# release for fedora.
test_images() {
    local target release

    for target in "${TARGETS[@]}"; do
        if [[ $target == fedora ]]; then
            for release in "${FEDORA_RELEASES[@]}"; do
                echo "registry.fedoraproject.org/fedora:$release"
            done
        else
            target_image "$target"
        fi
    done
}

# The target of this host, from os-release (or file $1): Ubuntu LTS releases
# and their derivatives (Linux Mint) by UBUNTU_CODENAME, Fedora from 42 on.
host_target() {
    local file=${1:-/etc/os-release}

    [[ -r $file ]] || return 1
    # A subshell: os-release sets NAME, VERSION and more.
    (
        ID='' VERSION_ID='' VERSION_CODENAME='' UBUNTU_CODENAME=''
        # shellcheck disable=SC1090 # os-release is a shell fragment
        . "$file"
        case "${UBUNTU_CODENAME:-$VERSION_CODENAME}" in
            jammy) echo ubuntu-22.04 && exit 0 ;;
            noble) echo ubuntu-24.04 && exit 0 ;;
            resolute) echo ubuntu-26.04 && exit 0 ;;
        esac
        [[ $ID == fedora && $VERSION_ID =~ ^[0-9]+$ ]] && ((VERSION_ID >= 42)) && echo fedora
    )
}

# docker when it runs (CONTAINER_ENGINE overrides), else podman.
container_engine() {
    if [[ -n ${CONTAINER_ENGINE:-} ]]; then
        echo "$CONTAINER_ENGINE"
    elif command -v docker >/dev/null && docker info >/dev/null 2>&1; then
        echo docker
    elif command -v podman >/dev/null; then
        echo podman
    else
        return 1
    fi
}

# Runs the command as root: itself as root, else with sudo.
as_root() {
    if [[ $(id -u) == 0 ]]; then
        "$@"
    else
        sudo "$@"
    fi
}
