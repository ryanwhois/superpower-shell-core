# Shared by the Windows CLI installer and its registered uninstaller.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:ReceiptName = '.sps-install-receipt.json'

function Assert-SpsPhysicalPath([string]$Path) {
    $itemPath = [IO.Path]::GetFullPath($Path)
    while ($itemPath) {
        $item = Get-Item -LiteralPath $itemPath -Force -ErrorAction Ignore
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Installation paths cannot pass through a junction or symbolic link: $itemPath"
        }
        $itemPath = [IO.Path]::GetDirectoryName($itemPath)
    }
}

function Resolve-SpsReceiptPath([string]$Root, [string]$RelativePath) {
    if (!$RelativePath -or [IO.Path]::IsPathRooted($RelativePath) -or $RelativePath -match '[:*?"<>|]' -or
        ($RelativePath -split '[/\\]' | Where-Object { !$_ -or $_ -match '[. ]$' })) {
        throw "Invalid path in installation receipt: $RelativePath"
    }
    $path = [IO.Path]::GetFullPath([IO.Path]::Combine($Root, $RelativePath))
    if ($path -eq (Join-Path $Root $script:ReceiptName)) { throw 'Receipt cannot list itself.' }
    Assert-SpsPhysicalPath $path
    return $path
}

function Get-SpsOwnershipReceipt([string]$Root, [string]$Owner) {
    Assert-SpsPhysicalPath $Root
    if ([IO.Path]::TrimEndingDirectorySeparator($Root) -eq [IO.Path]::GetPathRoot($Root)) {
        throw 'A drive or share root cannot be an installation destination.'
    }
    $path = Join-Path $Root $script:ReceiptName
    Assert-SpsPhysicalPath $path
    if (!(Test-Path -LiteralPath $path)) { return }
    $receipt = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if ($receipt.SchemaVersion -ne 1 -or $receipt.Root -ne $Root -or $receipt.Owner -ne $Owner -or
        $receipt.Files -isnot [System.Collections.IDictionary] -or $receipt.Directories -isnot [array]) {
        throw "This installation receipt belongs to a different root or module version, or is invalid: $path"
    }
    foreach ($entry in $receipt.Files.GetEnumerator()) {
        $null = Resolve-SpsReceiptPath $Root $entry.Key
        if ($entry.Value -notmatch '^[0-9a-f]{64}$') { throw "Invalid installation hash in $path" }
    }
    foreach ($directory in $receipt.Directories) {
        if ($directory -ne '.') { $null = Resolve-SpsReceiptPath $Root $directory }
    }
    return $receipt
}

function Invoke-SpsInstallTransaction([scriptblock]$Action) {
    $lock = [Threading.Mutex]::new($false, 'Global\SuperpowerShell.Installation.v1')
    $locked = $false
    try {
        try { $locked = $lock.WaitOne([TimeSpan]::FromSeconds(15)) }
        catch [Threading.AbandonedMutexException] { $locked = $true }
        if (!$locked) { throw 'Another SPS install or uninstall is running.' }
        $scratch = [IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('sps-cli-install-' + [guid]::NewGuid().ToString('N')))).FullName
        $transaction = @{
            Scratch = $scratch
            Undo = [Collections.Generic.List[object]]::new()
            Created = [Collections.Generic.List[string]]::new()
            Prune = [Collections.Generic.List[string]]::new()
        }
        $canClean = $true
        try {
            & $Action $transaction
        }
        catch {
            $cause = $_
            try {
                for ($index = $transaction.Undo.Count - 1; $index -ge 0; $index--) {
                    $record = $transaction.Undo[$index]
                    Assert-SpsPhysicalPath $record.Path
                    if ($record.Backup) { [IO.File]::Copy($record.Backup, $record.Path, $true) }
                    else { [IO.File]::Delete($record.Path) }
                }
                Remove-SpsEmptyInstallDirectories $transaction.Created
            }
            catch {
                $canClean = $false
                throw "Install operation failed ($cause). Rollback failed ($_). Backups retained in $scratch"
            }
            throw $cause
        }
        finally {
            if ($canClean -and [IO.Path]::GetDirectoryName($scratch) -eq [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetTempPath()) -and
                [IO.Path]::GetFileName($scratch).StartsWith('sps-cli-install-')) {
                [IO.Directory]::Delete($scratch, $true)
            }
        }
        Remove-SpsEmptyInstallDirectories $transaction.Prune
    }
    finally {
        if ($locked) { $lock.ReleaseMutex() }
        $lock.Dispose()
    }
}

function Remove-SpsEmptyInstallDirectories($Directories) {
    foreach ($directory in @($Directories | Sort-Object -Unique | Sort-Object Length -Descending)) {
        # Non-recursive removal protects any unrelated files added before or during uninstall.
        Assert-SpsPhysicalPath $directory
        if ([IO.Directory]::Exists($directory) -and ![IO.Directory]::EnumerateFileSystemEntries($directory).GetEnumerator().MoveNext()) {
            [IO.Directory]::Delete($directory, $false)
        }
    }
}

function Set-SpsTransactionFile($Transaction, [string]$Path, [string]$Source) {
    $backup = $null
    if ([IO.File]::Exists($Path)) {
        $backup = Join-Path $Transaction.Scratch ([guid]::NewGuid().ToString('N'))
        [IO.File]::Copy($Path, $backup)
    }
    if ($Source) {
        # Rename a fully written file on the same volume so a failed copy cannot expose a partial payload.
        $temporary = Join-Path ([IO.Path]::GetDirectoryName($Path)) ('.sps-staging-' + [guid]::NewGuid().ToString('N'))
        try {
            [IO.File]::Copy($Source, $temporary)
            [IO.File]::Move($temporary, $Path, [bool]$backup)
        }
        finally { [IO.File]::Delete($temporary) }
    }
    else { [IO.File]::Delete($Path) }
    $Transaction.Undo.Add(@{ Path = $Path; Backup = $backup })
}

function Install-SpsOwnedPayload($Transaction, [string]$Root, [string]$Owner, [string]$Staging) {
    $previous = Get-SpsOwnershipReceipt $Root $Owner
    $oldFiles = if ($previous) { $previous.Files } else { @{} }
    $ownedDirectories = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($previous) { foreach ($relative in $previous.Directories) { $null = $ownedDirectories.Add($relative) } }
    $files = [ordered]@{}
    $changes = [Collections.Generic.List[object]]::new()
    foreach ($source in Get-ChildItem -LiteralPath $Staging -Recurse -File -Force) {
        $relative = [IO.Path]::GetRelativePath($Staging, $source.FullName)
        $destination = Resolve-SpsReceiptPath $Root $relative
        $hash = (Get-FileHash -LiteralPath $source.FullName).Hash
        $files[$relative] = $hash
        if (Test-Path -LiteralPath $destination) {
            if (!$oldFiles.Contains($relative) -or ![IO.File]::Exists($destination)) {
                throw "A file outside this installation already occupies $destination. Select an isolated destination."
            }
            $existingHash = (Get-FileHash -LiteralPath $destination).Hash
            if ($existingHash -ne $oldFiles[$relative]) { throw "Installed file was modified. Preserve or move it before upgrading: $destination" }
            if ($existingHash -eq $hash) { continue }
        }
        $changes.Add(@{ Destination = $destination; Source = $source.FullName })
    }
    foreach ($relative in $oldFiles.Keys) {
        if ($files.Contains($relative)) { continue }
        $destination = Resolve-SpsReceiptPath $Root $relative
        if ([IO.File]::Exists($destination) -and (Get-FileHash -LiteralPath $destination).Hash -eq $oldFiles[$relative]) {
            $changes.Add(@{ Destination = $destination; Source = $null })
        }
    }

    foreach ($change in $changes) {
        $parent = [IO.Path]::GetDirectoryName($change.Destination)
        while (![IO.Directory]::Exists($parent)) {
            $Transaction.Created.Add($parent)
            if ($parent -eq $Root -or $parent.StartsWith($Root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
                $null = $ownedDirectories.Add([IO.Path]::GetRelativePath($Root, $parent))
            }
            $parent = [IO.Path]::GetDirectoryName($parent)
        }
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($change.Destination))
        Set-SpsTransactionFile $Transaction $change.Destination $change.Source
    }
    $receipt = [ordered]@{
        SchemaVersion = 1; Root = $Root; Owner = $Owner
        Files = $files; Directories = @($ownedDirectories | Sort-Object)
    }
    $receiptSource = Join-Path $Transaction.Scratch ([guid]::NewGuid().ToString('N'))
    [IO.File]::WriteAllText($receiptSource, ($receipt | ConvertTo-Json -Depth 5))
    Set-SpsTransactionFile $Transaction (Join-Path $Root $script:ReceiptName) $receiptSource
}

function Remove-SpsOwnedPayload($Transaction, [string]$Root, [string]$Owner) {
    $receipt = Get-SpsOwnershipReceipt $Root $Owner
    if (!$receipt) { throw "No ownership receipt at $Root. Existing files were retained." }
    foreach ($entry in $receipt.Files.GetEnumerator()) {
        $path = Resolve-SpsReceiptPath $Root $entry.Key
        if (![IO.File]::Exists($path)) { continue }
        if ((Get-FileHash -LiteralPath $path).Hash -ne $entry.Value) {
            Write-Warning "Preserving modified file: $path"
            continue
        }
        Set-SpsTransactionFile $Transaction $path $null
    }
    Set-SpsTransactionFile $Transaction (Join-Path $Root $script:ReceiptName) $null
    foreach ($directory in $receipt.Directories) {
        $path = if ($directory -eq '.') { $Root } else { Resolve-SpsReceiptPath $Root $directory }
        $Transaction.Prune.Add($path)
    }
}

Export-ModuleMember -Function Invoke-SpsInstallTransaction, Install-SpsOwnedPayload, Remove-SpsOwnedPayload
