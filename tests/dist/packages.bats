#!/usr/bin/env bats
# The packages of out/dist (SWTPM_DIST_DIR) as make build left them, of the
# targets of SWTPM_TARGETS (default all): each target has the packages of this
# version and of the pinned upstream versions, their SHA256SUMS match, swtpm of
# Ubuntu has CUSE, swtpm20-service holds the files of packaging/ as they are
# now. Nothing is installed (make test-os).

setup() {
    load ../test_helper
}

@test "each target has its packages, of this version, and nothing else" {
    for target in "${TARGETS[@]}"; do
        dir=$DIST_DIR/$target
        [[ -f $dir/SHA256SUMS ]] || fail "no $target/SHA256SUMS: make build"
        expected=$({ upstream_debs "$target" && service_pkg "$target"; } | LC_ALL=C sort)
        actual=$(cd "$dir" && find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%f\n' | LC_ALL=C sort)
        [[ $actual == "$expected" ]] || fail "out/dist/$target has:
$actual
and not (make build):
$expected"
        assert_equal "$(awk '{ print $2 }' "$dir/SHA256SUMS" | LC_ALL=C sort)" "$expected"
    done
}

@test "the packages match their SHA256SUMS" {
    for target in "${TARGETS[@]}"; do
        (cd "$DIST_DIR/$target" && sha256sum --quiet -c SHA256SUMS) || fail "$target: the packages do not match SHA256SUMS"
    done
}

@test "Ubuntu: swtpm with CUSE, its AppArmor profile allows /dev/cuse, the vTPM proxy and /var/lib/swtpm" {
    require dpkg-deb
    for target in "${TARGETS[@]}"; do
        [[ $target == ubuntu-* ]] || continue
        # Its postinst runs addgroup and adduser, which minimal systems lack.
        run dpkg-deb -f "$DIST_DIR/$target/swtpm-tools_${SWTPM_VERSION}+redist${REDIST_BUILD}_amd64.deb" Depends
        assert_output --regexp '^adduser, '
        deb=$DIST_DIR/$target/swtpm_${SWTPM_VERSION}+redist${REDIST_BUILD}_amd64.deb
        run dpkg-deb -f "$deb" Version Depends
        assert_line "Version: $SWTPM_VERSION+redist$REDIST_BUILD"
        assert_line --regexp '^Depends: .*libfuse2(t64)? '
        run bash -c "dpkg-deb --fsys-tarfile '$deb' | tar -xO ./etc/apparmor.d/usr.bin.swtpm"
        assert_success
        assert_line --regexp '^ +/dev/cuse rw,$'
        assert_line --regexp '^ +owner /dev/vtpmx rw,$'
        assert_line --regexp '^ +owner /var/lib/swtpm/\*\* rwk,$'
    done
}

@test "Ubuntu: swtpm20-service of this version holds the program, unit, settings and maintainer scripts of the repository" {
    require dpkg-deb
    for target in "${TARGETS[@]}"; do
        [[ $target == ubuntu-* ]] || continue
        deb=$DIST_DIR/$target/$(service_pkg "$target")
        run dpkg-deb -f "$deb" Version Architecture Depends
        assert_line "Version: $(pkg_version)"
        assert_line "Architecture: all"
        assert_line "Depends: swtpm (>= 0.10), systemd, kmod"
        check_service_deb "$deb" swtpm20
    done
}

@test "Fedora: swtpm20-service of this version, noarch, needs swtpm 0.10, holds the program, unit and settings of the repository" {
    require rpm
    is_target fedora || skip "fedora is not one of the targets"
    rpm=$DIST_DIR/fedora/$(service_pkg fedora)
    run rpm -qp --qf '%{VERSION}-%{RELEASE} %{ARCH}\n' "$rpm"
    assert_output "$(pkg_version)-1 noarch"
    run rpm -qp --requires "$rpm"
    assert_line "swtpm >= 0.10"
    assert_line kmod
    check_service_rpm "$rpm" swtpm20
}
