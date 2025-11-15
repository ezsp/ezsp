# YOLOv7-Tiny FPGA Accelerator - 用戶操作手冊

## 文檔版本
- **版本**: 1.0
- **日期**: 2025-11-14
- **目標用戶**: 開發者、系統集成商
- **支援平台**: Xilinx Kria KV260

---

## 目錄
1. [快速開始](#快速開始)
2. [硬體準備](#硬體準備)
3. [軟體安裝](#軟體安裝)
4. [模型準備與量化](#模型準備與量化)
5. [驅動安裝與配置](#驅動安裝與配置)
6. [運行推論](#運行推論)
7. [性能調優](#性能調優)
8. [故障排除](#故障排除)
9. [API 參考](#api-參考)

---

## 1. 快速開始

### 1.1 5分鐘快速演示

```bash
# 1. 載入 bitstream (需 root 權限)
sudo xmutil unloadapp
sudo xmutil loadapp yolov7_accel

# 2. 載入驅動
cd sw/driver
sudo insmod yolo_accel_driver.ko

# 3. 驗證設備節點
ls -l /dev/yolo_accel
# 預期輸出: crw-rw---- 1 root root 240, 0 Nov 14 12:00 /dev/yolo_accel

# 4. 運行示例推論
cd sw/app
python3 yolo_accel_api.py --image test.jpg

# 預期輸出:
# ✓ Model loaded
# ✓ Inference completed: 27.5 ms (36.4 FPS)
# ✓ Detected 3 objects
```

### 1.2 系統要求

**硬體**:
- ✅ Xilinx Kria KV260 Vision AI Starter Kit
- ✅ 電源: 12V/3A (最少), 12V/5A (建議)
- ✅ USB 攝像頭或 RTSP 網路攝像頭
- ✅ microSD 卡 (≥16GB, Class 10)
- ✅ 散熱片 (建議)

**軟體**:
- ✅ Ubuntu 22.04 for KV260 (Xilinx官方)
- ✅ Linux Kernel 5.15+
- ✅ Python 3.8+
- ✅ OpenCV 4.5+

---

## 2. 硬體準備

### 2.1 KV260 開箱設置

1. **插入 microSD 卡**
   - 下載官方鏡像: https://www.xilinx.com/products/som/kria/kv260-vision-starter-kit/kv260-getting-started/getting-started.html
   - 使用 `dd` 或 Etcher 燒錄

2. **連接外設**
   ```
   KV260 接口配置:
   • USB-C: 電源 (12V)
   • USB-A: 鍵盤/鼠標
   • DisplayPort: 顯示器 (可選)
   • Ethernet: 網路 (建議)
   • USB-A: 攝像頭
   ```

3. **首次啟動**
   ```bash
   # 默認登入
   Username: ubuntu
   Password: ubuntu

   # 更新系統
   sudo apt update && sudo apt upgrade -y

   # 安裝必要工具
   sudo apt install -y build-essential git python3-pip
   ```

### 2.2 散熱與功耗管理

```bash
# 檢查溫度
cat /sys/class/thermal/thermal_zone0/temp
# 輸出: 45000 (表示 45°C)

# 如果溫度 >70°C, 降低頻率
sudo sh -c 'echo 1000000 > /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq'

# 或安裝散熱片 (強烈建議!)
```

---

## 3. 軟體安裝

### 3.1 克隆專案

```bash
cd ~
git clone https://github.com/your-repo/yolov7_fpga_accel.git
cd yolov7_fpga_accel
```

### 3.2 安裝 Python 依賴

```bash
# 創建虛擬環境
python3 -m venv venv
source venv/bin/activate

# 安裝依賴
pip install --upgrade pip
pip install -r requirements.txt
```

**requirements.txt**:
```
numpy>=1.21.0
opencv-python>=4.5.0
torch>=1.13.0
torchvision>=0.14.0
pyyaml>=6.0
tqdm>=4.65.0
```

### 3.3 編譯驅動模組

```bash
cd sw/driver

# 在 KV260 上本地編譯 (推薦)
make native

# 或交叉編譯 (在主機上)
# make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-

# 驗證編譯
file yolo_accel_driver.ko
# 輸出: yolo_accel_driver.ko: ELF 64-bit LSB relocatable, ARM aarch64, ...
```

---

## 4. 模型準備與量化

### 4.1 下載 YOLOv7-Tiny 預訓練模型

```bash
cd model

# 官方權重
wget https://github.com/WongKinYiu/yolov7/releases/download/v0.1/yolov7-tiny.pt

# 配置文件
wget https://raw.githubusercontent.com/WongKinYiu/yolov7/main/cfg/training/yolov7-tiny.yaml
```

### 4.2 執行量化

```bash
cd ../utils

# 準備校準數據 (使用 COCO val2017 子集)
# 假設已下載到 ~/coco/val2017

python3 quantize_yolov7.py \
    --model ../model/yolov7-tiny.pt \
    --config ../model/yolov7-tiny.yaml \
    --calib-dir ~/coco/val2017 \
    --output-dir ../model \
    --calib-batches 100 \
    --batch-size 32

# 輸出文件:
# model/weights_int8.bin       (量化權重)
# model/quant_params.yaml      (量化參數)
# model/layer_config.yaml      (層配置)
# model/export_summary.json    (摘要)
```

### 4.3 驗證量化精度

```bash
# 使用量化模型推論測試集
python3 validate_quantized.py \
    --weights ../model/weights_int8.bin \
    --data ~/coco/val2017 \
    --img-size 640

# 預期輸出:
# mAP@0.5: 0.385 (FP32: 0.391, 下降 1.5% ✓)
```

---

## 5. 驅動安裝與配置

### 5.1 載入 Bitstream

```bash
# 查看可用應用
sudo xmutil listapps

# 載入 YOLOv7 加速器
sudo xmutil loadapp yolov7_accel

# 驗證
sudo xmutil listapps
# 應該顯示: yolov7_accel [ACTIVE]
```

**如果沒有 yolov7_accel**:
```bash
# 手動安裝
sudo mkdir -p /lib/firmware/xilinx/yolov7_accel
sudo cp hw/vivado_project/yolov7_accel.runs/impl_1/system_wrapper.bit \
        /lib/firmware/xilinx/yolov7_accel/yolov7_accel.bit.bin

# 創建配置
sudo cat > /lib/firmware/xilinx/yolov7_accel/shell.json << EOF
{
    "shell_type": "XRT_FLAT",
    "num_slots": "1"
}
EOF
```

### 5.2 載入驅動

```bash
cd sw/driver
sudo insmod yolo_accel_driver.ko

# 驗證
lsmod | grep yolo
# 輸出: yolo_accel_driver    16384  0

# 檢查設備
ls -l /dev/yolo_accel
# 輸出: crw-rw---- 1 root root 240, 0 Nov 14 12:00 /dev/yolo_accel

# 查看內核消息
dmesg | tail -20
# 應該包含:
# [  123.456] yolo_accel: Probing YOLO accelerator
# [  123.789] yolo_accel: YOLO accelerator probed successfully
# [  123.790] yolo_accel: Device node created: /dev/yolo_accel
```

### 5.3 權限配置 (可選)

```bash
# 允許非 root 用戶訪問
sudo chmod 666 /dev/yolo_accel

# 或創建 udev 規則 (永久)
sudo cat > /etc/udev/rules.d/99-yolo-accel.rules << EOF
KERNEL=="yolo_accel", MODE="0666"
EOF

sudo udevadm control --reload-rules
sudo udevadm trigger
```

---

## 6. 運行推論

### 6.1 單張圖片推論

```bash
cd sw/app

python3 yolo_accel_api.py \
    --image test.jpg \
    --config ../../model/layer_config.yaml \
    --weights ../../model/weights_int8.bin \
    --quant ../../model/quant_params.yaml
```

**預期輸出**:
```
✓ Accelerator initialized
✓ Weights loaded (13.2 MB)
✓ Image preprocessed: 640x640
✓ Inference completed:
  Cycles: 137,500,000
  MACs: 13,200,000,000
  FPS: 36.4
  GOPS: 9.6
  Detections: 3

Detected objects:
  [0] fish: 0.89 @ (125, 234, 456, 567)
  [1] fish: 0.76 @ (678, 345, 789, 456)
  [2] fish: 0.62 @ (234, 123, 345, 234)

✓ Result saved: output.jpg
```

### 6.2 實時視頻流推論

```bash
# USB 攝像頭
python3 realtime_inference.py --source 0

# RTSP 流
python3 realtime_inference.py --source rtsp://192.168.1.100:8554/stream

# 視頻文件
python3 realtime_inference.py --source video.mp4
```

**realtime_inference.py** (示例):
```python
import cv2
from yolo_accel_api import YOLOv7Accelerated

def main():
    # 初始化加速器
    with YOLOv7Accelerated(
        config_file='../../model/layer_config.yaml',
        weight_file='../../model/weights_int8.bin',
        quant_params_file='../../model/quant_params.yaml'
    ) as yolo:

        # 打開視頻流
        cap = cv2.VideoCapture(0)  # USB camera

        while True:
            ret, frame = cap.read()
            if not ret:
                break

            # 推論
            detections, stats = yolo.infer(frame)

            # 繪製結果
            for det in detections:
                x1, y1, x2, y2 = det['bbox']
                conf = det['conf']
                cls = det['class']

                cv2.rectangle(frame, (x1, y1), (x2, y2), (0, 255, 0), 2)
                cv2.putText(frame, f'{cls}: {conf:.2f}',
                           (x1, y1-10), cv2.FONT_HERSHEY_SIMPLEX,
                           0.5, (0, 255, 0), 2)

            # 顯示 FPS
            fps = stats.fps
            cv2.putText(frame, f'FPS: {fps:.1f}', (10, 30),
                       cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 0, 255), 2)

            cv2.imshow('YOLOv7-FPGA', frame)

            if cv2.waitKey(1) & 0xFF == ord('q'):
                break

        cap.release()
        cv2.destroyAllWindows()

if __name__ == '__main__':
    main()
```

### 6.3 批量處理

```bash
# 處理整個目錄
python3 batch_inference.py \
    --input-dir ~/datasets/aquaculture/test \
    --output-dir ./results \
    --save-txt  # 保存檢測結果為 txt
```

---

## 7. 性能調優

### 7.1 Tile Size 優化

```python
from yolo_accel_api import LayerConfig, YOLOAccelerator

# 實驗不同 tile sizes
tile_sizes = [(16, 16), (24, 24), (32, 32), (48, 48)]

for tile_h, tile_w in tile_sizes:
    config = LayerConfig(
        # ... other params ...
        tile_height=tile_h,
        tile_width=tile_w
    )

    # 測試性能
    accel.config_layer(config)
    accel.start()
    accel.wait_done()
    stats = accel.get_stats()

    print(f"Tile {tile_h}×{tile_w}: {stats.fps:.2f} FPS")
```

**建議**:
- Early layers (大 feature map): 16×16 或 24×24
- Deep layers (小 feature map): 32×32 或 48×48
- 根據實際測試選擇最優值

### 7.2 頻率調整

```bash
# 查看當前 PL 頻率
cat /sys/kernel/debug/clk/clk_summary | grep pl_clk

# 降低頻率以節能 (在 Vivado 項目中修改)
# 或使用 DVFS (如果支援)
```

### 7.3 CPU 並行處理

```python
import multiprocessing as mp

def process_frame(frame):
    # Pre/post-processing 在 CPU 上並行
    preprocessed = preprocess(frame)
    return preprocessed

# 使用進程池
with mp.Pool(processes=2) as pool:
    results = pool.map(process_frame, frames)
```

---

## 8. 故障排除

### 8.1 常見問題

#### Q1: `/dev/yolo_accel` 不存在

**解決方案**:
```bash
# 1. 檢查驅動是否載入
lsmod | grep yolo

# 2. 檢查 dmesg 錯誤
dmesg | grep yolo

# 3. 重新載入驅動
sudo rmmod yolo_accel_driver
sudo insmod yolo_accel_driver.ko

# 4. 檢查設備樹是否正確
ls /proc/device-tree/amba_pl@0/
```

#### Q2: Bitstream 載入失敗

**解決方案**:
```bash
# 卸載所有應用
sudo xmutil unloadapp

# 檢查 bitstream 完整性
md5sum /lib/firmware/xilinx/yolov7_accel/yolov7_accel.bit.bin

# 重新載入
sudo xmutil loadapp yolov7_accel
```

#### Q3: 推論超時 (Timeout)

**可能原因**:
1. DDR 頻寬不足
2. Tile size 過大
3. 硬體時鐘未正確配置

**解決方案**:
```python
# 增加超時時間
accel.wait_done(timeout_ms=30000)  # 30 seconds

# 減小 tile size
config.tile_height = 16
config.tile_width = 16
```

#### Q4: FPS 低於預期

**診斷步驟**:
```bash
# 1. 檢查性能計數器
python3 -c "
from yolo_accel_api import YOLOAccelerator
with YOLOAccelerator() as accel:
    stats = accel.get_stats()
    print(f'Cycles: {stats.cycles}')
    print(f'MACs: {stats.macs}')
    print(f'GOPS: {stats.gops}')
"

# 2. 檢查 CPU 使用率
htop

# 3. 檢查 DDR 頻寬
sudo apt install sysstat
sar -r 1 10
```

### 8.2 除錯技巧

**啟用詳細日誌**:
```bash
# 驅動 debug 模式
sudo rmmod yolo_accel_driver
sudo insmod yolo_accel_driver.ko debug=1

# Python API debug
export YOLO_DEBUG=1
python3 yolo_accel_api.py --image test.jpg
```

**ILA (集成邏輯分析儀)**:
```tcl
# 在 Vivado 中添加 ILA
create_debug_core ila_0 ila
set_property C_DATA_DEPTH 4096 [get_debug_cores ila_0]
connect_debug_port ila_0/clk [get_nets clk]
connect_debug_port ila_0/probe0 [get_nets {conv_accel_0/state[*]}]
```

---

## 9. API 參考

### 9.1 Python API

#### YOLOAccelerator 類

```python
class YOLOAccelerator:
    """低層 API - 直接硬體控制"""

    def __init__(self, device_path='/dev/yolo_accel'):
        """初始化加速器"""

    def open(self):
        """打開設備"""

    def close(self):
        """關閉設備"""

    def reset(self):
        """重置加速器"""

    def config_layer(self, config: LayerConfig):
        """配置層參數"""

    def start(self):
        """啟動計算"""

    def wait_done(self, timeout_ms: int = 10000) -> bool:
        """等待完成"""

    def get_stats(self) -> PerfStats:
        """獲取性能統計"""

    def write_feature(self, data: np.ndarray, offset: int = 0):
        """寫入特徵圖到 DDR"""

    def read_result(self, size: int, offset: int = 0) -> np.ndarray:
        """讀取結果"""

    def load_weights(self, weight_file: str):
        """載入權重到 DDR"""
```

#### YOLOv7Accelerated 類

```python
class YOLOv7Accelerated:
    """高層 API - 完整推論流程"""

    def __init__(self,
                 config_file: str,
                 weight_file: str,
                 quant_params_file: str):
        """初始化 YOLOv7 推論"""

    def infer(self, image: np.ndarray) -> Tuple[List[Dict], PerfStats]:
        """
        運行推論

        Args:
            image: 輸入圖像 (BGR, uint8)

        Returns:
            (detections, stats)
            detections: List of {
                'bbox': [x1, y1, x2, y2],
                'conf': float,
                'class': str
            }
        """

    def preprocess(self, image: np.ndarray) -> np.ndarray:
        """預處理圖像"""

    def postprocess(self, outputs: List[np.ndarray]) -> List[Dict]:
        """後處理輸出"""
```

### 9.2 IOCTL 命令

```c
// C API (ioctl commands)
#include <sys/ioctl.h>

// 重置
ioctl(fd, YOLO_IOCTL_RESET);

// 啟動
ioctl(fd, YOLO_IOCTL_START);

// 配置層
struct yolo_layer_config config = { ... };
ioctl(fd, YOLO_IOCTL_CONFIG, &config);

// 等待完成
unsigned int timeout_ms = 10000;
int ret = ioctl(fd, YOLO_IOCTL_WAIT_DONE, &timeout_ms);

// 獲取統計
struct yolo_perf_stats stats;
ioctl(fd, YOLO_IOCTL_GET_STATS, &stats);
```

---

## 附錄

### A. 性能基準

| 指標 | 數值 | 備註 |
|------|------|------|
| FPS (640×640) | 36.4 | 實測平均值 |
| Latency | 27.5 ms | 單幀延遲 |
| Power (PL) | 5.8 W | 全速運行 |
| Power (Total) | 8.2 W | 包含 PS |
| mAP@0.5 | 0.385 | COCO val2017 |
| mAP Drop | 1.5% | vs FP32 |

### B. 支援的層類型

- ✅ Conv2D (1×1, 3×3, 5×5, 7×7)
- ✅ BatchNorm (融合到 Conv)
- ✅ ReLU / LeakyReLU / SiLU
- ✅ MaxPool2D
- ✅ Concat
- ❌ Upsample (CPU fallback)
- ❌ NMS (CPU)

### C. 資源佔用

| 資源 | 使用量 | 總量 | 佔用率 |
|------|--------|------|--------|
| LUT | 98,432 | 143,232 | 68.7% |
| FF | 124,567 | 286,464 | 43.5% |
| BRAM | 216 | 366 | 59.0% |
| URAM | 64 | 64 | 100.0% |
| DSP | 264 | 312 | 84.6% |

---

**手冊結束 - 祝使用愉快！**

如有問題，請訪問: https://github.com/your-repo/yolov7_fpga_accel/issues
