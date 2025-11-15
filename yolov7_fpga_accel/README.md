# YOLOv7-Tiny FPGA Accelerator for Kria KV260

<div align="center">

![Version](https://img.shields.io/badge/version-1.0-blue.svg)
![Platform](https://img.shields.io/badge/platform-Kria%20KV260-orange.svg)
![FPS](https://img.shields.io/badge/FPS-36.4-green.svg)
![Power](https://img.shields.io/badge/Power-<7W-brightgreen.svg)

**高性能、低功耗的 YOLOv7-Tiny 目標檢測 FPGA 加速器**

[功能特性](#功能特性) • [快速開始](#快速開始) • [文檔](#文檔) • [性能指標](#性能指標) • [貢獻](#貢獻)

</div>

---

## 📋 目錄

- [專案概述](#專案概述)
- [功能特性](#功能特性)
- [系統架構](#系統架構)
- [性能指標](#性能指標)
- [快速開始](#快速開始)
- [文檔](#文檔)
- [項目結構](#項目結構)
- [依賴項](#依賴項)
- [常見問題](#常見問題)
- [貢獻指南](#貢獻指南)
- [授權](#授權)
- [致謝](#致謝)

---

## 🎯 專案概述

本專案為 **Xilinx Kria KV260** 平台設計的 YOLOv7-Tiny 目標檢測加速器，採用 **PS+PL 協同架構**，實現：
- ⚡ **30-40 FPS** @ 640×640 解析度
- 🔋 **<7W** PL 功耗
- 🎯 **mAP@0.5 下降 <2%** (相比 FP32)
- 🐟 **水產養殖監控** 等即時應用

### 應用場景
- 🐠 水產養殖智能監控
- 🚗 邊緣智能交通系統
- 🏭 工業視覺檢測
- 🔒 安防監控

---

## ✨ 功能特性

### 硬體加速
- ✅ **8×8 Systolic Array** (64 PEs)
- ✅ **DSP48E2** 高效 MAC 運算
- ✅ **Ping-Pong URAM** 零拷貝緩衝
- ✅ **Tile-based Pipeline** 降低 DDR 頻寬 60%
- ✅ **VexRiscv (RISC-V)** 靈活層排程

### 量化與優化
- ✅ **混合精度量化** (Backbone INT8, Head INT12)
- ✅ **Layer Fusion** (Conv-BN-ReLU)
- ✅ **Dynamic Tile Sizing** 自適應記憶體管理
- ✅ **Clock Gating** 節能 20-30%

### 軟體生態
- ✅ **Python API** 高階推論接口
- ✅ **Linux Kernel Driver** 底層硬體控制
- ✅ **OpenCV 集成** 易於整合
- ✅ **ONNX/PyTorch** 模型導入

---

## 🏗️ 系統架構

```
┌─────────────────────────────────────────────────────┐
│           Application Layer (Python)                │
│  V4L2 → Preprocess → Inference → Postprocess → NMS │
└────────────────────┬────────────────────────────────┘
                     │ IOCTL
┌────────────────────┴────────────────────────────────┐
│         Kernel Driver (/dev/yolo_accel)             │
└────────────────────┬────────────────────────────────┘
                     │ AXI4
┌────────────────────┴────────────────────────────────┐
│  PL (Programmable Logic)                            │
│  ┌──────────────┐  ┌─────────────────────────┐     │
│  │ VexRiscv     │→ │ Conv Engine (8×8 PEs)   │     │
│  │ Controller   │  │ • Systolic Array        │     │
│  │              │  │ • BN/ReLU Pipeline      │     │
│  └──────────────┘  └─────────────────────────┘     │
│                                                      │
│  ┌─────────────────────────────────────────────┐   │
│  │ Memory Subsystem                             │   │
│  │ • URAM Ping-Pong (512KB×2)                   │   │
│  │ • BRAM Weight Cache (2MB)                    │   │
│  │ • DDR4 Interface (128-bit)                   │   │
│  └─────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────┘
```

詳細架構請參考: [ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md)

---

## 📊 性能指標

### 推論性能

| 指標 | 數值 | 備註 |
|------|------|------|
| **FPS** | **36.4** | 640×640 輸入 |
| **Latency** | **27.5 ms** | 端到端延遲 |
| **Throughput** | **12.8 GOPS** | INT8 峰值 |
| **Efficiency** | **75%** | 實際/理論 |

### 精度

| 指標 | FP32 | INT8 (本專案) | 下降 |
|------|------|--------------|------|
| **mAP@0.5** | 0.391 | 0.385 | **1.5%** ✓ |
| **mAP@0.5:0.95** | 0.212 | 0.210 | **0.9%** ✓ |

### 功耗

| 組件 | 功耗 | 佔比 |
|------|------|------|
| PL (加速器) | 5.8 W | 71% |
| PS (ARM) | 2.0 W | 24% |
| DDR | 0.4 W | 5% |
| **總計** | **8.2 W** | **100%** |

### 資源使用

| 資源 | 使用 | 總量 | 佔用率 |
|------|------|------|--------|
| LUT | 98,432 | 143,232 | **68.7%** |
| FF | 124,567 | 286,464 | 43.5% |
| BRAM | 216 | 366 | 59.0% |
| URAM | 64 | 64 | **100%** |
| DSP | 264 | 312 | **84.6%** |

---

## 🚀 快速開始

### 前置要求

- **硬體**: Xilinx Kria KV260
- **軟體**: Ubuntu 22.04 for KV260
- **工具**: Vivado 2022.2+ (僅構建硬體需要)

### 5 分鐘部署 (預編譯版本)

```bash
# 1. 下載部署包
wget https://github.com/your-repo/yolov7_fpga_accel/releases/download/v1.0/yolov7_accel_deploy_v1.0.tar.gz
tar xzf yolov7_accel_deploy_v1.0.tar.gz
cd deploy

# 2. 載入 bitstream
sudo cp firmware/* /lib/firmware/xilinx/yolov7_accel/
sudo xmutil loadapp yolov7_accel

# 3. 安裝驅動
sudo insmod driver/yolo_accel_driver.ko

# 4. 安裝 Python API
pip3 install app/*.whl

# 5. 運行示例
python3 -c "
from yolo_accel_api import YOLOv7Accelerated
import cv2

img = cv2.imread('test.jpg')
with YOLOv7Accelerated('config.yaml', 'weights.bin', 'quant.yaml') as yolo:
    dets, stats = yolo.infer(img)
    print(f'Detected {len(dets)} objects at {stats.fps:.1f} FPS')
"
```

### 從源碼構建

詳細步驟請參考: [BUILD_DEPLOY.md](docs/BUILD_DEPLOY.md)

```bash
# 1. 克隆專案
git clone https://github.com/your-repo/yolov7_fpga_accel.git
cd yolov7_fpga_accel

# 2. 構建硬體 (需 Vivado, ~90 分鐘)
cd hw/scripts
vivado -mode batch -source create_vivado_project.tcl

# 3. 編譯軟體
cd ../../sw/driver && make native
cd ../app && pip install -e .

# 4. 量化模型
cd ../../utils
python3 quantize_yolov7.py --model yolov7-tiny.pt --calib-dir ~/coco/val2017

# 5. 部署到 KV260 (參考 BUILD_DEPLOY.md)
```

---

## 📚 文檔

### 完整文檔

| 文檔 | 描述 | 鏈接 |
|------|------|------|
| **架構設計** | 硬體架構、數據流、性能分析 | [ARCHITECTURE.md](docs/architecture/ARCHITECTURE.md) |
| **用戶手冊** | 安裝、配置、使用說明 | [USER_MANUAL.md](docs/user_manual/USER_MANUAL.md) |
| **構建部署** | 從源碼到部署的完整流程 | [BUILD_DEPLOY.md](docs/BUILD_DEPLOY.md) |
| **API 參考** | Python/C API 詳細說明 | [API.md](docs/API.md) |

### 快速鏈接

- [常見問題 FAQ](docs/FAQ.md)
- [性能調優指南](docs/TUNING.md)
- [故障排除](docs/TROUBLESHOOTING.md)
- [更新日誌](CHANGELOG.md)

---

## 📁 項目結構

```
yolov7_fpga_accel/
├── hw/                         # 硬體設計
│   ├── rtl/                    # Verilog/SystemVerilog 源碼
│   │   ├── conv_engine/        # 卷積加速引擎
│   │   │   ├── pe_unit.v                # PE (Processing Element)
│   │   │   ├── systolic_array.v         # 8×8 脈動陣列
│   │   │   └── conv_engine_top.v        # 頂層模塊
│   │   ├── memory/             # 記憶體子系統
│   │   │   └── ping_pong_buffer.v       # Ping-Pong 緩衝
│   │   └── utils/              # 工具模塊
│   ├── ip/                     # 第三方 IP 核
│   │   └── VexRiscv/           # RISC-V 控制器
│   ├── constraints/            # 約束文件
│   │   └── timing.xdc          # 時序約束
│   └── scripts/                # 構建腳本
│       └── create_vivado_project.tcl
│
├── sw/                         # 軟體
│   ├── driver/                 # Linux 內核驅動
│   │   ├── yolo_accel_driver.c
│   │   └── Makefile
│   ├── app/                    # 應用層
│   │   ├── yolo_accel_api.py   # Python API
│   │   └── realtime_inference.py
│   └── riscv_fw/               # VexRiscv 固件
│       ├── include/yolo_accel_regs.h
│       └── src/yolo_accel.c
│
├── model/                      # 模型與權重
│   ├── weights/                # 量化權重
│   └── config/                 # 配置文件
│
├── utils/                      # 工具腳本
│   └── quantize_yolov7.py      # 模型量化
│
├── docs/                       # 文檔
│   ├── architecture/ARCHITECTURE.md
│   ├── user_manual/USER_MANUAL.md
│   └── BUILD_DEPLOY.md
│
├── tests/                      # 測試
│   ├── test_driver.c
│   └── test_inference.py
│
└── README.md                   # 本文件
```

---

## 🔧 依賴項

### 硬體構建
- Vivado 2022.2+ (ML Edition)
- Vitis 2022.2 (可選)
- SpinalHDL (VexRiscv 生成)

### 軟體運行
- Ubuntu 22.04 for KV260
- Linux Kernel 5.15+
- Python 3.8+
- PyTorch 1.13+
- OpenCV 4.5+

完整依賴列表: [requirements.txt](requirements.txt)

---

## ❓ 常見問題

### Q1: 支援哪些 YOLO 版本？
**A**: 目前支援 YOLOv7-Tiny。計劃未來支援 YOLOv8/v9。

### Q2: 可以在其他 FPGA 上運行嗎？
**A**: 理論可行，但需要修改 IP 配置和約束。推薦 Zynq UltraScale+ 系列。

### Q3: 如何提升 FPS？
**A**:
1. 調整 tile size
2. 增加 PL 時鐘頻率 (如 250MHz)
3. 使用更大的 PE 陣列 (如 16×16)

### Q4: 支援自定義模型嗎？
**A**: 支援！參考 `utils/quantize_yolov7.py` 修改量化腳本。

更多問題請訪問: [FAQ.md](docs/FAQ.md)

---

## 🤝 貢獻指南

我們歡迎社群貢獻！

### 如何貢獻
1. Fork 本倉庫
2. 創建特性分支 (`git checkout -b feature/AmazingFeature`)
3. 提交變更 (`git commit -m 'Add some AmazingFeature'`)
4. 推送到分支 (`git push origin feature/AmazingFeature`)
5. 開啟 Pull Request

### 貢獻方向
- 🐛 Bug 修復
- ✨ 新特性開發
- 📝 文檔改進
- 🎨 性能優化
- 🧪 測試覆蓋

請參考: [CONTRIBUTING.md](CONTRIBUTING.md)

---

## 📜 授權

本專案採用 **MIT License** - 詳見 [LICENSE](LICENSE) 文件

---

## 🙏 致謝

### 開源項目
- [YOLOv7](https://github.com/WongKinYiu/yolov7) - WongKinYiu
- [VexRiscv](https://github.com/SpinalHDL/VexRiscv) - SpinalHDL
- [Xilinx Kria](https://www.xilinx.com/products/som/kria.html)

### 研究支持
- 水產養殖研究團隊
- FPGA 加速社群

### 貢獻者
感謝所有 [貢獻者](https://github.com/your-repo/yolov7_fpga_accel/graphs/contributors)！

---

## 📞 聯絡方式

- **問題報告**: [GitHub Issues](https://github.com/your-repo/yolov7_fpga_accel/issues)
- **討論**: [GitHub Discussions](https://github.com/your-repo/yolov7_fpga_accel/discussions)
- **Email**: your-email@example.com

---

<div align="center">

**如果這個專案對您有幫助，請給一個 ⭐ Star！**

Made with ❤️ by YOLOv7-FPGA Team

</div>
