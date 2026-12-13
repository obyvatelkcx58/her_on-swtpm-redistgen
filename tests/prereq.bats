#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031 # each test runs in a subshell of its own
# scripts/prereq.sh on a host that has nothing but what it needs itself: what it
# asks apt-get or dnf (stand-ins printing it) to install, what it says about
# the kernel. Nothing is installed.

setup() {
    load test_helper
    BIN=$BATS_TEST_TMPDIR/bin
    host_commands bash dirname env id sort
    stand_in sudo <<<$'#!/bin/sh\nexec "$@"'
    stand_in apt-get <<<$'#!/bin/sh\necho "apt-get $*"'
    # uname -r: STANDIN_RELEASE; modinfo: the modules of STANDIN_MODULES;
    # apt-cache: every linux-modules-extra package.
    stand_in uname <<<$'#!/bin/sh\necho "${STANDIN_RELEASE:-6.8.0-151-generic}"'
    stand_in modinfo <<<$'#!/bin/sh\ncase " $STANDIN_MODULES " in *" $1 "*) exit 0 ;; esac\nexit 1'
    stand_in apt-cache <<<$'#!/bin/sh\ncase "$2" in linux-modules-extra-*) exit 0 ;; esac\nexit 100'
    export SWTPM_DEV_DIR=$BATS_TEST_TMPDIR/dev STANDIN_MODULES=
    mkdir -p "$SWTPM_DEV_DIR"
}

prereq() {
    run env PATH="$BIN" "$ROOT_DIR/scripts/prereq.sh" "$@"
}

@test "test on Ubuntu: shellcheck, python3, dpkg and rpm with apt-get" {
    prereq test
    assert_success
    assert_line "Installing: dpkg git python3 rpm shellcheck"
    assert_line --partial "apt-get install -y -qq --no-install-recommends dpkg git python3 rpm shellcheck"
}

@test "test on Fedora: ShellCheck and dpkg with dnf" {
    rm "$BIN/apt-get"
    stand_in dnf <<<$'#!/bin/sh\necho "dnf $*"'
    prereq test
    assert_success
    assert_line "dnf install -y -q ShellCheck dpkg git python3 rpm"
}

@test "build: podman when there is neither docker nor podman" {
    prereq build
    assert_success
    assert_line "Installing: git podman"
}

@test "install on an Ubuntu kernel keeping the vTPM proxy in linux-modules-extra: that package" {
    prereq install
    assert_success
    assert_line "Installing: linux-modules-extra-6.8.0-151-generic"
}

@test "install with the vTPM proxy in the kernel: nothing for the kernel" {
    export STANDIN_MODULES=tpm_vtpm_proxy
    prereq install
    assert_success
    refute_line --partial Installing
    assert_line "Note: vTPM proxy: tpm_vtpm_proxy of the kernel 6.8.0-151-generic"
}

@test "install on WSL: no vTPM proxy in its kernel, CUSE instead" {
    export STANDIN_RELEASE=6.6.87.2-microsoft-standard-WSL2 STANDIN_MODULES=cuse
    prereq install
    assert_success
    refute_line --partial Installing
    assert_line --partial "Note: vTPM proxy: none, the WSL kernel 6.6.87.2-microsoft-standard-WSL2 has no tpm_vtpm_proxy; swtpm20 uses CUSE"
    refute_output --partial linux-modules-extra
}

@test "install on WSL without CUSE: the TPM on TCP" {
    export STANDIN_RELEASE=6.6.87.2-microsoft-standard-WSL2
    prereq install
    assert_success
    assert_line --partial "has no tpm_vtpm_proxy and no cuse either: swtpm20 offers the TPM on TCP only"
}

@test "nothing missing: nothing installed" {
    for cmd in git shellcheck python3 dpkg-deb rpm pre-commit docker; do
        stand_in "$cmd" <<<$'#!/bin/sh\nexit 0'
    done
    export STANDIN_MODULES=tpm_vtpm_proxy
    prereq all
    assert_success
    refute_line --partial Installing
}

@test "an unknown argument: usage" {
    prereq deps
    assert_failure 2
    assert_output --partial "Usage: prereq.sh [build|test|install|all]"
}
