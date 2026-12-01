# Deployment and bootstrap

Use [stow.md](../stow.md) for Unix and [windows.md](../windows.md) for Windows. Keep the package
trees, wrapper selection and path rules, tracked profiles, examples and fixtures in agreement. Check
the destination of generated files and local overrides, including when Stow could fold their parent
directory into a symlink. Dotter owns only the mappings selected through its wrapper.

- For Stow, run `TMPDIR=/tmp bash setup/tests/stow.Tests.sh` from the repository root on Linux. For
  Dotter, run `pwsh -NoProfile -File ./setup/tests/dotter.Tests.ps1` on Windows with Dotter.
  Exercise preview, deploy twice, a conflicting destination and selective undeploy. Inspect link
  targets, untouched sibling packages and machine-local files after each relevant operation.
- Preserve the Windows PowerShell 5.1 entrypoint for Scoop. The deployed shell profile and Dotter
  wrapper use PowerShell 7. For bootstrap changes, test the documented preview or use stub commands
  and a disposable target. Exercise a conflicting file with `--adopt` in the fixture’s `.stowrc` and
  check both the target and the checkout. Keep installers and deployment separate.
- For Python setup helpers and their tests, use
  [Python setup guidance](../.agents/skills/dotfiles-python-setup/SKILL.md).
