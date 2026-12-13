#!/usr/bin/env bats
# In a container of test-os.sh, as root, after install.sh: the packages of the
# target (SWTPM_TARGET) and swtpm20 in the modes this host offers: socket
# always, cuse with /dev/cuse, vtpm-proxy with /dev/vtpmx. Each test has its own
# links, ports and state, apart from a swtpm20.service of the host.

# AppArmor attaches the profile swtpm of a host with swtpm installed to
# /usr/bin/swtpm of the containers too, which may deny CUSE: the tests run a
# copy of it, which no profile attaches to. The CI tests the profile of the
# packages on its agent (make test-host).
setup_file() {
    install -m 0755 /usr/bin/swtpm /usr/local/sbin/swtpm
}

setup() {
    load ../test_helper
    TARGET=${SWTPM_TARGET:?}
    PROGRAM=/usr/libexec/swtpm20/swtpm20
    PORT=$(free_port)
    export SWTPM_NAME="swtpm20-test$BATS_TEST_NUMBER-$$"
    export SWTPM_SERVER_PORT=$PORT SWTPM_CTRL_PORT=$((PORT + 1))
    export STATE_DIRECTORY=$BATS_TEST_TMPDIR/state RUNTIME_DIRECTORY=$BATS_TEST_TMPDIR/run
    TPM_LINK=/dev/$SWTPM_NAME-tpm
    TPMRM_LINK=/dev/$SWTPM_NAME-tpmrm
    RUN_PID=
}

teardown() {
    if [[ -n $RUN_PID ]]; then
        kill -TERM "$RUN_PID" 2>/dev/null || true
        wait "$RUN_PID" 2>/dev/null || true
    fi
}

# Starts swtpm20 run in mode $1 in the background and waits until it is ready.
start() {
    SWTPM_MODE=$1 "$PROGRAM" run 3>&- &
    RUN_PID=$!
    run "$PROGRAM" wait
    assert_success
    run cat "$RUNTIME_DIRECTORY/ready"
    assert_line "MODE=$1"
}

# SIGTERM as systemd sends it: swtpm saves the state, run ends with 0.
stop() {
    local status=0

    kill -TERM "$RUN_PID"
    wait "$RUN_PID" || status=$?
    RUN_PID=
    assert_equal "$status" 0
}

@test "the packages of the target are installed in their versions" {
    case "$TARGET" in
        ubuntu-*)
            run dpkg-query -W -f '${Version}' swtpm20-service
            assert_output "$(pkg_version)"
            run dpkg-query -W -f '${Version}' libtpms0
            assert_output "$LIBTPMS_VERSION+redist$REDIST_BUILD"
            for package in swtpm swtpm-libs swtpm-tools; do
                run dpkg-query -W -f '${Version}' "$package"
                assert_output "$SWTPM_VERSION+redist$REDIST_BUILD"
            done
            ;;
        fedora)
            run rpm -q --qf '%{VERSION}' swtpm20-service
            assert_output "$(pkg_version)"
            run rpm -q --qf '%{VERSION}' swtpm
            assert_success
            [[ $(printf '0.10\n%s\n' "$output" | sort -V | head -n 1) == 0.10 ]] ||
                fail "Fedora's swtpm $output is older than 0.10"
            ;;
    esac
}

@test "swtpm runs a TPM 2.0; the one of Ubuntu is the pinned version, with CUSE" {
    run swtpm socket --tpm2 --print-capabilities
    assert_success
    assert_output --partial '"tpm-2.0"'
    [[ $TARGET == ubuntu-* ]] || skip "Fedora's swtpm"
    run swtpm --version
    assert_output --partial "version $SWTPM_VERSION"
    run swtpm cuse --help
    assert_success
}

@test "swtpm20-service: its program, unit and settings, the unit enabled and valid" {
    [[ -x $PROGRAM ]] || fail "no $PROGRAM"
    [[ -f /etc/default/swtpm20 ]] || fail "no /etc/default/swtpm20"
    [[ -L /etc/systemd/system/multi-user.target.wants/swtpm20.service ]] || fail "swtpm20.service not enabled"
    # --man=no: the containers of Fedora have no man pages.
    run systemd-analyze verify --man=no /usr/lib/systemd/system/swtpm20.service
    assert_success
}

@test "socket: the TPM answers on its port, SIGTERM saves its state" {
    start socket
    run swtpm_bios --tpm2 -n -cs --tcp "127.0.0.1:$PORT"
    assert_success
    stop
    [[ -s $STATE_DIRECTORY/tpm2-00.permall ]] || fail "no TPM state in $STATE_DIRECTORY"
}

@test "cuse: both links point to the CUSE device, the TPM answers there" {
    [[ -e /dev/cuse ]] || skip "no /dev/cuse on the host"
    swtpm cuse --help >/dev/null 2>&1 || skip "this swtpm has no CUSE"
    start cuse
    assert_equal "$(readlink "$TPM_LINK")" "/dev/$SWTPM_NAME-cuse"
    assert_equal "$(readlink "$TPMRM_LINK")" "/dev/$SWTPM_NAME-cuse"
    run swtpm_bios --tpm2 -n -cs --tpm-device "$TPM_LINK"
    assert_success
    stop
    [[ ! -L $TPM_LINK && ! -L $TPMRM_LINK ]] || fail "links left behind"
}

@test "vtpm-proxy: the links point to /dev/tpmN and /dev/tpmrmN, the TPM answers through the resource manager" {
    [[ -e /dev/vtpmx ]] || skip "no /dev/vtpmx on the host"
    start vtpm-proxy
    tpm=$(readlink "$TPM_LINK")
    [[ $tpm =~ ^/dev/tpm[0-9]+$ ]] || fail "$TPM_LINK -> $tpm"
    assert_equal "$(readlink "$TPMRM_LINK")" "/dev/tpmrm${tpm#/dev/tpm}"
    run swtpm_bios --tpm2 -n -cs --tpm-device "$TPMRM_LINK"
    assert_success
    stop
    [[ ! -L $TPM_LINK && ! -L $TPMRM_LINK ]] || fail "links left behind"
}

@test "auto: the vTPM proxy when the host has it, else CUSE, else socket" {
    expected=socket
    if [[ -e /dev/vtpmx ]]; then
        expected=vtpm-proxy
    elif [[ -e /dev/cuse ]] && swtpm cuse --help >/dev/null 2>&1; then
        expected=cuse
    fi
    SWTPM_MODE=auto "$PROGRAM" run 3>&- &
    RUN_PID=$!
    run "$PROGRAM" wait
    assert_success
    run cat "$RUNTIME_DIRECTORY/ready"
    assert_line "MODE=$expected"
    stop
}

@test "install.sh --remove: swtpm20-service goes, swtpm stays" {
    run "$ROOT_DIR/scripts/install.sh" --remove
    assert_success
    [[ ! -e $PROGRAM ]] || fail "$PROGRAM still there"
    case "$TARGET" in
        ubuntu-*)
            run dpkg-query -W -f '${Status}' swtpm libtpms0
            assert_output "install ok installedinstall ok installed"
            ;;
        fedora)
            run rpm -q swtpm libtpms
            assert_success
            ;;
    esac
}
