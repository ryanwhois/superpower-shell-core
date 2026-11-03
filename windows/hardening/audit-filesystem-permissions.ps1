<#
.SYNOPSIS
    Audit Windows filesystem permission posture.
.DESCRIPTION
    Performs bounded ACL checks for writable-by-everyone paths and suspicious
    executable locations, mirroring Linux filesystem permission posture checks.
.PARAMETER OutputJson
    Path to export the JSON report.
.PARAMETER OutputCsv
    Path to export the CSV report.
.PARAMETER MaxFindings
    Maximum number of findings to record.
.EXAMPLE
    pwsh ./windows/hardening/audit-filesystem-permissions.ps1 -MaxFindings 100
#>
param(
	[string]$OutputJson = $null,
	[string]$OutputCsv = $null,

	[ValidateRange(10, 1000)]
	[int]$MaxFindings = 200
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputJson')) { $OutputJson = Resolve-SpsToolOutputPath -RelativePath 'audit-filesystem-permissions/windows-filesystem-permissions-audit.json' }
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'audit-filesystem-permissions/windows-filesystem-permissions-audit.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv, $OutputJson)

$findings = @()
$roots = @(
	'C:\Windows\Temp',
	'C:\Temp',
	'C:\Users\Public',
	'C:\ProgramData'
)

<#
.SYNOPSIS
    Appends one finding while enforcing MaxFindings bound.
#>
function Add-Finding {
	param(
		[Parameter(Mandatory)] [string]$Category,
		[Parameter(Mandatory)] [string]$Name,
		[Parameter(Mandatory)] [string]$Status,
		[Parameter(Mandatory)] [string]$Details,
		[Parameter(Mandatory)] [string]$Recommendation,
		[Parameter(Mandatory)] [string]$Source
	)

	if (@($script:findings).Count -ge $MaxFindings) {
		return
	}

	$script:findings += [PSCustomObject]@{
		Category       = $Category
		Name           = $Name
		Status         = $Status
		Details        = $Details
		Recommendation = $Recommendation
		Source         = $Source
	}
}

<#
.SYNOPSIS
    Tests whether an ACL grants write to broad principals.
#>
function Test-BroadWriteAcl {
	param(
		[Parameter(Mandatory)] [string]$Path,
		[Parameter(Mandatory)] [System.Security.AccessControl.FileSecurity]$Acl
	)

	foreach ($rule in $Acl.Access) {
		$identity = [string]$rule.IdentityReference
		$hasWrite = [string]$rule.FileSystemRights -match 'Write|Modify|FullControl'
		$isBroadPrincipal = $identity -match 'Everyone|Users|Authenticated Users'
		if ($hasWrite -and $isBroadPrincipal -and $rule.AccessControlType -eq 'Allow') {
			Add-Finding -Category 'ACL' -Name $Path -Status 'WARNING' -Details "Writable by broad principal: $identity ($($rule.FileSystemRights))" -Recommendation 'Review ACLs on shared-write paths for least-privilege access.' -Source 'Get-Acl'
		}
	}
}

<#
.SYNOPSIS
    Audits one target path and selected child entries.
#>
function Audit-Path {
	param([Parameter(Mandatory)] [string]$Path)

	if (-not (Test-Path -LiteralPath $Path)) {
		Add-Finding -Category 'Path' -Name $Path -Status 'SKIPPED' -Details 'Path not present.' -Recommendation 'No action required for absent optional paths.' -Source 'Test-Path'
		return
	}

	try {
		$rootAcl = Get-Acl -LiteralPath $Path -ErrorAction Stop
		Test-BroadWriteAcl -Path $Path -Acl $rootAcl
	}
	catch {
		Add-Finding -Category 'Path' -Name $Path -Status 'SKIPPED' -Details $_.Exception.Message -Recommendation 'Ensure ACL query permissions when auditing this path.' -Source 'Get-Acl'
		return
	}

	try {
		Get-ChildItem -LiteralPath $Path -Force -ErrorAction Stop | Select-Object -First 50 | ForEach-Object {
			try {
				$acl = Get-Acl -LiteralPath $_.FullName -ErrorAction Stop
				Test-BroadWriteAcl -Path $_.FullName -Acl $acl
			}
			catch {
				Add-Finding -Category 'Path' -Name $_.FullName -Status 'INFO' -Details 'ACL read failed for entry.' -Recommendation 'Review entry manually if needed.' -Source 'Get-Acl'
			}
		}
	}
	catch {
		Add-Finding -Category 'Path' -Name $Path -Status 'INFO' -Details 'Child enumeration failed.' -Recommendation 'Review path contents manually if needed.' -Source 'Get-ChildItem'
	}
}

foreach ($root in $roots) {
	Audit-Path -Path $root
}

if (@($findings).Count -eq 0) {
	Add-Finding -Category 'ACL' -Name 'Filesystem Permission Posture' -Status 'OK' -Details 'No broad-write ACL findings in sampled paths.' -Recommendation 'Continue periodic ACL posture reviews.' -Source 'Get-Acl'
}

$report = [ordered]@{
	SchemaVersion = '1.0'
	Tool          = 'audit-filesystem-permissions'
	GeneratedAt   = [DateTime]::UtcNow.ToString('o')
	ComputerName  = $env:COMPUTERNAME
	Summary       = [ordered]@{
		Findings = @($findings).Count
		Warning  = @($findings | Where-Object Status -EQ 'WARNING').Count
		Info     = @($findings | Where-Object Status -EQ 'INFO').Count
		OK       = @($findings | Where-Object Status -EQ 'OK').Count
		Skipped  = @($findings | Where-Object Status -EQ 'SKIPPED').Count
	}
	Findings      = $findings
}

$findings | Export-Csv -Path $OutputCsv -NoTypeInformation
$report | ConvertTo-Json -Depth 7 | Set-Content -Path $OutputJson -Encoding utf8
Write-Host "Filesystem permissions audit exported to $OutputJson and $OutputCsv" -ForegroundColor Green
