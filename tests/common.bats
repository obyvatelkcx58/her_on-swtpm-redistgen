#!/usr/bin/env bats
# scripts/common.sh: the target of a host by its os-release, the versions and
# names of the packages, the targets and the images of test-os.

setup() {
    load test_helper
    OS=$BATS_TEST_TMPDIR/os-release
}

# Writes the lines $@ as the os-release file OS.
os_release() {
    printf '%s\n' "$@" >"$OS"
}

@test "host_target: the Ubuntu LTS releases by their codename" {
    os_release ID=ubuntu 'VERSION_ID="22.04"' VERSION_CODENAME=jammy UBUNTU_CODENAME=jammy
    run host_target "$OS"
    assert_output ubuntu-22.04
    os_release ID=ubuntu 'VERSION_ID="24.04"' VERSION_CODENAME=noble UBUNTU_CODENAME=noble
    run host_target "$OS"
    assert_output ubuntu-24.04
    os_release ID=ubuntu 'VERSION_ID="26.04"' VERSION_CODENAME=resolute UBUNTU_CODENAME=resolute
    run host_target "$OS"
    assert_output ubuntu-26.04
}

@test "host_target: Linux Mint by the Ubuntu it is based on" {
    os_release ID=linuxmint ID_LIKE='"ubuntu debian"' 'VERSION_ID="22.1"' VERSION_CODENAME=xia UBUNTU_CODENAME=noble
    run host_target "$OS"
    assert_output ubuntu-24.04
}

@test "host_target: Fedora from 42 on" {
    for release in 42 45; do
        os_release ID=fedora "VERSION_ID=$release" "VERSION_CODENAME=\"\""
        run host_target "$OS"
        assert_output fedora
    done
    os_release ID=fedora VERSION_ID=41
    run host_target "$OS"
    assert_failure
}

@test "host_target: other systems are no target" {
    os_release ID=debian 'VERSION_ID="12"' VERSION_CODENAME=bookworm
    run host_target "$OS"
    assert_failure
    os_release ID=ubuntu 'VERSION_ID="25.10"' VERSION_CODENAME=questing UBUNTU_CODENAME=questing
    run host_target "$OS"
    assert_failure
    os_release ID=rhel 'VERSION_ID="9.6"'
    run host_target "$OS"
    assert_failure
    run host_target "$BATS_TEST_TMPDIR/none"
    assert_failure
}

@test "pkg_version: the version of the repository, a pre-release sorting before its release" {
    REPO_ROOT=$BATS_TEST_TMPDIR
    echo 1.0.0 >"$REPO_ROOT/version"
    run pkg_version
    assert_output 1.0.0
    echo 1.1.0-rc.1 >"$REPO_ROOT/version"
    run pkg_version
    assert_output '1.1.0~rc.1'
}

@test "the packages of a target: libtpms and swtpm of the pinned versions for Ubuntu, swtpm20-service" {
    run upstream_debs ubuntu-24.04
    assert_output "libtpms0_${LIBTPMS_VERSION}+redist${REDIST_BUILD}_amd64.deb
swtpm-libs_${SWTPM_VERSION}+redist${REDIST_BUILD}_amd64.deb
swtpm_${SWTPM_VERSION}+redist${REDIST_BUILD}_amd64.deb
swtpm-tools_${SWTPM_VERSION}+redist${REDIST_BUILD}_amd64.deb"
    run upstream_debs fedora
    assert_output ''
    run service_pkg ubuntu-22.04
    assert_output "swtpm20-service_$(pkg_version)_all.deb"
    run service_pkg fedora
    assert_output "swtpm20-service-$(pkg_version)-1.noarch.rpm"
}

@test "the images: of each target for build, of each Ubuntu target and Fedora release for test-os" {
    run target_image fedora
    assert_output "registry.fedoraproject.org/fedora:${FEDORA_RELEASES[0]}"
    run target_image ubuntu-26.04
    assert_output docker.io/library/ubuntu:26.04
    run target_image debian-12
    assert_failure
    run test_images
    assert_line docker.io/library/ubuntu:22.04
    assert_line registry.fedoraproject.org/fedora:42
    assert_equal "${#lines[@]}" $((3 + ${#FEDORA_RELEASES[@]}))
    for image in "${lines[@]}"; do
        image_target "$image" >/dev/null || fail "no target for $image"
    done
    run image_target ubuntu:24.04
    assert_output ubuntu-24.04
    run image_target registry.fedoraproject.org/fedora:45
    assert_output fedora
}

@test "SWTPM_TARGETS: the targets of the scripts and their images of test-os" {
    # The test runs in a subshell of its own: common.sh again, with SWTPM_TARGETS.
    SWTPM_TARGETS='ubuntu-24.04 fedora'
    # shellcheck source=scripts/common.sh
    . "$ROOT_DIR/scripts/common.sh"
    assert_equal "${TARGETS[*]}" 'ubuntu-24.04 fedora'
    run test_images
    assert_success
    assert_line --index 0 docker.io/library/ubuntu:24.04
    assert_line --index 1 "registry.fedoraproject.org/fedora:${FEDORA_RELEASES[0]}"
    assert_equal "${#lines[@]}" $((1 + ${#FEDORA_RELEASES[@]}))
    run check_targets ubuntu-24.04 fedora
    assert_success
    run check_targets ubuntu-24.04 debian-12
    assert_failure
    assert_output "ERROR: unknown target debian-12, not one of: ${ALL_TARGETS[*]}"
}
