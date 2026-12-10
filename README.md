# MindTheGapps: workaround for "Not enough space" caused by a full system_ext

A patch and a build script for [MindTheGapps](https://github.com/MindTheGapps) packages. They help when a custom ROM leaves too little free space on `system_ext`. The patched package installs its `system_ext` files to `/system` instead and does not touch `system_ext` at all.

> **This repository contains no Google apps.** You download the official MindTheGapps package yourself, and the script repacks it on your machine.

## The problem

Some custom ROMs on dynamic partitions build `system_ext` with almost no free space. Installing MindTheGapps on such a ROM fails with:

```
Not enough space for GApps! Aborting
```

This happens even when `product`, where most of GApps goes, has plenty of room. There are two reasons:

- MindTheGapps puts a few files into `system_ext`: GoogleServicesFramework, GoogleFeedback, SetupWizard and their privileged permissions file, about 18 MB for 16.0.0 arm64.
- The installer requires an extra 10 MB of headroom on every partition it writes to.

So `system_ext` needs roughly 28 MB free.

Growing `system_ext` is not a good fix. It needs a resized logical partition and a resized filesystem, and every ROM update recreates the partitions at the sizes chosen by the ROM maintainer anyway.

## The workaround

1. **Every file under `system/system_ext/` in the package is moved to the same path under `system/`**, for example `system/system_ext/priv-app/SetupWizard` → `system/priv-app/SetupWizard`. The permissions XML moves along to `system/etc/permissions/`. Android loads privileged apps and their permission allowlists from `/system` just as it does from `/system_ext`.
2. **The installer (`META-INF/com/google/android/update-binary`)** no longer checks free space on `system_ext` and copies nothing there. It still removes the stock `Provision` app (the AOSP/LineageOS setup wizard) when SetupWizard is installed, as the original does. It also prints `Patched: system_ext payload is installed to /system` at the start. See [`update-binary.patch`](update-binary.patch).
3. **`product/priv-app/VelvetTitan` is left out by default** (414 MB in 16.0.0 arm64). It is the Google app variant for the Pixel Tablet (`tangorpro`), and the original installer deletes it on every other device anyway. Leaving it out roughly halves the zip size. Pass `-KeepVelvetTitan` to keep it.

Every other file is copied unchanged. The installer builds the `addon.d` file list (`/system/addon.d/30-gapps.sh`) from the actual package contents, so the new `/system` paths are included. That list is what keeps GApps across ROM updates.

## Does it apply to your ROM?

The workaround fits when all of the following hold:

- `system_ext` has less than about 28 MB free;
- `system` has at least about 30 MB free (18 MB of files plus the 10 MB headroom);
- `product` has enough room for the rest of GApps: about 671 MB for 16.0.0 arm64 without VelvetTitan, plus 10 MB headroom.

To check a ROM before flashing, run `tools/rom_partition_space.ps1` on its zip. It works with block-based OTA zips (`*.transfer.list` + `*.new.dat.br`), not with `payload.bin`. Example output for the build this was tested on:

```
odm         fs=ext4  image=    1 MB  fs_size=    1 MB  free=     0 MB
product     fs=ext4  image= 1647 MB  fs_size= 1647 MB  free= 1140.3 MB
system      fs=ext4  image= 1098 MB  fs_size= 1098 MB  free=  101.3 MB
system_ext  fs=ext4  image=  429 MB  fs_size=  429 MB  free=    1.3 MB
vendor      fs=ext4  image=  344 MB  fs_size=  344 MB  free=    1.1 MB
```

If `product` or `system` is the partition that is short on space, this patch does not help.

## Tested on

| Device | ROM | MindTheGapps | Date |
|---|---|---|---|
| Xiaomi Mi Max 2 (`oxygen`) | LineageOS 23.2 UNOFFICIAL 20261209 ([Max2Rom](https://t.me/Max2Rom)) | 16.0.0-arm64-20261023_034858 | 2026-12-10 |

If it works (or fails) on another device, an issue or PR adding it to this table is welcome.

## Building

Requirements: PowerShell 7, or Windows PowerShell 5.1 for `repack_gapps.ps1`. `rom_partition_space.ps1` needs PowerShell 7 to read brotli-compressed images. You also need git. `pwsh` runs on Linux and macOS as well.

1. Clone this repository with git rather than downloading single files, so that `update-binary` keeps its LF line endings:
   ```
   git clone https://github.com/Rage911/MindTheGapps-system_ext-space-fix.git
   cd MindTheGapps-system_ext-space-fix
   ```
2. Download the official MindTheGapps package for your Android version and architecture from [MindTheGapps](https://github.com/MindTheGapps). `update-binary` in this repository is made from `MindTheGapps-16.0.0-arm64-20261023_034858.zip`, whose SHA256 is in [`SHA256SUMS`](SHA256SUMS). For any other release, see [Other MindTheGapps releases](#other-mindthegapps-releases).
3. Build the patched package:
   ```powershell
   .\tools\repack_gapps.ps1 -Src C:\path\to\MindTheGapps-16.0.0-arm64-20261023_034858.zip `
                            -Dst C:\path\to\MindTheGapps-16.0.0-arm64-20261023_034858-sysext-fix.zip `
                            -PatchedBinary .\update-binary
   ```
   The script prints every file it moves or skips. It stops if a moved file would overwrite an existing one, or if `update-binary` has CRLF line endings.

## Installation

1. Flash the ROM: recovery → **Apply update → Apply from ADB** → `adb sideload <rom>.zip`.
2. Right after that, before the first boot: **Apply update → Apply from ADB** → `adb sideload <...>-sysext-fix.zip`.
3. The screen should show `Patched: system_ext payload is installed to /system`. When the recovery reports `Signature verification failed`, confirm the installation. The repacked zip is unsigned, and stock MindTheGapps is not signed with the ROM key either.
4. If the ROM has already booted without GApps, run **Factory reset → Format data**.
5. **Reboot system now.**

## Updates

- The Google apps update themselves through the Play Store, so there is no need to reflash the package for that.
- When the ROM is updated, the `addon.d` script backs up and restores GApps automatically.
- The package only needs to be flashed again after a clean install, that is, after a data format.

## Other MindTheGapps releases

Extract `META-INF/com/google/android/update-binary` from the official zip you want to use, and apply the patch from the root of the extracted tree:

```
patch -p1 < update-binary.patch
```

If the patch applies cleanly, pass the result to `tools/repack_gapps.ps1` as `-PatchedBinary`. If it does not, port the changes by hand; there are only a few. Either way, the file must keep LF line endings.

## Repository contents

| File | Purpose |
|---|---|
| `update-binary` | Patched installer for MindTheGapps-16.0.0-arm64-20261023_034858 |
| `update-binary.patch` | Diff against the original installer |
| `tools/repack_gapps.ps1` | Builds the patched zip from an official MindTheGapps zip |
| `tools/rom_partition_space.ps1` | Shows FS type, size and free space of each partition in a block-based ROM OTA zip |
| `SHA256SUMS` | Checksums of the official package and the patched installer |

## License

GNU General Public License v2.0, see [`LICENSE`](LICENSE).

`update-binary` and `update-binary.patch` are derived from the MindTheGapps [vendor_gapps](https://github.com/MindTheGapps/vendor_gapps) installer, which is distributed under GPL v2. The modifications are described above and noted at the top of `update-binary`.

The Google apps inside MindTheGapps packages are proprietary and are not part of this repository.
