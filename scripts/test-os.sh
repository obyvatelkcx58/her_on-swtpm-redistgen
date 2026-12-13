#!/usr/bin/env bash
# Installs the packages of out/dist in a container of each image with
# install.sh, as on a host, then runs the bats tests of the service in a
# container of the result: the packages and the service in socket mode; in CUSE
# and vTPM proxy mode too when this host has /dev/cuse and /dev/vtpmx (docker
# only: the tests run privileged with the /dev of the host, where swtpm makes
# its devices). The packages are installed without the /dev of the host.
#   TPM 2.0 (default): swtpm20-service, the tests of tests/os
#   TPM 1.2 (--tpm12, obsolete): swtpm12-service, the tests of obsolete/tpm12/tests/os.bats
#
# Usage: test-os.sh [--tpm12] [image...]
#   (default: the image of each Ubuntu target of SWTPM_TARGETS, each Fedora
#   release for fedora)
#
# Environment:
#   CONTAINER_ENGINE  docker or podman (default: docker when it runs, else podman)
#   SWTPM_TARGETS     the targets of the default images, default all
set -euo pipefail

# shellcheck source=scripts/common.sh
. "$(dirname "${BASH_SOURCE[0]}")/common.sh"

install_args=()
tests=/src/tests/os
if [[ ${1:-} == --tpm12 ]]; then
    install_args=(--tpm12)
    tests=/src/obsolete/tpm12/tests/os.bats
    shift
fi
images=("$@")
if ((${#images[@]} == 0)); then
    check_targets "${TARGETS[@]}"
    mapfile -t images < <(test_images)
fi
for image in "${images[@]}"; do
    image_target "$image" >/dev/null || die "no target for image $image: ubuntu:22.04, ubuntu:24.04, ubuntu:26.04 or fedora:<release>"
done
engine=$(container_engine) || die "neither docker nor podman: make prereq"

devices=()
modes=socket
if [[ $engine == docker ]] && [[ -e /dev/vtpmx || -e /dev/cuse ]]; then
    devices=(--privileged -v /dev:/dev)
    [[ -e /dev/cuse ]] && modes+=", cuse"
    [[ -e /dev/vtpmx ]] && modes+=", vtpm-proxy"
fi
echo "Modes tested: $modes"

name=swtpm-test-os-$$
cleanup() {
    "$engine" rm -f "$name" >/dev/null 2>&1 || true
    "$engine" rmi -f "$name:installed" >/dev/null 2>&1 || true
}
trap cleanup EXIT

failed=()
for image in "${images[@]}"; do
    echo "== $image"
    env=(-e "SWTPM_TARGET=$(image_target "$image")")
    if "$engine" run --name "$name" --security-opt label=disable -v "$REPO_ROOT:/src:ro" "${env[@]}" \
        "$image" bash /src/tests/os/prepare.sh "${install_args[@]}" &&
        "$engine" commit "$name" "$name:installed" >/dev/null &&
        "$engine" run --rm --security-opt label=disable "${devices[@]}" -v "$REPO_ROOT:/src:ro" "${env[@]}" \
            "$name:installed" /src/tests/bats/bats-core/bin/bats --print-output-on-failure "$tests"; then
        :
    else
        failed+=("$image")
    fi
    cleanup
done
((${#failed[@]} == 0)) || die "failed in: ${failed[*]}"
