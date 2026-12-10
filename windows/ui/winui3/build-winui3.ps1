<#
.SYNOPSIS
    Build or publish the Superpower Shell WinUI 3 application.
.DESCRIPTION
    Produces local build, portable publish, ZIP, or optional MSIX output. A
    portable publish includes a private SPS backend beside the application.
#>
param(
    [Parameter()]
    [ValidateSet("Debug", "Release")]
    [string]$Configuration = "Release",

    [Parameter()]
    [ValidateSet("win-x64")]
    [string]$Runtime = "win-x64",

    [switch]$Publish,
    [switch]$Zip,
    [switch]$Package,
    [switch]$Clean,
    [switch]$NoRestore,
    [switch]$Install
)

$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$repositoryRoot = (Resolve-Path (Join-Path $scriptRoot "..\..\..")).Path
$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $scriptRoot '../../../script-style/tool-runtime.ps1'))
. $toolRuntimePath
Initialize-SpsTool -ScriptPath $PSCommandPath

$ErrorActionPreference = "Stop"

$project = Join-Path $scriptRoot "SuperpowerShell.UI\SuperpowerShell.UI.csproj"
$framework = "net8.0-windows10.0.19041.0"
$artifactRoot = Join-Path $scriptRoot "artifacts"
$buildOutput = Join-Path $scriptRoot "SuperpowerShell.UI\bin\x64\$Configuration\net8.0-windows10.0.19041.0\$Runtime"
$publishOutput = Join-Path $artifactRoot "publish\$Configuration\$Runtime"
$packageOutput = Join-Path $artifactRoot "package\$Configuration\$Runtime"
$packageIdentity = "com.superpowershell.ui"

$artifactUsedForOutput = $null
$packageArtifacts = @()
$signingCertificate = $null

function Ensure-Command([string]$Command)
{
    if (-not (Get-Command $Command -ErrorAction SilentlyContinue))
    {
        throw "Required command '$Command' was not found in PATH."
    }
}

function Write-Phase([string]$Message)
{
    Write-Host ""
    Write-Host "=== $Message ===" -ForegroundColor Cyan
}

function Invoke-DotNet([string[]]$Arguments)
{
    Push-Location -LiteralPath $scriptRoot
    try {
        # The SDK resolver reads global.json from the process working directory.
        & dotnet @Arguments
        if ($LASTEXITCODE -ne 0) { throw "dotnet failed with exit code $LASTEXITCODE." }
    }
    finally { Pop-Location }
}

function Get-PackageArtifacts([string]$Path)
{
    if (-not (Test-Path $Path))
    {
        return @()
    }
    return Get-ChildItem -Path $Path -Recurse -File -Include *.msix, *.msixbundle -ErrorAction SilentlyContinue
}

function Test-IsAdministrator
{
    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [System.Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-DevelopmentSigningCertificate
{
    $subject = "CN=SuperpowerShell"
    $minimumExpiry = (Get-Date).AddDays(30)
    $certificate = Get-ChildItem Cert:\CurrentUser\My |
        Where-Object {
            $_.Subject -eq $subject -and
            $_.HasPrivateKey -and
            $_.NotAfter -gt $minimumExpiry
        } |
        Sort-Object NotAfter -Descending |
        Select-Object -First 1

    if ($null -eq $certificate)
    {
        $certificateParameters = @{
            Type = "CodeSigningCert"
            Subject = $subject
            FriendlyName = "Superpower Shell local MSIX signing"
            CertStoreLocation = "Cert:\CurrentUser\My"
            HashAlgorithm = "SHA256"
            NotAfter = (Get-Date).AddYears(5)
        }
        $certificate = New-SelfSignedCertificate @certificateParameters
    }

    $trustedPeople = [System.Security.Cryptography.X509Certificates.X509Store]::new(
        [System.Security.Cryptography.X509Certificates.StoreName]::TrustedPeople,
        [System.Security.Cryptography.X509Certificates.StoreLocation]::LocalMachine
    )
    try
    {
        $trustedPeople.Open([System.Security.Cryptography.X509Certificates.OpenFlags]::ReadWrite)
        $trusted = $trustedPeople.Certificates.Find(
            [System.Security.Cryptography.X509Certificates.X509FindType]::FindByThumbprint,
            $certificate.Thumbprint,
            $false
        )
        if ($trusted.Count -eq 0)
        {
            $trustedPeople.Add($certificate)
        }
    }
    finally
    {
        $trustedPeople.Close()
    }

    return $certificate
}

if ($Install -and -not $Package)
{
    throw "The -Install switch requires -Package."
}

if ($Install -and -not (Test-IsAdministrator))
{
    throw "Local MSIX installation requires an elevated PowerShell session so the development signing certificate can be trusted in Cert:\LocalMachine\TrustedPeople."
}

if ($Clean)
{
    Write-Phase "Clean"
    Invoke-DotNet @("clean", $project, "--configuration", $Configuration)
}

if ($Publish -and $Package)
{
    Write-Phase "Preflight"
    Ensure-Command "dotnet"
    if ($Install)
    {
        if (-not (Get-Module -ListAvailable -Name Appx))
        {
            Write-Warning "Appx module is not currently discoverable. Install cmdlets may fail until Windows management modules are available."
        }
    }
}

if (-not $NoRestore)
{
    Write-Phase "Restore"
    Invoke-DotNet @("restore", $project, "--runtime", $Runtime, "/p:Platform=x64")
}

if ($Publish)
{
    if (-not $Package)
    {
        foreach ($privateCategory in @('purple', '_restricted_red'))
        {
            if (Test-Path -LiteralPath (Join-Path $publishOutput "windows/$privateCategory"))
            {
                throw "The publish directory contains an old private payload. Choose a new empty output directory: $publishOutput"
            }
        }
    }
    New-Item -ItemType Directory -Path $publishOutput -Force | Out-Null
    $packageType = if ($Package) { "MSIX" } else { "None" }
    $publishOut = if ($Package) { $packageOutput } else { $publishOutput }
    if ($Package)
    {
        New-Item -ItemType Directory -Path $packageOutput -Force | Out-Null
    }

    $publishArgs = @(
        "publish"
        $project
        "--framework"
        $framework
        "--configuration"
        $Configuration
        "--runtime"
        $Runtime
        "--output"
        $publishOut
        "/p:WindowsPackageType=$packageType"
        "/p:Platform=x64"
        "/p:SelfContained=$(-not $Package)"
        "/p:GenerateAppxPackageOnBuild=$Package"
    )
    if ($Package)
    {
        $publishArgs += "/p:AppxPackageDir=$packageOutput\"
        if ($Install)
        {
            Write-Phase "Local signing"
            $signingCertificate = Get-DevelopmentSigningCertificate
            $publishArgs += "/p:AppxPackageSigningEnabled=true"
            $publishArgs += "/p:PackageCertificateThumbprint=$($signingCertificate.Thumbprint)"
            Write-Host "Using development certificate: $($signingCertificate.Thumbprint)"
        }
    }
    else
    {
        $publishArgs += "/p:WindowsAppSDKSelfContained=true"
        $publishArgs += "/p:ApplicationManifest="
    }

    if ($NoRestore)
    {
        $publishArgs += "--no-restore"
    }

    Invoke-DotNet $publishArgs

    if (-not $Package)
    {
        Write-Phase "Bundle SPS backend"
        $windowsDestination = Join-Path $publishOutput "windows"
        New-Item -ItemType Directory -Path $windowsDestination -Force | Out-Null
        Get-ChildItem -LiteralPath (Join-Path $repositoryRoot "windows") -Force |
            Where-Object Name -NotIn @("ui", "purple", "_restricted_red") |
            Copy-Item -Destination $windowsDestination -Recurse -Force
        Remove-Item -LiteralPath (Join-Path $windowsDestination 'cli/build-windows-standalone-tools.ps1') -Force
        Remove-Item -LiteralPath (Join-Path $windowsDestination 'cli/standalone-launcher') -Recurse -Force
        Copy-Item -LiteralPath (Join-Path $repositoryRoot "script-style") -Destination $publishOutput -Recurse -Force
        foreach ($noticeFile in @('VERSION', 'LICENSE', 'THIRD-PARTY-NOTICES.md'))
        {
            Copy-Item -LiteralPath (Join-Path $repositoryRoot $noticeFile) -Destination $publishOutput -Force
        }
        Set-Content -LiteralPath (Join-Path $publishOutput '.sps-core-distribution') -Value 'Core-only distribution; source extensions are disabled.' -Encoding utf8
    }
}
else
{
    $buildArgs = @(
        "build"
        $project
        "--configuration"
        $Configuration
        "--runtime"
        $Runtime
        "/p:Platform=x64"
        "/p:WindowsPackageType=None"
        "/p:WindowsAppSDKSelfContained=true"
        "/p:ApplicationManifest="
    )
    if ($NoRestore)
    {
        $buildArgs += "--no-restore"
    }

    Invoke-DotNet $buildArgs
}

$artifactUsedForOutput = if ($Publish) { $publishOutput } else { $buildOutput }

if ($Publish -and $Package)
{
    $packageArtifacts = Get-PackageArtifacts $packageOutput
    if ($packageArtifacts.Count -gt 0)
    {
        $artifactUsedForOutput = $packageOutput
        Write-Host "MSIX publish complete. Package output is in: $artifactUsedForOutput"
    }
    else
    {
        Write-Warning "WindowsPackageType=MSIX was requested, but no .msix/.msixbundle file was generated."
        Write-Host "Check $project for package metadata and manifest content if installable output is required."
        if ($NoRestore)
        {
            Write-Warning "Try re-running with -NoRestore omitted once to refresh package assets and manifest inputs."
        }
    }
}

if ($Publish -and $Zip)
{
    $releaseVersion = (Get-Content -LiteralPath (Join-Path $repositoryRoot "VERSION") -Raw).Trim()
    if ($releaseVersion -notmatch '^\d+\.\d+\.\d+$')
    {
        throw "VERSION must contain a three-part semantic version; found '$releaseVersion'."
    }
    $zipPath = Join-Path $artifactRoot "superpower-shell-ui-$releaseVersion-windows-x64-portable.zip"
    $zipSource = if ($Package -and $packageArtifacts.Count -gt 0)
    {
        $packageOutput
    }
    else
    {
        $publishOutput
    }

    if (-not (Test-Path $zipSource))
    {
        throw "Zip source directory does not exist: $zipSource"
    }
    if ((Get-ChildItem -Path $zipSource -File -ErrorAction SilentlyContinue).Count -eq 0)
    {
        throw "Zip source directory is empty: $zipSource"
    }

    if (Test-Path $zipPath)
    {
        Remove-Item -Force $zipPath
    }

    Compress-Archive -Path (Join-Path $zipSource "*") -DestinationPath $zipPath
    $archiveHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath "$zipPath.sha256" -Value "$archiveHash  $([IO.Path]::GetFileName($zipPath))" -Encoding ascii
}

if ($Install)
{
    if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue))
    {
        try
        {
            Import-Module Appx -ErrorAction Stop | Out-Null
        }
        catch
        {
            throw "Install requires the Appx PowerShell module/cmdlets. Ensure a Windows client environment with Appx support."
        }
    }

    if ($packageArtifacts.Count -eq 0)
    {
        $packageArtifacts = Get-PackageArtifacts $artifactUsedForOutput
    }

    $packagePath = $packageArtifacts | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($null -eq $packagePath)
    {
        throw "No MSIX package found at $artifactUsedForOutput. Use -Publish -Package and ensure packaging metadata exists in SuperpowerShell.UI.csproj and Package.appxmanifest."
    }

    $installed = Get-AppxPackage -Name $packageIdentity -ErrorAction SilentlyContinue
    if ($installed)
    {
        Write-Host "Removing existing installation for package identity '$packageIdentity'..."
        $installed | ForEach-Object {
            try
            {
                Remove-AppxPackage -Package $_.PackageFullName | Out-Null
            }
            catch
            {
                Write-Warning "Could not remove previous package '$($_.PackageFullName)'. Install may still succeed if package is not actively running."
            }
        }
    }

    Add-AppxPackage -Path $packagePath.FullName
    Write-Host "Installed: $($packagePath.Name)"
}

Write-Host "Build complete. Output: $artifactUsedForOutput"
if ($Zip -and $Publish)
{
    Write-Host "Zip: $zipPath"
}
