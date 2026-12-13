# swtpm12-service (TPM 1.2, obsolete) for Fedora 42 and later, built by
# scripts/build-in-container.sh: rpmbuild -bb --define "pkg_version <version>" swtpm12-service.spec
Name:           swtpm12-service
Version:        %{pkg_version}
Release:        1
Summary:        swtpm as a TPM 1.2 of this host (obsolete)
License:        Apache-2.0
URL:            https://github.com/obyvatelkcx58/her_on-swtpm-redistgen
BuildArch:      noarch
Source0:        swtpm-service
Source1:        swtpm12.service
Source2:        swtpm12.default
BuildRequires:  systemd-rpm-macros
Requires:       swtpm >= 0.10
Requires:       kmod
Requires:       /usr/bin/awk
Recommends:     swtpm-tools
%{?systemd_requires}

%description
swtpm12.service runs swtpm as a TPM 1.2 with the vTPM proxy of the kernel and
links its device as /dev/swtpm12-tpm. TPM 1.2 is obsolete: swtpm20-service
gives the TPM 2.0 of today's software.

%prep

%build

%install
install -D -m 0755 %{SOURCE0} %{buildroot}%{_libexecdir}/swtpm12/swtpm12
install -D -m 0644 %{SOURCE1} %{buildroot}%{_unitdir}/swtpm12.service
install -D -m 0644 %{SOURCE2} %{buildroot}%{_sysconfdir}/default/swtpm12
install -d %{buildroot}%{_presetdir}
echo 'enable swtpm12.service' >%{buildroot}%{_presetdir}/80-swtpm12.preset

%post
%systemd_post swtpm12.service
if [ $1 -eq 1 ] && [ -d /run/systemd/system ]; then
    systemctl start swtpm12.service >/dev/null 2>&1 || :
fi

%preun
%systemd_preun swtpm12.service

%postun
%systemd_postun_with_restart swtpm12.service

%files
%dir %{_libexecdir}/swtpm12
%{_libexecdir}/swtpm12/swtpm12
%{_unitdir}/swtpm12.service
%{_presetdir}/80-swtpm12.preset
%config(noreplace) %{_sysconfdir}/default/swtpm12
