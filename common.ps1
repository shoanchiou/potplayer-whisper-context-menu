function Get-LocalConfigPath {
    return (Join-Path $PSScriptRoot "config.json")
}

function Resolve-PotPlayerExeFromDir {
    param([string]$Dir)
    if ([string]::IsNullOrWhiteSpace($Dir)) { return $null }
    $cleanDir = $Dir.Trim().Trim('"')
    if (-not (Test-Path -LiteralPath $cleanDir -PathType Container)) { return $null }
    foreach ($exeName in @("PotPlayerMini64.exe", "PotPlayer64.exe", "PotPlayerMini.exe")) {
        $candidate = Join-Path $cleanDir $exeName
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Get-Item -LiteralPath $candidate).FullName
        }
    }
    return $null
}

function Extract-ExePathFromCommand {
    param([string]$Cmd)
    if ([string]::IsNullOrWhiteSpace($Cmd)) { return $null }
    $trimmed = $Cmd.Trim()
    if ($trimmed.StartsWith('"')) {
        $endQuote = $trimmed.IndexOf('"', 1)
        if ($endQuote -gt 1) {
            return $trimmed.Substring(1, $endQuote - 1)
        }
    } else {
        $match = [regex]::Match($trimmed, '^(.+?\.exe)\b', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if ($match.Success) {
            return $match.Groups[1].Value
        }
    }
    return $null
}

function Find-PotPlayerInfo {
    param([string]$ExplicitDir)

    $potExe = $null
    $potRoot = $null

    # 0. Explicit parameter override
    if (-not [string]::IsNullOrWhiteSpace($ExplicitDir)) {
        $potExe = Resolve-PotPlayerExeFromDir $ExplicitDir
    }

    # 1. Environment variable POTPLAYER_DIR
    if (-not $potExe -and -not [string]::IsNullOrWhiteSpace($env:POTPLAYER_DIR)) {
        $potExe = Resolve-PotPlayerExeFromDir $env:POTPLAYER_DIR
    }

    # 2. Local config.json
    if (-not $potExe) {
        $cfgPath = Get-LocalConfigPath
        if (Test-Path -LiteralPath $cfgPath -PathType Leaf) {
            try {
                $cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($cfg -and $cfg.PotPlayerRoot) {
                    $potExe = Resolve-PotPlayerExeFromDir ([string]$cfg.PotPlayerRoot)
                }
            } catch {}
        }
    }

    # 3. Running PotPlayer process
    if (-not $potExe) {
        foreach ($procName in @("PotPlayerMini64", "PotPlayer64", "PotPlayerMini")) {
            $proc = Get-Process -Name $procName -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($proc -and $proc.Path -and (Test-Path -LiteralPath $proc.Path -PathType Leaf)) {
                $potExe = $proc.Path
                break
            }
        }
    }

    # 4. Registry file association commands
    if (-not $potExe) {
        $assocPatterns = @(
            "HKCU:\Software\Classes\PotPlayerMini64.*\shell\open\command",
            "HKLM:\Software\Classes\PotPlayerMini64.*\shell\open\command",
            "HKCU:\Software\Classes\Applications\PotPlayerMini64.exe\shell\open\command"
        )
        foreach ($pattern in $assocPatterns) {
            $entries = Get-ItemProperty -Path $pattern -ErrorAction SilentlyContinue | Select-Object -First 3
            foreach ($entry in $entries) {
                $cmdVal = $entry.'(default)'
                $exeCandidate = Extract-ExePathFromCommand $cmdVal
                if ($exeCandidate -and (Test-Path -LiteralPath $exeCandidate -PathType Leaf)) {
                    $potExe = (Get-Item -LiteralPath $exeCandidate).FullName
                    break
                }
            }
            if ($potExe) { break }
        }
    }

    # 5. Registry Uninstall keys
    if (-not $potExe) {
        $uninstallRoots = @(
            "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
            "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
            "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
        )
        $uninstallItems = Get-ItemProperty -Path $uninstallRoots -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match "PotPlayer" }
        foreach ($item in $uninstallItems) {
            if ($item.InstallLocation) {
                $potExe = Resolve-PotPlayerExeFromDir ([string]$item.InstallLocation)
                if ($potExe) { break }
            }
            if ($item.DisplayIcon) {
                $iconPath = ([string]$item.DisplayIcon).Split(',')[0].Trim().Trim('"')
                if ($iconPath -and (Test-Path -LiteralPath $iconPath -PathType Leaf)) {
                    $iconDir = [System.IO.Path]::GetDirectoryName($iconPath)
                    $potExe = Resolve-PotPlayerExeFromDir $iconDir
                    if ($potExe) { break }
                }
            }
        }
    }

    # 6. Standard install folders on available fixed drives
    if (-not $potExe) {
        $drives = [System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq [System.IO.DriveType]::Fixed -and $_.IsReady }
        foreach ($drive in $drives) {
            $root = $drive.RootDirectory.FullName
            foreach ($sub in @("Program Files\DAUM\PotPlayer", "Program Files (x86)\DAUM\PotPlayer", "PotPlayer")) {
                $potExe = Resolve-PotPlayerExeFromDir (Join-Path $root $sub)
                if ($potExe) { break }
            }
            if ($potExe) { break }
        }
    }

    if ($potExe) {
        $potRoot = [System.IO.Path]::GetDirectoryName($potExe)
    }

    # Detect Registry Settings key
    $regSettingsPath = $null
    foreach ($rp in @("HKCU:\SOFTWARE\DAUM\PotPlayerMini64\Settings", "HKCU:\SOFTWARE\DAUM\PotPlayerMini\Settings")) {
        if (Test-Path -LiteralPath $rp) {
            $regSettingsPath = $rp
            break
        }
    }

    $settings = $null
    if ($regSettingsPath) {
        $settings = Get-ItemProperty -LiteralPath $regSettingsPath -ErrorAction SilentlyContinue
    }

    # Detect Faster-Whisper-XXL Engine
    $engineExe = $null
    $engineCandidates = @()
    if ($potRoot) {
        $engineCandidates += (Join-Path $potRoot "Engine\Faster-Whisper-XXL\faster-whisper-xxl.exe")
    }
    if ($env:APPDATA) {
        $engineCandidates += (Join-Path $env:APPDATA "PotPlayerMini64\Engine\Faster-Whisper-XXL\faster-whisper-xxl.exe")
        $engineCandidates += (Join-Path $env:APPDATA "PotPlayerMini\Engine\Faster-Whisper-XXL\faster-whisper-xxl.exe")
    }
    foreach ($ec in $engineCandidates) {
        if (Test-Path -LiteralPath $ec -PathType Leaf) {
            $engineExe = (Get-Item -LiteralPath $ec).FullName
            break
        }
    }

    # Detect Model directory
    $modelDir = $null
    if ($settings -and $settings.PSObject.Properties["WhisperModelFolder"]) {
        $cfgModelDir = [string]$settings.WhisperModelFolder
        if (-not [string]::IsNullOrWhiteSpace($cfgModelDir) -and (Test-Path -LiteralPath $cfgModelDir -PathType Container)) {
            $modelDir = (Get-Item -LiteralPath $cfgModelDir).FullName
        }
    }
    if (-not $modelDir) {
        $modelCandidates = @()
        if ($potRoot) {
            $modelCandidates += (Join-Path $potRoot "Model")
        }
        if ($env:APPDATA) {
            $modelCandidates += (Join-Path $env:APPDATA "PotPlayerMini64\Model")
            $modelCandidates += (Join-Path $env:APPDATA "PotPlayerMini\Model")
        }
        foreach ($mc in $modelCandidates) {
            if (Test-Path -LiteralPath $mc -PathType Container) {
                $modelDir = (Get-Item -LiteralPath $mc).FullName
                break
            }
        }
    }

    return [PSCustomObject]@{
        PotPlayerRoot   = $potRoot
        PotPlayerExe    = $potExe
        EngineExe       = $engineExe
        ModelDir        = $modelDir
        RegSettingsPath = $regSettingsPath
    }
}
