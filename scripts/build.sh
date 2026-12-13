#!/usr/bin/env bash
# Builds the packages of the targets, each in a container of its distribution,
# with their SHA256SUMS:
#   out/dist/<target>, TPM 2.0:
#     ubuntu-22.04, ubuntu-24.04, ubuntu-26.04: libtpms and swtpm from their
#       pinned upstream tags (common.sh), with CUSE, and swtpm20-service
#     fedora: swtpm20-service, noarch, for Fedora 42 and later, whose libtpms
#       and swtpm are as new
#   out/dist/obsolete-tpm12/<target>, TPM 1.2, obsolete (--tpm12):
#     swtpm12-service, on top of the libtpms and swtpm of TPM 2.0
# The libtpms and swtpm packages already there in their pinned versions are
# kept: a new version of the repository rebuilds swtpm20-service only.
#
# Usage: build.sh [--tpm12] [target...]   (default: SWTPM_TARGETS, else all)
#
# Environment:
#   CONTAINER_ENGINE  docker or podman (default: docker when it runs, else podman)
#   REBUILD=1         build libtpms and swtpm again
#   NOCHECK=1         skip the test suites of libtpms and swtpm
#   SWTPM_TARGETS     the targets, default all: ubuntu-22.04 ubuntu-24.04 ubuntu-26.04 fedora
#   SWTPM_DIST_DIR    the packages, default out/dist
#   SWTPM_BUILD_DIR   the upstream sources and the build logs, default out/build
set -euo pipefail

# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

service=swtpm20
if [[ ${1:-} == --tpm12 ]]; then
    service=swtpm12
    shift
fi
targets=("$@")
((${#targets[@]})) || targets=("${TARGETS[@]}")
check_targets "${targets[@]}"
engine=$(container_engine) || die "neither docker nor podman: make prereq"

build_dir=${SWTPM_BUILD_DIR:-$REPO_ROOT/out/build}
mkdir -p "$build_dir"

# Clones $1 at tag v$2 into out/build/src unless there, and checks it is commit $3.
fetch() {
    local dir=$build_dir/src/$1

    if [[ $(git -C "$dir" rev-parse HEAD 2>/dev/null) != "$3" ]]; then
        rm -rf "$dir"
        git -c advice.detachedHead=false clone -q --depth 1 --branch "v$2" \
            "https://github.com/stefanberger/$1.git" "$dir"
    fi
    [[ $(git -C "$dir" rev-parse HEAD) == "$3" ]] || die "$1 v$2 is not commit $3"
}

# Succeeds when out/dist/$1 has the upstream packages of its pinned versions.
upstream_built() {
    local deb

    while read -r deb; do
        [[ -f $DIST_DIR/$1/$deb ]] || return 1
    done < <(upstream_debs "$1")
}

for target in "${targets[@]}"; do
    out=$(dist_dir "$target" "$service")
    log=$build_dir/$target.log
    [[ $service == swtpm12 ]] && log=$build_dir/$target-tpm12.log
    mkdir -p "$out"
    args=(run --rm --security-opt label=disable -v "$REPO_ROOT:/src:ro" -v "$out:/out")
    if [[ $service == swtpm20 && $target == ubuntu-* ]] &&
        { [[ ${REBUILD:-} == 1 ]] || ! upstream_built "$target"; }; then
        fetch libtpms "$LIBTPMS_VERSION" "$LIBTPMS_COMMIT"
        fetch swtpm "$SWTPM_VERSION" "$SWTPM_COMMIT"
        args+=(-v "$build_dir/src:/upstream:ro" -e REBUILD=1)
    else
        args+=(-e REBUILD=0)
    fi
    args+=(-e "TARGET=$target" -e "SERVICE=$service" -e "NOCHECK=${NOCHECK:-}"
        -e "SOURCE_DATE_EPOCH=$(git -C "$REPO_ROOT" log -1 --format=%ct 2>/dev/null || date +%s)")
    # Rootless podman maps root of the container to the user already.
    [[ $engine == docker ]] && args+=(-e "HOST_UID=$(id -u)" -e "HOST_GID=$(id -g)")
    echo "== $target, $service: $(target_image "$target") (log: $log)"
    "$engine" "${args[@]}" "$(target_image "$target")" bash /src/scripts/build-in-container.sh \
        2>&1 | tee "$log"
    (
        cd "$out"
        shopt -s nullglob
        files=(*.deb *.rpm)
        sha256sum -- "${files[@]}" >SHA256SUMS
    )
    echo "== $target, $service: $(wc -l <"$out/SHA256SUMS") packages in ${out#"$REPO_ROOT"/}"
done
