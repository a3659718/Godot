<#
.SYNOPSIS
  Exports the Web build and publishes it to the gh-pages branch (GitHub Pages).

.EXAMPLE
  .\tools\deploy_web.ps1 -Godot "C:\Godot\Godot_v4.3-stable_win64_console.exe"
  .\tools\deploy_web.ps1 -NoPush        # export + commit locally, don't push

.NOTES
  Needs Godot 4.3+ (use the *_console.exe on Windows to see output) with the
  4.3 web export templates installed. You can also set the GODOT environment variable.
#>
param(
    [string]$Godot = $env:GODOT,
    [switch]$NoPush
)

# 'Continue': git/Godot print progress on stderr, which Windows PowerShell 5.1 would otherwise
# turn into terminating errors when output is redirected. Exit codes are checked explicitly instead.
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot

if (-not $Godot) {
    $cmd = Get-Command godot -ErrorAction SilentlyContinue
    if ($cmd) { $Godot = $cmd.Source }
}
if (-not $Godot -or -not (Test-Path $Godot)) {
    throw "Godot 4.3+ not found. Pass -Godot <path to Godot exe> or set the GODOT environment variable."
}

# 1) Export
$out = Join-Path $root 'build\web'
if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force $out | Out-Null
Write-Host "==> Exporting Web build with $Godot"
& $Godot --headless --path $root --export-release 'Web' (Join-Path $out 'index.html') | Out-Null
if (-not (Test-Path (Join-Path $out 'index.wasm'))) {
    throw "Export failed (no index.wasm). Are the Godot 4.3 web export templates installed?"
}

# 2) Copy into a temporary gh-pages worktree
$wt = Join-Path ([IO.Path]::GetTempPath()) ("tb-ghpages-" + [guid]::NewGuid().ToString('N'))
Write-Host "==> Preparing gh-pages worktree"
git -C $root fetch origin gh-pages
if ($LASTEXITCODE -ne 0) { throw "git fetch failed" }
git -C $root worktree add -B gh-pages $wt origin/gh-pages
if ($LASTEXITCODE -ne 0) { throw "git worktree add failed" }
try {
    Get-ChildItem $wt -Force | Where-Object { $_.Name -ne '.git' } | Remove-Item -Recurse -Force
    Copy-Item (Join-Path $out '*') $wt -Recurse
    New-Item -ItemType File (Join-Path $wt '.nojekyll') -Force | Out-Null

    git -C $wt add -A
    git -C $wt diff --cached --quiet
    if ($LASTEXITCODE -eq 0) {
        Write-Host "==> No changes in the web build; nothing to publish."
    } else {
        $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm'
        git -C $wt commit -q -m "Deploy web build ($stamp)"
        if ($LASTEXITCODE -ne 0) { throw "git commit failed" }
        if ($NoPush) {
            Write-Host "==> Committed locally on gh-pages (not pushed because of -NoPush)."
        } else {
            git -C $wt push origin gh-pages
            if ($LASTEXITCODE -ne 0) { throw "git push failed" }
            Write-Host "==> Published. GitHub Pages updates in about a minute."
        }
    }
} finally {
    git -C $root worktree remove --force $wt
}
