# SPDX-License-Identifier: GPL-2.0-only
<#
.SYNOPSIS
  Shows the filesystem type, size and free space of each partition image in a block-based ROM OTA zip.

.DESCRIPTION
  Works with ROM zips that contain <partition>.transfer.list and <partition>.new.dat.br
  (or an uncompressed <partition>.new.dat), as most LineageOS-based builds for non-A/B devices do.
  It reads only the ext4 superblock at the start of each image, so it is fast and needs no extra tools.
  ROMs that ship payload.bin (A/B devices) are not supported.
  Brotli support needs PowerShell 7 (.NET Core); Windows PowerShell 5.1 can only read uncompressed .new.dat.

.EXAMPLE
  .\tools\rom_partition_space.ps1 -ZipPath lineage-23.2-20261209-UNOFFICIAL-oxygen.zip
#>
param([Parameter(Mandatory = $true)][string]$ZipPath)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$ZipPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ZipPath)

$z = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
try {
  $lists = $z.Entries | Where-Object { $_.FullName -match '^([^/]+)\.transfer\.list$' }
  if (-not $lists) { throw "No *.transfer.list files in $ZipPath; this is not a block-based OTA zip." }
  foreach ($tl in $lists) {
    $n = $tl.FullName -replace '\.transfer\.list$', ''
    $r = New-Object System.IO.StreamReader($tl.Open()); $lines = $r.ReadToEnd() -split "`n"; $r.Close()
    $maxBlock = 0; $firstNewStart = $null
    foreach ($l in $lines | Select-Object -Skip 4) {
      if ($l -match '^(new|zero|erase)\s+(\S+)') {
        $nums = $matches[2].Split(',') | Select-Object -Skip 1 | ForEach-Object { [int64]$_ }
        for ($i = 0; $i -lt $nums.Count; $i += 2) { if ($nums[$i + 1] -gt $maxBlock) { $maxBlock = $nums[$i + 1] } }
        if ($matches[1] -eq 'new' -and $null -eq $firstNewStart) { $firstNewStart = $nums[0] }
      }
    }
    $imageMB = [math]::Round($maxBlock * 4096 / 1MB)
    if ($firstNewStart -ne 0) { "{0,-11} image={1,5} MB  (image does not start with block 0; skipped)" -f $n, $imageMB; continue }

    $br = $z.Entries | Where-Object FullName -eq "$n.new.dat.br"
    $raw = $z.Entries | Where-Object FullName -eq "$n.new.dat"
    $s = $null; $ds = $null
    if ($br) {
      $s = $br.Open()
      $ds = New-Object System.IO.Compression.BrotliStream($s, [System.IO.Compression.CompressionMode]::Decompress)
    } elseif ($raw) {
      $s = $raw.Open(); $ds = $s
    } else { "{0,-11} no {0}.new.dat(.br) found; skipped" -f $n; continue }
    $buf = New-Object byte[] 8192; $got = 0
    try {
      while ($got -lt $buf.Length) { $k = $ds.Read($buf, $got, $buf.Length - $got); if ($k -le 0) { break }; $got += $k }
    } finally { $ds.Dispose(); if ($s -ne $ds) { $s.Dispose() } }

    $sb = 1024
    $type = 'unknown'; $fsMB = ''; $freeMB = ''
    if ([BitConverter]::ToUInt16($buf, $sb + 0x38) -eq 0xEF53) {
      $type = 'ext4'
      $bsize = 1024 -shl [BitConverter]::ToUInt32($buf, $sb + 0x18)
      $fsMB = [math]::Round([BitConverter]::ToUInt32($buf, $sb + 0x04) * $bsize / 1MB)
      $freeMB = [math]::Round([BitConverter]::ToUInt32($buf, $sb + 0x0C) * $bsize / 1MB, 1)
    } elseif ([BitConverter]::ToUInt32($buf, $sb) -eq 0xE0F5E1E2) {
      $type = 'erofs (read-only)'
    }
    "{0,-11} fs={1,-18} image={2,5} MB  fs_size={3,5} MB  free={4,6} MB" -f $n, $type, $imageMB, $fsMB, $freeMB
  }
} finally { $z.Dispose() }
