@{
    RootModule = 'SuperpowerShell.psm1'
    ModuleVersion = '1.2.0'
    GUID = 'e6d5dfef-1c37-4f22-b735-03592d2bbbe4'
    Author = 'Superpower Shell'
    CompanyName = 'Superpower Shell'
    Copyright = '(c) Superpower Shell. All rights reserved.'
    Description = 'Installable SPS command-line interface for the Superpower Shell.'
    PowerShellVersion = '7.0'
    FunctionsToExport = @('sps')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
    PrivateData = @{
        SpsUpdate = @{
            ApiUri = 'https://api.github.com/repos/ryanwhois/superpower-shell-core/releases/latest'
            CacheHours = 24
        }
        PSData = @{
            Tags = @('CLI', 'Windows', 'Administration', 'Security', 'SpsTechnologies')
            ProjectUri = 'https://github.com/ryanwhois/superpower-shell-core'
			LicenseUri = 'https://github.com/ryanwhois/superpower-shell-core/blob/main/LICENSE'
		}
	}
}
