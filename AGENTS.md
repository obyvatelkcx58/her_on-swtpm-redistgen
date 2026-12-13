# AGENTS.md

Read CONTRIBUTING.md first.

Unless explicitly overridden below, all instructions from CONTRIBUTING.md apply to AI agents.

## Overrides

- As an AI never ever do not `git commit`, `git push` anything into the git repository without human supervision or being asked to do so
  - Never commit/push/PR without asking first - devs they commits and pushes their own work, always
  - As developers we want to have full control of what is being pushed into git upstream branch
  - As developers we want to revise AI changes, understand them and eventually approve..
  - Without explicit human approval do not execute by yourself any remote state changing commands ie `gh` (pull requests, releases, workflow runs) or pushing a tag.
- Never install, remove or restart anything of swtpm on the developer's host without asking first (`make install`, `make uninstall` and their `-tpm12` twins, `apt-get`/`dnf` of the packages, `systemctl` on `swtpm20.service` or `swtpm12.service`): software of the host may use its TPM, and its state is the identity that software was provisioned with. `make test-os` and `make test-os-tpm12` are fine: their vTPMs are their own and go with their containers.
- Never introduce any new 3rd party dependencies without asking for approval.
- Never introduce any breaking change without asking for approval, highlighting it (changelog, docs etc) and without having important reason for doing so.
  - Breaking change from perspective of repository outcome/context: the packages (their names, what they install, the hosts they support), `swtpm20.service` (its links `/dev/swtpm20-tpm` and `/dev/swtpm20-tpmrm`, its modes, ports and state directory), the tarball of a release and the make targets with their variables
- Keep it generic: nothing of a particular user of this repository (company or product names, their hosts, paths or users) in the code, the packages or the docs, and no copyright headers.
- Never upload packages anywhere without being asked: a release comes from the release workflow, on a tag a developer pushes.
- Never add anything of TPM 1.2 (`obsolete/tpm12`, `*-tpm12`) to the workflows or the releases.
- Do not put comments everywhere, just in places wherever needed the most and flow cannot be inferred easily other way than reading the comment.
