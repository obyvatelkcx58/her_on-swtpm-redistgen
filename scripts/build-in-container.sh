#!/usr/bin/env bash
# Runs inside a container, hence no docker here: build.sh starts it as
#   docker|podman run --rm -v <repository>:/src:ro -v <out dir>:/out ... \
#       <image of TARGET> bash /src/scripts/build-in-container.sh
# from the plain images of the distributions (target_image of common.sh), no
# Dockerfile: this script installs what the build needs, the container goes
# afterwards. The repository is in /src and the upstream sources in /upstream
# (read-only), the directory of the packages of SERVICE of TARGET in /out: it
# builds them there.
#
# Environment: TARGET; SERVICE swtpm20 (default: swtpm20-service, and libtpms
# and swtpm with REBUILD=1) or swtpm12 (swtpm12-service only, TPM 1.2,
# obsolete); NOCHECK=1 skips the test suites of libtpms and swtpm;
# SOURCE_DATE_EPOCH; HOST_UID and HOST_GID own the packages (docker).
set -euo pipefail

# shellcheck source=scripts/common.sh
. /src/scripts/common.sh

target=${TARGET:-}
service=${SERVICE:-swtpm20}
sources=$(service_dir "$service") || die "SERVICE must be swtpm20 or swtpm12, not '$service'"
work=/build
version=$(pkg_version)

# Runs the package manager command $@, its output shown only when it fails.
quietly() {
    local output

    output=$("$@" 2>&1) || {
        printf '%s\n' "$output" >&2
        return 1
    }
}

# The files of $service-service under directory $1: the program under its name.
install_service() {
    install -D -m 0755 /src/packaging/swtpm-service "$1/usr/libexec/$service/$service"
    install -D -m 0644 "$sources/$service.service" "$1/usr/lib/systemd/system/$service.service"
    install -D -m 0644 "$sources/$service.default" "$1/etc/default/$service"
}

# Builds the Debian packages of upstream source $1 in $work, with the upstream
# fixes of packaging/patches/$1.
build_upstream() {
    local patch

    cp -a "/upstream/$1" "$work/$1"
    cd "$work/$1"
    for patch in /src/packaging/patches/"$1"/*.patch; do
        [[ -e $patch ]] && patch -p1 --quiet <"$patch"
    done
    sed -i "1s/(\([^)]*\))/(\1+redist$REDIST_BUILD)/" debian/changelog
    if [[ $1 == swtpm ]]; then
        # CUSE: the fallback of swtpm20 without the vTPM proxy of the kernel (WSL).
        sed -i 's/--without-cuse/--with-cuse/' debian/rules
        sed -i 's|^\( *\)owner /dev/vtpmx rw,|&\n\1/dev/cuse rw,|' debian/usr.bin.swtpm
        if ! grep -q -- '--with-cuse' debian/rules || ! grep -q '/dev/cuse rw,' debian/usr.bin.swtpm; then
            die "swtpm $SWTPM_VERSION: its debian/ changed, CUSE is not turned on"
        fi
        # The postinst of swtpm-tools creates the user tss with addgroup and adduser.
        sed -i '/^Package: swtpm-tools/,/^$/ s/^Depends: /Depends: adduser,\n         /' debian/control
        grep -q '^Depends: adduser,' < <(awk '/^Package: swtpm-tools/,/^$/' debian/control) ||
            die "swtpm $SWTPM_VERSION: its debian/control changed, swtpm-tools does not depend on adduser"
    fi
    DEB_BUILD_OPTIONS="parallel=$(nproc)"
    export DEB_BUILD_OPTIONS
    if [[ ${NOCHECK:-} == 1 ]]; then
        DEB_BUILD_OPTIONS+=" nocheck"
        sed -i '/^override_dh_auto_test:/,/^$/d' debian/rules
    fi
    quietly apt-get build-dep -y ./
    dpkg-buildpackage -b -us -uc
    cd "$work"
}

build_ubuntu() {
    local stage=$work/$service-service deb script

    export DEBIAN_FRONTEND=noninteractive
    quietly apt-get update
    quietly apt-get install -y --no-install-recommends dpkg-dev
    if [[ $service == swtpm20 && ${REBUILD:-} == 1 ]]; then
        build_upstream libtpms
        quietly apt-get install -y "$work"/libtpms0_*.deb "$work"/libtpms-dev_*.deb
        build_upstream swtpm
        rm -f /out/libtpms*.deb /out/swtpm_*.deb /out/swtpm-libs_*.deb /out/swtpm-tools_*.deb
        while read -r deb; do
            cp "$work/$deb" /out/
        done < <(upstream_debs "$target")
    fi

    install_service "$stage"
    install -d "$stage/DEBIAN"
    for script in postinst prerm postrm; do
        render_template "/src/packaging/deb/$script" "$service" >"$stage/DEBIAN/$script"
        chmod 0755 "$stage/DEBIAN/$script"
    done
    echo "/etc/default/$service" >"$stage/DEBIAN/conffiles"
    sed -e "s/@VERSION@/$version/" -e "s/@SIZE@/$(du -sk --exclude=DEBIAN "$stage" | cut -f1)/" \
        "$sources/deb/control" >"$stage/DEBIAN/control"
    rm -f "/out/$service-service_"*.deb
    dpkg-deb --root-owner-group --build "$stage" "/out/$(service_pkg "$target" "$service")"
}

build_fedora() {
    local top=$work/rpm

    quietly dnf -y install rpm-build systemd-rpm-macros
    mkdir -p "$top/SOURCES"
    cp /src/packaging/swtpm-service "$sources/$service.service" "$sources/$service.default" "$top/SOURCES/"
    rpmbuild -bb --define "_topdir $top" --define "pkg_version $version" \
        --define "use_source_date_epoch_as_buildtime 1" --define "clamp_mtime_to_source_date_epoch 1" \
        "$sources/rpm/$service-service.spec"
    rm -f "/out/$service-service-"*.rpm
    cp "$top/RPMS/noarch/$(service_pkg fedora "$service")" /out/
}

mkdir -p "$work"
case "$target" in
    ubuntu-*) build_ubuntu ;;
    fedora) build_fedora ;;
    *) die "TARGET must be one of: ${ALL_TARGETS[*]}" ;;
esac
if [[ -n ${HOST_UID:-} ]]; then
    chown -R "$HOST_UID:${HOST_GID:-$HOST_UID}" /out
fi
