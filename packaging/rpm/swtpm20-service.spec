# swtpm20-service for Fedora 42 and later, built by scripts/build-in-container.sh:
# rpmbuild -bb --define "pkg_version <version>" swtpm20-service.spec
Name:           swtpm20-service
Version:        %{pkg_version}
Release:        1
Summary:        swtpm as the TPM 2.0 of this host
License:        Apache-2.0
URL:            https://github.com/obyvatelkcx58/her_on-swtpm-redistgen
BuildArch:      noarch
Source0:        swtpm-service
Source1:        swtpm20.service
Source2:        swtpm20.default
BuildRequires:  systemd-rpm-macros
Requires:       swtpm >= 0.10
Requires:       kmod
Requires:       /usr/bin/awk
Recommends:     swtpm-tools
%{?systemd_requires}

%description
swtpm20.service runs swtpm with the vTPM proxy of the kernel and links its
devices as /dev/swtpm20-tpm and /dev/swtpm20-tpmrm. Without the vTPM proxy it
falls back to TCP on 127.0.0.1:2321: Fedora's swtpm has no CUSE.

%prep

%build

%install
install -D -m 0755 %{SOURCE0} %{buildroot}%{_libexecdir}/swtpm20/swtpm20
install -D -m 0644 %{SOURCE1} %{buildroot}%{_unitdir}/swtpm20.service
install -D -m 0644 %{SOURCE2} %{buildroot}%{_sysconfdir}/default/swtpm20
install -d %{buildroot}%{_presetdir}
echo 'enable swtpm20.service' >%{buildroot}%{_presetdir}/80-swtpm20.preset

%post
%systemd_post swtpm20.service
if [ $1 -eq 1 ] && [ -d /run/systemd/system ]; then
    systemctl start swtpm20.service >/dev/null 2>&1 || :
fi

%preun
%systemd_preun swtpm20.service

%postun
%systemd_postun_with_restart swtpm20.service

%files
%dir %{_libexecdir}/swtpm20
%{_libexecdir}/swtpm20/swtpm20
%{_unitdir}/swtpm20.service
%{_presetdir}/80-swtpm20.preset
%config(noreplace) %{_sysconfdir}/default/swtpm20
