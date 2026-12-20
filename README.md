# potplayer-whisper-context-menu

在 Windows 檔案總管對音訊/視訊檔案按右鍵，直接呼叫你本機 **PotPlayer 內建的 `Faster-Whisper-XXL` 引擎與已下載模型**產生 `.srt` 字幕——免開播放器、免播音訊、免管理員權限，並提供標準 CLI / JSON 介面供其他工具或外掛整合。

> Lightweight Windows right-click subtitle generator & CLI wrapper that reuses your local **PotPlayer `Faster-Whisper-XXL`** engine and downloaded Whisper models—no bundled binaries, no admin rights required.

---

## 特色 (Features)

- **零重複下載、零肥大體積**：倉庫只放純原始碼與腳本，不內含任何 `.exe` / `.ico` 或模型檔。安裝時會自動從你電腦的 PotPlayer 提取圖示並以 Windows 內建 `csc.exe` 編譯啟動器。
- **自動偵測 PotPlayer 路徑**：支援從環境變數 `POTPLAYER_DIR`、本機 `config.json`、執行中行程、登錄檔檔案關聯、解除安裝清單與各硬碟常見安裝路徑自動尋找，**換新電腦也能直接用**。
- **即時同步 PotPlayer Whisper 設定**：動態讀取 `HKCU\SOFTWARE\DAUM\PotPlayerMini64\Settings` 中的模型、模型資料夾、語言與 VAD 開關。你在 PotPlayer 裡換模型，右鍵工具會自動跟著換。
- **覆蓋前先確認**：若同目錄已有同名 `.srt`，會顯示舊檔修改時間與大小，詢問 `[Y] 繼續並覆蓋 / [N] 取消 (預設 N)`。
- **免系統管理員權限**：所有登錄檔項目只寫入目前使用者（`HKCU`）與 `SendTo`。
- **可當外掛 / CLI 呼叫**：支援 `--overwrite`、`--skip`、`--model`、`--language`、`--json`、`--no-pause`，方便整合進 Quicker、Everything、批處理腳本或其他自動化工具。

---

## 環境需求 (Requirements)

- Windows 10 / 11（內建 .NET Framework 4.x `csc.exe` 與 Windows PowerShell 5.1）
- 已安裝 **PotPlayer**，並在 PotPlayer 內（右鍵 → 字幕 → 產生語音字幕）下載 **Faster-Whisper-XXL** 引擎與至少一個 Whisper 模型（推薦 `large-v3-turbo` 或 `medium`）。

---

## 快速安裝 (Install)

1. 下載本倉庫 ZIP 並解壓縮（或 `git clone`）到任意固定資料夾。
2. 雙擊執行 **`install.bat`**。
   - 腳本會自動偵測 PotPlayer 位置（若偵測不到會提示輸入安裝資料夾並存入 `config.json`）。
   - 自動提取 `potplayer.ico` 並編譯 `PotPlayerSubtitleGen.exe`。
   - 自動註冊右鍵選單與 `SendTo` 捷徑。

> 若想移除，隨時雙擊 **`uninstall.bat`** 即可清除所有登錄檔項目與 `SendTo` 捷徑。

---

## 在哪裡使用 (Windows 11 入口)

Windows 11 預設的簡化右鍵選單不開放未簽署的傳統登錄檔項目直接插入最外層，因此安裝後會提供三個免管理員入口：

1. **經典右鍵選單**：對音訊/視訊按 **`Shift + 右鍵`**（或點「顯示更多選項」），**最上方**即可看到 **`[PotPlayer 圖示] 產生字幕`**。
2. **第一層右鍵「開啟檔案」**：直接按右鍵 → **開啟檔案** → 選擇 **`產生字幕 (PotPlayer)`**。
3. **多檔批次「傳送到」**：框選多個檔案 → 右鍵 → **傳送到** → **`產生字幕 (PotPlayer)`**。

支援副檔名：`.mp3`、`.wav`、`.m4a`、`.flac`、`.ogg`、`.aac`、`.wma`、`.opus`、`.mp4`、`.mkv`、`.avi`、`.mov`、`.webm`、`.wmv`、`.ts`、`.m4v`。

---

## CLI / 外掛呼叫方式 (CLI & Plugin Usage)

其他程式、腳本或工作流可以直接呼叫安裝後產生的 `PotPlayerSubtitleGen.exe`：

```powershell
# 顯示說明
PotPlayerSubtitleGen.exe --help

# 無互動直接覆蓋舊字幕
PotPlayerSubtitleGen.exe --overwrite "D:\Media\sample.mp3"

# 已有同名 .srt 時自動略過
PotPlayerSubtitleGen.exe --skip "D:\Media\*.wav"

# 臨時指定模型與語言，並以 JSON 輸出結果至 stdout（進度訊息輸出至 stderr）
PotPlayerSubtitleGen.exe --overwrite --model large-v3-turbo --language ja --json "D:\Media\audio.mp3"
```

### 支援參數

| 參數 | 說明 |
| :--- | :--- |
| `--overwrite`, `--yes`, `-y` | 偵測到已有同名 `.srt` 時直接覆蓋（不詢問） |
| `--skip`, `--skip-existing` | 偵測到已有同名 `.srt` 時直接略過（不詢問） |
| `--model <name>` | 覆寫 PotPlayer 註冊表設定的模型名稱（例如 `large-v3-turbo`、`medium`） |
| `--language <code>` | 覆寫語言代碼（例如 `zh`、`en`、`ja`；`auto` 為自動偵測） |
| `--json` | 結束時在 `stdout` 輸出結構化 JSON 結果（自動關閉暫停） |
| `--no-pause` | 執行結束後不等待按 Enter |
| `--help`, `-h` | 顯示說明 |

### JSON 輸出範例

```json
{
  "model": "large-v3-turbo",
  "engine": "<PotPlayer>\\Engine\\Faster-Whisper-XXL\\faster-whisper-xxl.exe",
  "results": [
    {
      "file": "D:\\Media\\audio.mp3",
      "srt": "D:\\Media\\audio.srt",
      "status": "ok",
      "model": "large-v3-turbo",
      "elapsed_sec": 12.4,
      "exit_code": 0
    }
  ]
}
```

`status` 可能值：`ok`、`no_speech`、`skipped`、`cancelled`、`error`。

---

## 檔案說明 (Project Structure)

- `common.ps1`：PotPlayer 路徑、引擎、模型資料夾與設定鍵自動偵測模組
- `generate_subtitle.ps1`：核心字幕產生腳本（讀取 PotPlayer 設定、覆蓋檢查、CLI/JSON 支援）
- `PotPlayerSubtitleGen.cs`：原生啟動器原始碼（安裝時本地編譯並內嵌本機 PotPlayer 圖示）
- `install_context_menu.ps1` / `install.bat`：一鍵編譯並註冊右鍵選單
- `uninstall_context_menu.ps1` / `uninstall.bat`：一鍵移除右鍵選單與 `SendTo` 捷徑

---

## 聲明 (Disclaimer)

本專案與 Daum / Kakao / PotPlayer 及 Faster-Whisper-XXL 無關，亦不散佈任何專有執行檔、圖示或模型檔案；所有權利歸原作者所有。

## License

[MIT](./LICENSE)
