#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031 # each test runs in a subshell of its own
# packaging/swtpm-service as swtpm20, the program of swtpm20.service (TPM 2.0),
# with stand-ins of swtpm and modprobe and a device directory of its own
# (service_setup of test_helper): the mode it picks, how it starts swtpm, its
# links, readiness and stop. No root.

setup() {
    load test_helper
    service_setup swtpm20
}

teardown() {
    service_teardown
}

@test "auto with /dev/vtpmx: swtpm chardev with the vTPM proxy, links to tpmN and tpmrmN" {
    touch "$DEV/vtpmx"
    service_start
    run cat "$RUNTIME_DIRECTORY/ready"
    assert_line MODE=vtpm-proxy
    assert_equal "$(readlink "$DEV/swtpm20-tpm")" "$DEV/tpm7"
    assert_equal "$(readlink "$DEV/swtpm20-tpmrm")" "$DEV/tpmrm7"
    run cat "$LOG"
    assert_line "swtpm chardev --vtpm-proxy --tpm2 --tpmstate dir=$STATE_DIRECTORY --ctrl type=tcp,port=2322"
    refute_line --partial modprobe
    run cat "$RUN_LOG"
    assert_line --partial "TPM 2.0 (vtpm-proxy): $DEV/swtpm20-tpm -> $DEV/tpm7"
}

@test "SIGTERM: swtpm stops, the links go, run ends with 0" {
    touch "$DEV/vtpmx"
    service_start
    service_stop
    assert_equal "$RUN_STATUS" 0
    [[ ! -e $DEV/tpm7 ]] || fail "swtpm still runs"
    [[ ! -L $DEV/swtpm20-tpm && ! -L $DEV/swtpm20-tpmrm ]] || fail "links left behind"
    [[ ! -e $RUNTIME_DIRECTORY/ready ]] || fail "still ready"
}

@test "auto loads tpm_vtpm_proxy when /dev/vtpmx is not there" {
    export STANDIN_MODULES=tpm_vtpm_proxy
    service_start
    run cat "$LOG"
    assert_line "modprobe tpm_vtpm_proxy"
    assert_line --partial "swtpm chardev --vtpm-proxy"
}

@test "auto without the vTPM proxy (WSL): CUSE, both links to its device, no control channel" {
    export STANDIN_MODULES=cuse STANDIN_CUSE=1
    stand_in uname <<<$'#!/bin/sh\necho 6.6.87.2-microsoft-standard-WSL2'
    service_start
    run cat "$RUNTIME_DIRECTORY/ready"
    assert_line MODE=cuse
    assert_equal "$(readlink "$DEV/swtpm20-tpm")" "$DEV/swtpm20-cuse"
    assert_equal "$(readlink "$DEV/swtpm20-tpmrm")" "$DEV/swtpm20-cuse"
    run cat "$LOG"
    assert_line --regexp "^swtpm cuse --tpm2 -n swtpm20-cuse --tpmstate dir=$STATE_DIRECTORY --flags not-need-init,startup-clear --pid file=.+$"
    refute_line --partial -- "--ctrl"
    run cat "$RUN_LOG"
    assert_line --partial "the WSL kernel 6.6.87.2-microsoft-standard-WSL2 has no vTPM proxy (tpm_vtpm_proxy): CUSE instead"
    service_stop
    assert_equal "$RUN_STATUS" 0
    [[ ! -e $DEV/swtpm20-cuse ]] || fail "swtpm cuse still runs"
}

@test "auto without the vTPM proxy and a swtpm without CUSE: the TPM on TCP" {
    require python3
    port=$(free_port)
    export STANDIN_MODULES=cuse SWTPM_SERVER_PORT=$port SWTPM_CTRL_PORT=$((port + 1))
    service_start
    run cat "$RUNTIME_DIRECTORY/ready"
    assert_line MODE=socket
    run cat "$LOG"
    assert_line "swtpm socket --tpm2 --tpmstate dir=$STATE_DIRECTORY --server type=tcp,port=$port --ctrl type=tcp,port=$((port + 1)) --flags not-need-init,startup-clear"
    run cat "$RUN_LOG"
    assert_line --partial "this swtpm has no CUSE"
    assert_line --partial "TPM 2.0 (socket): 127.0.0.1:$port, TCTI swtpm:port=$port"
    [[ ! -L $DEV/swtpm20-tpm ]] || fail "a link in socket mode"
}

@test "vtpm-proxy without it: run fails with what to install, wait fails at once" {
    export SWTPM_MODE=vtpm-proxy
    stand_in uname <<<$'#!/bin/sh\necho 6.8.0-151-generic'
    run "$PROGRAM" run
    assert_failure
    assert_output --partial "sudo apt-get install linux-modules-extra-6.8.0-151-generic"
    SECONDS=0
    run "$PROGRAM" wait
    assert_failure
    ((SECONDS < 3)) || fail "wait waited for its timeout"
}

@test "SWTPM_NAME and SWTPM_CTRL_PORT: other links, no control channel when empty" {
    touch "$DEV/vtpmx"
    export SWTPM_NAME=edge1 SWTPM_CTRL_PORT=
    service_start
    assert_equal "$(readlink "$DEV/edge1-tpmrm")" "$DEV/tpmrm7"
    run cat "$LOG"
    assert_line "swtpm chardev --vtpm-proxy --tpm2 --tpmstate dir=$STATE_DIRECTORY"
}

@test "swtpm ending by itself: run removes the links and fails, for systemd to restart it" {
    touch "$DEV/vtpmx"
    export STANDIN_EXIT=1
    service_start
    RUN_STATUS=0
    wait "$RUN_PID" || RUN_STATUS=$?
    RUN_PID=
    assert_equal "$RUN_STATUS" 1
    [[ ! -L $DEV/swtpm20-tpm ]] || fail "link left behind"
}

@test "an unknown mode fails" {
    SWTPM_MODE=tcp run "$PROGRAM" run
    assert_failure
    assert_output --partial "SWTPM_MODE must be auto, vtpm-proxy, cuse or socket, not 'tcp'"
}

@test "cleanup removes the links only" {
    ln -s "$DEV/tpm7" "$DEV/swtpm20-tpm"
    touch "$DEV/swtpm20-tpmrm"
    run "$PROGRAM" cleanup
    assert_success
    [[ ! -L $DEV/swtpm20-tpm ]] || fail "link left behind"
    [[ -f $DEV/swtpm20-tpmrm ]] || fail "a file that is no link removed"
}

@test "usage" {
    run "$PROGRAM"
    assert_failure 2
    assert_output --partial "Usage: swtpm20 run|wait|cleanup"
}
