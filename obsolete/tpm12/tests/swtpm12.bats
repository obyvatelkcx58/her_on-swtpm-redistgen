#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031 # each test runs in a subshell of its own
# TPM 1.2, obsolete (make test-tpm12, not in the workflows): packaging/swtpm-service
# as swtpm12, the program of swtpm12.service, with the stand-ins of
# tests/swtpm20.bats: what differs from TPM 2.0. No root.

setup() {
    load ../../../tests/test_helper
    service_setup swtpm12
}

teardown() {
    service_teardown
}

@test "vtpm-proxy: swtpm without --tpm2, with not-need-init; one link, to tpmN" {
    touch "$DEV/vtpmx"
    service_start
    run cat "$RUNTIME_DIRECTORY/ready"
    assert_line TPM_VERSION=1.2
    assert_line MODE=vtpm-proxy
    assert_line TPMRM=
    assert_equal "$(readlink "$DEV/swtpm12-tpm")" "$DEV/tpm7"
    [[ ! -e $DEV/swtpm12-tpmrm ]] || fail "a link to a resource manager TPM 1.2 has not"
    run cat "$LOG"
    assert_line "swtpm chardev --vtpm-proxy --tpmstate dir=$STATE_DIRECTORY --ctrl type=tcp,port=2323 --flags not-need-init"
    run cat "$RUN_LOG"
    assert_line "swtpm12: TPM 1.2 (vtpm-proxy): $DEV/swtpm12-tpm -> $DEV/tpm7"
    service_stop
    assert_equal "$RUN_STATUS" 0
    [[ ! -L $DEV/swtpm12-tpm ]] || fail "link left behind"
}

@test "cuse (WSL): its device swtpm12-cuse, one link" {
    export STANDIN_MODULES=cuse STANDIN_CUSE=1
    service_start
    assert_equal "$(readlink "$DEV/swtpm12-tpm")" "$DEV/swtpm12-cuse"
    [[ ! -e $DEV/swtpm12-tpmrm ]] || fail "a link to a resource manager TPM 1.2 has not"
    run cat "$LOG"
    assert_line --regexp "^swtpm cuse -n swtpm12-cuse --tpmstate dir=$STATE_DIRECTORY --flags not-need-init,startup-clear --pid file=.+$"
    service_stop
    [[ ! -e $DEV/swtpm12-cuse ]] || fail "swtpm cuse still runs"
}

@test "socket: swtpm without --tpm2 on its ports" {
    require python3
    port=$(free_port)
    export SWTPM_SERVER_PORT=$port SWTPM_CTRL_PORT=$((port + 1))
    service_start
    run cat "$LOG"
    assert_line "swtpm socket --tpmstate dir=$STATE_DIRECTORY --server type=tcp,port=$port --ctrl type=tcp,port=$((port + 1)) --flags not-need-init,startup-clear"
    run cat "$RUN_LOG"
    assert_line --partial "TPM 1.2 (socket): 127.0.0.1:$port"
}

@test "usage" {
    run "$PROGRAM"
    assert_failure 2
    assert_output --partial "Usage: swtpm12 run|wait|cleanup"
}
