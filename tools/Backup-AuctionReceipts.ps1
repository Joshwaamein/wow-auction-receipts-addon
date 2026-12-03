# Copies the saved record of AuctionReceipts into a folder of dated backups.
# The game keeps only one older copy of the file, so this keeps more.
#
#   .\Backup-AuctionReceipts.ps1 -GameFolder "<game folder>"
#   .\Backup-AuctionReceipts.ps1 -GameFolder "<game folder>" -To "<backup folder>" -Keep 60
#
# It only reads from the game folder. It copies each account's
# AuctionReceipts.lua, and its .bak when there is one, into a folder named for
# the date and time in UTC. A file that another program has open for writing,
# a file that changes while the backup is being made, or an account folder
# that cannot be listed, stops the run with an error and no backup is kept.
# Finding no saved record at all ends with exit code 1. The last step of a
# backup writes a marker file into its folder. The files are compared with the
# newest backup that holds the marker before anything is copied, and when
# nothing has changed no folder is made. A newest backup that cannot be read
# gives a warning and a new backup. With -Keep, the oldest backups beyond that
# number are removed, counting and removing only folders that hold the marker.
# Nothing is removed in a run that warns of a file the newest backup holds and
# the game folder no longer does, because an older backup may then hold the
# only copy of it.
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

# Removes a backup folder, its marker file first. If the removal stops part
# way, what is left has no marker, so it is not taken for a finished backup.
function Remove-Backup([string]$Path) {
  $mark = Join-Path $Path $marker
  if (Test-Path -LiteralPath $mark -PathType Leaf) { Remove-Item -LiteralPath $mark -Force }
  Remove-Item -LiteralPath $Path -Recurse -Force
}

# Opens a file of the game for reading. Sharing the file for reading only
# makes this fail while another program has it open for writing, and keeps
# writers out until it is closed again.
function Open-Source([string]$Path) {
  try {
    [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
  } catch {
    Write-Error ("Could not open $Path for reading. If the game is running it may be writing the file: " +
      "close the game and run this again. The system said: " + $_.Exception.GetBaseException().Message)
  }
}

# Gives the checksum of a file of the game without copying it, so a run can
# tell whether anything has changed before it makes a folder.
function Get-SourceChecksum([string]$Path) {
  $sha = [Security.Cryptography.SHA256]::Create()
  $source = $null
  try {
    $source = Open-Source $Path
    [BitConverter]::ToString($sha.ComputeHash($source)) -replace '-', ''
  } finally {
    if ($source) { $source.Dispose() }
    $sha.Dispose()
  }
}

# Copies one file and gives back the checksum of what was read. The copy and
# the checksum come from one read, so they cannot be of two different states
# of the file.
function Copy-WithChecksum([string]$From, [string]$Dest) {
  $sha = [Security.Cryptography.SHA256]::Create()
  $source = $null
  $copy = $null
  try {
    $source = Open-Source $From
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
# holds every file the game folder had when it was made. A folder without the
# marker may be missing files, so it is not used.
$last = @{}
$held = @()
$listed = $true
$unreadable = $false
$newest = Get-ChildItem -LiteralPath $To -Directory |
  Where-Object { $_.Name -match $shape -and (Test-Finished $_) } |
  Sort-Object Name | Select-Object -Last 1
if ($newest) {
  # A backup that cannot be read must not stop a new one from being made, so
  # this is a warning. The names are listed before any checksum is read, so
  # they are still known when a file cannot be read.
  $listed = $false
  try {
    $held = @(Get-ChildItem -LiteralPath $newest.FullName -Recurse -File |
      ForEach-Object { $_.FullName.Substring($newest.FullName.Length + 1) } |
      Where-Object { $_ -ne $marker })
    $listed = $true
    foreach ($name in $held) { $last[$name] = Get-Checksum (Join-Path $newest.FullName $name) }
  } catch {
    $unreadable = $true
    $then = 'so a new backup is made'
    # Without the list of its files there is no telling whether an older
    # backup holds the only copy of one.
    if (-not $listed) { $then += ' and no old backup is removed in this run' }
    Write-Warning ("The newest backup {0} could not be read, {1}. The system said: {2}" -f
      $newest.Name, $then, $_.Exception.GetBaseException().Message)
  }
}

# Every file is read before anything is copied, so a run in which nothing has
# changed makes no folder at all.
$sources = @(foreach ($file in $found) {
  [pscustomobject]@{
    Name = Join-Path (Split-Path (Split-Path $file.DirectoryName -Parent) -Leaf) $file.Name
    Path = $file.FullName
    Hash = Get-SourceChecksum $file.FullName
  }
})
# A file the newest backup holds and the game folder no longer does. The new
# backup will not hold it, so an older backup may hold the only copy.
$gone = @($held | Where-Object { $sources.Name -notcontains $_ })
foreach ($name in $gone) {
  Write-Warning (("{0} is in the newest backup {1} and no longer in the game folder. " +
    "The new backup will not hold it, so no old backup is removed in this run.") -f $name, $newest.Name)
}
$mayRemove = $listed -and $gone.Count -eq 0
$changed = $unreadable -or $gone.Count -gt 0 -or
  @($sources | Where-Object { $last[$_.Name] -ne $_.Hash }).Count -gt 0

$target = $null
if (-not $changed) {
  Write-Output 'Nothing has changed since the last backup.'
} else {
  # UTC, so the hour the clocks go back cannot give one name twice.
  $stamp = [DateTime]::UtcNow.ToString('yyyy-MM-dd-HHmmss', [Globalization.CultureInfo]::InvariantCulture)
  $target = Join-Path $To $stamp
  if (Test-Path -LiteralPath $target) {
    Write-Error "The backup folder $target already exists. Nothing was copied or removed."
  }
  $report = @()
  $made = $false
  $done = $false
  try {
    # No -Force, so this fails if the folder has appeared since the check above.
    New-Item -ItemType Directory -Path $target | Out-Null
    $made = $true
    foreach ($source in $sources) {
      $dest = Join-Path $target $source.Name
      New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
      $hash = Copy-WithChecksum $source.Path $dest
      # The decision to make this backup was taken on the earlier read, so a
      # file that has changed since then would give a backup of mixed states.
      if ($hash -ne $source.Hash) {
        Write-Error "$($source.Name) changed while this backup was being made. No backup was kept from this run."
      }
      if ((Get-Checksum $dest) -ne $hash) {
        Write-Error "The copy of $($source.Name) does not match the file it was made from."
      }
      $report += "copied {0} ({1} bytes)" -f $source.Name, (Get-Item -LiteralPath $dest).Length
    }
    Set-Content -LiteralPath (Join-Path $target $marker) -Encoding ASCII -Value (
      'Backup-AuctionReceipts.ps1 finished this backup. With -Keep it removes only folders that hold this file.')
    $done = $true
  } finally {
    # A folder that does not hold every file must not be left looking like a
    # backup. This is in finally, not catch, because stopping the script with
    # Ctrl+C runs no catch block.
    if ($made -and -not $done) {
      try {
        Remove-Backup $target
      } catch {
        # A warning, so that the error which stopped the backup is still the
        # one this run ends with.
        Write-Warning (("The unfinished backup folder {0} could not be removed. Remove it by hand. " +
          "The system said: {1}") -f $target, $_.Exception.GetBaseException().Message)
      }
    }
  }
  Write-Output $report
  Write-Output "Backup written to $target"
}

# This is reached only after a finished backup or a check that nothing had
# changed, because every failure above stops the script.
if ($Keep -gt 0) {
  $all = @(Get-ChildItem -LiteralPath $To -Directory | Where-Object { $_.Name -match $shape } | Sort-Object Name)
  $finished = @($all | Where-Object { Test-Finished $_ })
  # The backup this run wrote is never removed, even if a wrong clock once
  # gave an older backup a later name.
  $old = @($finished | Where-Object { $_.FullName -ne $target })
  # Nothing is removed in a run that could not tell, or has just warned, that
  # an older backup may hold the only copy of a file.
  $extra = if ($mayRemove) { $finished.Count - $Keep } else { 0 }
  for ($i = 0; $i -lt $extra; $i++) {
    Remove-Backup $old[$i].FullName
    Write-Output ("removed old backup {0}" -f $old[$i].Name)
  }
  if ($all.Count -gt $finished.Count) {
    Write-Output ("backup folders without the marker file, left in place: {0}" -f ($all.Count - $finished.Count))
  }
}
