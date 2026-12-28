#Requires -Version 5.1
<#
.SYNOPSIS
Builds fynora-api for Linux and installs it as a systemd service on the OCI instance.

.DESCRIPTION
Runs the release build inside WSL (Ubuntu by default) with cargo, uploads the binary and
service files over SSH, installs them under /opt/fynora-api, and checks the public
health endpoint.

.EXAMPLE
powershell -ExecutionPolicy Bypass -File .\deploy\deploy.ps1 -Port 8080
#>
[CmdletBinding()]
param(
    [string]$ServerHost = '140.245.228.144',
    [string]$User = 'ubuntu',
    [ValidateRange(1, 65535)]
    [int]$Port = 8080,
    [string]$BindHost = '0.0.0.0',
    [ValidatePattern('^[A-Za-z0-9_-]+$')]
    [string]$ApiKey = 'fynora0011',
    [string]$KeyPath = 'C:\Users\hipradeep\.ssh\oracle_key.pem',
    [ValidateSet('x86_64-unknown-linux-musl', 'x86_64-unknown-linux-gnu')]
    [string]$Target = 'x86_64-unknown-linux-musl',
    [string]$WslDistro = 'Ubuntu',
    [switch]$SkipBuild,
    [switch]$SkipHealthCheck
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$deployDir = $PSScriptRoot
$apiDir = Split-Path -Parent $deployDir
$binaryPath = Join-Path $apiDir "target\$Target\release\fynora-api"
$sshTarget = "${User}@${ServerHost}"
$remoteStage = 'fynora-api-deploy'
$sshOptions = @(
    '-i', $KeyPath,
    '-o', 'BatchMode=yes',
    '-o', 'ConnectTimeout=10',
    '-o', 'StrictHostKeyChecking=accept-new'
)

function Resolve-KeyFile {
    param([string]$RequestedPath)

    $candidates = @(
        $RequestedPath,
        (Join-Path $env:USERPROFILE '.ssh\oracle_key.pem'),
        (Join-Path $apiDir '..\docs\oci\oci_pen_key\oracle_key.pem')
    )

    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    throw "SSH key not found. Pass -KeyPath <path>."
}

function Test-WslDistro {
    param([string]$Distro)

    if (-not (Get-Command wsl -ErrorAction SilentlyContinue)) {
        return $false
    }

    try {
        & wsl -d $Distro -- true *> $null
        return ($LASTEXITCODE -eq 0)
    }
    catch {
        return $false
    }
}

function Invoke-ApiBuild {
    param(
        [string]$Distro,
        [string]$TargetTriple
    )

    if ($env:OS -eq 'Windows_NT' -and (Test-WslDistro -Distro $Distro)) {
        # wsl.exe strips backslashes from Windows paths, so pass forward slashes to wslpath.
        $scriptPath = (Join-Path $deployDir 'build-wsl.sh') -replace '\\', '/'
        $wslScript = (& wsl -d $Distro -- wslpath -a $scriptPath | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or -not $wslScript) {
            throw "Could not resolve the WSL path for $scriptPath."
        }

        Write-Host "Building $TargetTriple in WSL ($Distro)"
        & wsl -d $Distro -- bash $wslScript $TargetTriple
        if ($LASTEXITCODE -ne 0) {
            throw "WSL build failed (exit code $LASTEXITCODE)."
        }
        return
    }

    $cargo = Get-Command cargo -ErrorAction SilentlyContinue
    if (-not $cargo) {
        throw "No build environment found. Install Rust in WSL ($Distro) or add cargo to PATH."
    }

    Write-Host "Building $TargetTriple with cargo"
    & $cargo.Source build --release --manifest-path (Join-Path $apiDir 'Cargo.toml') --target $TargetTriple
    if ($LASTEXITCODE -ne 0) {
        throw "cargo build failed (exit code $LASTEXITCODE)."
    }
}

$KeyPath = Resolve-KeyFile -RequestedPath $KeyPath

if (-not $SkipBuild) {
    Invoke-ApiBuild -Distro $WslDistro -TargetTriple $Target
}

if (-not (Test-Path -LiteralPath $binaryPath -PathType Leaf)) {
    throw "Binary not found: $binaryPath. Run without -SkipBuild or build it first."
}

$sizeMb = [math]::Round((Get-Item -LiteralPath $binaryPath).Length / 1MB, 2)
Write-Host "Binary: $binaryPath ($sizeMb MB)"

Write-Host "Preparing ~/$remoteStage on $sshTarget"
& ssh -n -T @sshOptions $sshTarget "rm -rf ~/$remoteStage && mkdir -p ~/$remoteStage"
if ($LASTEXITCODE -ne 0) {
    throw "SSH connection to $sshTarget failed."
}

$uploads = @(
    @{ Local = $binaryPath; Remote = "$remoteStage/fynora-api" },
    @{ Local = (Join-Path $deployDir 'fynora-api.service'); Remote = "$remoteStage/fynora-api.service" },
    @{ Local = (Join-Path $deployDir 'install-remote.sh'); Remote = "$remoteStage/install-remote.sh" }
)

foreach ($upload in $uploads) {
    & scp @sshOptions $upload.Local "${sshTarget}:$($upload.Remote)"
    if ($LASTEXITCODE -ne 0) {
        throw "Upload failed: $($upload.Local)"
    }
}

Write-Host "Installing systemd service on port $Port"
& ssh -n -T @sshOptions $sshTarget "sudo -n bash ~/$remoteStage/install-remote.sh $Port $BindHost '$ApiKey'"
if ($LASTEXITCODE -ne 0) {
    throw "Remote install failed."
}

$healthUrl = "http://${ServerHost}:${Port}/fynora-api/health?key=$([uri]::EscapeDataString($ApiKey))"

if (-not $SkipHealthCheck) {
    $healthy = $false
    for ($attempt = 1; $attempt -le 5; $attempt++) {
        try {
            $result = Invoke-RestMethod -Uri $healthUrl -TimeoutSec 8
            if ($result.status -eq 'ok') {
                Write-Host "Health: $($result.status) (version $($result.version)) at $healthUrl"
                $healthy = $true
                break
            }
        }
        catch {
            Start-Sleep -Seconds 2
        }
    }

    if (-not $healthy) {
        Write-Warning "Public health check failed for $healthUrl. Open TCP $Port in the OCI security list and VM firewall."
    }
}

Write-Host "Endpoint: http://${ServerHost}:${Port}/fynora-api"
