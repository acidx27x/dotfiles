#Requires -Version 7.0
# Run from the repository root: pwsh -NoProfile -File ./setup/tests/fzf-preview.Tests.ps1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$modulePath = Join-Path $PSScriptRoot '../../powershell/.config/powershell/conf.d/02-fzf.ps1'
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) "fzf preview $([Guid]::NewGuid())"
$previousEnvironment = @{}
foreach ($name in 'SHELL', 'FZF_DEFAULT_OPTS', 'FZF_DEFAULT_OPTS_FILE', 'PSModulePath') {
  $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
}

function Test-Command {
  param([string] $Name)
  return $Name -in 'fzf', 'rg', 'fd' -or ($Name -eq 'bat' -and $script:useBat)
}

function Invoke-FixtureBat {
  $script:batPath = $args[-1]
  Get-Content -LiteralPath $script:batPath
}

function Invoke-FixtureFzf {
  $script:pickerArguments = $args
  $script:pickerShell = $env:SHELL
  $global:LASTEXITCODE = 1
}

Set-Alias -Name bat -Value Invoke-FixtureBat
Set-Alias -Name fzf -Value Invoke-FixtureFzf

try {
  $env:PSModulePath = Join-Path $PSHOME 'Modules'
  $parentShell = (Get-Process -Id $PID).Path
  $env:SHELL = $parentShell
  $directory = Join-Path $testRoot 'fixture directory'
  [System.IO.Directory]::CreateDirectory($directory) | Out-Null
  $file = Join-Path $directory "owner's [sample].txt"
  [System.IO.File]::WriteAllText($file, 'sample content')
  $missing = Join-Path $directory "owner's [missing].txt"

  foreach ($script:useBat in @($false, $true)) {
    $env:FZF_DEFAULT_OPTS = ''
    . $modulePath
    if ($env:FZF_DEFAULT_OPTS -notmatch "--preview '([^']+)'") {
      throw 'Missing default preview.'
    }
    $template = $Matches[1]
    foreach ($path in @($file, $missing, $directory)) {
      # On Windows, fzf quotes entries for PowerShell with doubled apostrophes.
      $literal = "'" + $path.Replace("'", "''") + "'"
      $command = $template.Replace('{}', $literal)
      $script:batPath = $null
      $content = (& ([scriptblock]::Create($command))) -join "`n"
      $expected = if ($path -eq $file) { 'sample content' } else { '' }
      if ($content -cne $expected) {
        throw "Preview of '$path' returned unexpected content: $content"
      }
      $expectedBatPath = if ($script:useBat -and $path -eq $file) { $file } else { $null }
      if ($script:batPath -cne $expectedBatPath) {
        throw "Unexpected bat path for '$path': '$script:batPath'."
      }
    }

    foreach ($picker in 'ffd', 'frg') {
      & $picker
      if ($script:pickerShell -or $env:SHELL -cne $parentShell) {
        throw "$picker did not use the cmd.exe fallback and restore SHELL."
      }
      $previewIndex = [Array]::IndexOf($script:pickerArguments, '--preview')
      if ($previewIndex -lt 0) { throw "$picker inherited the default PowerShell preview." }
      $pickerPreview = $script:pickerArguments[$previewIndex + 1]
      if ($picker -eq 'ffd' -and $pickerPreview -notlike 'if "%FZF_PROMPT%"*') {
        throw 'ffd did not use its cmd.exe preview.'
      }
      if ($picker -eq 'frg' -and $pickerPreview -notlike '*{1}*') {
        throw 'frg did not preview the path field.'
      }
    }

    $env:SHELL = 'C:\Windows\System32\cmd.exe'
    $env:FZF_DEFAULT_OPTS = ''
    . $modulePath
    if (-not $env:FZF_DEFAULT_OPTS.Contains("--preview 'if exist {} if not exist {}\* (")) {
      throw 'The default preview did not respect cmd.exe.'
    }
    $env:SHELL = $parentShell
  }
  Write-Output '[PASS] PowerShell fzf preview tests completed.'
}
finally {
  foreach ($name in $previousEnvironment.Keys) {
    [Environment]::SetEnvironmentVariable($name, $previousEnvironment[$name])
  }
  if ([System.IO.Directory]::Exists($testRoot)) {
    [System.IO.Directory]::Delete($testRoot, $true)
  }
}
