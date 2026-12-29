# Windows counterpart of install.sh. Supports the same environment variables:
# INSTALL_DIR, VERSION and DRY_RUN.
#
# This script is meant to be piped into iex, so it runs in the user's session:
#   - everything is inside a script block to avoid leaking variables into it
#   - errors are thrown, because calling exit would close the user's terminal

& {
  $ErrorActionPreference = 'Stop'
  # The progress bar makes downloads very slow in Windows PowerShell
  $ProgressPreference = 'SilentlyContinue'

  $repo = 'AleksaC/tffumpt'
  $dryRun = $env:DRY_RUN -and $env:DRY_RUN -ne 'false'

  ## Platform detection

  if ([Environment]::OSVersion.Platform -ne 'Win32NT') {
    throw 'This script only supports Windows. Use install.sh on other operating systems.'
  }

  # The PROCESSOR_ARCHITECTURE variable of the current process can't be trusted, as
  # it's AMD64 in an emulated x64 shell on ARM64. The machine-wide value in the
  # registry is always the architecture of the operating system.
  $machineEnv = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
  $machineArch = (Get-ItemProperty -LiteralPath $machineEnv).PROCESSOR_ARCHITECTURE
  $arch = switch ($machineArch) {
    'AMD64' { 'amd64' }
    'ARM64' { 'arm64' }
    default { throw "Unsupported architecture: $machineArch" }
  }

  ## Installation directory setup

  $installDir = $env:INSTALL_DIR
  if (-not $installDir) {
    $installDir = Join-Path $env:LOCALAPPDATA 'Programs\tffumpt'
  }
  # .NET methods don't use PowerShell's current directory to resolve relative paths
  $installDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($installDir)
  $binary = Join-Path $installDir 'tffumpt.exe'

  ## Version detection

  $version = $env:VERSION
  if (-not $version -or $version -eq 'latest') {
    $version = (Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -UseBasicParsing).tag_name
    if (-not $version) {
      throw 'Failed to fetch latest version from GitHub API'
    }
  }

  # Add v prefix if missing
  $version = 'v' + ($version -replace '^v', '')

  ## Archive download and extraction

  $url = "https://github.com/$repo/releases/download/$version/tffumpt-$version-windows-$arch.zip"

  Write-Host "Downloading from: $url"
  Write-Host "Installing to: $installDir"

  if ($dryRun) {
    return
  }

  New-Item -ItemType Directory -Force -Path $installDir | Out-Null
  $archive = [IO.Path]::GetTempFileName()
  try {
    Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing

    # Expand-Archive is part of a script module, so restrictive execution policies
    # can prevent it from loading
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($archive)
    try {
      $entry = $zip.GetEntry('tffumpt.exe')
      if (-not $entry) {
        throw "tffumpt.exe not found in $url"
      }
      [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $binary, $true)
    } finally {
      $zip.Dispose()
    }
  } finally {
    Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue
  }

  Write-Host "Installation complete! The binary has been installed to: $binary"

  $pathEntries = $env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') }
  if ($pathEntries -notcontains $installDir.TrimEnd('\')) {
    Write-Host ''
    Write-Host "Warning: $installDir is not in your PATH."
    Write-Host ''
    Write-Host 'To add it permanently, search for "Edit environment variables for your account" in the'
    Write-Host 'Start menu, add the directory to the Path variable and open a new terminal.'
    Write-Host ''
    Write-Host 'To add it for the current PowerShell session only, run:'
    Write-Host "  `$env:Path += ';$installDir'"
  }
}
