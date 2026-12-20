param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$RawArgs
)

$ErrorActionPreference = "Stop"

# UTF-8 console & subprocess encoding
try {
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
} catch {}
$env:PYTHONIOENCODING = "utf-8"
$env:PYTHONUTF8 = "1"
try {
    $Host.UI.RawUI.WindowTitle = "PotPlayer 產生字幕 (Whisper)"
} catch {}

# Parse CLI flags and file paths
$NoPause = $false
$Overwrite = $false
$SkipExisting = $false
$JsonOutput = $false
$ShowHelp = $false
$ModelOverride = $null
$LangOverride = $null
$Files = @()
$afterDoubleDash = $false

if ($RawArgs) {
    for ($i = 0; $i -lt $RawArgs.Count; $i++) {
        $arg = [string]$RawArgs[$i]
        if ($afterDoubleDash) {
            $Files += $arg
            continue
        }

        switch -Regex ($arg) {
            '^--$' {
                $afterDoubleDash = $true
            }
            '^(-h|--help|-help|-Help)$' {
                $ShowHelp = $true
            }
            '^(--no-pause|-no-pause|-NoPause)$' {
                $NoPause = $true
            }
            '^(--overwrite|-overwrite|-Overwrite|-y|--yes|-Yes)$' {
                $Overwrite = $true
            }
            '^(--skip|--skip-existing|-skip|-SkipExisting)$' {
                $SkipExisting = $true
            }
            '^(--json|-json|-Json)$' {
                $JsonOutput = $true
                $NoPause = $true
            }
            '^(--model|-model|-Model)$' {
                if ($i + 1 -ge $RawArgs.Count) {
                    [Console]::Error.WriteLine("錯誤：--model 需要指定模型名稱。")
                    exit 1
                }
                $i++
                $ModelOverride = [string]$RawArgs[$i]
            }
            '^(--model=|-model=)' {
                $ModelOverride = ($arg -split '=', 2)[1]
            }
            '^(--language|-language|-Language|--lang|-lang)$' {
                if ($i + 1 -ge $RawArgs.Count) {
                    [Console]::Error.WriteLine("錯誤：--language 需要指定語言代碼（例如 zh、en、ja、auto）。")
                    exit 1
                }
                $i++
                $LangOverride = [string]$RawArgs[$i]
            }
            '^(--language=|-language=|--lang=|-lang=)' {
                $LangOverride = ($arg -split '=', 2)[1]
            }
            default {
                $Files += $arg
            }
        }
    }
}

function Write-Info {
    param(
        [string]$Message,
        [string]$Color = "Gray"
    )
    if ($JsonOutput) {
        [Console]::Error.WriteLine($Message)
    } else {
        Write-Host $Message -ForegroundColor $Color
    }
}

function Pause-IfNeeded {
    if ($NoPause -or $JsonOutput) { return }
    Write-Host ""
    try {
        [void](Read-Host "按 Enter 鍵關閉視窗")
    } catch {}
}

if ($ShowHelp) {
    @"
PotPlayer 產生字幕 (Faster-Whisper-XXL) - 使用說明

用法：
  PotPlayerSubtitleGen.exe [選項] <音訊/視訊檔案...>

選項：
  --overwrite, --yes, -y    偵測到已有同名 .srt 時直接覆蓋（不詢問）
  --skip, --skip-existing   偵測到已有同名 .srt 時直接略過（不詢問）
  --model <name>            覆寫 PotPlayer 註冊表設定的模型（例如 large-v3-turbo、medium）
  --language <code>         覆寫語言設定（例如 zh、en、ja；填 auto 為自動偵測）
  --json                    以 JSON 格式輸出結果至 stdout（供程式/外掛整合，自動關閉暫停）
  --no-pause                執行結束後不等待按 Enter
  --help, -h                顯示此說明

若未指定 --overwrite 或 --skip，且同目錄已有同名 .srt，會先提示並詢問是否覆蓋。
"@ | Write-Host
    exit 0
}

if ($Overwrite -and $SkipExisting) {
    [Console]::Error.WriteLine("錯誤：--overwrite 與 --skip 不能同時使用。")
    Pause-IfNeeded
    exit 1
}

# Validate input files
$validFiles = @()
foreach ($f in $Files) {
    if (-not [string]::IsNullOrWhiteSpace($f) -and (Test-Path -LiteralPath $f -PathType Leaf)) {
        $validFiles += (Get-Item -LiteralPath $f).FullName
    } elseif (-not [string]::IsNullOrWhiteSpace($f)) {
        Write-Info "找不到檔案：$f" "Red"
    }
}

if ($validFiles.Count -eq 0) {
    Write-Info "請對音訊/視訊檔案按右鍵選擇「產生字幕」，或將檔案拖曳至本程式。" "Yellow"
    Write-Info "使用 --help 可查看命令列/外掛呼叫參數。" "Gray"
    Pause-IfNeeded
    exit 1
}

# Auto-detect PotPlayer & Whisper environment
. (Join-Path $PSScriptRoot "common.ps1")
$info = Find-PotPlayerInfo

if (-not $info.EngineExe) {
    Write-Info "錯誤：找不到 PotPlayer 的 Faster-Whisper-XXL 引擎（faster-whisper-xxl.exe）。" "Red"
    Write-Info "請先在 PotPlayer 中「右鍵 → 字幕 → 產生語音字幕」下載並安裝 Faster-Whisper-XXL 引擎。" "Yellow"
    Pause-IfNeeded
    exit 1
}

if (-not $info.ModelDir) {
    Write-Info "錯誤：找不到 PotPlayer Whisper 模型資料夾（Model）。" "Red"
    Write-Info "請確認已在 PotPlayer 中下載至少一個 Whisper 模型。" "Yellow"
    Pause-IfNeeded
    exit 1
}

$settings = $null
if ($info.RegSettingsPath) {
    $settings = Get-ItemProperty -LiteralPath $info.RegSettingsPath -ErrorAction SilentlyContinue
}

# Model mapping
$modelMap = @{
    0  = "tiny"
    1  = "tiny.en"
    2  = "base"
    3  = "base.en"
    4  = "small"
    5  = "small.en"
    6  = "medium"
    7  = "medium.en"
    8  = "large"
    9  = "large-v1"
    10 = "large-v2"
    11 = "large-v3"
    12 = "large-v3-turbo"
}

$model = "large-v3-turbo"
$modelSource = "預設"
if (-not [string]::IsNullOrWhiteSpace($ModelOverride)) {
    $model = $ModelOverride.Trim()
    $modelSource = "命令列指定"
} elseif ($settings -and $settings.PSObject.Properties["WhisperExeModel"] -and $null -ne $settings.WhisperExeModel) {
    $modelIdx = [int]$settings.WhisperExeModel
    if ($modelMap.ContainsKey($modelIdx)) {
        $model = $modelMap[$modelIdx]
        $modelSource = "PotPlayer 設定"
    } else {
        Write-Info "提示：WhisperExeModel ($modelIdx) 未在對照表中，改用預設模型：$model" "Yellow"
    }
}

# VAD setting
$vad = "True"
if ($settings -and $settings.PSObject.Properties["WhisperExeVAD"] -and $null -ne $settings.WhisperExeVAD) {
    if ([int]$settings.WhisperExeVAD -eq 0) {
        $vad = "False"
    } else {
        $vad = "True"
    }
}

# Language setting
$langArg = $null
$langDisplay = "自動偵測 (Auto)"
$langIndexMap = @{
    1 = "en"
    2 = "zh"
    3 = "de"
    4 = "es"
    5 = "ru"
    6 = "ko"
    7 = "fr"
    8 = "ja"
}

if (-not [string]::IsNullOrWhiteSpace($LangOverride)) {
    $trimmed = $LangOverride.Trim()
    if ($trimmed.ToLowerInvariant() -ne "auto" -and $trimmed -ne "0") {
        $langArg = $trimmed
        $langDisplay = "$trimmed (命令列指定)"
    } else {
        $langDisplay = "自動偵測 (Auto)"
    }
} elseif ($settings -and $settings.PSObject.Properties["WhisperExeLang"] -and $null -ne $settings.WhisperExeLang) {
    $rawLang = $settings.WhisperExeLang
    if ($rawLang -is [string]) {
        $trimmed = $rawLang.Trim()
        if ($trimmed -ne "" -and $trimmed -ne "0" -and $trimmed.ToLowerInvariant() -ne "auto") {
            $langArg = $trimmed
            $langDisplay = $trimmed
        }
    } else {
        $langIdx = [int]$rawLang
        if ($langIdx -ne 0) {
            if ($langIndexMap.ContainsKey($langIdx)) {
                $langArg = $langIndexMap[$langIdx]
                $langDisplay = "$langArg (設定索引 $langIdx)"
            } else {
                $langDisplay = "自動偵測 (未對應語言索引 $langIdx)"
            }
        }
    }
}

# Banner
Write-Info "========================================" "Cyan"
Write-Info "  PotPlayer 產生字幕 (Faster-Whisper-XXL)" "Cyan"
Write-Info "========================================" "Cyan"
if ($info.RegSettingsPath) {
    Write-Info "設定來源  ：$($info.RegSettingsPath)"
} else {
    Write-Info "設定來源  ：預設值（未偵測到 PotPlayer 註冊表設定）"
}
Write-Info "使用引擎  ：$($info.EngineExe)"
Write-Info "目前模型  ：$model（$modelSource ｜ 資料夾：$($info.ModelDir)）"
Write-Info "語言設定  ：$langDisplay"
Write-Info "VAD 濾波器：$vad"
Write-Info "檔案數量  ：$($validFiles.Count)"
Write-Info "========================================" "Cyan"

$exitCode = 0
$index = 0
$results = @()

foreach ($fullPath in $validFiles) {
    $index++
    $dir = [System.IO.Path]::GetDirectoryName($fullPath)
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($fullPath)
    $srtPath = Join-Path $dir ($baseName + ".srt")

    Write-Info ""
    Write-Info "[$index/$($validFiles.Count)] 處理檔案：$fullPath" "Green"

    # Check existing .srt
    if (Test-Path -LiteralPath $srtPath -PathType Leaf) {
        $srtInfo = Get-Item -LiteralPath $srtPath
        $sizeKB = [math]::Round($srtInfo.Length / 1KB, 1)
        $mtime = $srtInfo.LastWriteTime.ToString("yyyy-MM-dd HH:mm:ss")

        if ($SkipExisting) {
            Write-Info "偵測到已存在字幕檔：$($srtInfo.Name)（--skip 已啟用，略過）" "Yellow"
            $results += [PSCustomObject]@{
                file        = $fullPath
                srt         = $srtPath
                status      = "skipped"
                model       = $model
                elapsed_sec = 0
                exit_code   = 0
            }
            continue
        } elseif ($Overwrite) {
            Write-Info "偵測到已存在字幕檔：$($srtInfo.Name)（--overwrite 已啟用，將覆蓋）" "Cyan"
        } else {
            Write-Info ""
            Write-Info "偵測到已存在字幕檔：$($srtInfo.Name)" "Yellow"
            Write-Info "修改時間：$mtime ｜ 大小：$sizeKB KB" "Yellow"

            $answer = ""
            try {
                $answer = Read-Host "此檔案已經跑過字幕。是否繼續重跑並覆蓋舊檔？[Y] 繼續並覆蓋 / [N] 取消 (預設 N)"
            } catch {
                $answer = ""
            }

            if ($answer -notmatch "^[yY]$") {
                Write-Info "已取消此檔案，保留原本的字幕檔。" "Yellow"
                $results += [PSCustomObject]@{
                    file        = $fullPath
                    srt         = $srtPath
                    status      = "cancelled"
                    model       = $model
                    elapsed_sec = 0
                    exit_code   = 0
                }
                continue
            }
            Write-Info "將重新產生並覆蓋舊字幕檔..." "Cyan"
        }
    }

    # Build Whisper arguments safely
    $whisperArgs = @(
        "--model", $model,
        "--model_dir", $info.ModelDir,
        "--output_dir", "source",
        "--output_format", "srt",
        "--vad_filter", $vad,
        "--beep_off"
    )
    if ($langArg) {
        $whisperArgs += @("--language", $langArg)
    }
    $whisperArgs += $fullPath

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    if ($JsonOutput) {
        & $info.EngineExe @whisperArgs 2>&1 | ForEach-Object {
            [Console]::Error.WriteLine([string]$_)
        }
        $code = $LASTEXITCODE
    } else {
        & $info.EngineExe @whisperArgs
        $code = $LASTEXITCODE
    }
    $sw.Stop()

    $elapsed = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    if ($code -eq 0) {
        $srtExists = Test-Path -LiteralPath $srtPath -PathType Leaf
        if ($srtExists) {
            Write-Info "完成！耗時 $elapsed 秒，字幕已存至：$srtPath" "Green"
            $status = "ok"
        } else {
            Write-Info "執行完成（代碼 0，耗時 $elapsed 秒），但未產生字幕檔（可能是音訊中沒有偵測到語音）。" "Yellow"
            $status = "no_speech"
        }
        $results += [PSCustomObject]@{
            file        = $fullPath
            srt         = $(if ($srtExists) { $srtPath } else { $null })
            status      = $status
            model       = $model
            elapsed_sec = $elapsed
            exit_code   = 0
        }
    } else {
        Write-Info "失敗！結束代碼：$code（耗時 $elapsed 秒）" "Red"
        $exitCode = $code
        $results += [PSCustomObject]@{
            file        = $fullPath
            srt         = $null
            status      = "error"
            model       = $model
            elapsed_sec = $elapsed
            exit_code   = $code
        }
    }
}

if ($JsonOutput) {
    $payload = [PSCustomObject]@{
        model   = $model
        engine  = $info.EngineExe
        results = @($results)
    }
    Write-Output ($payload | ConvertTo-Json -Depth 5)
}

Pause-IfNeeded
exit $exitCode
