<#
.SYNOPSIS
    Run the repository smoke-test suite used by CI.
.DESCRIPTION
    Invokes the focused PowerShell test scripts and reports any failed checks.
    The script exits non-zero when any delegated test fails.
#>
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$checks = @(
	[PSCustomObject]@{ Name = 'Integration repair fixtures'; Path = Join-Path $PSScriptRoot 'test-integration-repairs.ps1' },
	[PSCustomObject]@{
		Name = 'GUID and random data generators'
		Path = Join-Path $PSScriptRoot 'test-generators.ps1'
	},
	[PSCustomObject]@{
		Name = 'Test suite classification checks'
		Path = Join-Path $PSScriptRoot 'test-suite-manifest.ps1'
	},
	[PSCustomObject]@{
		Name = 'Repository branding and output conventions'
		Path = Join-Path $PSScriptRoot 'test-repository-conventions.ps1'
	},
	[PSCustomObject]@{
		Name = 'All Windows command contract checks'
		Path = Join-Path $PSScriptRoot 'test-command-contracts.ps1'
	},
	[PSCustomObject]@{
		Name = 'Website PHP usage detection'
		Path = Join-Path $PSScriptRoot 'test-website-php-usage.ps1'
	},
	[PSCustomObject]@{
		Name = 'Shared tool runtime contract checks'
		Path = Join-Path $PSScriptRoot 'test-tool-runtime-contracts.ps1'
	},
	[PSCustomObject]@{
		Name = 'Fixture-backed data transformation checks'
		Path = Join-Path $PSScriptRoot 'test-data-transformations.ps1'
	},
	[PSCustomObject]@{
		Name = 'Release and packaging contract checks'
		Path = Join-Path $PSScriptRoot 'test-release-contracts.ps1'
	},
	[PSCustomObject]@{
		Name = 'Public release boundary checks'
		Path = Join-Path $PSScriptRoot 'test-public-release-boundary.ps1'
	},
	[PSCustomObject]@{
		Name = 'Private source extension boundary checks'
		Path = Join-Path $PSScriptRoot 'test-source-extension.ps1'
	},
	[PSCustomObject]@{
		Name = 'WinUI layout and input contract checks'
		Path = Join-Path $PSScriptRoot 'test-winui-layout.ps1'
	},
	[PSCustomObject]@{
		Name = 'Guided command workbench behavior checks'
		Path = Join-Path $PSScriptRoot 'test-command-workbench.ps1'
	},
	[PSCustomObject]@{
		Name = 'Superpower Shell CLI checks'
		Path = Join-Path $PSScriptRoot 'test-sps-cli.ps1'
	},
	[PSCustomObject]@{
		Name = 'Sps console progress checks'
		Path = Join-Path $PSScriptRoot 'test-sps-progress.ps1'
	},
	[PSCustomObject]@{
		Name = 'Canonical disclaimer consistency checks'
		Path = Join-Path $PSScriptRoot 'test-disclaimer-consistency.ps1'
	},
	[PSCustomObject]@{
		Name = 'Documentation portal static checks'
		Path = Join-Path $PSScriptRoot 'test-documentation-portal.ps1'
	},
	[PSCustomObject]@{
		Name = 'Windows security toolkit static checks'
		Path = Join-Path $PSScriptRoot 'test-windows-security-toolkit.ps1'
	},
	[PSCustomObject]@{
		Name = 'Linux security toolkit static checks'
		Path = Join-Path $PSScriptRoot 'test-linux-security-toolkit.ps1'
	},
	[PSCustomObject]@{
		Name = 'Windows management tooling smoke checks'
		Path = Join-Path $PSScriptRoot 'test-windows-management-tooling.ps1'
	}
	[PSCustomObject]@{
		Name = 'Windows performance workflow static checks'
		Path = Join-Path $PSScriptRoot 'test-windows-performance-workflow.ps1'
	}
	[PSCustomObject]@{
		Name = 'Peripheral diagnostics and repair safety checks'
		Path = Join-Path $PSScriptRoot 'test-peripheral-support.ps1'
	}
	[PSCustomObject]@{
		Name = 'Bluetooth adapter reset safety checks'
		Path = Join-Path $PSScriptRoot 'test-bluetooth-adapter-reset.ps1'
	}
)

$failures = @()

Write-Host 'Running lightweight CI smoke suite...' -ForegroundColor Cyan

foreach ($check in $checks) {
	Write-Host "-> $($check.Name)" -ForegroundColor Yellow

	if (-not (Test-Path -LiteralPath $check.Path)) {
		$failures += "$($check.Name): missing script $($check.Path)"
		Write-Host "FAILED: missing script $($check.Path)" -ForegroundColor Red
		continue
	}

	try {
		& pwsh -NoLogo -NoProfile -File $check.Path
		if ($LASTEXITCODE -ne 0) {
			$failures += "$($check.Name): exited with code $LASTEXITCODE"
			Write-Host "FAILED: script exited with code $LASTEXITCODE" -ForegroundColor Red
			continue
		}

		Write-Host "PASS: $($check.Name)" -ForegroundColor Green
	}
	catch {
		$message = $_.Exception.Message
		$failures += "$($check.Name): $message"
		Write-Host "FAILED: $message" -ForegroundColor Red
	}
}

if ($failures.Count -gt 0) {
	Write-Host ''
	Write-Host 'CI smoke suite failed:' -ForegroundColor Red
	foreach ($failure in $failures) {
		Write-Host " - $failure" -ForegroundColor Red
	}
	exit 1
}

Write-Host ''
Write-Host 'CI smoke suite passed.' -ForegroundColor Green
