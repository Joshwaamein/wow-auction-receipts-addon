# Copies the saved record of AuctionReceipts into a folder of dated backups.
# The game keeps only one older copy of the file, so this keeps more.
#
#   .\Backup-AuctionReceipts.ps1 -GameFolder "<game folder>"
#   .\Backup-AuctionReceipts.ps1 -GameFolder "<game folder>" -To "<backup folder>" -Keep 60
#
# It only reads from the game folder. It copies each account's
# AuctionReceipts.lua, and its .bak when there is one, into a folder named for
# the date and time in UTC. A file that another program has open for writing,
# or an account folder that cannot be listed, stops the run with an error and
# no backup is kept. Finding no saved record at all ends with exit code 1. The
# last step of a backup writes a marker file into its folder. When nothing has
# changed since the newest backup that holds the marker, no new one is kept.
# With -Keep, the oldest backups beyond that number are removed, counting and
# removing only folders that hold the marker.
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$GameFolder,
  [string]$To = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'AuctionReceipts backups'),
  [ValidateRange(0, 100000)][int]$Keep = 0
)
$ErrorActionPreference = 'Stop'

$shape = '^\d{4}-\d{2}-\d{2}-\d{6}$'
# Written into a backup folder as the last step of a backup. A folder without
# it was not finished by this script, or not made by it, and is never removed.
$marker = 'AuctionReceipts-backup-complete.txt'

function Test-Finished($Folder) {
  Test-Path -LiteralPath (Join-Path $Folder.FullName $marker) -PathType Leaf
}

# On PowerShell 5.1 Get-FileHash does not obey this script's
# $ErrorActionPreference, so the call asks for the stop itself. Without that,
# two failed checksums are both empty and compare as equal.
function Get-Checksum([string]$Path) {
  $hash = (Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
  if (-not $hash) { Write-Error "No checksum could be made for $Path." }
  $hash
}

# Copies one file and gives back the checksum of what was read. The copy and
# the checksum come from one read, so they cannot be of two different states
# of the file.
function Copy-WithChecksum([string]$From, [string]$Dest) {
  $sha = [Security.Cryptography.SHA256]::Create()
  $source = $null
  $copy = $null
  try {
    # Sharing the file for reading only makes this fail while another program
    # has it open for writing, and keeps writers out until the copy is done.
    try {
      $source = [IO.File]::Open($From, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    } catch {
      Write-Error ("Could not open $From for reading. If the game is running it may be writing the file: " +
        "close the game and run this again. The system said: " + $_.Exception.GetBaseException().Message)
    }
    # CreateNew fails when the file is already there, so nothing is overwritten.
    $copy = [IO.File]::Open($Dest, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    $buffer = New-Object byte[] 1048576
    while (($count = $source.Read($buffer, 0, $buffer.Length)) -gt 0) {
      $copy.Write($buffer, 0, $count)
      $sha.TransformBlock($buffer, 0, $count, $null, 0) | Out-Null
    }
    $sha.TransformFinalBlock($buffer, 0, 0) | Out-Null
    [BitConverter]::ToString($sha.Hash) -replace '-', ''
  } finally {
    if ($copy) { $copy.Dispose() }
    if ($source) { $source.Dispose() }
    $sha.Dispose()
  }
}

$accounts = Join-Path $GameFolder '_forever_\WTF\Account'
if (-not (Test-Path -LiteralPath $accounts)) {
  Write-Error "No accounts folder at $accounts. Give the folder that holds _forever_."
}
# An account that has never saved anything has no SavedVariables folder, and
# that is the only thing passed over. A folder that cannot be listed stops the
# run, because leaving it out would give a backup that looks complete and is
# not.
$found = @(foreach ($account in (Get-ChildItem -LiteralPath $accounts -Directory)) {
  $saved = Get-ChildItem -LiteralPath $account.FullName -Directory |
    Where-Object { $_.Name -eq 'SavedVariables' }
  if (-not $saved) { continue }
  Get-ChildItem -LiteralPath $saved.FullName -File |
    Where-Object { $_.Name -eq 'AuctionReceipts.lua' -or $_.Name -eq 'AuctionReceipts.lua.bak' }
})
if ($found.Count -eq 0) {
  Write-Output 'No saved record found. The game writes it at logout or /reload.'
  # Nothing was backed up, so whatever started this run must not read it as done.
  exit 1
}

# The full path is kept, because the file calls in Copy-WithChecksum do not
# follow PowerShell's current folder.
$To = (New-Item -ItemType Directory -Force -Path $To).FullName
# What the newest finished backup holds, by account and file name. A backup
# holds every file, so the oldest can be removed without losing the only copy
# of one. A folder without the marker may be missing files, so it is not used.
$last = @{}
$newest = Get-ChildItem -LiteralPath $To -Directory |
  Where-Object { $_.Name -match $shape -and (Test-Finished $_) } |
  Sort-Object Name | Select-Object -Last 1
if ($newest) {
  foreach ($file in (Get-ChildItem -LiteralPath $newest.FullName -Recurse -File)) {
    $name = $file.FullName.Substring($newest.FullName.Length + 1)
    if ($name -ne $marker) { $last[$name] = Get-Checksum $file.FullName }
  }
}

# UTC, so the hour the clocks go back cannot give one name twice.
$stamp = [DateTime]::UtcNow.ToString('yyyy-MM-dd-HHmmss', [Globalization.CultureInfo]::InvariantCulture)
$target = Join-Path $To $stamp
if (Test-Path -LiteralPath $target) {
  Write-Error "The backup folder $target already exists. Nothing was copied or removed."
}
$changed = $last.Count -ne $found.Count
$report = @()
$made = $false
try {
  # No -Force, so this fails if the folder has appeared since the check above.
  New-Item -ItemType Directory -Path $target | Out-Null
  $made = $true
  foreach ($file in $found) {
    $name = Join-Path (Split-Path (Split-Path $file.DirectoryName -Parent) -Leaf) $file.Name
    $dest = Join-Path $target $name
    New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
    $hash = Copy-WithChecksum $file.FullName $dest
    if ((Get-Checksum $dest) -ne $hash) {
      Write-Error "The copy of $name does not match the file it was made from."
    }
    if ($last[$name] -ne $hash) { $changed = $true }
    $report += "copied {0} ({1} bytes)" -f $name, (Get-Item -LiteralPath $dest).Length
  }
  if ($changed) {
    Set-Content -LiteralPath (Join-Path $target $marker) -Encoding ASCII -Value (
      'Backup-AuctionReceipts.ps1 finished this backup. With -Keep it removes only folders that hold this file.')
  } else {
    # The newest finished backup already holds exactly these files.
    Remove-Item -LiteralPath $target -Recurse -Force
  }
} catch {
  # A folder that does not hold every file must not be left looking like a backup.
  if ($made) { Remove-Item -LiteralPath $target -Recurse -Force }
  throw
}
if ($changed) {
  Write-Output $report
  Write-Output "Backup written to $target"
} else {
  Write-Output 'Nothing has changed since the last backup.'
}

# This is reached only after a finished backup or a check that nothing had
# changed, because every failure above stops the script.
if ($Keep -gt 0) {
  $all = @(Get-ChildItem -LiteralPath $To -Directory | Where-Object { $_.Name -match $shape } | Sort-Object Name)
  $finished = @($all | Where-Object { Test-Finished $_ })
  # The backup this run wrote is never removed, even if a wrong clock once
  # gave an older backup a later name.
  $old = @($finished | Where-Object { $_.FullName -ne $target })
  $extra = $finished.Count - $Keep
  for ($i = 0; $i -lt $extra; $i++) {
    Remove-Item -LiteralPath $old[$i].FullName -Recurse -Force
    Write-Output ("removed old backup {0}" -f $old[$i].Name)
  }
  if ($all.Count -gt $finished.Count) {
    Write-Output ("backup folders without the marker file, left in place: {0}" -f ($all.Count - $finished.Count))
  }
}
