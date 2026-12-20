param(
    [switch]$NoPause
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

$extensions = @(
    ".mp3", ".wav", ".m4a", ".flac", ".ogg", ".aac", ".wma", ".opus",
    ".mp4", ".mkv", ".avi", ".mov", ".webm", ".wmv", ".ts", ".m4v"
)

$keysToRemove = @(
    "HKCU:\Software\Classes\SystemFileAssociations\audio\shell\PotPlayerGenerateSubtitle",
    "HKCU:\Software\Classes\SystemFileAssociations\video\shell\PotPlayerGenerateSubtitle",
    "HKCU:\Software\Classes\Applications\PotPlayerSubtitleGen.exe",
    "HKCU:\Software\Classes\PotPlayerSubtitleGen.Media"
)

foreach ($k in $keysToRemove) {
    if (Test-Path -LiteralPath $k) {
        Remove-Item -LiteralPath $k -Recurse -Force
        Write-Host "已移除：$k"
    }
}

foreach ($ext in $extensions) {
    $owpKey = "HKCU:\Software\Classes\$ext\OpenWithProgids"
    if (Test-Path -LiteralPath $owpKey) {
        $props = Get-ItemProperty -LiteralPath $owpKey -ErrorAction SilentlyContinue
        if ($props -and $props.PSObject.Properties["PotPlayerSubtitleGen.Media"]) {
            Remove-ItemProperty -LiteralPath $owpKey -Name "PotPlayerSubtitleGen.Media" -Force
            Write-Host "已移除 OpenWithProgids 項目：$ext"
        }
    }
}

$lnkPath = Join-Path $env:APPDATA "Microsoft\Windows\SendTo\產生字幕 (PotPlayer).lnk"
if (Test-Path -LiteralPath $lnkPath -PathType Leaf) {
    Remove-Item -LiteralPath $lnkPath -Force
    Write-Host "已移除 SendTo 捷徑：$lnkPath"
}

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
Write-Host "已完整移除右鍵「產生字幕」所有註冊項目！" -ForegroundColor Green
Write-Host "本資料夾內本地產生的 PotPlayerSubtitleGen.exe / potplayer.ico / config.json 未自動刪除，若不再需要可直接刪除整個資料夾。" -ForegroundColor Gray

Pause-IfNeeded
