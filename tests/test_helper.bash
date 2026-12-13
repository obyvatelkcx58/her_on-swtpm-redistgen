#!/usr/bin/env bash
# Loaded by the bats tests (load test_helper, load ../test_helper): assertions,
# ROOT_DIR, the helpers of scripts/common.sh and stand-ins.

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC2034
ROOT_DIR="$(cd "$TESTS_DIR/.." && pwd)"
load "$TESTS_DIR/bats/bats-support/load"
load "$TESTS_DIR/bats/bats-assert/load"
# shellcheck source=scripts/common.sh
. "$ROOT_DIR/scripts/common.sh"

# Skips the test unless the commands are there.
require() {
    local cmd

    for cmd in "$@"; do
        command -v "$cmd" >/dev/null || skip "needs $cmd"
    done
}

# Succeeds when $1 is one of TARGETS (SWTPM_TARGETS).
is_target() {
    [[ " ${TARGETS[*]} " == *" $1 "* ]]
}

# Succeeds when TCP port $1 listens on this host.
port_listens() {
    local port

    printf -v port ':%04X' "$1"
    awk -v port="$port" '$4 == "0A" && substr($2, length($2) - 4) == port { found = 1 }
        END { exit !found }' /proc/net/tcp /proc/net/tcp6 2>/dev/null
}

# A TCP port that is free, as the next one: the TPM and its control channel.
free_port() {
    local port

    while :; do
        port=$((20000 + RANDOM % 30000))
        port_listens "$port" || port_listens "$((port + 1))" || break
    done
    echo "$port"
}

# Writes the executable stand-in $1 into directory BIN from stdin.
stand_in() {
    mkdir -p "$BIN"
    cat >"$BIN/$1"
    chmod +x "$BIN/$1"
}

# Links the commands of the host into BIN, for tests on a PATH of BIN alone.
host_commands() {
    local cmd

    mkdir -p "$BIN"
    for cmd in "$@"; do
        ln -sf "$(command -v "$cmd")" "$BIN/$cmd"
    done
}

# For the tests of packaging/swtpm-service run as service $1 (swtpm20 or
# swtpm12): PROGRAM, a link of that name to it; stand-ins of swtpm and modprobe
# in BIN, which record their calls in LOG; DEV, a device directory of its own.
#   swtpm: chardev makes tpm7 (and tpmrm7 with --tpm2) and prints it as the
#     vTPM proxy does, cuse goes into the background and makes its device,
#     socket listens on its port; STANDIN_CUSE=1: built with CUSE,
#     STANDIN_EXIT=1: chardev ends by itself after a moment
#   modprobe: loads the modules of STANDIN_MODULES, their device appears
service_setup() {
    PROGRAM=$BATS_TEST_TMPDIR/libexec/$1
    BIN=$BATS_TEST_TMPDIR/bin
    DEV=$BATS_TEST_TMPDIR/dev
    LOG=$BATS_TEST_TMPDIR/calls
    mkdir -p "$DEV" "${PROGRAM%/*}"
    ln -s "$ROOT_DIR/packaging/swtpm-service" "$PROGRAM"
    export PATH="$BIN:$PATH" STANDIN_LOG=$LOG SWTPM_DEV_DIR=$DEV SWTPM_TIMEOUT=5
    export STATE_DIRECTORY=$BATS_TEST_TMPDIR/state RUNTIME_DIRECTORY=$BATS_TEST_TMPDIR/run
    unset SWTPM_MODE SWTPM_CTRL_PORT SWTPM_SERVER_PORT SWTPM_NAME
    RUN_PID=

    stand_in swtpm <<'EOF'
#!/usr/bin/env bash
echo "swtpm $*" >>"$STANDIN_LOG"
option() { local arg; for arg in "$@"; do [[ $arg == "$1"* && $arg != "$1" ]] && echo "${arg#"$1"}"; done; }
case "$1" in
    chardev)
        printf 'New TPM device: %s/tpm7 (major/minor = 10/7)\n' "$SWTPM_DEV_DIR"
        touch "$SWTPM_DEV_DIR/tpm7"
        [[ " $* " == *" --tpm2 "* ]] && touch "$SWTPM_DEV_DIR/tpmrm7"
        trap 'rm -f "$SWTPM_DEV_DIR/tpm7" "$SWTPM_DEV_DIR/tpmrm7"; exit 0' TERM
        for ((i = 0; i < 300; i++)); do
            sleep 0.1
            [[ -n ${STANDIN_EXIT:-} && $i == 5 ]] && exit 3
        done
        ;;
    cuse)
        if [[ $2 == --help ]]; then
            [[ -n ${STANDIN_CUSE:-} ]] && exit 0
            echo "Unsupported TPM interface type 'cuse'." >&2
            exit 1
        fi
        for ((i = 1; i < $#; i++)); do
            j=$((i + 1))
            [[ ${!i} == -n ]] && name=${!j}
        done
        pidfile=$(option file= "${@:2}")
        (
            trap 'rm -f "$SWTPM_DEV_DIR/$name"; exit 0' TERM
            touch "$SWTPM_DEV_DIR/$name"
            echo "$BASHPID" >"$pidfile"
            for ((i = 0; i < 300; i++)); do sleep 0.1; done
        ) </dev/null >/dev/null 2>&1 &
        ;;
    socket)
        port=$(option type=tcp,port= "$@" | head -n 1)
        exec python3 -c 'import signal, socket, sys
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", int(sys.argv[1])))
s.listen()
signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
signal.pause()' "$port"
        ;;
esac
EOF
    stand_in modprobe <<'EOF'
#!/usr/bin/env bash
echo "modprobe $*" >>"$STANDIN_LOG"
[[ " ${STANDIN_MODULES:-} " == *" $1 "* ]] || exit 1
case "$1" in
    tpm_vtpm_proxy) touch "$SWTPM_DEV_DIR/vtpmx" ;;
    cuse) touch "$SWTPM_DEV_DIR/cuse" ;;
esac
EOF
}

# Starts PROGRAM run in the background (RUN_PID), its log in RUN_LOG, and waits
# until it is ready.
service_start() {
    RUN_LOG=$BATS_TEST_TMPDIR/run.log
    "$PROGRAM" run >"$RUN_LOG" 2>&1 3>&- &
    RUN_PID=$!
    run "$PROGRAM" wait
    assert_success
}

# SIGTERM, as systemd sends it; RUN_STATUS is the exit status of run.
# shellcheck disable=SC2034 # for the tests
service_stop() {
    RUN_STATUS=0
    kill -TERM "$RUN_PID"
    wait "$RUN_PID" || RUN_STATUS=$?
    RUN_PID=
}

# Stops a run that a failed test left.
service_teardown() {
    if [[ -n ${RUN_PID:-} ]]; then
        kill -TERM "$RUN_PID" 2>/dev/null || true
        wait "$RUN_PID" 2>/dev/null || true
    fi
}

# Fails unless deb $1 of service $2 holds the program, unit, settings and
# maintainer scripts of the repository as make build puts them there.
check_service_deb() {
    local deb=$1 service=$2 sources tree script

    sources=$(service_dir "$service")
    tree=$(mktemp -d -p "$BATS_TEST_TMPDIR")/root
    dpkg-deb -R "$deb" "$tree"
    cmp -s "$ROOT_DIR/packaging/swtpm-service" "$tree/usr/libexec/$service/$service" ||
        fail "${deb##*/}: /usr/libexec/$service/$service is not packaging/swtpm-service: make build"
    [[ -x $tree/usr/libexec/$service/$service ]] || fail "${deb##*/}: the program is not executable"
    cmp -s "$sources/$service.service" "$tree/usr/lib/systemd/system/$service.service" ||
        fail "${deb##*/}: its unit is not $sources/$service.service: make build"
    cmp -s "$sources/$service.default" "$tree/etc/default/$service" ||
        fail "${deb##*/}: its settings are not $sources/$service.default: make build"
    for script in postinst prerm postrm; do
        cmp -s <(render_template "$ROOT_DIR/packaging/deb/$script" "$service") "$tree/DEBIAN/$script" ||
            fail "${deb##*/}: its $script is not packaging/deb/$script: make build"
    done
    assert_equal "$(cat "$tree/DEBIAN/conffiles")" "/etc/default/$service"
}

# Fails unless rpm $1 of service $2 holds the program, unit and settings of the
# repository as make build puts them there.
check_service_rpm() {
    local rpm=$1 service=$2 sources pair digest

    sources=$(service_dir "$service")
    # --dump: path size mtime sha256 mode owner group config ...
    run rpm -qp --dump "$rpm"
    assert_success
    for pair in "$ROOT_DIR/packaging/swtpm-service:/usr/libexec/$service/$service" \
        "$sources/$service.service:/usr/lib/systemd/system/$service.service" \
        "$sources/$service.default:/etc/default/$service"; do
        # rpmbuild of Fedora makes #!/usr/bin/env bash #!/usr/bin/bash (brp-mangle-shebangs).
        digest=$(sed '1s|^#!/usr/bin/env bash$|#!/usr/bin/bash|' "${pair%%:*}" | sha256sum | cut -d' ' -f1)
        assert_line --regexp "^${pair#*:} [0-9]+ [0-9]+ $digest "
    done
    assert_line --regexp "^/usr/lib/systemd/system-preset/80-$service.preset "
    assert_line --regexp "^/etc/default/$service [0-9]+ [0-9]+ [0-9a-f]+ 0100644 root root 1 "
}
