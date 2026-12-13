#!/usr/bin/env bats
# TPM 1.2, obsolete (make test-tpm12, not in the workflows): build.sh --tpm12
# and install.sh --tpm12 with stand-ins of the container engine, apt-get, dnf,
# sudo and systemctl, which record their calls.

setup() {
    load ../../../tests/test_helper
    BIN=$BATS_TEST_TMPDIR/bin
    LOG=$BATS_TEST_TMPDIR/calls
    export SWTPM_DIST_DIR=$BATS_TEST_TMPDIR/dist SWTPM_BUILD_DIR=$BATS_TEST_TMPDIR/build
    # common.sh took DIST_DIR before: dist_dir of these tests must not reach out/dist.
    # shellcheck disable=SC2034 # used by dist_dir of common.sh
    DIST_DIR=$SWTPM_DIST_DIR
    export STANDIN_LOG=$LOG CONTAINER_ENGINE=$BIN/engine
    for cmd in apt-get dnf systemctl; do
        stand_in "$cmd" <<EOF
#!/bin/sh
echo "$cmd \$*" >>"\$STANDIN_LOG"
EOF
    done
    stand_in sudo <<<$'#!/bin/sh\nexec "$@"'
    # The engine leaves the package of SERVICE in /out, as the container would.
    stand_in engine <<'EOF'
#!/usr/bin/env bash
echo "engine $*" >>"$STANDIN_LOG"
for ((i = 1; i <= $#; i++)); do
    [[ ${!i} == -v && ${*:i+1:1} == *:/out ]] && out=${*:i+1:1} && out=${out%:/out}
    [[ ${!i} == TARGET=* ]] && target=${!i#TARGET=}
    [[ ${!i} == SERVICE=* ]] && service=${!i#SERVICE=}
done
case "$target" in
    fedora) touch "$out/$service-service-$STANDIN_VERSION-1.noarch.rpm" ;;
    *) touch "$out/${service}-service_${STANDIN_VERSION}_all.deb" ;;
esac
EOF
    export PATH="$BIN:$PATH" STANDIN_VERSION
    STANDIN_VERSION=$(pkg_version)
}

# Writes packages $3... of service $2 of target $1 with their SHA256SUMS.
make_dist() {
    local dir file

    dir=$(dist_dir "$1" "$2")
    mkdir -p "$dir"
    for file in "${@:3}"; do
        echo "package $file" >"$dir/$file"
    done
    (cd "$dir" && sha256sum -- "${@:3}" >SHA256SUMS)
}

@test "build.sh --tpm12: swtpm12-service into out/dist/obsolete-tpm12, no libtpms and swtpm" {
    run "$ROOT_DIR/scripts/build.sh" --tpm12 ubuntu-24.04 fedora
    assert_success
    run cat "$LOG"
    assert_line --partial "-v $SWTPM_DIST_DIR/obsolete-tpm12/ubuntu-24.04:/out -e REBUILD=0 -e TARGET=ubuntu-24.04 -e SERVICE=swtpm12 "
    assert_line --partial "-v $SWTPM_DIST_DIR/obsolete-tpm12/fedora:/out -e REBUILD=0 -e TARGET=fedora -e SERVICE=swtpm12 "
    refute_line --partial /upstream
    run cat "$SWTPM_DIST_DIR/obsolete-tpm12/fedora/SHA256SUMS"
    assert_output --regexp "^[0-9a-f]{64}  swtpm12-service-$STANDIN_VERSION-1.noarch.rpm$"
    [[ -f $SWTPM_BUILD_DIR/ubuntu-24.04-tpm12.log ]] || fail "no build log"
    [[ ! -e $SWTPM_DIST_DIR/ubuntu-24.04 ]] || fail "packages of TPM 2.0 touched"
}

@test "install.sh --tpm12 on Ubuntu: libtpms and swtpm of TPM 2.0, swtpm12-service instead of swtpm20-service" {
    make_dist ubuntu-24.04 swtpm20 libtpms0_0.10.2+redist1_amd64.deb swtpm_0.10.2+redist1_amd64.deb swtpm20-service_1.0.0_all.deb
    make_dist ubuntu-24.04 swtpm12 swtpm12-service_1.0.0_all.deb
    SWTPM_TARGET=ubuntu-24.04 run "$ROOT_DIR/scripts/install.sh" --tpm12
    assert_success
    dir=$SWTPM_DIST_DIR/ubuntu-24.04
    run cat "$LOG"
    assert_line "apt-get install -y -qq --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold $dir/libtpms0_0.10.2+redist1_amd64.deb $dir/swtpm_0.10.2+redist1_amd64.deb $SWTPM_DIST_DIR/obsolete-tpm12/ubuntu-24.04/swtpm12-service_1.0.0_all.deb"
}

@test "install.sh --tpm12 on Fedora: swtpm12-service alone" {
    make_dist fedora swtpm20 swtpm20-service-1.0.0-1.noarch.rpm
    make_dist fedora swtpm12 swtpm12-service-1.0.0-1.noarch.rpm
    SWTPM_TARGET=fedora run "$ROOT_DIR/scripts/install.sh" --tpm12
    assert_success
    run cat "$LOG"
    assert_line "dnf install -y -q $SWTPM_DIST_DIR/obsolete-tpm12/fedora/swtpm12-service-1.0.0-1.noarch.rpm"
}

@test "install.sh --tpm12 without its packages: make build-tpm12" {
    make_dist fedora swtpm20 swtpm20-service-1.0.0-1.noarch.rpm
    SWTPM_TARGET=fedora run "$ROOT_DIR/scripts/install.sh" --tpm12
    assert_failure
    assert_output --partial "make build-tpm12"
}

@test "install.sh --tpm12 --remove: only swtpm12-service goes" {
    SWTPM_TARGET=ubuntu-22.04 run "$ROOT_DIR/scripts/install.sh" --tpm12 --remove
    assert_success
    run cat "$LOG"
    assert_line "apt-get remove -y swtpm12-service"
}
