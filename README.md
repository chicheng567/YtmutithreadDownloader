# YouTube Multi-threaded Downloader

這是一個支援多線程批次下載的 YouTube 視頻下載器，具有進度追蹤、速率限制和錯誤處理功能。

## 功能特色

- 🚀 **多線程下載** - 使用可配置的工作線程數量進行並行下載
- 📊 **進度追蹤** - 持久化進度記錄，支持斷點續傳
- ⚡ **速率限制** - 內建延遲機制避免觸發 YouTube 速率限制
- 🍪 **Cookie 支援** - 支援使用 cookies 下載需要登入的影片
- 📦 **批次處理** - 可配置批次大小，分批處理大量影片
- 🔄 **錯誤重試** - 內建重試機制和錯誤分類處理

## 系統需求

### 必要依賴
- Python 3.6+
- [yt-dlp](https://github.com/yt-dlp/yt-dlp)

### 安裝 yt-dlp
```bash
pip install yt-dlp
# 或
pip3 install yt-dlp
```

## 輸入文件格式

腳本支援兩種 TXT 格式：

### 1. 完整 YouTube URL 格式
```
https://www.youtube.com/watch?v=dQw4w9WgXcQ
https://www.youtube.com/watch?v=VIDEO_ID_2
https://youtu.be/VIDEO_ID_3
```

### 2. 純 YouTube ID 格式
```
dQw4w9WgXcQ
VIDEO_ID_2
VIDEO_ID_3
```

### 注意事項
- 空行和以 `#` 開頭的行會被忽略
- 每行一個 URL 或 YouTube ID
- 文件必須是 `.txt` 格式

## 使用方式

### 基本用法

```bash
# 下載指定文件中的所有視頻
python3 mutithread_download.sh video_list.txt

# 指定批次大小和工作線程數
python3 mutithread_download.sh video_list.txt --batch-size 30 --workers 5
```

### 進階用法

```bash
# 從指定索引開始下載（斷點續傳）
python3 mutithread_download.sh video_list.txt --start 100

# 使用 cookies 文件
python3 mutithread_download.sh video_list.txt --cookies cookies.txt

# 組合使用多個參數
python3 mutithread_download.sh video_list.txt --batch-size 20 --workers 3 --start 50 --cookies cookies.txt
```

### 輔助功能

```bash
# 檢查 cookies 是否有效
python3 mutithread_download.sh video_list.txt --check-cookies --cookies cookies.txt

# 重置下載進度
python3 mutithread_download.sh video_list.txt --reset-progress
```

## 命令行參數

| 參數 | 縮寫 | 類型 | 預設值 | 說明 |
|------|------|------|--------|------|
| `input_file` | - | str | 必填 | TXT 文件路徑，包含 YouTube URLs 或 IDs |
| `--batch-size` | `-b` | int | 50 | 每批次處理的視頻數量 |
| `--start` | `-s` | int | 0 | 開始索引（用於斷點續傳） |
| `--workers` | `-w` | int | 3 | 並行下載的線程數（最大 8） |
| `--cookies` | `-c` | str | - | cookies 文件路徑 |
| `--check-cookies` | - | flag | - | 僅檢查 cookies 有效性 |
| `--reset-progress` | - | flag | - | 重置下載進度 |

## 輸出結構

下載的視頻會保存在 `./videos/` 目錄下：

```
./videos/
├── dQw4w9WgXcQ.mp4
├── VIDEO_ID_2.webm
└── VIDEO_ID_3.mp4
```

- 文件名使用 YouTube ID
- 自動選擇最佳格式（最高 720p）
- 支援多種視頻格式（mp4, webm, mkv 等）

## 進度管理

腳本使用 `download_progress.pkl` 文件記錄下載進度：
- ✅ **已完成**: 成功下載的視頻
- ❌ **失敗記錄**: 下載失敗的視頻
- 🔄 **自動跳過**: 已存在或已處理的視頻

## 錯誤處理

### 常見錯誤類型
1. **Cookie 過期** - 腳本會停止並提示更新 cookies
2. **視頻不可用** - 私人、已刪除或地區限制視頻
3. **網路超時** - 單個視頻下載超時（10分鐘）
4. **其他錯誤** - 記錄詳細錯誤信息

### 速率限制策略
- 每線程隨機延遲 0.5-2.0 秒
- 避免同時對 YouTube 發起過多請求
- 自動重試機制（最多 3 次）

## 使用範例

### 範例 1: 小批次測試
```bash
# 下載前 5 個視頻進行測試
python3 mutithread_download.sh relevant-video-links-v1.txt --batch-size 5 --workers 1
```

### 範例 2: 大批次下載
```bash
# 使用 5 個線程，每批次 100 個視頻
python3 mutithread_download.sh relevant-video-links-v1.txt --batch-size 100 --workers 5 --cookies cookies.txt
```

### 範例 3: 斷點續傳
```bash
# 從第 500 個視頻開始繼續下載
python3 mutithread_download.sh relevant-video-links-v1.txt --start 500 --cookies cookies.txt
```

## Cookie 設定

某些視頻需要登入才能觀看，這時需要提供 cookies：

1. 使用瀏覽器插件匯出 YouTube cookies
2. 將 cookies 保存為文本文件
3. 使用 `--cookies` 參數指定文件路徑

```bash
# 檢查 cookies 是否有效
python3 mutithread_download.sh video_list.txt --check-cookies --cookies cookies.txt
```

## 效能調整

### 線程數建議
- **慢網路**: 2-3 個線程
- **一般網路**: 3-5 個線程  
- **高速網路**: 5-8 個線程（最大限制）

### 批次大小建議
- **小文件列表** (< 100): 20-30
- **中等文件列表** (100-1000): 50-100
- **大文件列表** (> 1000): 100-200

## 常見問題

### Q: 下載速度很慢？
A: 嘗試調整 `--workers` 參數，但不要設定太高避免被限制。

### Q: 經常出現 "Cookie expired" 錯誤？
A: 重新匯出瀏覽器的 cookies 文件並使用最新的。

### Q: 某些視頻下載失敗？
A: 檢查視頻是否為私人、已刪除或有地區限制。

### Q: 如何重新下載失敗的視頻？
A: 使用 `--reset-progress` 重置進度，或手動刪除 `download_progress.pkl` 文件。

## 授權與免責聲明

此工具僅供個人學習和研究使用。請遵守 YouTube 的使用條款和相關法律法規。下載的內容版權歸原作者所有。