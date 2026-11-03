<#
.SYNOPSIS
    Surface recently modified executables and scripts from bounded Windows paths.
.DESCRIPTION
    Searches a small, explicit set of user and system locations for recently
    changed executable or script files. The script is read-only and exports
    JSON/CSV for triage.
.PARAMETER OutputJson
    Path to export the JSON report.
.PARAMETER OutputCsv
    Path to export the CSV report.
.PARAMETER DaysBack
    How far back to search for recent files.
.PARAMETER MaxResults
    Maximum number of rows to return.
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,
	[int]$DaysBack = 7,
	[int]$MaxResults = 150
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'scan-recent-executables/windows-recent-executables.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'scan-recent-executables/windows-recent-executables.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$results = @()

function Get-UtcStamp {
	return [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Add-Finding {
	param(
		[Parameter(Mandatory)] [string]$Category,
		[Parameter(Mandatory)] [string]$Name,
		[Parameter(Mandatory)] [string]$Status,
		[Parameter(Mandatory)] [string]$Details,
		[Parameter(Mandatory)] [string]$Recommendation,
		[Parameter(Mandatory)] [string]$Source
	)

	$script:results += [PSCustomObject]@{
		Category       = $Category
		Name           = $Name
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
		Source         = $Source
	}
}

function Test-SuspiciousPath {
	param([string]$Path)

	if (-not $Path) {
		return $false
	}

	return $Path -match '(?i)(\\appdata\\|\\temp\\|\\downloads\\|\\users\\public\\|\\windows\\temp\\)'
}

function Get-SignatureState {
	param([string]$Path)

	if (-not $Path) {
		return 'Unknown'
	}

	try {
		$sig = Get-AuthenticodeSignature -FilePath $Path -ErrorAction Stop
		return $sig.Status.ToString()
	}
	catch {
		return 'Unavailable'
	}
}

# Keep the search bounded to a small set of interesting roots so the script stays
# fast and predictable on larger hosts.
$cutoff = (Get-Date).AddDays( - [Math]::Abs($DaysBack))
$paths = @(
	$env:TEMP,
	$env:TMP,
	"$env:WINDIR\Temp",
	$env:ProgramData,
	$env:PUBLIC,
	$env:LOCALAPPDATA,
	$env:APPDATA
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -Unique

$extensions = @('.exe', '.dll', '.scr', '.com', '.cpl', '.ps1', '.bat', '.cmd', '.vbs', '.js', '.wsf', '.lnk')

foreach ($root in $paths) {
	try {
		Get-ChildItem -Path $root -Recurse -File -Force -ErrorAction SilentlyContinue |
			Where-Object { $_.LastWriteTime -ge $cutoff -and $extensions -contains $_.Extension.ToLowerInvariant() } |
			Sort-Object LastWriteTime -Descending |
			Select-Object -First $MaxResults |
			ForEach-Object {
				$status = 'OK'
				$recommendation = 'Recent executable or script observed.'
				$details = "$($_.LastWriteTime.ToString('s')) | $($_.Extension)"
				$signature = Get-SignatureState -Path $_.FullName

				if (Test-SuspiciousPath -Path $_.FullName) {
					$status = 'WARNING'
					$recommendation = 'File resides in a user-writable or staging path.'
				}

				if ($status -ne 'WARNING' -and $_.Extension -in '.exe', '.dll', '.scr', '.com', '.cpl') {
					if ($signature -eq 'Valid') {
						$recommendation = 'Signed binary observed in a bounded path.'
					}
					else {
						$status = 'WARNING'
						$recommendation = 'Binary is unsigned or signature validation is unavailable.'
					}
				}

				if ($status -eq 'OK' -and $_.Extension -notin '.exe', '.dll', '.scr', '.com', '.cpl') {
					$status = 'INFO'
					$recommendation = 'Recent script or launcher observed in a bounded path.'
				}

				if ($status -eq 'WARNING' -and $_.Extension -notin '.exe', '.dll', '.scr', '.com', '.cpl') {
					$status = 'WARNING'
					$recommendation = 'Recent script lives in a user-writable or staging path.'
				}

				Add-Finding -Category 'RecentFile' -Name $_.Name -Status $status -Details "$details | $($_.FullName)" -Recommendation $recommendation -Source $signature
			}
	}
	catch {
		Add-Finding -Category 'RecentFile' -Name $root -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Could not enumerate this root path.' -Source 'Get-ChildItem'
	}
}

$results = $results | Sort-Object Details -Descending | Select-Object -First $MaxResults

$summary = [ordered]@{
	totalFindings = $results.Count
	ok            = @($results | Where-Object { $_.Status -eq 'OK' }).Count
	warning       = @($results | Where-Object { $_.Status -eq 'WARNING' }).Count
	info          = @($results | Where-Object { $_.Status -eq 'INFO' }).Count
	error         = @($results | Where-Object { $_.Status -eq 'ERROR' }).Count
	skipped       = @($results | Where-Object { $_.Status -eq 'SKIPPED' }).Count
}

$report = [ordered]@{
	schemaVersion = '1.0'
	tool          = 'scan-recent-executables'
	generatedAt   = Get-UtcStamp
	computerName  = $env:COMPUTERNAME
	summary       = $summary
	findings      = $results
}

$results | Format-Table Category, Name, Status, Details -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 6 | Set-Content -Path $OutputJson -Encoding utf8

Write-Host "Recent executable scan exported to $OutputJson and $OutputCsv" -ForegroundColor Green
