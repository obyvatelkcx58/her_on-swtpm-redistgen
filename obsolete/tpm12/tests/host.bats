#!/usr/bin/env bats
# TPM 1.2, obsolete (make test-host-tpm12, not in the workflows): swtpm12.service
# of this host after make install-tpm12: enabled and active, its device, a TPM
# 1.2 command (sudo), its state.

setup() {
    load ../../../tests/test_helper
    [[ -d /run/systemd/system ]] || skip "systemd does not run here"
    [[ -f /usr/lib/systemd/system/swtpm12.service ]] || skip "swtpm12-service is not installed: make install-tpm12"
}

@test "swtpm12.service: enabled and active, a TPM 1.2" {
    run systemctl is-enabled swtpm12.service
    assert_output enabled
    run systemctl is-active swtpm12.service
    assert_output active
    run cat /run/swtpm12/ready
    assert_line TPM_VERSION=1.2
}

@test "the TPM 1.2 answers (swtpm_bios, with sudo for the device)" {
    require swtpm_bios
    if grep -qx MODE=socket /run/swtpm12/ready; then
        run swtpm_bios -n -cs --tcp 127.0.0.1:2324
    else
        [[ -c /dev/swtpm12-tpm ]] || fail "/dev/swtpm12-tpm points to no device"
        run sudo swtpm_bios -n -cs --tpm-device /dev/swtpm12-tpm
    fi
    assert_success
}

@test "its TPM state lives in /var/lib/swtpm/swtpm12" {
    run sudo test -d /var/lib/swtpm/swtpm12
    assert_success
}
