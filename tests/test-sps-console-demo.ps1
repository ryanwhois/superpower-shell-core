<#
.SYNOPSIS
    Demonstrates the shared Sps console UI helpers without invoking toolkit scripts.
.DESCRIPTION
    Imports the Sps console module and prints representative banner, section, status, and progress bar output.
    Interactive elements pause briefly so the output can be viewed.
#>
Set-StrictMode -Version Latest

$modulePath = Join-Path $PSScriptRoot '..\windows\cli\SuperpowerShell\SuperpowerShellConsole.psm1'
Import-Module $modulePath -Force

# Briefly pause between sections while viewing.
function Wait-ForDemoView {
	[CmdletBinding()]
	param(
		[int]$Seconds = 2
	)

	Start-Sleep -Seconds $Seconds
}

Initialize-SpsConsolePreference -AnimationEnabled $true -ColorEnabled $true

Write-Host ''
Write-SpsBanner

Write-SpsSection -Title 'Status Samples'
Write-SpsStatus -Level Info -Message 'Informational message for the demo.'
Write-SpsStatus -Level Success -Message 'Operation completed successfully.'
Write-SpsStatus -Level Warning -Message 'A non-blocking warning requires attention.'
Write-SpsStatus -Level Error -Message 'A simulated failure state.'
Write-SpsStatus -Level Muted -Message 'This is a quieter background message.'

Write-SpsSection -Title 'Progress Demo'
Invoke-SpsSpinner -Message 'Preparing progress demo...' -Action { Start-Sleep -Milliseconds 750 }

Invoke-SpsProgressBar -Message 'Rendering task progress...' -TotalProgress 200 -Action {
	param($progress)

	for ($i = 5; $i -le 200; $i += 5) {
		Start-Sleep -Milliseconds 60
		Update-SpsProgress -Progress $progress -CurrentProgress $i -Status "Completed step $($i / 5) of 40"
	}
}

Write-SpsSection -Title 'Finished'
Write-SpsStatus -Level Success -Message 'Sps console demo completed.'

Write-Host ''
Write-Host '✓ Demo completed successfully.' -ForegroundColor Green
exit 0
