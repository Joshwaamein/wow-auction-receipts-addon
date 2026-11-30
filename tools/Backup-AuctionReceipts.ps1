# Copies the saved record of AuctionReceipts into a folder of dated backups.
# The game keeps only one older copy of the file, so this keeps more.
#
#   .\Backup-AuctionReceipts.ps1 -GameFolder "<game folder>"
#   .\Backup-AuctionReceipts.ps1 -GameFolder "<game folder>" -To "<backup folder>" -Keep 60
#
# It only reads from the game folder. It copies each account's
# AuctionReceipts.lua, and its .bak when there is one, into a folder named for
# the date and time. When nothing has changed since the newest backup, no new
# one is made. With -Keep, the oldest backups beyond that number are removed.
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$GameFolder,
  [string]$To = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'AuctionReceipts backups'),
  [ValidateRange(0, 100000)][int]$Keep = 0
)
$ErrorActionPreference = 'Stop'

$accounts = Join-Path $GameFolder '_forever_\WTF\Account'
if (-not (Test-Path -LiteralPath $accounts)) {
  Write-Error "No accounts folder at $accounts. Give the folder that holds _forever_."
}
$found = @(Get-ChildItem -LiteralPath $accounts -Directory | ForEach-Object {
  Get-ChildItem -LiteralPath (Join-Path $_.FullName 'SavedVariables') -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -eq 'AuctionReceipts.lua' -or $_.Name -eq 'AuctionReceipts.lua.bak' }
})
if ($found.Count -eq 0) {
  Write-Output 'No saved record found. The game writes it at logout or /reload.'
  return
}

New-Item -ItemType Directory -Force -Path $To | Out-Null
# What the newest backup holds, by account and file name. A backup holds
# every file, so the oldest can be removed without losing the only copy of one.
$last = @{}
$newest = Get-ChildItem -LiteralPath $To -Directory | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}-\d{6}$' } |
  Sort-Object Name | Select-Object -Last 1
if ($newest) {
  foreach ($file in (Get-ChildItem -LiteralPath $newest.FullName -Recurse -File)) {
    $last[$file.FullName.Substring($newest.FullName.Length + 1)] = (Get-FileHash -LiteralPath $file.FullName).Hash
  }
}
$changed = $last.Count -ne $found.Count
foreach ($file in $found) {
  $name = Join-Path (Split-Path (Split-Path $file.DirectoryName -Parent) -Leaf) $file.Name
  if ($last[$name] -ne (Get-FileHash -LiteralPath $file.FullName).Hash) { $changed = $true }
}

$stamp = Get-Date -Format 'yyyy-MM-dd-HHmmss'
$target = Join-Path $To $stamp
$copied = 0
foreach ($file in $found) {
  if (-not $changed) { break }
  $account = Split-Path (Split-Path $file.DirectoryName -Parent) -Leaf
  $name = Join-Path $account $file.Name
  $hash = (Get-FileHash -LiteralPath $file.FullName).Hash
  $dest = Join-Path $target $name
  New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
  Copy-Item -LiteralPath $file.FullName -Destination $dest
  if ((Get-FileHash -LiteralPath $dest).Hash -ne $hash) {
    Write-Error "The copy of $name does not match the file it was made from."
  }
  $copied++
  Write-Output ("copied {0} ({1} bytes)" -f $name, $file.Length)
}
if ($copied -eq 0) {
  Write-Output 'Nothing has changed since the last backup.'
} else {
  Write-Output "Backup written to $target"
}

if ($Keep -gt 0) {
  $all = @(Get-ChildItem -LiteralPath $To -Directory | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}-\d{6}$' } | Sort-Object Name)
  $extra = $all.Count - $Keep
  for ($i = 0; $i -lt $extra; $i++) {
    Remove-Item -LiteralPath $all[$i].FullName -Recurse -Force
    Write-Output ("removed old backup {0}" -f $all[$i].Name)
  }
}
