# Provider-specific inventory is deliberately read-only and scoped to one explicitly chosen context.
function Invoke-SpsScopedCloudInventory {
    param([string[]]$Provider, [string]$AwsProfile, [string]$AwsRegion, [guid]$SubscriptionId, [string]$ResourceGroup, [string]$Project, [string]$Directory)
    if (-not $Provider) { throw 'Select at least one provider with -Provider.' }
    if ('AWS' -in $Provider -and (-not $AwsProfile -or -not $AwsRegion)) { throw 'AWS requires -AwsProfile and -AwsRegion.' }
    if ('Azure' -in $Provider -and $SubscriptionId -eq [guid]::Empty) { throw 'Azure requires -SubscriptionId.' }
    if ('GCP' -in $Provider -and -not $Project) { throw 'GCP requires -Project.' }
    $Directory = [IO.Path]::GetFullPath($Directory)
    New-Item -ItemType Directory -Path $Directory -ErrorAction Stop | Out-Null
    $receipts = foreach ($selected in ($Provider | Sort-Object -Unique)) {
        $scope = switch ($selected) {
            AWS { @{Profile=$AwsProfile; Region=$AwsRegion} }
            Azure { @{SubscriptionId=$SubscriptionId.ToString(); ResourceGroup=$ResourceGroup} }
            GCP { @{Project=$Project} }
        }
        $receipt = [ordered]@{
            Provider=$selected; Scope=$scope; StartedAt=[DateTimeOffset]::UtcNow.ToString('o')
            EndedAt=$null; Status='Failed'; ExitCode=$null; Count=0; Records=@(); Message=''
        }
        try {
            $tool, $arguments = switch ($selected) {
                AWS { 'aws'; ,@('ec2','describe-instances','--profile',$AwsProfile,'--region',$AwsRegion,'--output','json','--no-cli-pager') }
                Azure {
                    $azArgs = @('resource','list','--subscription',$SubscriptionId.ToString(),'--output','json','--only-show-errors')
                    if ($ResourceGroup) { $azArgs += @('--resource-group',$ResourceGroup) }
                    'az'; ,$azArgs
                }
                GCP { 'gcloud'; ,@('compute','instances','list','--project',$Project,'--format=json','--quiet') }
            }
            $command = Get-Command $tool -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if (-not $command) {
                $receipt.Status = 'MissingCli'
                throw "Install or make the selected $tool CLI available to SPS."
            }
            # Keep diagnostics separate from JSON and avoid persisting provider error text
            # that can include credentials, tenant IDs or paths.
            $PSNativeCommandUseErrorActionPreference = $false
            $output = @(& $command.Source @arguments 2>&1)
            $receipt.ExitCode = $LASTEXITCODE
            $diagnostic = ($output | Where-Object { $_ -is [Management.Automation.ErrorRecord] }) -join ' '
            $json = ($output | Where-Object { $_ -isnot [Management.Automation.ErrorRecord] }) -join [Environment]::NewLine
            $outcome = if ($receipt.ExitCode -eq 0) { 'Completed' }
                elseif ($diagnostic -match 'Unable to locate credentials|config profile .+ could not be found|ExpiredToken|InvalidClientTokenId|az login|gcloud auth login|unauthenticated|no active account|no credential|invalid.grant|AADSTS70008') { 'MissingCredentials' }
                elseif ($diagnostic -match 'access.?denied|forbidden|permission.?denied|not authorized|unauthorizedoperation|AuthorizationFailed|insufficient.*permission') { 'Denied' }
                else { 'Failed' }
            $records = [Collections.Generic.List[object]]::new()
            $partial = $diagnostic -match 'some requests did not succeed|partial results|unreachable zones'
            if ($json.Trim()) {
                try {
                    $data = ConvertFrom-Json -AsHashtable -NoEnumerate -InputObject $json -ErrorAction Stop
                    if ($selected -eq 'AWS') {
                        if ($data -isnot [Collections.IDictionary] -or $data.Reservations -isnot [array]) { throw 'Invalid reservations.' }
                        $partial = $partial -or ($data.Contains('NextToken') -and $data.NextToken)
                        foreach ($reservation in $data.Reservations) {
                            if ($reservation.Instances -isnot [array]) { throw 'Invalid instances.' }
                            foreach ($vm in $reservation.Instances) {
                                if (-not $vm.InstanceId) { throw 'Missing instance identifier.' }
                                $records.Add([ordered]@{Id=$vm.InstanceId; Type=$vm.InstanceType; State=$vm.State.Name})
                            }
                        }
                    } else {
                        if ($data -isnot [array]) { throw 'Expected an array.' }
                        foreach ($item in $data) {
                            if ($item -isnot [Collections.IDictionary] -or -not $item.Contains('id') -or -not $item.id) { throw 'Missing resource identifier.' }
                            if ($selected -eq 'Azure') { $records.Add([ordered]@{Id=$item.id; Name=$item.name; Type=$item.type; Location=$item.location}) }
                            else { $records.Add([ordered]@{Id=$item.id; Name=$item.name; Zone=$item.zone; State=$item.status}) }
                        }
                    }
                } catch {
                    if ($outcome -eq 'Completed') { $outcome = 'Failed' }
                }
            } elseif ($outcome -eq 'Completed') { $outcome = 'Failed' }
            $receipt.Count = $records.Count
            $receipt.Records = $records.ToArray()
            $receipt.Status = if ($records.Count -gt 0 -and $outcome -ne 'Completed' -or ($partial -and $outcome -eq 'Completed')) { 'Partial' }
                elseif ($outcome -eq 'Completed' -and $records.Count -eq 0) { 'Empty' }
                else { $outcome }
            $receipt.Message = switch ($receipt.Status) {
                'MissingCredentials' { 'The provider requires an authenticated credential or renewed session.' }
                'Denied' { 'The provider denied this inventory in the selected scope.' }
                'Partial' { 'The provider returned an incomplete inventory.' }
                'Failed' { 'The provider failed or returned an invalid response.' }
                default { '' }
            }
        } catch { $receipt.Message = if ($receipt.Status -eq 'MissingCli') { $_.Exception.Message } else { 'Provider invocation failed.' } }
        $receipt.EndedAt = [DateTimeOffset]::UtcNow.ToString('o')
        $file = "$($selected.ToLowerInvariant()).json"
        $receipt | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Directory $file) -Encoding utf8
        [pscustomobject]@{Provider=$selected; Scope=$scope; Status=$receipt.Status; Count=$receipt.Count; Artifact=$file}
    }
    $complete = @($receipts | Where-Object Status -In 'Completed','Empty').Count
    $status = if ($complete -eq @($receipts).Count) { 'Completed' }
        elseif ($complete -gt 0 -or @($receipts | Where-Object Status -eq 'Partial').Count) { 'Partial' } else { 'Failed' }
    $manifest = [pscustomobject]@{SchemaVersion='1.0'; Status=$status; Providers=@($receipts)}
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Directory 'inventory.json') -Encoding utf8
    return $manifest
}
