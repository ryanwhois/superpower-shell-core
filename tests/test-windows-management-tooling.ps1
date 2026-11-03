<#
.SYNOPSIS
    Smoke test for under-tested Windows management scripts and alias wiring.
.DESCRIPTION
    Inputs: none.
    Outputs: exit 0 when the checks pass, exit 1 when any validation fails.
    Side effects: reads script contents, creates a temporary profile directory,
    temporarily rewrites the global PROFILE variable while testing alias setup,
    and verifies that the management scripts still expose the expected functions,
    ValidateSet values, and alias registrations.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$testsPassed = 0
$testsFailed = 0

Write-Host 'Running Windows management tooling smoke checks...' -ForegroundColor Cyan

# Each entry defines a focused smoke case for an under-tested management script.
# ValidateSetValues records the allowed action names, while Required stores
# function names, command references, or literal markers that must remain present.
$staticChecks = @(
	[PSCustomObject]@{
		Name              = 'Windows services manager'
		Path              = 'windows/services/manage-windows-services.ps1'
		ValidateSetValues = @('List', 'Start', 'Stop', 'Restart', 'Enable', 'Disable', 'GetStatus', 'GetDependencies')
		Required          = @(
			'Get-ServiceDetails',
			'Get-ServiceDependencyTree',
			'Set-Service',
			'Export-Csv'
		)
	},
	[PSCustomObject]@{
		Name              = 'Windows backup manager'
		Path              = 'windows/backup/manage-windows-backup.ps1'
		ValidateSetValues = @('CreateBackup', 'RestoreBackup', 'ListBackups', 'GetStatus', 'VerifyBackup', 'DeleteOldBackups', 'ScheduleBackup')
		Required          = @(
			'New-FileBackup',
			'Get-BackupList',
			'Remove-OldBackups',
			'backup-manifest'
		)
	},
	[PSCustomObject]@{
		Name              = 'Windows update manager'
		Path              = 'windows/updates/manage-windows-updates.ps1'
		ValidateSetValues = @('Check', 'List', 'Install', 'Download', 'GetHistory', 'GetSettings')
		Required          = @(
			'PSWindowsUpdate',
			'Get-WindowsUpdateSettings',
			'Get-WindowsUpdate',
			'Install-WindowsUpdate'
		)
	},
	[PSCustomObject]@{
		Name              = 'Windows registry manager'
		Path              = 'windows/registry/manage-windows-registry.ps1'
		ValidateSetValues = @('Monitor', 'Backup', 'Restore', 'Search', 'GetValue', 'SetValue', 'Export', 'Compare', 'GetPermissions')
		Required          = @(
			'Watch-RegistryKey',
			'Search-Registry',
			'Get-RegistryPermissions',
			'Export-Csv',
			'Get-Acl'
		)
	},
	[PSCustomObject]@{
		Name     = 'Windows service monitor'
		Path     = 'windows/services/monitor-critical-services.ps1'
		Required = @(
			'Test-AndRestartService',
			'Write-ServiceLog',
			'MaxRestartAttempts',
			'=== Service Monitoring Started ===',
			'=== Service Monitoring Stopped ==='
		)
	},
	[PSCustomObject]@{
		Name     = 'Windows command aliases'
		Path     = 'windows/utils/register-windows-command-aliases.ps1'
		Required = @(
			'Register-WindowsCommandAliases',
			'Invoke-WindowsSecuritySuite',
			'Invoke-WindowsSecurityReport',
			'Invoke-WindowsIncidentBundle',
			'Get-WindowsHostFacts',
			'wss',
			'wsr',
			'wib',
			'whf',
			'wlogons',
			'wdns',
			'wsocket',
			'wstartup'
		)
	}
)

# Validate each script twice: once for its ValidateSet definition, and once for
# the function names, command references, and literal markers that document its
# supported actions and safety checks.
foreach ($check in $staticChecks) {
	$fullPath = Join-Path $repoRoot $check.Path

	if (-not (Test-Path -LiteralPath $fullPath)) {
		Write-Host "❌ Missing script: $($check.Path)" -ForegroundColor Red
		$testsFailed++
		continue
	}

	$content = Get-Content -LiteralPath $fullPath -Raw
	$validateSetProperty = $check.PSObject.Properties['ValidateSetValues']
	if ($null -ne $validateSetProperty) {
		$validateSetValues = $validateSetProperty.Value
		$escapedValues = $validateSetValues | ForEach-Object { [regex]::Escape($_) }
		# Builds a pattern like ValidateSet('Action1', 'Action2', ...) for exact
		# action-list verification without locking the test to one whitespace style.
		$validateSetPattern = "ValidateSet\('" + ($escapedValues -join "',\s*'") + "'\)"
		if ($content -notmatch $validateSetPattern) {
			Write-Host "❌ $($check.Name) has an unexpected ValidateSet definition." -ForegroundColor Red
			$testsFailed++
		}
		else {
			$testsPassed++
		}
	}

	foreach ($marker in $check.Required) {
		if ($content -notmatch [regex]::Escape($marker)) {
			Write-Host "❌ $($check.Name) is missing marker: $marker" -ForegroundColor Red
			$testsFailed++
		}
		else {
			$testsPassed++
		}
	}
}

# Load the alias registration helper, create a temporary profile file, and verify
# the wrapper functions, aliases, persisted bootstrap line, and idempotent
# profile insertion behavior stay consistent.
try {
	. (Join-Path $repoRoot 'windows/utils/register-windows-command-aliases.ps1')

	$profileDirectory = Join-Path ([System.IO.Path]::GetTempPath()) ('ps-profile-test-{0}' -f [Guid]::NewGuid().ToString())
	if (-not (Test-Path -LiteralPath $profileDirectory)) {
		New-Item -ItemType Directory -Path $profileDirectory -Force | Out-Null
	}

	$profilePath = Join-Path $profileDirectory 'Microsoft.PowerShell_profile.ps1'
	if (Test-Path -LiteralPath $profilePath) {
		Remove-Item -LiteralPath $profilePath -Force
	}

	$originalProfile = $PROFILE
	try {
		Set-Variable -Name PROFILE -Scope Global -Value $profilePath -Force
		Register-WindowsCommandAliases -PersistProfile -Force
		# Invoke the bootstrap twice to confirm profile insertion stays idempotent
		# (the profile line should still appear exactly once after repeated runs).
		Register-WindowsCommandAliases -PersistProfile -Force

		$expectedAliases = @(
			[PSCustomObject]@{ Alias = 'wss'; FunctionName = 'Invoke-WindowsSecuritySuite'; ScriptName = 'run-windows-security-suite.ps1' },
			[PSCustomObject]@{ Alias = 'wsr'; FunctionName = 'Invoke-WindowsSecurityReport'; ScriptName = 'generate-windows-security-report.ps1' },
			[PSCustomObject]@{ Alias = 'wib'; FunctionName = 'Invoke-WindowsIncidentBundle'; ScriptName = 'collect-incident-bundle.ps1' },
			[PSCustomObject]@{ Alias = 'whf'; FunctionName = 'Get-WindowsHostFacts'; ScriptName = 'collect-host-facts.ps1' },
			[PSCustomObject]@{ Alias = 'wlogons'; FunctionName = 'Get-WindowsFailedLogons'; ScriptName = 'audit-logon-failures.ps1' },
			[PSCustomObject]@{ Alias = 'wdns'; FunctionName = 'Get-WindowsDnsClientAudit'; ScriptName = 'audit-dns-client.ps1' },
			[PSCustomObject]@{ Alias = 'wsocket'; FunctionName = 'Get-WindowsSocketExposure'; ScriptName = 'snapshot-socket-exposure.ps1' },
			[PSCustomObject]@{ Alias = 'wstartup'; FunctionName = 'Get-WindowsStartupPersistence'; ScriptName = 'audit-startup-persistence.ps1' }
		)

		foreach ($entry in $expectedAliases) {
			$aliasInfo = Get-Alias -Name $entry.Alias -ErrorAction Stop
			if ($aliasInfo.Definition -ne $entry.FunctionName) {
				throw "Alias $($entry.Alias) points to $($aliasInfo.Definition) instead of $($entry.FunctionName)"
			}

			$functionInfo = Get-Command -Name $entry.FunctionName -CommandType Function -ErrorAction Stop
			if ($functionInfo.Definition -notmatch [regex]::Escape($entry.ScriptName)) {
				throw "Wrapper $($entry.FunctionName) does not reference $($entry.ScriptName)"
			}
		}

		if (-not (Test-Path -LiteralPath $profilePath)) {
			throw "Profile bootstrap file was not created: $profilePath"
		}

		$bootstrapLine = ". '$((Join-Path $repoRoot 'windows/utils/register-windows-command-aliases.ps1'))'"
		$profileLines = Get-Content -LiteralPath $profilePath
		if (@($profileLines | Where-Object { $_ -eq $bootstrapLine }).Count -ne 1) {
			throw 'Profile bootstrap line should appear exactly once.'
		}

		Write-Host '✓ Alias bootstrap helper created the expected wrappers and profile entry.' -ForegroundColor Green
		$testsPassed++
	}
	finally {
		Set-Variable -Name PROFILE -Scope Global -Value $originalProfile -Force
		Remove-Item -LiteralPath $profileDirectory -Recurse -Force -ErrorAction SilentlyContinue
	}
}
catch {
	Write-Host "❌ Alias bootstrap validation failed: $($_.Exception.Message)" -ForegroundColor Red
	$testsFailed++
}

if ($testsFailed -gt 0) {
	Write-Host "Windows management tooling smoke checks failed: $testsFailed issue(s)." -ForegroundColor Red
	exit 1
}

Write-Host "Windows management tooling smoke checks passed: $testsPassed check(s)." -ForegroundColor Green
exit 0
