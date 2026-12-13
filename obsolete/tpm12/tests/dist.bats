#!/usr/bin/env bats
# TPM 1.2, obsolete (make test-dist-tpm12, not in the workflows): the packages of
# out/dist/obsolete-tpm12 as make build-tpm12 left them: swtpm12-service of this
# version for each target, matching its SHA256SUMS and the repository.

setup() {
    load ../../../tests/test_helper
}

@test "each target has swtpm12-service of this version, and nothing else" {
    for target in "${TARGETS[@]}"; do
        dir=$(dist_dir "$target" swtpm12)
        [[ -f $dir/SHA256SUMS ]] || fail "no $dir/SHA256SUMS: make build-tpm12"
        actual=$(cd "$dir" && find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%f\n')
        assert_equal "$actual" "$(service_pkg "$target" swtpm12)"
        (cd "$dir" && sha256sum --quiet -c SHA256SUMS) || fail "$target: the package does not match SHA256SUMS"
    done
}

@test "Ubuntu: swtpm12-service holds the program, unit, settings and maintainer scripts of the repository" {
    require dpkg-deb
    for target in "${TARGETS[@]}"; do
        [[ $target == ubuntu-* ]] || continue
        deb=$(dist_dir "$target" swtpm12)/$(service_pkg "$target" swtpm12)
        run dpkg-deb -f "$deb" Package Version Architecture Depends
        assert_line "Package: swtpm12-service"
        assert_line "Version: $(pkg_version)"
        assert_line "Architecture: all"
        assert_line "Depends: swtpm (>= 0.10), systemd, kmod"
        check_service_deb "$deb" swtpm12
    done
}

@test "Fedora: swtpm12-service, noarch, needs swtpm 0.10, holds the program, unit and settings of the repository" {
    require rpm
    is_target fedora || skip "fedora is not one of the targets"
    rpm=$(dist_dir fedora swtpm12)/$(service_pkg fedora swtpm12)
    run rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' "$rpm"
    assert_output "swtpm12-service $(pkg_version)-1 noarch"
    run rpm -qp --requires "$rpm"
    assert_line "swtpm >= 0.10"
    check_service_rpm "$rpm" swtpm12
}
