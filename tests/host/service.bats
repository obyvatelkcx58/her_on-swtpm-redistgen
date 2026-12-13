#!/usr/bin/env bats
# swtpm20.service of this host after make install: enabled and active from the
# unit of swtpm20-service, its mode and devices, a TPM command (sudo), its state.

setup() {
    load ../test_helper
    [[ -d /run/systemd/system ]] || skip "systemd does not run here"
    [[ -f /usr/lib/systemd/system/swtpm20.service ]] || skip "swtpm20-service is not installed: make install"
    READY=/run/swtpm20/ready
}

# The value of $1 in the ready file of the service.
ready() {
    sed -n "s/^$1=//p" "$READY"
}

@test "swtpm20.service: enabled and active, its unit the one of swtpm20-service" {
    run systemctl is-enabled swtpm20.service
    assert_output enabled
    run systemctl is-active swtpm20.service
    assert_output active
    run systemctl show -P FragmentPath swtpm20.service
    assert_output /usr/lib/systemd/system/swtpm20.service
}

@test "its mode: the vTPM proxy where the kernel has it; the links point to its devices" {
    [[ -f $READY ]] || fail "no $READY"
    mode=$(ready MODE)
    if [[ -e /dev/vtpmx ]]; then
        assert_equal "$mode" vtpm-proxy
    fi
    case "$mode" in
        vtpm-proxy)
            [[ $(readlink /dev/swtpm20-tpm) =~ ^/dev/tpm[0-9]+$ ]] || fail "/dev/swtpm20-tpm -> $(readlink /dev/swtpm20-tpm)"
            assert_equal "$(readlink /dev/swtpm20-tpmrm)" "$(ready TPMRM)"
            ;;
        cuse)
            assert_equal "$(readlink /dev/swtpm20-tpm)" /dev/swtpm20-cuse
            ;;
        socket)
            [[ ! -e /dev/swtpm20-tpm ]] || fail "a link in socket mode"
            ;;
        *) fail "unknown mode '$mode'" ;;
    esac
    if [[ $mode != socket ]]; then
        [[ -c /dev/swtpm20-tpm && -c /dev/swtpm20-tpmrm ]] || fail "the links point to no devices"
    fi
}

@test "the TPM answers (swtpm_bios, with sudo for the device)" {
    require swtpm_bios
    if [[ $(ready MODE) == socket ]]; then
        run swtpm_bios --tpm2 -n -cs --tcp 127.0.0.1:2321
    else
        run sudo swtpm_bios --tpm2 -n -cs --tpm-device /dev/swtpm20-tpmrm
    fi
    assert_success
}

@test "its TPM state lives in /var/lib/swtpm/swtpm20" {
    run sudo test -d /var/lib/swtpm/swtpm20
    assert_success
}
