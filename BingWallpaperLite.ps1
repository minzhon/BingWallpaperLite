<#
.SYNOPSIS
    Minimal Bing daily wallpaper for Windows.

.DESCRIPTION
    Re-implementation of the single core feature of Microsoft Bing Wallpaper:
    fetch the current Bing homepage image and set it as the desktop wallpaper.

        1. GET https://services.bingapis.com/ge-apps/api/v2/bwc/hpimages?mkt=<market>
        2. Take images[0].urlbase (the 3840x2160 UHD original)
        3. Save it to data\images\<date>_<image-id>.jpg
        4. Write HKCU\Control Panel\Desktop (Wallpaper / WallpaperStyle / TileWallpaper)
           and call SystemParametersInfo(SPI_SETDESKWALLPAPER) so the change is immediate
        5. Record the result in data\state.json; on the next run everything is skipped
           when the image, the current wallpaper and the style already match

    Deliberately NOT implemented: shell context menu, tray icon, resident background
    process, news/quiz feeds, Visual Search, theme catalogue, toast notifications,
    telemetry, default-browser promotion.

.PARAMETER Market
    Market code (zh-CN, en-US, ja-JP, de-DE, ...). Defaults to config.json, then to
    the Windows display locale.

.PARAMETER Style
    Fill (default), Fit, Stretch, Center, Span or Tile.

.PARAMETER Force
    Re-download and re-apply even if today's image is already the current wallpaper.

.PARAMETER Quiet
    Write to the log file only, print nothing to the console.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\BingWallpaperLite.ps1

.EXAMPLE
    .\BingWallpaperLite.ps1 -Market ja-JP -Style Fit -Force
#>
[CmdletBinding()]
param(
    [string]$Market,
    [ValidateSet('Fill', 'Fit', 'Stretch', 'Center', 'Span', 'Tile')]
    [string]$Style,
    [switch]$Force,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

# --------------------------------------------------------------------- paths
$Root       = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigFile = Join-Path $Root 'config.json'
$DataDir    = Join-Path $Root 'data'
$ImageDir   = Join-Path $DataDir 'images'
$StateFile  = Join-Path $DataDir 'state.json'
$LogFile    = Join-Path $DataDir 'log.txt'

foreach ($d in @($DataDir, $ImageDir)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

# -------------------------------------------------------------------- config
$ConfigMarket = $null
$ConfigStyle  = $null
if (Test-Path -LiteralPath $ConfigFile) {
    try {
        $cfg = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cfg.PSObject.Properties.Name -contains 'market') { $ConfigMarket = [string]$cfg.market }
        if ($cfg.PSObject.Properties.Name -contains 'style')  { $ConfigStyle  = [string]$cfg.style }
    } catch {
        Write-Warning "Cannot parse config.json, ignoring it: $($_.Exception.Message)"
    }
}
if (-not $Market) { $Market = $ConfigMarket }

# $Style carries a ValidateSet, so assigning $null/'' to it throws. Resolve first.
$resolvedStyle = $Style
if (-not $resolvedStyle) { $resolvedStyle = $ConfigStyle }
if (-not $resolvedStyle) { $resolvedStyle = 'Fill' }
if ($resolvedStyle -notin @('Fill', 'Fit', 'Stretch', 'Center', 'Span', 'Tile')) { $resolvedStyle = 'Fill' }
$Style = $resolvedStyle

# ------------------------------------------------------------------ logging
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-TextFile {
    param([string]$Path, [string]$Text, [switch]$Append)
    if ($Append) { [System.IO.File]::AppendAllText($Path, $Text, $Utf8NoBom) }
    else         { [System.IO.File]::WriteAllText($Path, $Text, $Utf8NoBom) }
}

function Write-Log {
    param([string]$Message, [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO')
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    try { Write-TextFile -Path $LogFile -Text ($line + "`r`n") -Append } catch { }
    if (-not $Quiet) {
        switch ($Level) {
            'ERROR' { Write-Host $line -ForegroundColor Red }
            'WARN'  { Write-Host $line -ForegroundColor Yellow }
            default { Write-Host $line }
        }
    }
}

# -------------------------------------------------------------- win32 interop
if (-not ('BwLite.Spi' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

namespace BwLite
{
    public static class Spi
    {
        const uint SPI_SETDESKWALLPAPER = 0x0014;
        const uint SPIF_UPDATEINIFILE   = 0x01;
        const uint SPIF_SENDCHANGE      = 0x02;

        [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
        [return: MarshalAs(UnmanagedType.Bool)]
        static extern bool SystemParametersInfo(uint uiAction, uint uiParam, string pvParam, uint fWinIni);

        // Returns the WallpaperStyle / TileWallpaper pair for a style name:
        // WallpaperStyle: 0=Center 2=Stretch 6=Fit 10=Fill 22=Span
        public static string[] StyleValues(string style)
        {
            switch ((style ?? "Fill").Trim().ToLowerInvariant())
            {
                case "center":  return new[] { "0",  "0" };
                case "tile":    return new[] { "0",  "1" };
                case "stretch": return new[] { "2",  "0" };
                case "fit":     return new[] { "6",  "0" };
                case "span":    return new[] { "22", "0" };
                default:        return new[] { "10", "0" };   // Fill
            }
        }

        public static bool Set(string file)
        {
            return SystemParametersInfo(SPI_SETDESKWALLPAPER, 0, file,
                                        SPIF_UPDATEINIFILE | SPIF_SENDCHANGE);
        }

        public static int LastError()
        {
            return Marshal.GetLastWin32Error();
        }
    }
}
'@ -ErrorAction Stop
}

function Set-DesktopWallpaper {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [string]$Style = 'Fill'
    )

    $full = [System.IO.Path]::GetFullPath($FilePath)
    if (-not (Test-Path -LiteralPath $full)) { throw "Wallpaper file not found: $full" }

    $vals = [BwLite.Spi]::StyleValues($Style)
    $key = 'HKCU:\Control Panel\Desktop'
    Set-ItemProperty -LiteralPath $key -Name WallpaperStyle  -Value $vals[0] -Type String
    Set-ItemProperty -LiteralPath $key -Name TileWallpaper   -Value $vals[1] -Type String
    Set-ItemProperty -LiteralPath $key -Name Wallpaper       -Value $full    -Type String

    if (-not [BwLite.Spi]::Set($full)) {
        $err = [BwLite.Spi]::LastError()
        throw ("SystemParametersInfo(SPI_SETDESKWALLPAPER) failed, Win32 error {0}: {1}" -f $err,
               (New-Object System.ComponentModel.Win32Exception($err)).Message)
    }
}

# ------------------------------------------------------------ default market
function Get-DefaultMarket {
    try {
        $name = (Get-Culture).Name
        if ($name) { return $name }
    } catch { }
    return 'en-US'
}
if (-not $Market) { $Market = Get-DefaultMarket }

# ------------------------------------------------------------- image listing
$ApiBase   = 'https://services.bingapis.com/ge-apps/api/v2/bwc/hpimages'
$UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) ' +
             'Chrome/120.0.0.0 Safari/537.36 Edg/120.0.0.0'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try { [Net.ServicePointManager]::Expect100Continue = $false } catch { }

# Fetch the raw bytes and decode them as UTF-8: Windows PowerShell 5.1 decodes a
# charset-less application/json response as Latin-1 and mangles non-ASCII titles.
function Get-TextUtf8 {
    param([string]$Uri, [hashtable]$Headers, [int]$TimeoutSec = 30)
    $req = [System.Net.HttpWebRequest]::Create($Uri)
    $req.Timeout          = $TimeoutSec * 1000
    $req.ReadWriteTimeout = $TimeoutSec * 1000
    if ($Headers['User-Agent']) { $req.UserAgent = $Headers['User-Agent'] }
    if ($Headers['Accept'])     { $req.Accept     = $Headers['Accept'] }
    $req.CachePolicy = New-Object System.Net.Cache.RequestCachePolicy('NoCache')
    $resp = $req.GetResponse()
    try {
        $ms = New-Object System.IO.MemoryStream
        $resp.GetResponseStream().CopyTo($ms)
        return [System.Text.Encoding]::UTF8.GetString($ms.ToArray())
    } finally {
        $resp.Close()
    }
}

function Get-ImageFeed {
    param([string]$Mkt, [int]$Retries = 3)
    $uri = '{0}?mkt={1}' -f $ApiBase, [uri]::EscapeDataString($Mkt)
    $last = 'unknown'
    for ($i = 1; $i -le $Retries; $i++) {
        try {
            $text = Get-TextUtf8 -Uri $uri -Headers @{
                'User-Agent' = $UserAgent
                'Accept'     = 'application/json'
            }
            $json = $text | ConvertFrom-Json
            if ($json -and $json.images -and $json.images.Count -gt 0) { return $json }
            $last = 'response contains no images'
        } catch {
            $last = $_.Exception.Message
        }
        if ($i -lt $Retries) { Start-Sleep -Seconds (2 * $i) }
    }
    throw "Cannot get the image list (mkt=$Mkt): $last"
}

$feed = $null
try {
    $feed = Get-ImageFeed -Mkt $Market
} catch {
    if ($Market -ne 'en-US') {
        Write-Log "Market $Market failed, retrying with en-US: $($_.Exception.Message)" 'WARN'
        $Market = 'en-US'
        $feed = Get-ImageFeed -Mkt $Market
    } else { throw }
}

$img     = $feed.images[0]
$urlBase = [string]$img.urlbase
if (-not $urlBase) { throw 'The feed returned an empty urlbase' }
Write-Log "Today's image $($img.startdate): $([string]$img.title) (mkt=$Market)"

# --------------------------------------------------------------- target file
# The zh-CN URLs rotate between ts1/ts2/ts3/ts4.tc.mm.bing.net, so the image
# identity is the "id=" query value, never the full URL.
$imageId = ''
try {
    $query = ([uri]$urlBase).Query.TrimStart('?')
    foreach ($pair in $query.Split('&')) {
        if ($pair -like 'id=*') { $imageId = [uri]::UnescapeDataString($pair.Substring(3)); break }
    }
} catch { }
if (-not $imageId) {
    $imageId = [System.IO.Path]::GetFileNameWithoutExtension(([uri]$urlBase).AbsolutePath)
}
$idPart = [System.IO.Path]::GetFileNameWithoutExtension($imageId)   # drop the .jpg
$idPart = ($idPart -replace '_UHD$', '') -replace '[^\w\.\-]', '_'
$datePart = if ($img.startdate) { [string]$img.startdate } else { Get-Date -Format 'yyyyMMdd' }
$targetPath = Join-Path $ImageDir ('{0}_{1}.jpg' -f $datePart, $idPart)

# --------------------------------------------------------- already applied?
$state = $null
if (Test-Path -LiteralPath $StateFile) {
    try { $state = Get-Content -LiteralPath $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
}

function Get-CurrentWallpaperRegistry {
    try {
        return (Get-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction Stop).Wallpaper
    } catch { return $null }
}

if (-not $Force -and $state) {
    $sameImage = $false
    if ($state.PSObject.Properties.Name -contains 'imageId' -and $state.imageId) {
        $sameImage = ($state.imageId -eq $imageId)
    } else {
        # Older state.json without imageId: read the id from the stored urlbase.
        $sameImage = ($state.urlbase -and ($state.urlbase -match 'id=([^&]+)') -and
                      ([uri]::UnescapeDataString($Matches[1]) -eq $imageId))
    }

    if ($sameImage -and (Test-Path -LiteralPath $targetPath)) {
        $current      = Get-CurrentWallpaperRegistry
        $styleChanged = ($state.style -and ($state.style -ne $Style))
        if ($current -and ($current -eq $targetPath) -and -not $styleChanged) {
            Write-Log "Today's wallpaper is already this image ($imageId), skipping; use -Force to refresh"
            return
        }
        if ($styleChanged) { Write-Log "Same image, updating the display style only: $($state.style) -> $Style" }
        else               { Write-Log 'Image already downloaded but it is not the current wallpaper, re-applying' }
        Set-DesktopWallpaper -FilePath $targetPath -Style $Style
        try {
            $state | Add-Member -NotePropertyName appliedAt -NotePropertyValue (Get-Date).ToString('o') -Force
            $state | Add-Member -NotePropertyName style     -NotePropertyValue $Style -Force
            Write-TextFile -Path $StateFile -Text ($state | ConvertTo-Json -Depth 6)
        } catch { }
        return
    }
}

# ------------------------------------------------------------------ download
function Save-Image {
    param([string]$Url, [string]$Destination, [int]$Retries = 3)
    $tmp  = "$Destination.part"
    $last = 'unknown'
    for ($i = 1; $i -le $Retries; $i++) {
        try {
            Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -TimeoutSec 180 -Headers @{
                'User-Agent' = $UserAgent
                'Accept'     = 'image/jpeg,image/*;q=0.9,*/*;q=0.8'
            }
            $len = (Get-Item -LiteralPath $tmp).Length
            if ($len -lt 20480) { throw "downloaded file is only $len bytes, not a valid image" }
            Move-Item -LiteralPath $tmp -Destination $Destination -Force
            return $len
        } catch {
            $last = $_.Exception.Message
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
            if ($i -lt $Retries) { Start-Sleep -Seconds (2 * $i) }
        }
    }
    throw "Image download failed: $last"
}

Write-Log "Downloading: $urlBase"
$bytes = Save-Image -Url $urlBase -Destination $targetPath
Write-Log ("Downloaded: {0} ({1:N0} bytes)" -f $targetPath, $bytes)

# ------------------------------------------------------- apply and persist
Set-DesktopWallpaper -FilePath $targetPath -Style $Style

$newState = [ordered]@{
    imageId       = $imageId
    urlbase       = $urlBase
    file          = $targetPath
    startdate     = [string]$img.startdate
    title         = [string]$img.title
    copyright     = [string]$img.copyrighttext
    copyrightlink = [string]$img.copyrightlink
    market        = $Market
    style         = $Style
    bytes         = $bytes
    appliedAt     = (Get-Date).ToString('o')
}
Write-TextFile -Path $StateFile -Text ($newState | ConvertTo-Json -Depth 6)
Write-Log 'Done, state.json updated.'

# Keep the 30 most recent images only.
try {
    Get-ChildItem -LiteralPath $ImageDir -Filter '*.jpg' |
        Sort-Object LastWriteTime -Descending |
        Select-Object -Skip 30 |
        Remove-Item -Force -ErrorAction SilentlyContinue
} catch { }
