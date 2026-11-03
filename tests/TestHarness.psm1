<#
.SYNOPSIS
    Provide dependency-free assertions and process isolation for SPS tests.
.DESCRIPTION
    Keeps repository tests runnable with stock PowerShell 7 while providing
    consistent failure collection, temporary workspaces, timeout handling, and
    argument-safe child-process invocation.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:SpsTestSuiteName = ''
$script:SpsTestPassCount = 0
$script:SpsTestFailures = [Collections.Generic.List[string]]::new()

function Initialize-SpsTestSuite {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)

    $script:SpsTestSuiteName = $Name
    $script:SpsTestPassCount = 0
    $script:SpsTestFailures = [Collections.Generic.List[string]]::new()
    Write-Host "Running $Name..." -ForegroundColor Cyan
}

function Assert-SpsTest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][bool]$Condition,
        [Parameter(Mandatory)][string]$Message
    )

    if ($Condition) {
        $script:SpsTestPassCount++
        return
    }
    $script:SpsTestFailures.Add($Message)
}

function Assert-SpsEqual {
    [CmdletBinding()]
    param(
        [AllowNull()][object]$Actual,
        [AllowNull()][object]$Expected,
        [Parameter(Mandatory)][string]$Message
    )

    Assert-SpsTest -Condition ($Actual -eq $Expected) -Message "$Message (expected: '$Expected'; actual: '$Actual')"
}

function Assert-SpsThrow {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$Action,
        [Parameter(Mandatory)][string]$Message,
        [string]$MessagePattern = '*'
    )

    $exceptionMessage = $null
    try {
        & $Action
    }
    catch {
        $exceptionMessage = $_.Exception.Message
    }
    Assert-SpsTest -Condition (
        -not [string]::IsNullOrWhiteSpace($exceptionMessage) -and $exceptionMessage -like $MessagePattern
    ) -Message "$Message (observed: '$exceptionMessage')"
}

function New-SpsTestDirectory {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
    param([string]$Prefix = 'sps-test')

    $path = Join-Path ([IO.Path]::GetTempPath()) "$Prefix $([Guid]::NewGuid().ToString('N'))"
    if ($PSCmdlet.ShouldProcess($path, 'Create isolated test directory')) {
        [void](New-Item -ItemType Directory -Path $path -Force)
    }
    return $path
}

function Invoke-SpsTestProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        [string]$WorkingDirectory = (Get-Location).Path,
        [ValidateRange(1, 1800)][int]$TimeoutSeconds = 60,
        [hashtable]$Environment = @{}
    )

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $FilePath
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    foreach ($argument in $ArgumentList) {
        [void]$startInfo.ArgumentList.Add([string]$argument)
    }
    foreach ($name in $Environment.Keys) {
        if ($null -eq $Environment[$name]) {
            [void]$startInfo.Environment.Remove([string]$name)
        }
        else {
            $startInfo.Environment[[string]$name] = [string]$Environment[$name]
        }
    }

    $process = [Diagnostics.Process]::new()
    $process.StartInfo = $startInfo
    if (-not $process.Start()) {
        throw "Unable to start test process: $FilePath"
    }
    $standardOutput = $process.StandardOutput.ReadToEndAsync()
    $standardError = $process.StandardError.ReadToEndAsync()
    $timedOut = -not $process.WaitForExit($TimeoutSeconds * 1000)
    if ($timedOut) {
        $process.Kill($true)
        $process.WaitForExit()
    }
    $outputText = $standardOutput.GetAwaiter().GetResult()
    $errorText = $standardError.GetAwaiter().GetResult()
    $exitCode = if ($timedOut) { 124 } else { $process.ExitCode }
    $process.Dispose()

    return [pscustomobject]@{
        ExitCode = $exitCode
        TimedOut = $timedOut
        StandardOutput = $outputText
        StandardError = $errorText
        CombinedOutput = (@($outputText, $errorText) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join [Environment]::NewLine
    }
}

function Complete-SpsTestSuite {
    [CmdletBinding()]
    param()

    if ($script:SpsTestFailures.Count -gt 0) {
        Write-Host "$($script:SpsTestSuiteName) failed with $($script:SpsTestFailures.Count) failure(s):" -ForegroundColor Red
        foreach ($failure in $script:SpsTestFailures) {
            Write-Host " - $failure" -ForegroundColor Red
        }
        return $false
    }

    Write-Host "$($script:SpsTestSuiteName) passed: $($script:SpsTestPassCount) assertion(s)." -ForegroundColor Green
    return $true
}

Export-ModuleMember -Function @(
    'Initialize-SpsTestSuite',
    'Assert-SpsTest',
    'Assert-SpsEqual',
    'Assert-SpsThrow',
    'New-SpsTestDirectory',
    'Invoke-SpsTestProcess',
    'Complete-SpsTestSuite'
)
