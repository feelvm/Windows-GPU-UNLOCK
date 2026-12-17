# GPL-2.0-only. Stage the built read-only probe on a FAT32 USB stick for this laptop.
# Copies internal-boot/boot/build/probe-generic/BOOTX64.EFI to <Drive>:\EFI\BOOT\BOOTX64.EFI
# after verifying it against the build manifest. Never touches GPU, firmware or boot entries.
param([Parameter(Mandatory)][ValidatePattern('^[D-Zd-z]$')][string]$Drive)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$probeDir = Join-Path $repo 'internal-boot/boot/build/probe-generic'
$probe = Join-Path $probeDir 'BOOTX64.EFI'
$manifest = Join-Path $probeDir 'manifest.json'
if (!(Test-Path -LiteralPath $probe) -or !(Test-Path -LiteralPath $manifest)) {
  throw 'Probe is not built. Run research/profile/build-probe.ps1 first (see laptop/README.md).'
}
$m = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $probe).Hash.ToLowerInvariant()
if ($hash -ne $m.EfiSha256) { throw 'BOOTX64.EFI does not match build/probe-generic/manifest.json; rebuild the probe.' }
$part = Get-Partition -DriveLetter $Drive
$disk = Get-Disk -Number $part.DiskNumber
$vol = Get-Volume -DriveLetter $Drive
if ($disk.BusType -ne 'USB' -or $vol.FileSystem -ne 'FAT32' -or $part.IsSystem -or $disk.IsBoot) {
  throw "$($Drive): is not a FAT32 USB data stick (BusType=$($disk.BusType), FileSystem=$($vol.FileSystem))."
}
if ($vol.SizeRemaining -lt 64MB) { throw "$($Drive): has less than 64 MB free." }
$usb = "$($Drive.ToUpperInvariant()):"
$dir = Join-Path $usb 'RTX3090-UNLOCK'
[void][IO.Directory]::CreateDirectory($dir)
[void][IO.Directory]::CreateDirectory((Join-Path $usb 'EFI\BOOT'))
$bootFile = Join-Path $usb 'EFI\BOOT\BOOTX64.EFI'
if (Test-Path -LiteralPath $bootFile) {
  $current = (Get-FileHash -Algorithm SHA256 -LiteralPath $bootFile).Hash.ToLowerInvariant()
  if ($current -ne $hash) {
    $bak = Join-Path $dir ('backup\BOOTX64-' + $current.Substring(0, 12) + '.EFI')
    [void][IO.Directory]::CreateDirectory((Split-Path $bak))
    if (!(Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $bootFile -Destination $bak }
    "previous BOOTX64.EFI kept as $bak"
  }
}
# Earlier captures on this stick must not mix with the new probe's.
$old = @(Get-ChildItem -LiteralPath $dir -File | Where-Object { $_.Name -match '^(DIAG\d\d\.TXT|IMG\d\d\.BIN|PROM\.BIN)$' })
if ($old.Count) {
  $keep = Join-Path $dir ('old-' + [DateTime]::Now.ToString('yyyyMMdd-HHmmss'))
  [void][IO.Directory]::CreateDirectory($keep)
  $old | Move-Item -Destination $keep
  "earlier capture files moved to $keep"
}
Copy-Item -LiteralPath $probe -Destination $bootFile -Force
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $bootFile).Hash.ToLowerInvariant() -ne $hash) {
  throw 'Probe copy verification failed.'
}
@(
  'Windows GPU UNLOCK - read-only generic probe (RTX 3060 Laptop 10de:2560 build).',
  'This image only reads PCI config, BAR0 registers, the 1 MiB PROM and loaded driver images; it never writes to the GPU.',
  'It writes DIAGnn.TXT, PROM.BIN and IMGnn.BIN into this RTX3090-UNLOCK folder, then starts Windows Boot Manager.',
  'Boot it twice, each time after a full shutdown (not Restart) from the firmware boot menu. See laptop/README.md.'
) | Set-Content -LiteralPath (Join-Path $dir 'README.TXT') -Encoding ascii
"Staged read-only probe on $usb ($hash)."
