# Portable BloodHound Legacy for Windows x64; Windows PowerShell 5.1+.
# If dist.neo4j.org or api.adoptium.net are blocked (AWS/CloudFront geo-block),
# pre-download the archives and pass their local paths via -Neo4jZip / -JavaZip,
# or simply place them next to this script as:
#   neo4j-community-4.4.48-windows.zip
#   jre11-windows-x64.zip
[CmdletBinding()]
param(
    [Parameter(Position=0)]
    [ValidateSet('up','setup','start','gui','status','console')]
    [string]$Action = 'up',

    # Optional: local path to pre-downloaded neo4j-community-4.4.48-windows.zip
    [string]$Neo4jZip,

    # Optional: local path to pre-downloaded JRE 11 zip (OpenJDK11U-jre_x64_windows_hotspot_*.zip)
    [string]$JavaZip
)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT' -or -not [Environment]::Is64BitOperatingSystem) {
    throw 'Windows x64 is required.'
}
$root = Join-Path $PSScriptRoot 'bhl-windows'
$neo = Join-Path $root 'neo4j'
$java = Join-Path $root 'java'
$gui = Join-Path $root 'gui'
$marker = Join-Path $root 'configured'
$bolt = 7687
$http = 7474

function Download-WithFallback([string]$Name, [string[]]$Urls, [string]$Dest) {
    $lastErr = $null
    foreach ($url in $Urls) {
        try {
            Write-Host "Downloading $Name from $url"
            Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $Dest
            Write-Host "OK: $Name"
            return
        } catch {
            Write-Warning "  Failed ($url): $_"
            $lastErr = $_
            if (Test-Path -LiteralPath $Dest) { Remove-Item -LiteralPath $Dest -Force }
        }
    }
    throw "All download sources failed for ${Name}: $lastErr"
}

function Install-Zip($Name, [string[]]$Urls, $Destination, $Entry, [switch]$Nested, [string]$Override) {
    if (Test-Path -LiteralPath (Join-Path $Destination $Entry) -PathType Leaf) { return }
    if (Test-Path -LiteralPath $Destination) { throw "Incomplete installation: $Destination" }
    $stage = Join-Path $root ([guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $stage | Out-Null
    try {
        $archive = Join-Path $stage 'package.zip'
        # Priority: explicit -Override param > file cached next to script > download with fallbacks
        if ($Override -and (Test-Path -LiteralPath $Override -PathType Leaf)) {
            Write-Host "Using pre-downloaded $Name from: $Override"
            $archive = $Override
        } else {
            $cached = @((Join-Path $PSScriptRoot $Name), (Join-Path $root $Name)) |
                Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
            if ($cached) {
                Write-Host "Using cached $Name"
                $archive = $cached
            } else {
                Download-WithFallback $Name $Urls $archive
            }
        }
        $expanded = Join-Path $stage 'expanded'
        Expand-Archive -LiteralPath $archive -DestinationPath $expanded
        $source = $expanded
        if ($Nested) {
            $dirs = @(Get-ChildItem -LiteralPath $expanded -Directory | Where-Object {
                Test-Path -LiteralPath (Join-Path $_.FullName $Entry) -PathType Leaf
            })
            if ($dirs.Count -eq 1) { $source = $dirs[0].FullName }
        }
        if (-not (Test-Path -LiteralPath (Join-Path $source $Entry) -PathType Leaf)) {
            throw "Missing $Entry in $Name"
        }
        Move-Item -LiteralPath $source -Destination $Destination
    } finally { Remove-Item -LiteralPath $stage -Recurse -Force }
}

function Invoke-Neo($Tool, $Command, $Value) {
    $env:JAVA_HOME = $java
    $env:NEO4J_HOME = $neo
    $env:NEO4J_CONF = Join-Path $neo 'conf'
    $launcher = Join-Path $neo "bin\$Tool.bat"
    if ($null -eq $Value) { & $launcher $Command }
    else { & $launcher $Command $Value }
    if ($LASTEXITCODE -ne 0) { throw "$Tool $Command failed (exit $LASTEXITCODE)." }
}

function Initialize-Root {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    New-Item -ItemType Directory -Path $root -Force | Out-Null
}

function Initialize-Gui {
    Initialize-Root
    Install-Zip 'BloodHound-win32-x64.zip' @(
        'https://github.com/SpecterOps/BloodHound-Legacy/releases/download/v4.3.1/BloodHound-win32-x64.zip'
    ) $gui 'BloodHound.exe' -Nested
}

function Initialize-Portable {
    Initialize-Root
    # Neo4j: dist.neo4j.org (AWS CloudFront) is geo-blocked in some regions, so the
    # repackaged copy on our GitHub release goes first; the official CDN is the fallback.
    # You can also pass -Neo4jZip or place the zip next to this script.
    Install-Zip 'neo4j-community-4.4.48-windows.zip' @(
        'https://github.com/krolchonok/bloodhound-legacy-portable/releases/download/neo4j-4.4.48-win/neo4j-community-4.4.48-windows.zip'
        'https://dist.neo4j.org/neo4j-community-4.4.48-windows.zip'
    ) $neo 'bin\neo4j.bat' -Nested -Override $Neo4jZip

    # JRE: api.adoptium.net redirects to GitHub releases — works in most regions.
    # Direct GitHub asset URL pinned as fallback.
    Install-Zip 'jre11-windows-x64.zip' @(
        'https://api.adoptium.net/v3/binary/latest/11/ga/windows/x64/jre/hotspot/normal/eclipse'
        'https://github.com/adoptium/temurin11-binaries/releases/download/jdk-11.0.33.1%2B1/OpenJDK11U-jre_x64_windows_hotspot_11.0.33.1_1.zip'
    ) $java 'bin\java.exe' -Nested -Override $JavaZip
    Initialize-Gui
    if (Test-Path -LiteralPath $marker) { return }
    $config = Join-Path $neo 'conf\neo4j.conf'
    $original = "$config.orig"
    if (-not (Test-Path -LiteralPath $original)) { Copy-Item -LiteralPath $config -Destination $original }
    $lines = @(Get-Content -LiteralPath $original | Where-Object {
        $_ -notmatch '^\s*dbms\.(default_listen_address|connector\.(bolt|http)\.listen_address|memory\.heap\.(initial_size|max_size))\s*='
    })
    $lines += @('dbms.default_listen_address=127.0.0.1', "dbms.connector.bolt.listen_address=127.0.0.1:$bolt", "dbms.connector.http.listen_address=127.0.0.1:$http", 'dbms.memory.heap.initial_size=2g', 'dbms.memory.heap.max_size=2g')
    Set-Content -LiteralPath $config -Value $lines -Encoding ASCII
    $secret = Read-Host 'Set Neo4j password (12+ characters: letters, digits, dot, underscore, hyphen; start with a letter or digit)' -AsSecureString
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    try {
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
        if ($plain -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._-]{11,127}\z') { throw 'Invalid password format.' }
        Invoke-Neo 'neo4j-admin' 'set-initial-password' $plain
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
        $plain = $null
        $secret.Dispose()
    }
    New-Item -ItemType File -Path $marker | Out-Null
}

function Test-LocalPort([int]$Port) {
    $client = [Net.Sockets.TcpClient]::new()
    try {
        $pending = $client.ConnectAsync('127.0.0.1', $Port)
        return ($pending.Wait(300) -and $client.Connected)
    } catch { return $false }
    finally { $client.Dispose() }
}

function Start-Database {
    if ((Test-LocalPort $bolt) -or (Test-LocalPort $http)) {
        throw "Port $bolt or $http is already in use. If Neo4j is already running, use gui."
    }
    $hostExe = (Get-Process -Id $PID).Path
    $server = Start-Process -FilePath $hostExe -ArgumentList "-NoProfile -File `"$PSCommandPath`" console" -PassThru
    $deadline = (Get-Date).AddSeconds(120)
    while ((Get-Date) -lt $deadline) {
        $server.Refresh()
        if ($server.HasExited) { throw "Neo4j console exited. Check $neo\logs or run with the console action." }
        if (Test-LocalPort $bolt) { return }
        Start-Sleep -Seconds 1
    }
    throw "Neo4j did not open port $bolt in 120 seconds. Check its console and $neo\logs."
}

function Open-Gui {
    Write-Host "Connect to bolt://127.0.0.1:$bolt as neo4j with the password you set."
    Start-Process -FilePath (Join-Path $gui 'BloodHound.exe') -WorkingDirectory $gui
}

switch ($Action) {
    'setup' { Initialize-Portable }
    'up' { Initialize-Portable; Start-Database; Open-Gui }
    'start' { Initialize-Portable; Start-Database }
    'gui' { Initialize-Gui; Open-Gui }
    'status' { Write-Host "TCP 127.0.0.1:$bolt reachable: $(Test-LocalPort $bolt)" }
    'console' { Invoke-Neo 'neo4j' 'console' }
}
