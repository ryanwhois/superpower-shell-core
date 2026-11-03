<#
.SYNOPSIS
    Passively identify observable PHP indicators for a list of websites.
.DESCRIPTION
    Requests only the HTTP(S) URLs supplied by the operator, follows ordinary
    redirects, and reports response-level PHP indicators. It does not probe
    unlisted paths such as phpinfo.php, administrator panels, or login pages.

    Detected means direct evidence was returned by the supplied URL. Likely
    means the response contains a PHP-based CMS marker. NotObserved does not
    prove that PHP is absent because a reverse proxy, CDN, cache, or suppressed
    headers can conceal the application implementation.
.PARAMETER Url
    One or more HTTP(S) URLs to inspect. A URL without a scheme defaults to HTTPS.
.PARAMETER InputFile
    A text file with one URL per line, or a CSV with a Url/URL column. If a CSV
    has no such column, its first column is used.
.PARAMETER OutputCsv
    CSV path for one result row per supplied URL.
.PARAMETER OutputJson
    JSON path for the report envelope and all result rows.
.PARAMETER TimeoutSeconds
    Timeout applied to each request.
.PARAMETER MaximumRedirections
    Maximum redirects to follow. Set to zero to report the initial response.
.PARAMETER MaximumResponseKilobytes
    Maximum response body retained for inspection.
.EXAMPLE
    pwsh ./windows/network/test-website-php-usage.ps1 -InputFile ./sites.csv
.EXAMPLE
    sps network/test-website-php-usage -Url https://example.com,https://www.php.net
.NOTES
    Use only for websites you own or are authorised to assess.
#>
[CmdletBinding(DefaultParameterSetName = 'Urls')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Urls')]
    [ValidateNotNullOrEmpty()]
    [string[]]$Url,

    [Parameter(Mandatory, ParameterSetName = 'InputFile')]
    [ValidateScript({ Test-Path -LiteralPath $_ -PathType Leaf })]
    [string]$InputFile,

    [string]$OutputCsv = $null,

    [string]$OutputJson = $null,

    [ValidateRange(1, 120)]
    [int]$TimeoutSeconds = 20,

    [ValidateRange(0, 10)]
    [int]$MaximumRedirections = 5,

    [ValidateRange(64, 10240)]
    [int]$MaximumResponseKilobytes = 1024
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
    throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)

if (-not $PSBoundParameters.ContainsKey('OutputCsv')) {
    $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'test-website-php-usage/website-php-usage.csv'
}
if (-not $PSBoundParameters.ContainsKey('OutputJson')) {
    $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'test-website-php-usage/website-php-usage.json'
}
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

function Get-WebsitePhpScanUrls {
    [CmdletBinding()]
    param(
        [string[]]$DirectUrls,
        [string]$Path
    )

    if ($DirectUrls) {
        return @($DirectUrls)
    }

    if ([IO.Path]::GetExtension($Path) -ieq '.csv') {
        $rows = @(Import-Csv -LiteralPath $Path)
        if ($rows.Count -eq 0) {
            return @()
        }

        $properties = @($rows[0].PSObject.Properties.Name)
        $urlColumn = $properties | Where-Object { $_ -ieq 'Url' } | Select-Object -First 1
        if (-not $urlColumn) {
            $urlColumn = $properties | Select-Object -First 1
        }

        return @($rows | ForEach-Object {
                $value = [string]$_.PSObject.Properties[$urlColumn].Value
                if (-not [string]::IsNullOrWhiteSpace($value)) {
                    $value.Trim()
                }
            })
    }

    return @(Get-Content -LiteralPath $Path | Where-Object {
            -not [string]::IsNullOrWhiteSpace($_) -and -not $_.Trim().StartsWith('#')
        } | ForEach-Object { $_.Trim() })
}

function ConvertTo-WebsitePhpScanUri {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Value)

    $candidate = $Value.Trim()
    if ($candidate -notmatch '^[a-zA-Z][a-zA-Z0-9+.-]*://') {
        $candidate = "https://$candidate"
    }

    $uri = $null
    if (-not [Uri]::TryCreate($candidate, [UriKind]::Absolute, [ref]$uri) -or
        $uri.Scheme -notin @('http', 'https')) {
        throw "Expected an absolute HTTP(S) URL; received '$Value'."
    }

    return $uri
}

function Get-WebsitePhpEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Uri]$RequestedUri,
        [Parameter(Mandatory)][Uri]$FinalUri,
        [Parameter(Mandatory)][Net.Http.HttpResponseMessage]$Response,
        [Parameter(Mandatory)][string]$Body
    )

    $evidence = [Collections.Generic.List[string]]::new()
    $headers = @($Response.Headers.GetEnumerator()) + @($Response.Content.Headers.GetEnumerator())
    $headerText = ($headers | ForEach-Object {
            '{0}: {1}' -f $_.Key, ($_.Value -join '; ')
        }) -join "`n"

    if ($RequestedUri.AbsolutePath -match '(?i)\.php(?:/|$)') {
        $evidence.Add('Requested URL contains a .php path')
    }
    if ($FinalUri.AbsolutePath -match '(?i)\.php(?:/|$)') {
        $evidence.Add('Final URL contains a .php path')
    }
    if ($headerText -match '(?im)^x-powered-by:\s*php(?:/|\s|$)') {
        $evidence.Add('X-Powered-By response header identifies PHP')
    }
    if ($headerText -match '(?i)set-cookie:.*\bPHPSESSID=') {
        $evidence.Add('Set-Cookie contains PHPSESSID')
    }
    if ($Body -match '(?i)<(?:br\s*/?>\s*)?(?:fatal error|parse error|warning|notice|deprecated)\s*:\s*.*\bon line\s+\d+') {
        $evidence.Add('Response body contains a PHP-style error message')
    }
    if ($Body -match '(?i)(?:/wp-content/|/wp-includes/|wp-json)') {
        $evidence.Add('Response body references WordPress assets or API')
    }
    if ($Body -match '(?i)(?:/sites/default/files/|drupalSettings)') {
        $evidence.Add('Response body references Drupal assets or settings')
    }
    if ($Body -match '(?i)(?:/media/system/js/|/components/com_)') {
        $evidence.Add('Response body references Joomla assets or components')
    }

    $highConfidenceEvidence = @($evidence | Where-Object {
            $_ -in @(
                'Requested URL contains a .php path',
                'Final URL contains a .php path',
                'X-Powered-By response header identifies PHP',
                'Set-Cookie contains PHPSESSID',
                'Response body contains a PHP-style error message'
            )
        })

    if ($highConfidenceEvidence.Count -gt 0) {
        return [PSCustomObject]@{
            Verdict = 'Detected'
            Confidence = 'High'
            Evidence = $evidence
        }
    }
    if ($evidence.Count -gt 0) {
        return [PSCustomObject]@{
            Verdict = 'Likely'
            Confidence = 'Medium'
            Evidence = $evidence
        }
    }
    return [PSCustomObject]@{
        Verdict = 'NotObserved'
        Confidence = 'None'
        Evidence = @()
    }
}

function Invoke-WebsitePhpScan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Value,
        [Parameter(Mandatory)][Net.Http.HttpClient]$Client
    )

    try {
        $requestedUri = ConvertTo-WebsitePhpScanUri -Value $Value
        $response = $Client.GetAsync($requestedUri).GetAwaiter().GetResult()
        try {
            $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            $finalUri = $response.RequestMessage.RequestUri
            $analysis = Get-WebsitePhpEvidence -RequestedUri $requestedUri -FinalUri $finalUri -Response $response -Body $body

            return [PSCustomObject]@{
                InputUrl = $Value
                FinalUrl = $finalUri.AbsoluteUri
                StatusCode = [int]$response.StatusCode
                Verdict = $analysis.Verdict
                Confidence = $analysis.Confidence
                Evidence = $analysis.Evidence -join ' | '
                Error = $null
            }
        }
        finally {
            $response.Dispose()
        }
    }
    catch {
        return [PSCustomObject]@{
            InputUrl = $Value
            FinalUrl = $null
            StatusCode = $null
            Verdict = 'Error'
            Confidence = 'None'
            Evidence = $null
            Error = $_.Exception.Message
        }
    }
}

$scanUrls = @(Get-WebsitePhpScanUrls -DirectUrls $Url -Path $InputFile)
if ($scanUrls.Count -eq 0) {
    throw 'No URLs were supplied.'
}

$handler = [Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $MaximumRedirections -gt 0
if ($handler.AllowAutoRedirect) {
    $handler.MaxAutomaticRedirections = $MaximumRedirections
}

$client = [Net.Http.HttpClient]::new($handler)
$client.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
$client.MaxResponseContentBufferSize = $MaximumResponseKilobytes * 1KB
$client.DefaultRequestHeaders.UserAgent.ParseAdd('SuperpowerShell-WebsitePhpUsage/1.0 (passive URL inspection)')

try {
    $results = @($scanUrls | ForEach-Object {
            Invoke-WebsitePhpScan -Value $_ -Client $client
        })
}
finally {
    $client.Dispose()
    $handler.Dispose()
}

$report = [ordered]@{
    SchemaVersion = 1
    GeneratedAtUtc = [DateTime]::UtcNow.ToString('o')
    Tool = 'test-website-php-usage'
    Results = $results
}

$results | Export-Csv -LiteralPath $OutputCsv -NoTypeInformation -Encoding utf8
$report | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $OutputJson -Encoding utf8
$results | Format-Table InputUrl, StatusCode, Verdict, Confidence, Evidence, Error -AutoSize
