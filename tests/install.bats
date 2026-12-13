#!/usr/bin/env bats
# scripts/install.sh with stand-ins of apt-get, dnf, sudo and systemctl, which
# record their calls: which packages it installs, how, and when it refuses.

setup() {
    load test_helper
    BIN=$BATS_TEST_TMPDIR/bin
    LOG=$BATS_TEST_TMPDIR/calls
    export SWTPM_DIST_DIR=$BATS_TEST_TMPDIR/dist STANDIN_LOG=$LOG
    for cmd in apt-get dnf systemctl; do
        stand_in "$cmd" <<EOF
#!/bin/sh
echo "$cmd \$*" >>"\$STANDIN_LOG"
EOF
    done
    stand_in sudo <<<$'#!/bin/sh\nexec "$@"'
    export PATH="$BIN:$PATH"
}

# Writes packages $2... of target $1 into the dist directory with their SHA256SUMS.
make_dist() {
    local dir=$SWTPM_DIST_DIR/$1 file

    mkdir -p "$dir"
    for file in "${@:2}"; do
        echo "package $file" >"$dir/$file"
    done
    (cd "$dir" && sha256sum -- "${@:2}" >SHA256SUMS)
}

@test "Ubuntu: apt-get installs every package of the target, keeping changed configuration files" {
    make_dist ubuntu-24.04 libtpms0_0.10.2+redist1_amd64.deb swtpm20-service_1.0.0_all.deb
    SWTPM_TARGET=ubuntu-24.04 run "$ROOT_DIR/scripts/install.sh"
    assert_success
    dir=$SWTPM_DIST_DIR/ubuntu-24.04
    run cat "$LOG"
    assert_line "apt-get update -qq"
    assert_line "apt-get install -y -qq --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold $dir/libtpms0_0.10.2+redist1_amd64.deb $dir/swtpm20-service_1.0.0_all.deb"
    refute_line --partial dnf
}

@test "Fedora: dnf installs the rpm" {
    make_dist fedora swtpm20-service-1.0.0-1.noarch.rpm
    SWTPM_TARGET=fedora run "$ROOT_DIR/scripts/install.sh"
    assert_success
    run cat "$LOG"
    assert_line "dnf install -y -q $SWTPM_DIST_DIR/fedora/swtpm20-service-1.0.0-1.noarch.rpm"
}

@test "a package that does not match SHA256SUMS: nothing installed" {
    make_dist ubuntu-26.04 swtpm20-service_1.0.0_all.deb
    echo changed >>"$SWTPM_DIST_DIR/ubuntu-26.04/swtpm20-service_1.0.0_all.deb"
    SWTPM_TARGET=ubuntu-26.04 run "$ROOT_DIR/scripts/install.sh"
    assert_failure
    assert_output --partial "do not match their SHA256SUMS"
    [[ ! -e $LOG ]] || fail "$(cat "$LOG")"
}

@test "no packages for the target: make build" {
    SWTPM_TARGET=fedora run "$ROOT_DIR/scripts/install.sh"
    assert_failure
    assert_output --partial "no packages for fedora"
}

@test "--remove: only swtpm20-service goes" {
    SWTPM_TARGET=ubuntu-24.04 run "$ROOT_DIR/scripts/install.sh" --remove
    assert_success
    SWTPM_TARGET=fedora run "$ROOT_DIR/scripts/install.sh" --remove
    assert_success
    run cat "$LOG"
    assert_line "apt-get remove -y swtpm20-service"
    assert_line "dnf remove -y --setopt=clean_requirements_on_remove=False swtpm20-service"
}

@test "an unknown argument: usage" {
    run "$ROOT_DIR/scripts/install.sh" --purge
    assert_failure 2
    assert_output --partial "Usage: install.sh [--tpm12] [--remove]"
}
