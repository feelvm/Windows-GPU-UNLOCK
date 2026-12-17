# GPL-2.0-only. Copy probe captures from the USB stick into research/profile/local/capture/.
# Archives any previous local capture set first. Read-only with respect to the stick.
param([Parameter(Mandatory)][ValidatePattern('^[D-Zd-z]$')][string]$Drive)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$usb = "$($Drive.ToUpperInvariant()):"
$src = Join-Path $usb 'RTX3090-UNLOCK'
if (!(Test-Path -LiteralPath $src)) { throw "No RTX3090-UNLOCK folder on $usb." }
$complete = @(Get-ChildItem -LiteralPath $src -Filter 'DIAG??.TXT' -File | Where-Object {
  $t = [IO.File]::ReadAllText($_.FullName); $t.Contains('probe-pci-handles=') -and $t.Contains("capture-complete=1`r`n")
})
if ($complete.Count -lt 2) {
  "Found $($complete.Count) complete capture(s) on $usb; need 2 from separate full shutdowns."
  $complete | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize
}
$local = Join-Path $repo 'research/profile/local'
$capture = Join-Path $local 'capture'
[void][IO.Directory]::CreateDirectory($local)
if (Test-Path -LiteralPath $capture) {
  $archive = Join-Path $local ('capture-archive-' + [DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss'))
  Move-Item -LiteralPath $capture -Destination $archive
  "previous local captures preserved in $archive"
}
[void][IO.Directory]::CreateDirectory($capture)
$complete | Copy-Item -Destination $capture
Get-ChildItem -LiteralPath $src -File | Where-Object { $_.Name -match '^(IMG\d\d\.BIN|PROM\.BIN)$' } | Copy-Item -Destination $capture
"Copied $($complete.Count) DIAG file(s) and the current IMG/PROM set to $capture"
Get-ChildItem -LiteralPath $capture | Select-Object Name, Length | Format-Table -AutoSize
if (Test-Path -LiteralPath (Join-Path $capture 'PROM.BIN')) {
  'PROM.BIN sha256: ' + (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $capture 'PROM.BIN')).Hash.ToLowerInvariant()
}
