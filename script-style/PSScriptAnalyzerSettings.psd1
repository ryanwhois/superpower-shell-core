<#
.SYNOPSIS
    Central PSScriptAnalyzer policy for repository PowerShell scripts.
.DESCRIPTION
    Defines shared analyzer rules for style, layout, and script/function header
    conventions so the same standards are applied across all linted scripts.
.INPUTS
    None. Referenced by Invoke-ScriptAnalyzer -Settings.
.OUTPUTS
    Hashtable consumed by PSScriptAnalyzer.
.SIDE_EFFECTS
    Changes lint behavior when this settings file is used.
#>
@{
	Severity            = @('Warning', 'Error')

	IncludeDefaultRules = $true

	Rules               = @{
		PSProvideCommentHelp       = @{
			# Toggle on to enforce script/function header help consistently.
			Enable                  = $false
			ExportedOnly            = $false
			BlockComment            = $true
			VSCodeSnippetCorrection = $false
			Placement               = 'before'
		}

		PSUseConsistentIndentation = @{
			Enable              = $true
			Kind                = 'space'
			IndentationSize     = 4
			PipelineIndentation = 'IncreaseIndentationAfterEveryPipeline'
		}

		PSPlaceOpenBrace           = @{
			Enable             = $true
			OnSameLine         = $true
			NewLineAfter       = $true
			IgnoreOneLineBlock = $true
		}

		PSPlaceCloseBrace          = @{
			Enable             = $true
			NewLineAfter       = $true
			IgnoreOneLineBlock = $true
			NoEmptyLineBefore  = $false
		}

		PSUseConsistentWhitespace  = @{
			Enable         = $true
			CheckOpenBrace = $true
			CheckOpenParen = $true
			CheckOperator  = $true
			CheckSeparator = $true
			CheckPipe      = $true
		}
	}
}
