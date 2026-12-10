<#
.SYNOPSIS
    Verify passive website PHP detection with a loopback-only HTTP fixture.
.DESCRIPTION
    Starts a temporary loopback listener that returns direct PHP indicators, then
    asserts the command reports a high-confidence detection in its JSON output.
    The test never contacts an external host.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'TestHarness.psm1') -Force
Initialize-SpsTestSuite -Name 'Website PHP usage detection'

$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$scriptPath = Join-Path $repositoryRoot 'windows/network/test-website-php-usage.ps1'
$temporaryRoot = New-SpsTestDirectory -Prefix 'sps-website-php'
$port = Get-Random -Minimum 20000 -Maximum 40000
$outputCsv = Join-Path $temporaryRoot 'website-php-usage.csv'
$outputJson = Join-Path $temporaryRoot 'website-php-usage.json'
$listenerJob = $null
$readyFile = Join-Path $temporaryRoot 'listener-ready'

try {
    Assert-SpsTest -Condition (Test-Path -LiteralPath $scriptPath -PathType Leaf) -Message 'Website PHP usage command must exist'

    $listenerJob = Start-Job -ArgumentList $port,$readyFile -ScriptBlock {
        param([int]$ListenerPort,[string]$ReadyFile)

        $listener = [Net.HttpListener]::new()
        $listener.Prefixes.Add("http://127.0.0.1:$ListenerPort/")
        $listener.Start()
        try {
            [IO.File]::WriteAllText($ReadyFile, "Listening")
            $context = $listener.GetContext()
            $context.Response.StatusCode = 200
            $context.Response.Headers.Add('X-Powered-By', 'PHP/8.3')
            $context.Response.Headers.Add('Set-Cookie', 'PHPSESSID=fixture; Path=/; HttpOnly')
            $bytes = [Text.Encoding]::UTF8.GetBytes('<html>Loopback PHP fixture</html>')
            $context.Response.ContentType = 'text/html; charset=utf-8'
            $context.Response.ContentLength64 = $bytes.Length
            $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
            $context.Response.Close()
        }
        finally {
            $listener.Stop()
            $listener.Close()
        }
    }

    $deadline = [DateTime]::UtcNow.AddSeconds(10)
    do {
        Start-Sleep -Milliseconds 100
        $ready = [IO.File]::Exists($readyFile)
        if ($listenerJob.State -eq 'Failed') { throw $listenerJob.ChildJobs[0].JobStateInfo.Reason }
    } while (-not $ready -and [DateTime]::UtcNow -lt $deadline)

    if (-not $ready) { throw 'Timed out waiting for the loopback HTTP fixture to listen.' }
    & (Get-Command pwsh -CommandType Application | Select-Object -First 1).Source -NoLogo -NoProfile -File $scriptPath -Url "http://127.0.0.1:$port/" -OutputCsv $outputCsv -OutputJson $outputJson -TimeoutSeconds 10 | Out-Null
    Assert-SpsEqual -Actual $LASTEXITCODE -Expected 0 -Message 'Website PHP usage command must exit successfully'
    Assert-SpsTest -Condition (Test-Path -LiteralPath $outputCsv -PathType Leaf) -Message 'Website PHP usage command must write CSV output'
    Assert-SpsTest -Condition (Test-Path -LiteralPath $outputJson -PathType Leaf) -Message 'Website PHP usage command must write JSON output'

    $report = Get-Content -LiteralPath $outputJson -Raw | ConvertFrom-Json
    Assert-SpsEqual -Actual $report.SchemaVersion -Expected 1 -Message 'Website PHP report schema must remain versioned'
    Assert-SpsEqual -Actual $report.Results.Count -Expected 1 -Message 'Website PHP report must retain one result for one supplied URL'
    Assert-SpsEqual -Actual $report.Results[0].Verdict -Expected 'Detected' -Message 'Direct PHP response evidence must be detected'
    Assert-SpsEqual -Actual $report.Results[0].Confidence -Expected 'High' -Message 'Direct PHP response evidence must be high confidence'
    Assert-SpsTest -Condition ($report.Results[0].Evidence -match 'X-Powered-By response header identifies PHP') -Message 'PHP response header must be retained as evidence'
    Assert-SpsTest -Condition ($report.Results[0].Evidence -match 'PHPSESSID') -Message 'PHP session cookie must be retained as evidence'
}
finally {
    if ($listenerJob) {
        Wait-Job -Job $listenerJob -Timeout 5 | Out-Null
        Remove-Job -Job $listenerJob -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $temporaryRoot -PathType Container) {
        Remove-Item -LiteralPath $temporaryRoot -Recurse -Force
    }
}

if (-not (Complete-SpsTestSuite)) { exit 1 }
exit 0
