# ~/.config/powershell/conf.d/04-worktrunk.ps1
# Worktrunk directory switching and completion.

# Bind git-wt so completion and the wrapper resolve the same executable.
if (Test-Command git-wt) {
  $worktrunkInit = git-wt config shell init powershell --cmd git-wt | Out-String
  if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrWhiteSpace($worktrunkInit)) {
    Invoke-Expression $worktrunkInit
  }
  else {
    Write-Warning "$($MyInvocation.MyCommand.Name): Worktrunk init failed"
  }
  Remove-Variable worktrunkInit
}
