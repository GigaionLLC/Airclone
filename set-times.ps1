# Gives the demo files their dates of summer 2026 again (git does not keep them).
# powershell -ExecutionPolicy Bypass -File set-times.ps1 [KIT_FOLDER]. The dates are local time.
param([string]$Kit = $PSScriptRoot)
$ErrorActionPreference = 'Stop'
$rows = [IO.File]::ReadAllLines((Join-Path $Kit 'times.tsv'))
foreach ($row in $rows) {
  $when, $path = $row -split "`t", 2
  $item = Get-Item -LiteralPath (Join-Path $Kit $path)
  $date = [datetime]::ParseExact($when, 'yyyyMMddHHmm', [cultureinfo]::InvariantCulture)
  $item.CreationTime = $date
  $item.LastWriteTime = $date
}
"set the dates of $($rows.Count) files and folders"
