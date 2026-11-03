<#
.SYNOPSIS
    Detect suspicious or potentially malicious processes.
.DESCRIPTION
    Scans running processes for common indicators of compromise (IoCs), such as unsigned binaries, odd parentage, or known bad hashes.
.PARAMETER OutputCsv
    Path to export results.
#>
param(
	[string]$OutputCsv = $null
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$toolRuntimePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../script-style/tool-runtime.ps1'))
if (-not (Test-Path -LiteralPath $toolRuntimePath -PathType Leaf)) {
	throw "Shared tool runtime not found: $toolRuntimePath"
}
. (Resolve-Path -LiteralPath $toolRuntimePath)
if (-not $PSBoundParameters.ContainsKey('OutputCsv')) { $OutputCsv = Resolve-SpsToolOutputPath -RelativePath 'detect-suspicious-processes/suspicious-processes.csv' }
Initialize-SpsTool -ScriptPath $PSCommandPath -OutputPath @($OutputCsv)

$results = @()
# Iterate Through All Running Processes on the System
foreach ($proc in Get-Process) {
	$suspicious = $false
	$reason = @()
	try {
		# Get the Executable Path for the Process
		$path = $proc.Path
		# Skip processes without a file path (system processes)
		if (-not $path) { continue }

		# Check if the executable has a valid digital signature
		$sig = Get-AuthenticodeSignature $path
		if ($sig.Status -ne 'Valid') {
			$suspicious = $true
			$reason += 'Unsigned or invalid signature'
		}

		# Retrieve the parent process ID to detect orphaned processes
		$parent = (Get-CimInstance Win32_Process -Filter "ProcessId=$($proc.Id)").ParentProcessId
		if ($parent -eq 0) {
			$suspicious = $true
			$reason += 'No parent process'
		}

		# Compare file hash against known malicious hashes (IoC detection)
		# TODO: Replace with actual threat intelligence feed or known bad hash list
		$hash = (Get-FileHash $path -Algorithm SHA256).Hash
		$badHashes = @('DEADBEEF...')
		if ($badHashes -contains $hash) {
			$suspicious = $true
			$reason += 'Known bad hash'
		}
	}
	catch { $reason += 'Error inspecting process' }

	# Add Suspicious Processes to Results Array
	if ($suspicious) {
		$results += [PSCustomObject]@{
			Name    = $proc.Name
			Id      = $proc.Id
			Path    = $path
			Reasons = $reason -join '; '
		}
	}
}
$results | Format-Table -AutoSize
$results | Export-Csv -Path $OutputCsv -NoTypeInformation
