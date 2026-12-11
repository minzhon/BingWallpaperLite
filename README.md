# BingWallpaperLite

**English** | [简体中文](README.CHS.md)

A minimal, dependency-free reimplementation of the only core feature of
**Microsoft Bing Wallpaper** (the Store app, v1.1.476.0): every day, fetch the
current Bing homepage image and set it as the Windows desktop wallpaper.

No Store app, no resident process, no shell context menu, no notifications.
Just one PowerShell script and one Scheduled Task (a `.vbs` shim keeps the
console window hidden).

---

## Why

The official app ships a lot more than wallpapers: a folder context-menu
handler, a startup task, toast notifications, a custom URI protocol, a theme
catalogue, Visual Search, daily quiz, news feeds and telemetry. This project
keeps **only** the daily wallpaper refresh, in a form you can read in a few
minutes and audit end to end.

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1 (built in) or PowerShell 7+
- No administrator rights, no third-party modules, no .NET SDK

## Quick start

```powershell
git clone https://github.com/minzhon/BingWallpaperLite.git C:\Tools\BingWallpaperLite
cd C:\Tools\BingWallpaperLite

# Refresh once, right now
powershell -NoProfile -ExecutionPolicy Bypass -File .\BingWallpaperLite.ps1

# Install the daily task (00:10 + one minute after logon) and run once
powershell -NoProfile -ExecutionPolicy Bypass -File .\install.ps1
```

You can also double-click `run.cmd` for a manual refresh with console output.

## Usage

```powershell
# Normal refresh; skips everything if today's image is already applied
.\BingWallpaperLite.ps1

# Force a re-download and re-apply
.\BingWallpaperLite.ps1 -Force

# Pick another market and display style
.\BingWallpaperLite.ps1 -Market ja-JP -Style Fit

# Silent: log file only, nothing on the console
.\BingWallpaperLite.ps1 -Quiet
```

| Parameter | Meaning |
|---|---|
| `-Market` | Market code: `zh-CN`, `en-US`, `ja-JP`, `de-DE`, ... Controls the image title language (and sometimes the image itself). Default: `config.json`, then the Windows display locale |
| `-Style` | `Fill` (default), `Fit`, `Stretch`, `Center`, `Span`, `Tile` |
| `-Force` | Ignore the "already up to date" check |
| `-Quiet` | Do not print to the console, write `data\log.txt` only |

### config.json

```json
{ "market": "", "style": "Fill" }
```

`"market": ""` means "follow the Windows display locale". Precedence:
command line > `config.json` > system locale > `Fill`.

Style to registry mapping (verified): `Fill -> WallpaperStyle 10`,
`Fit -> 6`, `Span -> 22`, `Stretch -> 2`, `Center -> 0`,
`Tile -> WallpaperStyle 0 + TileWallpaper 1`.

## How it works

1. `GET https://services.bingapis.com/ge-apps/api/v2/bwc/hpimages?mkt=<market>`
   and take `images[0].urlbase` (the 3840x2160 UHD original).
2. Download it to `data\images\<date>_<image-id>.jpg` (written to `.part`
   first, size-checked, retried up to three times).
3. Write `HKCU\Control Panel\Desktop` values `Wallpaper`, `WallpaperStyle`,
   `TileWallpaper`, then call
   `SystemParametersInfo(SPI_SETDESKWALLPAPER, ..., SPIF_UPDATEINIFILE|SPIF_SENDCHANGE)`
   so the change appears immediately.
4. Store the result in `data\state.json`. The next run skips the whole thing
   when the image id, the current wallpaper path and the style all match.

The image identity is the `id=` query value, not the full URL: the Chinese CDN
rotates between `ts1`..`ts4.tc.mm.bing.net` on every request.

### Why not the `IDesktopWallpaper` COM interface?

The official app declares both paths. On the test machine the COM route was
broken: `SetWallpaper` returned `S_OK` without changing anything visible,
`GetPosition` returned `E_INVALIDARG`, and `SetPosition` crashed the calling
process with an access violation (`0xC0000005`). The registry +
`SystemParametersInfo` route rewrote
`%APPDATA%\Microsoft\Windows\Themes\TranscodedWallpaper` and changed the
desktop immediately, so this project uses only that route.

## What gets installed

`install.ps1` registers a Scheduled Task named `BingWallpaperLite-Daily`:

- Triggers: daily at `00:10`, and one minute after logon (`StartWhenAvailable`
  catches up a missed run)
- Action: `wscript.exe "run-hidden.vbs"` -- hidden PowerShell, no console flash
- The launcher waits for PowerShell and returns its exit code to Task Scheduler.
- Runs as the current user, interactive, limited privileges
- On failure: retried twice, five minutes apart; 15-minute execution limit

`uninstall.ps1` removes the task and `run-hidden.vbs`; add `-RemoveData` to also
delete downloaded images and logs. The current wallpaper is never reverted.

If an earlier installation created the task from an elevated shell, Windows only
lets administrators change it. `install.ps1` warns and keeps going;
`uninstall.ps1` reports the error and stops without deleting the launcher or data.
Re-run the affected script once from an Administrator prompt (or use
`schtasks /Delete /TN BingWallpaperLite-Daily /F`).

After updating an existing installation, run `install.ps1 -SkipFirstRun` again
to regenerate the hidden launcher without refreshing the wallpaper.

## Files

```
BingWallpaperLite.ps1   the whole implementation
config.json             market / style defaults
install.ps1             task registration + hidden launcher
uninstall.ps1           task removal
run.cmd                 manual run with console output
data\                   generated at runtime: images\, state.json, log.txt
```

`data\` and `run-hidden.vbs` are generated, ignored by git, and can be deleted
at any time.

## Verified behaviour

- Works on both Windows PowerShell 5.1 and PowerShell 7.
- Idempotent: a second run reports "already this image, skipping".
- Style-only changes reuse the downloaded file.
- The Scheduled Task runs hidden and finishes with `LastTaskResult = 0`.
- Downloaded UHD images are ~3.7 MB; only the 30 newest are kept.

## Limitations

- Applies one image to all monitors (no per-monitor wallpapers, unlike the
  official app).
- Depends on a public Bing endpoint; if the response shape changes, update
  `$ApiBase` and the field names.
- If the official Bing Wallpaper app is still installed, both will set the
  wallpaper (normally the same image). `install.ps1` warns about this.
- Windows caches wallpapers; if the desktop does not update on a fresh machine,
  sign out and back in once, or run with `-Force`.

## License

[MIT](LICENSE) © 2026 BingWallpaperLite contributors
