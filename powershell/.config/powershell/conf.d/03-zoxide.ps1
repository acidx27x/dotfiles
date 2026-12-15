# ~/.config/powershell/conf.d/03-zoxide.ps1
# zoxide directory navigation.

if (Test-Command zoxide) {
  if ($IsWindows -and $null -eq $env:_ZO_FZF_OPTS) {
    # zoxide replaces its built-in fzf options when _ZO_FZF_OPTS is set.
    $env:_ZO_FZF_OPTS = @(
      $env:FZF_DEFAULT_OPTS
      '--exact --no-sort --bind=ctrl-z:ignore,btab:up,tab:down --cycle --keep-right'
      '--border=sharp --height=45% --info=inline --layout=reverse --tabstop=1 --exit-0'
      '--preview "Get-ChildItem -LiteralPath {2..} -Name"'
    ) -join ' '
  }

  zoxide init powershell --cmd z |
    Out-String |
    Invoke-Expression
}
