param(
    [switch]$NoPause,
    [string]$PotPlayerDir
)

$ErrorActionPreference = "Stop"

try {
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
} catch {}

function Pause-IfNeeded {
    if ($NoPause) { return }
    Write-Host ""
    try {
        [void](Read-Host "按 Enter 鍵關閉視窗")
    } catch {}
}

. (Join-Path $PSScriptRoot "common.ps1")

$info = Find-PotPlayerInfo -ExplicitDir $PotPlayerDir

# Prompt user if PotPlayer could not be auto-detected
if (-not $info.PotPlayerExe) {
    Write-Host "無法自動偵測 PotPlayer 安裝位置。" -ForegroundColor Yellow
    if ($NoPause) {
        throw "找不到 PotPlayerMini64.exe，請以 -PotPlayerDir 指定安裝資料夾。"
    }
    $inputDir = Read-Host "請輸入 PotPlayer 安裝資料夾路徑（例如 C:\Program Files\DAUM\PotPlayer）"
    $info = Find-PotPlayerInfo -ExplicitDir $inputDir
    if (-not $info.PotPlayerExe) {
        Write-Host "錯誤：在指定路徑中找不到 PotPlayerMini64.exe / PotPlayer64.exe / PotPlayerMini.exe。" -ForegroundColor Red
        Pause-IfNeeded
        exit 1
    }
    $cfgPath = Get-LocalConfigPath
    @{ PotPlayerRoot = $info.PotPlayerRoot } | ConvertTo-Json | Set-Content -LiteralPath $cfgPath -Encoding UTF8
    Write-Host "已將 PotPlayer 路徑儲存至：$cfgPath" -ForegroundColor Cyan
}

Write-Host "偵測到 PotPlayer：$($info.PotPlayerExe)" -ForegroundColor Cyan
if ($info.EngineExe) {
    Write-Host "偵測到 Whisper 引擎：$($info.EngineExe)" -ForegroundColor Green
} else {
    Write-Host "提醒：尚未偵測到 Faster-Whisper-XXL 引擎。安裝右鍵選單後，請記得在 PotPlayer 內下載並啟用 Faster-Whisper-XXL。" -ForegroundColor Yellow
}
if ($info.ModelDir) {
    Write-Host "偵測到模型資料夾：$($info.ModelDir)" -ForegroundColor Green
} else {
    Write-Host "提醒：尚未偵測到 Whisper 模型資料夾。" -ForegroundColor Yellow
}

# Build paths relative to this script directory
$icoPath = Join-Path $PSScriptRoot "potplayer.ico"
$csPath = Join-Path $PSScriptRoot "PotPlayerSubtitleGen.cs"
$exePath = Join-Path $PSScriptRoot "PotPlayerSubtitleGen.exe"

if (-not (Test-Path -LiteralPath $csPath -PathType Leaf)) {
    throw "找不到啟動器原始碼：$csPath"
}

# Extract icon from user's own PotPlayer executable
Add-Type -AssemblyName System.Drawing
$ico = [System.Drawing.Icon]::ExtractAssociatedIcon($info.PotPlayerExe)
$fs = [System.IO.File]::Create($icoPath)
try {
    $ico.Save($fs)
} finally {
    $fs.Close()
    $ico.Dispose()
}
Write-Host "已從本機 PotPlayer 提取圖示：$icoPath" -ForegroundColor Cyan

# Compile native launcher with built-in .NET Framework csc.exe
$cscCandidates = @(
    "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe",
    "$env:SystemRoot\Microsoft.NET\Framework\v4.0.30319\csc.exe"
)
$cscExe = $cscCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $cscExe) {
    throw "找不到 .NET Framework C# 編譯器 (csc.exe)。"
}

& $cscExe /nologo /target:exe /optimize+ /codepage:65001 /utf8output /win32icon:"$icoPath" /out:"$exePath" "$csPath"
if ($LASTEXITCODE -ne 0) {
    throw "編譯 PotPlayerSubtitleGen.exe 失敗（結束代碼：$LASTEXITCODE）。"
}
Write-Host "已編譯啟動器：$exePath" -ForegroundColor Cyan

# Register HKCU context menu & Open With & SendTo
$iconSpec = "$($info.PotPlayerExe),0"
$label = "產生字幕"
$openWithLabel = "產生字幕 (PotPlayer)"
$extensions = @(
    ".mp3", ".wav", ".m4a", ".flac", ".ogg", ".aac", ".wma", ".opus",
    ".mp4", ".mkv", ".avi", ".mov", ".webm", ".wmv", ".ts", ".m4v"
)
$commandValue = "`"$exePath`" `"%1`""

# 1. Classic Context Menu (Top position, PotPlayer icon + 產生字幕)
foreach ($kind in @("audio", "video")) {
    $shellKey = "HKCU:\Software\Classes\SystemFileAssociations\$kind\shell\PotPlayerGenerateSubtitle"
    $cmdKey = "$shellKey\command"
    New-Item -Path $cmdKey -Force | Out-Null
    Set-ItemProperty -LiteralPath $shellKey -Name "(Default)" -Value $label
    Set-ItemProperty -LiteralPath $shellKey -Name "MUIVerb" -Value $label
    Set-ItemProperty -LiteralPath $shellKey -Name "Icon" -Value $iconSpec
    Set-ItemProperty -LiteralPath $shellKey -Name "Position" -Value "Top"
    Set-ItemProperty -LiteralPath $cmdKey -Name "(Default)" -Value $commandValue
}

# 2. Win11 First-Level "Open with (開啟檔案)" Registration
$appKey = "HKCU:\Software\Classes\Applications\PotPlayerSubtitleGen.exe"
New-Item -Path "$appKey\DefaultIcon" -Force | Out-Null
New-Item -Path "$appKey\shell\open\command" -Force | Out-Null
Set-ItemProperty -LiteralPath $appKey -Name "FriendlyAppName" -Value $openWithLabel
Set-ItemProperty -LiteralPath "$appKey\DefaultIcon" -Name "(Default)" -Value $iconSpec
Set-ItemProperty -LiteralPath "$appKey\shell\open\command" -Name "(Default)" -Value $commandValue

$progIdKey = "HKCU:\Software\Classes\PotPlayerSubtitleGen.Media"
New-Item -Path "$progIdKey\DefaultIcon" -Force | Out-Null
New-Item -Path "$progIdKey\Application" -Force | Out-Null
New-Item -Path "$progIdKey\shell\open\command" -Force | Out-Null
Set-ItemProperty -LiteralPath $progIdKey -Name "(Default)" -Value $openWithLabel
Set-ItemProperty -LiteralPath "$progIdKey\DefaultIcon" -Name "(Default)" -Value $iconSpec
Set-ItemProperty -LiteralPath "$progIdKey\Application" -Name "ApplicationName" -Value $openWithLabel
Set-ItemProperty -LiteralPath "$progIdKey\Application" -Name "ApplicationIcon" -Value $iconSpec
Set-ItemProperty -LiteralPath "$progIdKey\shell\open\command" -Name "(Default)" -Value $commandValue

foreach ($ext in $extensions) {
    $owpKey = "HKCU:\Software\Classes\$ext\OpenWithProgids"
    New-Item -Path $owpKey -Force | Out-Null
    New-ItemProperty -LiteralPath $owpKey -Name "PotPlayerSubtitleGen.Media" -Value "" -PropertyType String -Force | Out-Null
}

# 3. SendTo Shortcut (for multi-file batch selection)
$sendToDir = Join-Path $env:APPDATA "Microsoft\Windows\SendTo"
$lnkPath = Join-Path $sendToDir "產生字幕 (PotPlayer).lnk"
$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($lnkPath)
$shortcut.TargetPath = $exePath
$shortcut.WorkingDirectory = $PSScriptRoot
$shortcut.IconLocation = $iconSpec
$shortcut.Description = "使用 PotPlayer Whisper 產生字幕"
$shortcut.Save()

# 4. Refresh Explorer Shell
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class ShellNotify {
    [DllImport("shell32.dll")]
    public static extern void SHChangeNotify(uint wEventId, uint uFlags, IntPtr dwItem1, IntPtr dwItem2);
}
"@
[ShellNotify]::SHChangeNotify(0x08000000, 0x0000, [IntPtr]::Zero, [IntPtr]::Zero)

Write-Host ""
Write-Host "安裝完成！（僅寫入目前使用者 HKCU，免系統管理員權限）" -ForegroundColor Green
Write-Host "1. 經典右鍵選單 (Shift+右鍵 / 顯示更多選項)：最上方顯示「$label」並附 PotPlayer 圖示"
Write-Host "2. 第一層右鍵「開啟檔案」：已註冊「$openWithLabel」"
Write-Host "3. 多檔批次「傳送到」：$lnkPath"

Pause-IfNeeded
