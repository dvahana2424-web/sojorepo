$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

# hammer.dll currently published in sojorepo Plugins.zip (Steam 1797451042, 2026-12-17).
$latestHash = '5c0355b04e258f5b8b4eca1ca544e690ae475e99adf7f37ceee9941b7897156c'
$zipUrl = 'https://github.com/dvahana2424-web/sojorepo/raw/refs/heads/main/Plugins.zip'

function Get-SteamRoot {
    $reg = Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue
    if ($reg -and $reg.SteamPath) {
        $p = ($reg.SteamPath -replace '/', '\').TrimEnd('\')
        if (Test-Path -LiteralPath (Join-Path $p 'steam.exe')) { return $p }
    }
    $fallback = 'C:\Program Files (x86)\Steam'
    if (Test-Path -LiteralPath (Join-Path $fallback 'steam.exe')) { return $fallback }
    return $null
}

function Get-FileSha256([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = $null
    try {
        $stream = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        return ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-', '').ToLower()
    } catch {
        return $null
    } finally {
        if ($stream) { $stream.Dispose() }
        $sha.Dispose()
    }
}

$steam = Get-SteamRoot
if (-not $steam) { exit 0 }

$hammer = Join-Path $steam 'hammer.dll'
$before = Get-FileSha256 $hammer
if ($before -and $before -eq $latestHash) { exit 0 }

$work = Join-Path $env:TEMP ('HammerUpdate-' + [Guid]::NewGuid().ToString('n'))
New-Item -ItemType Directory -Force -Path $work | Out-Null
$zipPath = Join-Path $work 'Plugins.zip'
try {
    Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -UseBasicParsing
} catch {
    exit 0
}
if (-not (Test-Path -LiteralPath $zipPath)) { exit 0 }
if ((Get-Item -LiteralPath $zipPath).Length -lt 1000) { exit 0 }

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = $null
try {
    $archive = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    foreach ($entry in $archive.Entries) {
        $rel = ($entry.FullName -replace '/', '\').Trim()
        if ([string]::IsNullOrWhiteSpace($rel)) { continue }
        if ($rel.EndsWith('\')) {
            New-Item -ItemType Directory -Force -Path (Join-Path $steam $rel.TrimEnd('\')) | Out-Null
            continue
        }
        $dest = Join-Path $steam $rel
        $parent = Split-Path -Parent $dest
        if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        $input = $null
        $output = $null
        try {
            if (Test-Path -LiteralPath $dest) {
                $bak = $dest + '.bak'
                Remove-Item -LiteralPath $bak -Force -ErrorAction SilentlyContinue
                [System.IO.File]::Move($dest, $bak)
            }
            $input = $entry.Open()
            $output = [System.IO.File]::Create($dest)
            $input.CopyTo($output)
        } catch {
        } finally {
            if ($output) { $output.Dispose() }
            if ($input) { $input.Dispose() }
        }
    }
} catch {
    exit 0
} finally {
    if ($archive) { $archive.Dispose() }
}

$after = Get-FileSha256 $hammer
if (-not $after -or $after -eq $before) { exit 0 }

$steamExe = Join-Path $steam 'steam.exe'
$bat = Join-Path $env:TEMP 'hammer-restart.cmd'
@(
    '@echo off'
    'timeout /t 3 /nobreak >nul'
    'taskkill /F /IM steam.exe >nul 2>&1'
    'timeout /t 2 /nobreak >nul'
    "start `"`" `"$steamExe`""
) | Set-Content -LiteralPath $bat -Encoding ASCII
Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList @('/c', "start `"`" `"$bat`"") -WindowStyle Hidden
exit 0
