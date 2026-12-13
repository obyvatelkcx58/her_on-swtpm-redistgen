#!/usr/bin/env bats
# scripts/build.sh with a stand-in container engine that records its arguments
# and leaves the package in /out as the container would: the image, mounts and
# settings of each target, the SHA256SUMS. No containers, no sources fetched.

setup() {
    load test_helper
    BIN=$BATS_TEST_TMPDIR/bin
    export SWTPM_DIST_DIR=$BATS_TEST_TMPDIR/dist SWTPM_BUILD_DIR=$BATS_TEST_TMPDIR/build
    export STANDIN_LOG=$BATS_TEST_TMPDIR/calls CONTAINER_ENGINE=$BIN/engine
    stand_in engine <<'EOF'
#!/usr/bin/env bash
echo "engine $*" >>"$STANDIN_LOG"
for ((i = 1; i <= $#; i++)); do
    [[ ${!i} == -v && ${*:i+1:1} == *:/out ]] && out=${*:i+1:1} && out=${out%:/out}
    [[ ${!i} == TARGET=* ]] && target=${!i#TARGET=}
done
case "$target" in
    fedora) touch "$out/swtpm20-service-$STANDIN_VERSION-1.noarch.rpm" ;;
    *) touch "$out/swtpm20-service_${STANDIN_VERSION}_all.deb" ;;
esac
EOF
    STANDIN_VERSION=$(pkg_version)
    export STANDIN_VERSION
}

@test "an unknown target: nothing built" {
    run "$ROOT_DIR/scripts/build.sh" fedora centos-9
    assert_failure
    assert_output --partial "unknown target centos-9"
    [[ ! -e $STANDIN_LOG ]] || fail "$(cat "$STANDIN_LOG")"
}

@test "fedora: in the oldest Fedora release, the repository read-only, then its SHA256SUMS" {
    run "$ROOT_DIR/scripts/build.sh" fedora
    assert_success
    run cat "$STANDIN_LOG"
    assert_line --regexp "^engine run --rm --security-opt label=disable -v $ROOT_DIR:/src:ro -v $SWTPM_DIST_DIR/fedora:/out -e REBUILD=0 -e TARGET=fedora -e SERVICE=swtpm20 -e NOCHECK= -e SOURCE_DATE_EPOCH=[0-9]+ registry.fedoraproject.org/fedora:${FEDORA_RELEASES[0]} bash /src/scripts/build-in-container.sh$"
    run cat "$SWTPM_DIST_DIR/fedora/SHA256SUMS"
    assert_output --regexp "^[0-9a-f]{64}  swtpm20-service-$STANDIN_VERSION-1.noarch.rpm$"
    [[ -f $SWTPM_BUILD_DIR/fedora.log ]] || fail "no build log"
}

@test "Ubuntu with libtpms and swtpm of the pinned versions in out/dist: they stay, swtpm20-service is built" {
    dir=$SWTPM_DIST_DIR/ubuntu-24.04
    mkdir -p "$dir"
    while read -r deb; do
        head -c 2048 /dev/zero >"$dir/$deb"
    done < <(upstream_debs ubuntu-24.04)
    run "$ROOT_DIR/scripts/build.sh" ubuntu-24.04
    assert_success
    run cat "$STANDIN_LOG"
    assert_line --partial "-e REBUILD=0 -e TARGET=ubuntu-24.04"
    assert_line --partial "docker.io/library/ubuntu:24.04 bash /src/scripts/build-in-container.sh"
    refute_line --partial /upstream
    [[ ! -e $SWTPM_BUILD_DIR/src ]] || fail "sources fetched"
    run cat "$dir/SHA256SUMS"
    assert_equal "${#lines[@]}" 5
}

@test "no target given: those of SWTPM_TARGETS" {
    SWTPM_TARGETS=fedora run "$ROOT_DIR/scripts/build.sh"
    assert_success
    run cat "$STANDIN_LOG"
    assert_equal "${#lines[@]}" 1
    assert_line --partial "-e TARGET=fedora "
}
