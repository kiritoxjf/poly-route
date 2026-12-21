# Creates directory junctions for Windows Flutter plugins when the current
# user cannot create symbolic links (Developer Mode off / non-admin shell).
# Junctions are enough for Flutter's plugin lookup on Windows and do not
# require elevation. Run from the repository root:
#   pwsh -File tools/ensure_windows_plugin_junctions.ps1

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'app'
$depsFile = Join-Path $app '.flutter-plugins-dependencies'
$linkRoot = Join-Path $app 'windows\flutter\ephemeral\.plugin_symlinks'

if (-not (Test-Path $depsFile)) {
    Write-Host "Missing $depsFile; run 'flutter pub get' in app/ first."
    exit 1
}

$deps = Get-Content $depsFile -Raw | ConvertFrom-Json
$plugins = @($deps.plugins.windows)
if ($plugins.Count -eq 0) {
    Write-Host 'No Windows plugins declared.'
    exit 0
}

New-Item -ItemType Directory -Force -Path $linkRoot | Out-Null

foreach ($plugin in $plugins) {
    $name = [string]$plugin.name
    $target = ([string]$plugin.path).TrimEnd('\', '/')
    if (-not (Test-Path $target)) {
        Write-Host "Skipping ${name}: target not found at $target"
        continue
    }

    $link = Join-Path $linkRoot $name
    $existing = Get-Item -LiteralPath $link -Force -ErrorAction SilentlyContinue
    if ($null -ne $existing) {
        $existingTarget = $null
        if ($existing.LinkType -in @('Junction', 'SymbolicLink')) {
            $existingTarget = ([string]$existing.Target).TrimEnd('\', '/')
        }
        if ($existingTarget -and ((Resolve-Path $existingTarget).Path -eq (Resolve-Path $target).Path)) {
            Write-Host "OK $name -> $target"
            continue
        }
        Remove-Item -LiteralPath $link -Recurse -Force
    }

    New-Item -ItemType Junction -Path $link -Target $target | Out-Null
    Write-Host "Linked $name -> $target"
}
