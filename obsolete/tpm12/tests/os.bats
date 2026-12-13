#!/usr/bin/env bats
# TPM 1.2, obsolete (make test-os-tpm12, not in the workflows): in a container
# of test-os.sh --tpm12, as root, after install.sh --tpm12: swtpm12-service and
# swtpm12 in the modes this host offers, as tests/os/swtpm20.bats does for TPM 2.0.

# A profile swtpm of the AppArmor of the host would confine /usr/bin/swtpm:
# the tests run a copy of it (see tests/os/swtpm20.bats).
setup_file() {
    install -m 0755 /usr/bin/swtpm /usr/local/sbin/swtpm
}

setup() {
    load ../../../tests/test_helper
    TARGET=${SWTPM_TARGET:?}
    PROGRAM=/usr/libexec/swtpm12/swtpm12
    PORT=$(free_port)
    export SWTPM_NAME="swtpm12-test$BATS_TEST_NUMBER-$$"
    export SWTPM_SERVER_PORT=$PORT SWTPM_CTRL_PORT=$((PORT + 1))
    export STATE_DIRECTORY=$BATS_TEST_TMPDIR/state RUNTIME_DIRECTORY=$BATS_TEST_TMPDIR/run
    TPM_LINK=/dev/$SWTPM_NAME-tpm
    RUN_PID=
}

teardown() {
    service_teardown
}

# Starts swtpm12 run in mode $1 in the background and waits until it is ready.
start() {
    SWTPM_MODE=$1 "$PROGRAM" run 3>&- &
    # shellcheck disable=SC2034 # for service_stop and service_teardown
    RUN_PID=$!
    run "$PROGRAM" wait
    assert_success
    run cat "$RUNTIME_DIRECTORY/ready"
    assert_line TPM_VERSION=1.2
}

@test "swtpm12-service of this version, its program, unit and settings, the unit enabled and valid" {
    case "$TARGET" in
        ubuntu-*) run dpkg-query -W -f '${Version}' swtpm12-service ;;
        fedora) run rpm -q --qf '%{VERSION}' swtpm12-service ;;
    esac
    assert_output "$(pkg_version)"
    [[ -x $PROGRAM && -f /etc/default/swtpm12 ]] || fail "no $PROGRAM or /etc/default/swtpm12"
    [[ -L /etc/systemd/system/multi-user.target.wants/swtpm12.service ]] || fail "swtpm12.service not enabled"
    run systemd-analyze verify --man=no /usr/lib/systemd/system/swtpm12.service
    assert_success
}

@test "socket: the TPM 1.2 answers on its port" {
    start socket
    run swtpm_bios -n -cs --tcp "127.0.0.1:$PORT"
    assert_success
    service_stop
    assert_equal "$RUN_STATUS" 0
    [[ -s $STATE_DIRECTORY/tpm-00.permall ]] || fail "no TPM 1.2 state in $STATE_DIRECTORY"
}

@test "cuse: the link points to the CUSE device, the TPM 1.2 answers there" {
    [[ -e /dev/cuse ]] || skip "no /dev/cuse on the host"
    swtpm cuse --help >/dev/null 2>&1 || skip "this swtpm has no CUSE"
    start cuse
    assert_equal "$(readlink "$TPM_LINK")" "/dev/$SWTPM_NAME-cuse"
    run swtpm_bios -n -cs --tpm-device "$TPM_LINK"
    assert_success
    service_stop
    [[ ! -L $TPM_LINK ]] || fail "link left behind"
}

@test "vtpm-proxy: the link points to /dev/tpmN, no resource manager; the TPM 1.2 answers" {
    [[ -e /dev/vtpmx ]] || skip "no /dev/vtpmx on the host"
    start vtpm-proxy
    tpm=$(readlink "$TPM_LINK")
    [[ $tpm =~ ^/dev/tpm[0-9]+$ ]] || fail "$TPM_LINK -> $tpm"
    [[ ! -e /dev/$SWTPM_NAME-tpmrm ]] || fail "a link to a resource manager"
    run swtpm_bios -n -cs --tpm-device "$TPM_LINK"
    assert_success
    service_stop
    [[ ! -L $TPM_LINK ]] || fail "link left behind"
}

@test "install.sh --tpm12 --remove: swtpm12-service goes, swtpm stays" {
    run "$ROOT_DIR/scripts/install.sh" --tpm12 --remove
    assert_success
    [[ ! -e $PROGRAM ]] || fail "$PROGRAM still there"
    case "$TARGET" in
        ubuntu-*) run dpkg-query -W -f '${Status}' swtpm ;;
        fedora) run rpm -q --qf 'install ok installed' swtpm ;;
    esac
    assert_output "install ok installed"
}
