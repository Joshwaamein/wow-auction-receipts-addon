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
# An old backup stays when it holds a file, by account folder and file name,
# that none of the backups being kept holds, and the run says how many stayed
# for that reason. Nothing at all is removed in a run that warns of any of
# these, because an older backup may then hold the only copy of a file: a file
# the newest backup holds and the game folder no longer does, a newest backup
# that could not be read, a newest backup named for a time later than now, or
# a backup whose files could not be listed.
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

# Gives the files a backup folder holds, each as its account folder and file
# name. The marker is left out, because it is not a file of the game.
function Get-HeldNames($Folder) {
  Get-ChildItem -LiteralPath $Folder.FullName -Recurse -File |
    ForEach-Object { $_.FullName.Substring($Folder.FullName.Length + 1) } |
    Where-Object { $_ -ne $marker }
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
$unreadable = $false
$newest = Get-ChildItem -LiteralPath $To -Directory |
  Where-Object { $_.Name -match $shape -and (Test-Finished $_) } |
  Sort-Object Name | Select-Object -Last 1
if ($newest) {
  # A backup that cannot be read must not stop a new one from being made, so
  # this is a warning. The names are listed before any checksum is read, so
  # they are still known when a file cannot be read.
  try {
    $held = @(Get-HeldNames $newest)
    foreach ($name in $held) { $last[$name] = Get-Checksum (Join-Path $newest.FullName $name) }
  } catch {
    # Whatever part of the reading failed, the backup may be damaged, and an
    # older backup may then hold the only good copy of a file.
    $unreadable = $true
    Write-Warning (("The newest backup {0} could not be read, so a new backup is made and " +
      "no old backup is removed in this run. The system said: {1}") -f
      $newest.Name, $_.Exception.GetBaseException().Message)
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
# UTC, so the hour the clocks go back cannot give one name twice.
$stamp = [DateTime]::UtcNow.ToString('yyyy-MM-dd-HHmmss', [Globalization.CultureInfo]::InvariantCulture)
# A newest backup with a name later than this run's own was made while the
# clock was ahead, or the clock is behind now. Every run is compared with it
# and not with the backup made last, so runs can copy the same files again and
# again, and removing the oldest by name would swap real history for those
# copies. All the names have one shape, so comparing them character by
# character compares their times.
$ahead = $newest -and [string]::CompareOrdinal($newest.Name, $stamp) -gt 0
if ($ahead) {
  Write-Warning (("The newest backup {0} has a name later than the time now, {1}, so a clock is or " +
    "was wrong. No old backup is removed in this run.") -f $newest.Name, $stamp)
}
$mayRemove = -not $unreadable -and -not $ahead -and $gone.Count -eq 0
$changed = $unreadable -or $gone.Count -gt 0 -or
  @($sources | Where-Object { $last[$_.Name] -ne $_.Hash }).Count -gt 0

$target = $null
if (-not $changed) {
  Write-Output 'Nothing has changed since the last backup.'
} else {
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
  # Nothing is removed in a run that has warned above that an older backup
  # may hold the only copy of a file.
  $extra = if ($mayRemove) { $finished.Count - $Keep } else { 0 }
  $beyond = @(for ($i = 0; $i -lt $extra; $i++) { $old[$i] })
  # An old backup stays when it holds a file that no backup being kept holds,
  # because it may hold the only copy. The old backups are looked at newest
  # first, so of several that hold such a file the newest stays, and it then
  # counts as kept for the ones before it. All of this is decided before
  # anything is removed.
  $kept = @{}
  $remove = @()
  $only = 0
  try {
    # With nothing beyond the number to keep, no backup needs to be listed.
    if ($beyond.Count -gt 0) {
      foreach ($folder in $finished) {
        if ($beyond.FullName -contains $folder.FullName) { continue }
        foreach ($name in (Get-HeldNames $folder)) { $kept[$name] = $true }
      }
    }
    for ($i = $beyond.Count - 1; $i -ge 0; $i--) {
      $folder = $beyond[$i]
      $names = @(Get-HeldNames $folder)
      if (@($names | Where-Object { -not $kept.ContainsKey($_) }).Count -eq 0) {
        $remove = @($folder) + $remove
        continue
      }
      foreach ($name in $names) { $kept[$name] = $true }
      $only++
    }
  } catch {
    # Without the list of its files there is no telling which backup holds
    # the only copy of one. The backup of this run is already made, so this
    # is a warning, as it is when the newest backup cannot be read.
    $remove = @()
    $only = 0
    Write-Warning (("The files of the backup {0} could not be listed, so no old backup is removed " +
      "in this run. The system said: {1}") -f $folder.Name, $_.Exception.GetBaseException().Message)
  }
  foreach ($folder in $remove) {
    Remove-Backup $folder.FullName
    Write-Output ("removed old backup {0}" -f $folder.Name)
  }
  if ($only -gt 0) {
    Write-Output ("old backups left in place because they hold a file that no kept backup holds: {0}" -f $only)
  }
  if ($all.Count -gt $finished.Count) {
    Write-Output ("backup folders without the marker file, left in place: {0}" -f ($all.Count - $finished.Count))
  }
}
