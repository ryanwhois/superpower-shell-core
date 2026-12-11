<#
.SYNOPSIS
    Render the centralized Superpower Shell terminal banner.
.DESCRIPTION
    This is the sole source of project presentation text and ASCII art. Tools
    load it through tool-runtime.ps1 instead of embedding repeated banners in
    their source files.
#>
$script:SpsBannerOptions = @(
    [PSCustomObject]@{
        Name = 'Powerline'
        Lines = @(
            '  ____                        ____                 ____  _          _ _',
            ' / ___| _   _ _ __   ___ _ __ |  _ \ _____      _____|  _ \| |__   ___| | |',
            ' \___ \| | | | ''_ \ / _ \ ''__|| |_) / _ \ \ /\ / / _ \| |_) | ''_ \ / _ \ | |',
            '  ___) | |_| | |_) |  __/ |   |  __/ (_) \ V  V /  __/|  _ <| |_) |  __/ | |',
            ' |____/ \__,_| .__/ \___|_|   |_|   \___/ \_/\_/ \___|_| \_\|_.__/ \___|_|_|',
            '             |_|',
            '                    S U P E R P O W E R   S H E L L',
            '                    about.whoisryan.chatgpt.site'
        )
    }
    [PSCustomObject]@{
        Name = 'Terminal'
        Lines = @(
            '  +-------------------------------------------------+',
            '  |  >>>  S U P E R P O W E R   S H E L L           |',
            '  |       -------------------------------           |',
            '  |       Automation, Diagnostics, And Security     |',
            '  |       More at about.whoisryan.chatgpt.site      |',
            '  +-------------------------------------------------+'
        )
    }
    [PSCustomObject]@{
        Name = 'Signal'
        Lines = @(
            '   _____ _    _ _____  ______ _____  _____   ______          __ ______ _____',
            '  / ____| |  | |  __ \|  ____|  __ \|  __ \ / __ \ \        / /|  ____|  __ \',
            ' | (___ | |  | | |__) | |__  | |__) | |__) | |  | \ \  /\  / / | |__  | |__) |',
            '  \___ \| |  | |  ___/|  __| |  _  /|  ___/| |  | |\ \/  \/ /  |  __| |  _  /',
            '  ____) | |__| | |    | |____| | \ \| |    | |__| | \  /\  /   | |____| | \ \',
            ' |_____/ \____/|_|    |______|_|  \_\_|     \____/   \/  \/    |______|_|  \_\',
            '                              S H E L L',
            '                    about.whoisryan.chatgpt.site'
        )
    }
)

# Change this one index to choose the banner printed when a tool launches.
# Available designs: 0 = Powerline, 1 = Terminal, 2 = Signal.
$script:SpsSelectedBannerIndex = 1

function Get-SpsBannerOptions {
    [CmdletBinding()]
    param()

    return @(for ($index = 0; $index -lt $script:SpsBannerOptions.Count; $index++) {
            [PSCustomObject]@{
                Index = $index
                Name  = $script:SpsBannerOptions[$index].Name
            }
        })
}

function Get-SpsBannerLines {
    [CmdletBinding()]
    param(
        [int]$Index = $script:SpsSelectedBannerIndex,
        [switch]$Aligned
    )

    if ($Index -lt 0 -or $Index -ge $script:SpsBannerOptions.Count) {
        throw "Banner index $Index is invalid. Choose an index from 0 to $($script:SpsBannerOptions.Count - 1)."
    }

    $lines = @($script:SpsBannerOptions[$Index].Lines)
    if (-not $Aligned) {
        return $lines
    }

    $width = ($lines | Measure-Object -Property Length -Maximum).Maximum
    return @($lines | ForEach-Object {
            $leftPadding = [Math]::Floor(($width - $_.Length) / 2)
            $_.PadLeft($_.Length + $leftPadding).PadRight($width)
        })
}

function Write-SpsBanner {
    [CmdletBinding()]
    param(
        [int]$Index = $script:SpsSelectedBannerIndex
    )

    if ($env:SPS_WORKBENCH_OUTPUT -eq '1') { return }
    $lines = Get-SpsBannerLines -Index $Index -Aligned
    foreach ($line in $lines) {
        Write-Host $line -ForegroundColor Cyan
    }
}
