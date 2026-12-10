# SPDX-License-Identifier: GPL-2.0-only
<#
.SYNOPSIS
  Repacks an official MindTheGapps zip so that nothing is installed into system_ext.

.DESCRIPTION
  - Every file under system/system_ext/ is moved to the same path under system/,
    for example system/system_ext/priv-app/SetupWizard -> system/priv-app/SetupWizard.
  - META-INF/com/google/android/update-binary is replaced with the patched installer.
  - system/product/priv-app/VelvetTitan/ is left out unless -KeepVelvetTitan is given.
    It is only used on the Pixel Tablet (tangorpro); the installer deletes it on every other device.
  All other files are copied unchanged. The script stops if a moved file would overwrite
  a file that already exists under system/, or if the patched installer has CRLF line endings.

.EXAMPLE
  .\tools\repack_gapps.ps1 -Src MindTheGapps-16.0.0-arm64-20261023_034858.zip `
                           -Dst MindTheGapps-16.0.0-arm64-20261023_034858-sysext-fix.zip `
                           -PatchedBinary .\update-binary
#>
param(
  [Parameter(Mandatory = $true)][string]$Src,
  [Parameter(Mandatory = $true)][string]$Dst,
  [Parameter(Mandatory = $true)][string]$PatchedBinary,
  [switch]$KeepVelvetTitan
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$resolve = { param($p) $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($p) }
$Src = & $resolve $Src
$Dst = & $resolve $Dst
$PatchedBinary = & $resolve $PatchedBinary

$installer = 'META-INF/com/google/android/update-binary'
$patched = [System.IO.File]::ReadAllBytes($PatchedBinary)
if ([Array]::IndexOf($patched, [byte]13) -ge 0) {
  throw "$PatchedBinary has CRLF line endings. It must use LF only, or the installer will not run in recovery."
}
if (Test-Path -LiteralPath $Dst) { throw "$Dst already exists." }

$srcZip = [System.IO.Compression.ZipFile]::OpenRead($Src)
$outStream = $null
$outZip = $null
try {
  $names = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($e in $srcZip.Entries) { [void]$names.Add($e.FullName) }
  if (-not $names.Contains($installer)) { throw "$Src does not look like a MindTheGapps package: $installer is missing." }

  $outStream = [System.IO.File]::Open($Dst, [System.IO.FileMode]::CreateNew)
  $outZip = [System.IO.Compression.ZipArchive]::new($outStream, [System.IO.Compression.ZipArchiveMode]::Create)
  $moved = 0; $skipped = 0; $copied = 0

  foreach ($e in $srcZip.Entries) {
    $name = $e.FullName
    if ($name.EndsWith('/')) { continue }
    if (-not $KeepVelvetTitan -and $name.StartsWith('system/product/priv-app/VelvetTitan/')) {
      "skip   $name"; $skipped++; continue
    }
    $newName = $name
    if ($name.StartsWith('system/system_ext/')) {
      $newName = 'system/' + $name.Substring('system/system_ext/'.Length)
      if ($names.Contains($newName)) { throw "Moving $name would overwrite $newName." }
      "move   $name -> $newName"; $moved++
    }
    $ne = $outZip.CreateEntry($newName, [System.IO.Compression.CompressionLevel]::Optimal)
    $ne.LastWriteTime = $e.LastWriteTime
    $ne.ExternalAttributes = $e.ExternalAttributes
    $out = $ne.Open()
    try {
      if ($name -eq $installer) {
        $out.Write($patched, 0, $patched.Length)
        "patch  $name"
      } else {
        $in = $e.Open()
        try { $in.CopyTo($out) } finally { $in.Dispose() }
        if ($newName -eq $name) { $copied++ }
      }
    } finally { $out.Dispose() }
  }
  "Done: $moved moved from system_ext, $skipped skipped, $copied copied unchanged, installer patched."
  if ($moved -eq 0) { Write-Warning 'The input package has no system_ext files; the patch was probably not needed.' }
} finally {
  if ($outZip) { $outZip.Dispose() }
  if ($outStream) { $outStream.Dispose() }
  $srcZip.Dispose()
}
