settings
{
	priority=1
	exclude.where = !process.is_explorer
	showdelay = 200
	// Options to allow modification of system items
	modify.remove.duplicate=1
	tip.enabled=true
}

import 'imports/theme.nss'
// Match the modern theme's Windows 11 Acrylic effect on Windows 10.
theme.background.effect=if(sys.is10, 3, auto)
import 'imports/images.nss'

$scoop_pwsh = "{{SCOOP}}\\apps\\pwsh\\current\\pwsh.exe"
$scoop_wezterm = "{{SCOOP}}\\apps\\wezterm-nightly\\current\\wezterm-gui.exe"
$scoop_wt = "{{SCOOP}}\\apps\\windows-terminal\\current\\wt.exe"
$scoop_preview = "{{SCOOP}}\\apps\\windows-terminal-preview\\current\\wt.exe"
$scoop_bash = "{{SCOOP}}\\apps\\git\\current\\git-bash.exe"

// Hide matching Explorer shortcuts only while their replacements are available.
modify(where=io.file.exists(scoop_pwsh) and
  str.equals(this.name, ["powershell core", "powershell 7"]) vis=vis.remove)
modify(where=io.file.exists(scoop_wezterm) and
  str.equals(this.name, ["open with wezterm", "open wezterm here", "wezterm here"]) vis=vis.remove)
modify(where=io.file.exists(scoop_wt) and
  str.equals(this.name, ["open in terminal", "open in windows terminal"]) vis=vis.remove)
modify(where=io.file.exists(scoop_preview) and
  str.equals(this.name, "open in windows terminal preview") vis=vis.remove)
modify(where=io.file.exists(scoop_bash) and
  str.equals(this.name, ["open git bash here", "git bash here"]) vis=vis.remove)

modify(mode=mode.multiple find="Scan with Microsoft Defender*" vis=vis.remove)

import 'imports/modify.nss'

menu(mode="multiple" title="Pin/Unpin" image=icon.pin)
{
}

menu(mode="multiple" title=title.more_options image=icon.more_options)
{
}

menu(type='*' where=(sel.count or sel.back or wnd.is_taskbar or wnd.is_edit)
  title=title.terminal sep='top' image=icon.run_with_powershell)
{
  $tip_run_admin = ["Press SHIFT to run " + this.title + " as administrator", tip.warning, 1.0]
  $has_admin = key.shift() or key.rbutton()
  $terminal_dir = if(sel.count or sel.back, sel.dir, user.dir)

  item(title=title.command_prompt tip=tip_run_admin admin=has_admin image
    cmd='cmd.exe' args='/K TITLE Command Prompt &ver& PUSHD "@terminal_dir"')
  item(title=title.windows_powershell tip=tip_run_admin admin=has_admin image
    cmd='powershell.exe' dir=terminal_dir)
  item(where=io.file.exists(scoop_pwsh) title="PowerShell 7" tip=tip_run_admin admin=has_admin image
    cmd=scoop_pwsh args='-NoLogo -WorkingDirectory "@terminal_dir\."')
  item(where=io.file.exists(scoop_wezterm) title="WezTerm" tip=tip_run_admin admin=has_admin image
    cmd=scoop_wezterm args='start --cwd "@terminal_dir\."')
  item(where=io.file.exists(scoop_wt) or package.exists("WindowsTerminal")
    title=title.windows_terminal tip=tip_run_admin admin=has_admin image
    cmd=if(io.file.exists(scoop_wt), scoop_wt, 'wt.exe') args='-d "@terminal_dir\."')
  item(where=io.file.exists(scoop_preview) title="Windows Terminal Preview"
    tip=tip_run_admin admin=has_admin image cmd=scoop_preview args='-d "@terminal_dir\."')
  item(where=io.file.exists(scoop_bash) title="Git Bash" tip=tip_run_admin admin=has_admin image
    cmd=scoop_bash args='--cd="@terminal_dir\."')
}

import 'imports/file-manage.nss'
import 'imports/develop.nss'
import 'imports/goto.nss'
import 'imports/taskbar.nss'
