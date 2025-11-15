# YOLOv7-Tiny FPGA Accelerator - 構建與部署指南

## 文檔版本
- **版本**: 1.0
- **日期**: 2025-11-14
- **目標**: 從源碼到部署的完整流程

---

## 目錄
1. [環境準備](#環境準備)
2. [硬體構建流程](#硬體構建流程)
3. [軟體編譯](#軟體編譯)
4. [部署到 KV260](#部署到-kv260)
5. [驗證與測試](#驗證與測試)
6. [CI/CD 集成](#cicd-集成)

---

## 1. 環境準備

### 1.1 開發主機要求

**硬體**:
- CPU: Intel i7/Xeon 或 AMD Ryzen 7 以上
- RAM: ≥32GB (64GB 建議)
- 磁盤: ≥200GB 可用空間 (SSD 建議)
- OS: Ubuntu 20.04/22.04 LTS

**軟體**:
- Vivado 2022.2 或更新版本
- Vitis 2022.2 (可選)
- GCC 9.0+
- Python 3.8+

### 1.2 安裝 Vivado

```bash
# 1. 下載 Vivado ML Edition
# 訪問: https://www.xilinx.com/support/download.html

# 2. 安裝
chmod +x Xilinx_Unified_2022.2_1014_8888_Lin64.bin
sudo ./Xilinx_Unified_2022.2_1014_8888_Lin64.bin

# 安裝選項:
# ✓ Vivado ML Enterprise
# ✓ Kria SOM support
# ✓ Install Cable Drivers

# 3. 設置環境變量
echo 'source /tools/Xilinx/Vivado/2022.2/settings64.sh' >> ~/.bashrc
source ~/.bashrc

# 4. 驗證
vivado -version
# 輸出: Vivado v2022.2 (64-bit)
```

### 1.3 安裝 RISC-V Toolchain

```bash
# 1. 克隆倉庫
cd ~/tools
git clone --recursive https://github.com/riscv/riscv-gnu-toolchain
cd riscv-gnu-toolchain

# 2. 安裝依賴
sudo apt-get install -y \
    autoconf automake autotools-dev curl python3 \
    libmpc-dev libmpfr-dev libgmp-dev gawk build-essential \
    bison flex texinfo gperf libtool patchutils bc \
    zlib1g-dev libexpat-dev

# 3. 配置並構建 (RV32IM)
./configure --prefix=/opt/riscv --with-arch=rv32im --with-abi=ilp32
sudo make -j$(nproc)  # 需要 2-3 小時

# 4. 設置 PATH
echo 'export PATH=/opt/riscv/bin:$PATH' >> ~/.bashrc
source ~/.bashrc

# 5. 驗證
riscv32-unknown-elf-gcc --version
```

### 1.4 安裝 SpinalHDL (VexRiscv 生成)

```bash
# 1. 安裝 Java/Scala
sudo apt install -y default-jdk scala sbt

# 2. 克隆 VexRiscv
cd ~/tools
git clone https://github.com/SpinalHDL/VexRiscv.git
cd VexRiscv

# 3. 編譯
sbt compile

# 4. 測試生成 Verilog
sbt "runMain vexriscv.demo.GenSmallest"
# 輸出: VexRiscv.v
```

### 1.5 Python 環境

```bash
# 安裝 Miniconda
wget https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh
bash Miniconda3-latest-Linux-x86_64.sh

# 創建環境
conda create -n yolo_fpga python=3.9
conda activate yolo_fpga

# 安裝依賴
pip install torch torchvision opencv-python numpy pyyaml tqdm
```

---

## 2. 硬體構建流程

### 2.1 生成 VexRiscv 核心

```bash
cd yolov7_fpga_accel/hw/ip

# 使用自定義配置生成
sbt "runMain vexriscv.demo.YoloVexRiscvConfig"

# 驗證生成的 Verilog
ls -lh VexRiscv.v
# 預期: ~3500 lines
```

### 2.2 Vivado 項目構建

#### 方法 1: 使用 TCL 腳本 (推薦)

```bash
cd yolov7_fpga_accel/hw/scripts

# 啟動 Vivado (GUI 模式)
vivado -source create_vivado_project.tcl

# 或 batch 模式
vivado -mode batch -source create_vivado_project.tcl 2>&1 | tee build.log

# 構建過程:
# 1. 創建項目 (~2 分鐘)
# 2. 生成 Block Design (~5 分鐘)
# 3. 運行 Synthesis (~30 分鐘)
# 4. 運行 Implementation (~45 分鐘)
# 5. 生成 Bitstream (~10 分鐘)
# 總計: ~90 分鐘 (取決於主機性能)
```

#### 方法 2: 手動構建 (教學用)

```bash
# 1. 啟動 Vivado GUI
vivado &

# 2. 創建項目
# Tools → Run Tcl Script → create_vivado_project.tcl

# 3. 打開 Block Design
# Flow Navigator → IP INTEGRATOR → Open Block Design

# 4. 驗證設計
# Tools → Validate Design

# 5. 生成 HDL Wrapper
# 右鍵 system.bd → Create HDL Wrapper

# 6. 運行 Synthesis
# Flow Navigator → SYNTHESIS → Run Synthesis

# 7. 運行 Implementation
# Flow Navigator → IMPLEMENTATION → Run Implementation

# 8. 生成 Bitstream
# Flow Navigator → PROGRAM AND DEBUG → Generate Bitstream
```

### 2.3 檢查構建結果

```bash
cd vivado_project/yolov7_accel.runs/impl_1

# 檢查 timing
grep "WNS" timing_summary.rpt
# 預期: WNS >= 0 (Setup time met)

# 檢查資源使用
grep "Slice LUTs" utilization.rpt
# 預期: ~70% (98432/143232)

# 檢查功耗
grep "Total On-Chip Power" power.rpt
# 預期: ~6W (PL only)

# 驗證 bitstream 存在
ls -lh system_wrapper.bit
# 預期: ~15MB
```

### 2.4 導出硬體平台

```bash
# 在 Vivado Tcl Console:
write_hw_platform -fixed -force \
    -file ../yolov7_accel.runs/yolov7_accel.xsa

# 或使用命令行
vivado -mode batch -source export_xsa.tcl
```

---

## 3. 軟體編譯

### 3.1 編譯 VexRiscv 固件

```bash
cd sw/riscv_fw

# 創建 Makefile
cat > Makefile << 'EOF'
CC = riscv32-unknown-elf-gcc
CFLAGS = -march=rv32im -mabi=ilp32 -O2 -Wall
LDFLAGS = -T link.ld -nostartfiles

SRCS = src/yolo_accel.c src/startup.S
OBJS = $(SRCS:.c=.o)
OBJS := $(OBJS:.S=.o)

TARGET = firmware.elf

all: $(TARGET)

$(TARGET): $(OBJS)
	$(CC) $(LDFLAGS) -o $@ $^
	riscv32-unknown-elf-objcopy -O binary $@ firmware.bin
	riscv32-unknown-elf-objdump -D $@ > firmware.dump

%.o: %.c
	$(CC) $(CFLAGS) -c -o $@ $<

%.o: %.S
	$(CC) $(CFLAGS) -c -o $@ $<

clean:
	rm -f $(OBJS) $(TARGET) firmware.bin firmware.dump

.PHONY: all clean
EOF

# 編譯
make clean && make

# 驗證
file firmware.elf
# 輸出: ELF 32-bit LSB executable, UCB RISC-V, version 1 (SYSV)
```

### 3.2 交叉編譯 Kernel Driver

#### 設置交叉編譯環境

```bash
# 安裝 ARM64 工具鏈
sudo apt install -y gcc-aarch64-linux-gnu

# 下載 KV260 kernel 源碼
cd ~/kv260
git clone --depth 1 --branch xlnx_rebase_v5.15_LTS \
    https://github.com/Xilinx/linux-xlnx.git
cd linux-xlnx

# 配置
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- xilinx_zynqmp_defconfig

# 準備模組構建環境
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- modules_prepare
```

#### 編譯驅動

```bash
cd yolov7_fpga_accel/sw/driver

# 編輯 Makefile, 指定 kernel 路徑
export KDIR=~/kv260/linux-xlnx

# 交叉編譯
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-

# 驗證
file yolo_accel_driver.ko
# 輸出: ELF 64-bit LSB relocatable, ARM aarch64
```

### 3.3 編譯 Python Wheel

```bash
cd sw/app

# 創建 setup.py
cat > setup.py << 'EOF'
from setuptools import setup, find_packages

setup(
    name='yolo_accel',
    version='1.0.0',
    packages=find_packages(),
    install_requires=[
        'numpy>=1.21.0',
        'opencv-python>=4.5.0',
        'pyyaml>=6.0',
    ],
    python_requires='>=3.8',
)
EOF

# 構建 wheel
python3 -m build

# 輸出: dist/yolo_accel-1.0.0-py3-none-any.whl
```

---

## 4. 部署到 KV260

### 4.1 準備部署包

```bash
# 創建部署目錄
cd yolov7_fpga_accel
mkdir -p deploy/firmware deploy/driver deploy/app deploy/model

# 拷貝文件
cp hw/vivado_project/yolov7_accel.runs/impl_1/system_wrapper.bit \
   deploy/firmware/yolov7_accel.bit.bin

cp hw/vivado_project/yolov7_accel.xsa \
   deploy/firmware/

cp sw/driver/yolo_accel_driver.ko deploy/driver/

cp sw/app/dist/*.whl deploy/app/

cp model/*.bin model/*.yaml deploy/model/

# 打包
tar czf yolov7_accel_deploy_v1.0.tar.gz deploy/
```

### 4.2 傳輸到 KV260

```bash
# 方法 1: SCP
scp yolov7_accel_deploy_v1.0.tar.gz ubuntu@192.168.1.100:~

# 方法 2: USB 驅動
# 拷貝到 USB 驅動並插入 KV260

# 方法 3: SD 卡
# 拷貝到 SD 卡的 /home/ubuntu 目錄
```

### 4.3 KV260 上安裝

```bash
# 在 KV260 上執行
ssh ubuntu@192.168.1.100

# 解壓
cd ~
tar xzf yolov7_accel_deploy_v1.0.tar.gz
cd deploy

# 1. 安裝 firmware
sudo mkdir -p /lib/firmware/xilinx/yolov7_accel
sudo cp firmware/yolov7_accel.bit.bin /lib/firmware/xilinx/yolov7_accel/

# 創建 shell.json
sudo cat > /lib/firmware/xilinx/yolov7_accel/shell.json << EOF
{
    "shell_type": "XRT_FLAT",
    "num_slots": "1"
}
EOF

# 2. 載入 bitstream
sudo xmutil loadapp yolov7_accel

# 3. 安裝驅動
sudo cp driver/yolo_accel_driver.ko /lib/modules/$(uname -r)/kernel/drivers/misc/
sudo depmod -a
sudo modprobe yolo_accel_driver

# 4. 安裝 Python package
pip3 install app/*.whl

# 5. 拷貝模型
mkdir -p ~/yolov7_models
cp model/* ~/yolov7_models/
```

### 4.4 設置開機自啟動

```bash
# 創建 systemd service
sudo cat > /etc/systemd/system/yolo-accel.service << 'EOF'
[Unit]
Description=YOLO FPGA Accelerator
After=network.target

[Service]
Type=oneshot
ExecStart=/usr/bin/xmutil loadapp yolov7_accel
ExecStart=/sbin/modprobe yolo_accel_driver
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

# 啟用服務
sudo systemctl daemon-reload
sudo systemctl enable yolo-accel.service
sudo systemctl start yolo-accel.service

# 驗證
sudo systemctl status yolo-accel.service
```

---

## 5. 驗證與測試

### 5.1 硬體驗證

```bash
# 檢查 bitstream 載入
sudo xmutil listapps
# 應顯示: yolov7_accel [ACTIVE]

# 檢查設備節點
ls -l /dev/yolo_accel
# 應輸出: crw-rw---- ...

# 檢查驅動
lsmod | grep yolo
# 應輸出: yolo_accel_driver ...

# 檢查 dmesg
dmesg | tail -20
# 應包含成功訊息
```

### 5.2 功能測試

```bash
cd ~/deploy/app

# 1. 單張圖片測試
python3 test_single_image.py --image test.jpg

# 2. 性能測試
python3 benchmark.py --iterations 100

# 預期輸出:
# Average FPS: 36.4 ± 1.2
# Average Latency: 27.5 ± 0.9 ms
# Power: 8.2 W

# 3. 壓力測試
python3 stress_test.py --duration 3600  # 1 hour
```

### 5.3 精度測試

```bash
# 使用 COCO val2017
python3 validate_coco.py \
    --data ~/coco/val2017 \
    --ann ~/coco/annotations/instances_val2017.json

# 預期結果:
# mAP@0.5: 0.385 (±0.005)
# mAP@0.5:0.95: 0.210 (±0.003)
```

---

## 6. CI/CD 集成

### 6.1 GitHub Actions 工作流

```yaml
# .github/workflows/build.yml
name: Build and Test

on:
  push:
    branches: [ main, develop ]
  pull_request:
    branches: [ main ]

jobs:
  build-sw:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v3

      - name: Setup Python
        uses: actions/setup-python@v4
        with:
          python-version: '3.9'

      - name: Install dependencies
        run: |
          pip install -r requirements.txt
          pip install pytest

      - name: Run tests
        run: |
          cd sw/app
          pytest tests/

  build-driver:
    runs-on: ubuntu-latest
    container:
      image: ubuntu:22.04
    steps:
      - uses: actions/checkout@v3

      - name: Install build tools
        run: |
          apt-get update
          apt-get install -y gcc-aarch64-linux-gnu make

      - name: Build driver
        run: |
          cd sw/driver
          make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-

  # Hardware build (需要 Vivado license)
  # build-hw:
  #   runs-on: self-hosted
  #   steps:
  #     - uses: actions/checkout@v3
  #     - name: Run Vivado build
  #       run: |
  #         source /tools/Xilinx/Vivado/2022.2/settings64.sh
  #         cd hw/scripts
  #         vivado -mode batch -source create_vivado_project.tcl
```

### 6.2 Docker 容器化

```dockerfile
# Dockerfile.kv260
FROM ubuntu:22.04

# 安裝依賴
RUN apt-get update && apt-get install -y \
    python3 python3-pip \
    libopencv-dev python3-opencv \
    && rm -rf /var/lib/apt/lists/*

# 安裝 Python packages
COPY requirements.txt .
RUN pip3 install -r requirements.txt

# 拷貝應用
COPY sw/app /app
COPY model /models

WORKDIR /app

# 啟動推論服務
CMD ["python3", "inference_server.py"]
```

```bash
# 構建
docker build -t yolov7-fpga:1.0 -f Dockerfile.kv260 .

# 運行 (在 KV260 上)
docker run --device /dev/yolo_accel -p 5000:5000 yolov7-fpga:1.0
```

---

## 7. 故障排除

### 7.1 Vivado 構建失敗

**錯誤**: `[DRC LUTLP-1] Combinatorial Loop Alert`

**解決**:
```tcl
# 在 constraints 中添加
set_property ALLOW_COMBINATORIAL_LOOPS TRUE [get_nets problematic_net]
```

**錯誤**: `Timing constraints are not met`

**解決**:
```tcl
# 降低時鐘頻率
set_property CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {150} [get_bd_cells zynq_ultra_ps_e_0]
```

### 7.2 驅動編譯錯誤

**錯誤**: `implicit declaration of function 'xxx'`

**解決**:
```c
// 添加缺失的 header
#include <linux/module.h>
#include <linux/kernel.h>
// ...
```

### 7.3 部署問題

**錯誤**: `xmutil: command not found`

**解決**:
```bash
# 安裝 xlnx-config
sudo apt update
sudo apt install xlnx-config
```

---

## 附錄

### A. 構建時間估算

| 階段 | 時間 | 硬體需求 |
|------|------|----------|
| VexRiscv 生成 | 2 min | 2GB RAM |
| Vivado Synthesis | 30 min | 16GB RAM |
| Vivado Implementation | 45 min | 32GB RAM |
| Bitstream 生成 | 10 min | - |
| 驅動編譯 | 1 min | - |
| 固件編譯 | 1 min | - |
| **總計** | **~90 min** | **32GB RAM 建議** |

### B. 磁盤空間需求

| 組件 | 大小 |
|------|------|
| Vivado 安裝 | ~50GB |
| VexRiscv 源碼 | ~100MB |
| Vivado 項目 | ~5GB |
| Kernel 源碼 | ~1GB |
| 部署包 | ~50MB |
| **總計** | **~60GB** |

### C. 版本兼容性

| 組件 | 最低版本 | 建議版本 | 最高測試版本 |
|------|----------|----------|--------------|
| Vivado | 2021.2 | 2022.2 | 2023.1 |
| Linux Kernel | 5.10 | 5.15 | 6.1 |
| Python | 3.8 | 3.9 | 3.11 |
| GCC | 9.0 | 11.0 | 12.0 |

---

**構建指南結束**

如有問題請訪問: https://github.com/your-repo/yolov7_fpga_accel/issues
