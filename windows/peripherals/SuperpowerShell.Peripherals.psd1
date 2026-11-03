@{
	RootModule = 'SuperpowerShell.Peripherals.psm1'
	ModuleVersion = '1.0.0'
	GUID = '6392937f-453b-41b5-935a-99608db99437'
	Author = 'Ryan Hughes'
	CompanyName = 'Superpower Shell'
	Copyright = '(c) Superpower Shell. All rights reserved.'
	Description = 'Reusable Windows peripheral diagnostics and guarded repair operations for Superpower Shell.'
	PowerShellVersion = '7.0'
	CompatiblePSEditions = @('Core')
	FunctionsToExport = @(
		'ConvertTo-SpsPeripheralEventRecord'
		'ConvertTo-SpsPeripheralRecord'
		'Get-SpsPeripheralDevice'
		'Get-SpsPeripheralEvent'
		'Get-SpsPeripheralDiagnosticReport'
		'Get-SpsPeripheralProblemDescription'
		'Get-SpsPeripheralService'
		'Get-SpsPeripheralSupportedClass'
		'Invoke-SpsPeripheralRepair'
	)
	CmdletsToExport = @()
	VariablesToExport = @()
	AliasesToExport = @()
	PrivateData = @{
		PSData = @{
			Tags = @('Windows', 'Peripheral', 'PnP', 'HID', 'USB', 'Diagnostics', 'Repair')
			ProjectUri = 'https://github.com/ryanwhois/superpower-shell-core'
			LicenseUri = 'https://github.com/ryanwhois/superpower-shell-core/blob/main/LICENSE'
		}
	}
}
