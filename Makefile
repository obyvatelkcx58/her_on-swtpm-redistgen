SHELL := /usr/bin/env bash

.DEFAULT_GOAL := help

REPO_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))

# Targets of build, test-dist and test-os, default all: ubuntu-22.04 ubuntu-24.04 ubuntu-26.04 fedora.
TARGETS ?=
export SWTPM_TARGETS := $(TARGETS)
# Images of test-os, default those of TARGETS (each Ubuntu target, Fedora 42 to 45 for fedora), e.g.
# IMAGES="ubuntu:24.04 registry.fedoraproject.org/fedora:43".
IMAGES ?=
# docker or podman for build and test-os (default: docker when it runs, else podman).
ifneq ($(CONTAINER_ENGINE),)
export CONTAINER_ENGINE
endif
# REBUILD=1: build builds libtpms and swtpm again; NOCHECK=1: without their test suites.
export REBUILD NOCHECK

BATS := $(REPO_ROOT)/tests/bats/bats-core/bin/bats
PREREQ := $(REPO_ROOT)/scripts/prereq.sh
SCRIPTS := scripts/*.sh packaging/swtpm-service tests/os/prepare.sh
MAINTAINER_SCRIPTS := packaging/deb/postinst packaging/deb/prerm packaging/deb/postrm
TARBALL := swtpm-redist-$(shell tr -d '[:space:]' <'$(REPO_ROOT)/version')

.PHONY: help \
	prereq \
	build \
	install \
	uninstall \
	tarball \
	build-tpm12 \
	install-tpm12 \
	uninstall-tpm12 \
	test-tpm12 \
	test-dist-tpm12 \
	test-os-tpm12 \
	test-host-tpm12 \
	lint \
	bats-init \
	test-bats \
	test-dist \
	test-os \
	test-host \
	test \
	t \
	pre-commit-install \
	pre-commit-run \
	clean

help: ## Show available targets
	@grep -hE '^[a-zA-Z0-9_-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "} {printf "  %-20s %s\n", $$1, $$2}'

prereq: ## Install what this host misses (apt-get: Ubuntu, WSL; dnf: Fedora) and check its kernel for swtpm20: the vTPM proxy, CUSE on WSL; the other targets install their part on their own
	$(PREREQ) all

build: ## Build the packages of TARGETS (default all: ubuntu-22.04 ubuntu-24.04 ubuntu-26.04 fedora) into out/dist, in containers; libtpms and swtpm only when missing there (REBUILD=1: again, NOCHECK=1: without their tests)
	@$(PREREQ) build
	$(REPO_ROOT)/scripts/build.sh

install: ## Install the packages of out/dist for this host (sudo), which start swtpm20.service: /dev/swtpm20-tpm and /dev/swtpm20-tpmrm
	@$(PREREQ) install
	$(REPO_ROOT)/scripts/install.sh

uninstall: ## Remove swtpm20-service and so swtpm20.service (sudo); swtpm, libtpms and the TPM state in /var/lib/swtpm/swtpm20 stay
	$(REPO_ROOT)/scripts/install.sh --remove

# What a release attaches: the packages of TPM 2.0 with install.sh, which installs them as from a checkout.
tarball: ## Pack the packages of out/dist (TPM 2.0) with scripts/install.sh into out/swtpm-redist-<version>.tar.gz
	@[[ -n $$(ls '$(REPO_ROOT)/out/dist' 2>/dev/null) ]] || { echo "ERROR: no packages in out/dist: make build" >&2; exit 1; }
	tar -C '$(REPO_ROOT)' -czf '$(REPO_ROOT)/out/$(TARBALL).tar.gz' --owner=0 --group=0 --numeric-owner --sort=name \
		--exclude=out/dist/obsolete-tpm12 --transform 's|^|$(TARBALL)/|' \
		version scripts/common.sh scripts/install.sh out/dist
	@echo "out/$(TARBALL).tar.gz: sudo $(TARBALL)/scripts/install.sh once extracted"

# TPM 1.2, obsolete (obsolete/tpm12): its packages are out/dist/obsolete-tpm12, its tests run in none of the workflows.
build-tpm12: ## TPM 1.2, obsolete: build swtpm12-service of TARGETS into out/dist/obsolete-tpm12, in containers (libtpms and swtpm are those of build)
	@$(PREREQ) build
	$(REPO_ROOT)/scripts/build.sh --tpm12

install-tpm12: ## TPM 1.2, obsolete: install libtpms, swtpm and swtpm12-service of out/dist for this host (sudo), which start swtpm12.service: /dev/swtpm12-tpm
	@$(PREREQ) install
	$(REPO_ROOT)/scripts/install.sh --tpm12

uninstall-tpm12: ## TPM 1.2, obsolete: remove swtpm12-service and so swtpm12.service (sudo); swtpm, libtpms and /var/lib/swtpm/swtpm12 stay
	$(REPO_ROOT)/scripts/install.sh --tpm12 --remove

test-tpm12: bats-init ## TPM 1.2, obsolete: lint and the bats tests of obsolete/tpm12 with stand-ins; in none of the workflows
	@$(PREREQ) test
	shellcheck -x obsolete/tpm12/tests/*.bats
	$(BATS) --print-output-on-failure obsolete/tpm12/tests/swtpm12.bats obsolete/tpm12/tests/scripts.bats

test-dist-tpm12: bats-init ## TPM 1.2, obsolete: check the packages of out/dist/obsolete-tpm12 of TARGETS after make build-tpm12
	@$(PREREQ) test
	$(BATS) --print-output-on-failure obsolete/tpm12/tests/dist.bats

test-os-tpm12: bats-init ## TPM 1.2, obsolete: test-os for swtpm12-service (obsolete/tpm12/tests/os.bats)
	@$(PREREQ) build
	$(REPO_ROOT)/scripts/test-os.sh --tpm12 $(IMAGES)

test-host-tpm12: bats-init ## TPM 1.2, obsolete: check swtpm12.service of this host after make install-tpm12 (sudo)
	$(BATS) --print-output-on-failure obsolete/tpm12/tests/host.bats

lint: ## Check the shell scripts and the bats tests (bash -n, sh -n, shellcheck)
	@$(PREREQ) test
	bash -n $(SCRIPTS)
	sh -n $(MAINTAINER_SCRIPTS)
	shellcheck -x $(SCRIPTS) $(MAINTAINER_SCRIPTS) tests/*.bash tests/*.bats tests/*/*.bats

# The bats submodules are pinned to tags (.gitmodules); --checkout checks them
# out even where submodule.<name>.update says otherwise.
bats-init: ## Check out the bats engine and helper submodules (tests/bats)
	git -C '$(REPO_ROOT)' submodule update --init --checkout tests/bats

test-bats: bats-init ## Run the bats tests of the scripts and of swtpm20 in tests/, with stand-ins: no root, no containers
	@$(PREREQ) test
	$(BATS) --print-output-on-failure tests

test-dist: bats-init ## Check the packages of out/dist of TARGETS after make build: names and versions, SHA256SUMS, swtpm with CUSE, the files and dependencies of swtpm20-service
	@$(PREREQ) test
	$(BATS) --print-output-on-failure tests/dist

test-os: bats-init ## Install the packages of out/dist in containers of IMAGES (default those of TARGETS: Ubuntu 22.04, 24.04, 26.04, Fedora 42 to 45) and run swtpm20 there: socket; CUSE and vTPM proxy when this host has /dev/cuse and /dev/vtpmx (docker)
	@$(PREREQ) build
	$(REPO_ROOT)/scripts/test-os.sh $(IMAGES)

test-host: bats-init ## Check swtpm20.service of this host after make install: active, its devices, a TPM command (sudo)
	$(BATS) --print-output-on-failure tests/host

test: lint test-bats ## Run lint and test-bats (make build, then test-dist and test-os check the packages)

t: ## Alias for test
	$(MAKE) test

pre-commit-install: ## (Re)install the pre-commit hooks of .pre-commit-config.yaml, once per clone
	pre-commit uninstall 2>/dev/null || true
	pre-commit install --install-hooks

pre-commit-run: ## Run pre-commit against all files in the current repository no matter their git status is and whether they are staged or not
	pre-commit run --all-files

clean: ## Remove out/: the packages, the upstream sources, the build logs and the tarball
	rm -rf '$(REPO_ROOT)/out'
