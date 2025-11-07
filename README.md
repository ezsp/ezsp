# S23 RTSP Camera & IMU HTTP Server

這是一個 Android 應用程式，專為 Samsung Galaxy S23 設計，可以透過 RTSP 串流相機畫面，並透過 HTTP 顯示 IMU（慣性測量單元）感測器資料。

## 功能特色

### 1. RTSP 相機串流
- 即時串流手機相機畫面
- 使用 RTSP 協定（預設埠號：8554）
- 支援遠端觀看相機畫面
- 相機預覽顯示在應用程式介面

### 2. HTTP IMU 資料顯示
- 即時讀取加速度計、陀螺儀、磁力計資料
- 提供 HTTP 伺服器（預設埠號：8080）
- 美觀的網頁介面顯示 IMU 資料
- JSON API 端點供外部程式存取

## 系統需求

- Android 9.0 (API 28) 或更高版本
- 相機權限
- 網路權限
- 支援的感測器：
  - 加速度計
  - 陀螺儀
  - 磁力計

## 安裝方式

1. 使用 Android Studio 開啟專案
2. 連接您的 S23 手機或使用模擬器
3. 點擊 "Run" 按鈕進行編譯和安裝

## 使用方式

### 啟動 RTSP 串流

1. 開啟應用程式
2. 授予相機權限
3. 點擊 "Start RTSP" 按鈕
4. 應用程式會顯示 RTSP URL，例如：`rtsp://192.168.1.100:8554/camera`
5. 使用 VLC 或其他 RTSP 播放器連接此 URL 觀看串流

### 啟動 HTTP IMU 伺服器

1. 點擊 "Start HTTP" 按鈕
2. 應用程式會顯示 HTTP URL，例如：`http://192.168.1.100:8080`
3. 使用瀏覽器開啟此 URL 查看 IMU 資料
4. 或使用 API 端點 `http://192.168.1.100:8080/api/imu` 取得 JSON 格式資料

## API 端點

### GET /
網頁介面，顯示即時 IMU 資料

### GET /api/imu
返回當前 IMU 資料（JSON 格式）

回應範例：
```json
{
  "accelerometer": {
    "x": 0.123,
    "y": 0.456,
    "z": 9.789,
    "timestamp": 1234567890
  },
  "gyroscope": {
    "x": 0.001,
    "y": 0.002,
    "z": 0.003,
    "timestamp": 1234567890
  },
  "magnetometer": {
    "x": 12.34,
    "y": 23.45,
    "z": 34.56,
    "timestamp": 1234567890
  }
}
```

## 使用 VLC 播放 RTSP 串流

1. 開啟 VLC Media Player
2. 點擊 "Media" -> "Open Network Stream"
3. 輸入 RTSP URL（從應用程式取得）
4. 點擊 "Play" 開始播放

## 注意事項

- 確保手機與觀看裝置在同一網路內
- RTSP 串流需要良好的網路連線
- IMU 資料每 100ms 更新一次
- 建議在實際裝置上測試，模擬器可能無法提供完整的感測器資料

## 技術架構

- **語言**: Kotlin
- **最低 SDK**: 28 (Android 9.0)
- **目標 SDK**: 34 (Android 14)
- **相機**: CameraX API
- **HTTP 伺服器**: NanoHTTPD
- **序列化**: Gson
- **協程**: Kotlin Coroutines

## 相依套件

- AndroidX Camera
- AndroidX Lifecycle
- NanoHTTPD
- Gson
- Kotlin Coroutines

## 授權

此專案為開源專案，供學習和研究使用。

## 常見問題

### Q: RTSP 串流無法連接？
A: 請確認：
- 手機與播放裝置在同一網路
- 防火牆沒有阻擋埠號 8554
- RTSP 伺服器已正確啟動

### Q: IMU 資料顯示為零？
A: 請確認：
- 裝置具有所需的感測器
- 應用程式已啟動 HTTP 伺服器
- 嘗試移動手機以產生感測器資料

### Q: 相機預覽畫面無法顯示？
A: 請確認：
- 已授予相機權限
- 沒有其他應用程式正在使用相機
- 重新啟動應用程式

## 開發者

此應用程式由 Claude AI 協助開發。

## 聯絡方式

如有問題或建議，請在 GitHub 上開啟 Issue。
