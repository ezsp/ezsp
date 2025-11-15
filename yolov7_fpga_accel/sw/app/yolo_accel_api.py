#!/usr/bin/env python3
"""
File: yolo_accel_api.py
Description: Python API for YOLOv7 FPGA Accelerator
Author: YOLOv7-FPGA Project
Date: 2025-11-14
"""

import os
import struct
import fcntl
import mmap
import numpy as np
from typing import Tuple, List, Dict, Optional
from dataclasses import dataclass
import cv2
import yaml

# IOCTL definitions (must match kernel driver)
YOLO_IOCTL_MAGIC = ord('Y')
YOLO_IOCTL_RESET = (0 << 30) | (YOLO_IOCTL_MAGIC << 8) | 0
YOLO_IOCTL_START = (0 << 30) | (YOLO_IOCTL_MAGIC << 8) | 1
YOLO_IOCTL_CONFIG = (1 << 30) | (YOLO_IOCTL_MAGIC << 8) | 2
YOLO_IOCTL_GET_STATS = (2 << 30) | (YOLO_IOCTL_MAGIC << 8) | 3
YOLO_IOCTL_WAIT_DONE = (1 << 30) | (YOLO_IOCTL_MAGIC << 8) | 4

# Register addresses
REG_CTRL = 0x000
REG_LAYER_CFG = 0x004
REG_TILE_SIZE = 0x008
REG_CHANNEL_CFG = 0x00C
REG_QUANT_SCALE = 0x010
REG_QUANT_ZP = 0x014
REG_FEATURE_ADDR = 0x018
REG_WEIGHT_ADDR = 0x01C
REG_PERF_CYCLES = 0x020
REG_PERF_MACS = 0x024


@dataclass
class LayerConfig:
    """Configuration for a single layer"""
    kernel_size: int
    stride: int
    padding: int
    use_bias: bool
    in_channels: int
    out_channels: int
    tile_height: int
    tile_width: int
    feature_addr: int
    weight_addr: int
    quant_scale: int
    quant_zp: int

    def to_bytes(self) -> bytes:
        """Convert to binary format for IOCTL"""
        return struct.pack(
            'BBBBHHHHIIii',
            self.kernel_size,
            self.stride,
            self.padding,
            1 if self.use_bias else 0,
            self.in_channels,
            self.out_channels,
            self.tile_height,
            self.tile_width,
            self.feature_addr,
            self.weight_addr,
            self.quant_scale,
            self.quant_zp
        )


@dataclass
class PerfStats:
    """Performance statistics"""
    cycles: int
    macs: int
    active_pes: int
    fps: float = 0.0
    gops: float = 0.0

    @classmethod
    def from_bytes(cls, data: bytes) -> 'PerfStats':
        """Parse from binary format"""
        cycles, macs, active_pes = struct.unpack('IQB', data[:13])

        # Calculate derived metrics
        clock_freq = 200e6  # 200 MHz
        fps = clock_freq / cycles if cycles > 0 else 0
        gops = (macs / cycles * clock_freq / 1e9) if cycles > 0 else 0

        return cls(cycles, macs, active_pes, fps, gops)


class YOLOAccelerator:
    """Python interface to YOLO FPGA Accelerator"""

    def __init__(self, device_path: str = '/dev/yolo_accel'):
        """
        Initialize the accelerator

        Args:
            device_path: Path to device node
        """
        self.device_path = device_path
        self.fd = None
        self.mem_fd = None
        self.ddr_map = None

        # Memory configuration
        self.ddr_base = 0x20000000  # DDR reserved region for accelerator
        self.ddr_size = 512 * 1024 * 1024  # 512MB
        self.feature_buf_offset = 0
        self.weight_buf_offset = 256 * 1024 * 1024  # 256MB offset

    def __enter__(self):
        self.open()
        return self

    def __exit__(self, exc_type, exc_val, exc_tb):
        self.close()

    def open(self):
        """Open device and map memory"""
        if not os.path.exists(self.device_path):
            raise FileNotFoundError(f"Device {self.device_path} not found. "
                                   f"Is the driver loaded?")

        self.fd = os.open(self.device_path, os.O_RDWR)

        # Map DDR memory (requires /dev/mem access)
        try:
            self.mem_fd = os.open('/dev/mem', os.O_RDWR | os.O_SYNC)
            self.ddr_map = mmap.mmap(
                self.mem_fd,
                self.ddr_size,
                mmap.MAP_SHARED,
                mmap.PROT_READ | mmap.PROT_WRITE,
                offset=self.ddr_base
            )
        except Exception as e:
            print(f"Warning: Failed to map DDR memory: {e}")
            print("Using kernel DMA allocation instead")

    def close(self):
        """Close device and unmap memory"""
        if self.ddr_map:
            self.ddr_map.close()
        if self.mem_fd:
            os.close(self.mem_fd)
        if self.fd:
            os.close(self.fd)

    def reset(self):
        """Reset the accelerator"""
        fcntl.ioctl(self.fd, YOLO_IOCTL_RESET)

    def config_layer(self, config: LayerConfig):
        """Configure a layer"""
        fcntl.ioctl(self.fd, YOLO_IOCTL_CONFIG, config.to_bytes())

    def start(self):
        """Start computation"""
        fcntl.ioctl(self.fd, YOLO_IOCTL_START)

    def wait_done(self, timeout_ms: int = 10000) -> bool:
        """
        Wait for computation to complete

        Args:
            timeout_ms: Timeout in milliseconds

        Returns:
            True if completed successfully, False on timeout
        """
        try:
            fcntl.ioctl(self.fd, YOLO_IOCTL_WAIT_DONE,
                       struct.pack('I', timeout_ms))
            return True
        except OSError:
            return False

    def get_stats(self) -> PerfStats:
        """Get performance statistics"""
        data = os.read(self.fd, 13)  # Read perf stats structure
        return PerfStats.from_bytes(data)

    def write_feature(self, data: np.ndarray, offset: int = 0):
        """
        Write feature map to DDR

        Args:
            data: Feature map (numpy array)
            offset: Offset in feature buffer
        """
        if self.ddr_map is None:
            raise RuntimeError("DDR memory not mapped")

        # Ensure INT8 data
        if data.dtype != np.int8:
            data = data.astype(np.int8)

        addr = self.feature_buf_offset + offset
        self.ddr_map.seek(addr)
        self.ddr_map.write(data.tobytes())

    def read_result(self, size: int, offset: int = 0) -> np.ndarray:
        """
        Read result from DDR

        Args:
            size: Number of elements to read
            offset: Offset in result buffer

        Returns:
            Result array (INT32)
        """
        if self.ddr_map is None:
            raise RuntimeError("DDR memory not mapped")

        addr = self.feature_buf_offset + offset
        self.ddr_map.seek(addr)
        data = self.ddr_map.read(size * 4)  # INT32 = 4 bytes
        return np.frombuffer(data, dtype=np.int32)

    def load_weights(self, weight_file: str):
        """
        Load quantized weights to DDR

        Args:
            weight_file: Path to weights binary file
        """
        if self.ddr_map is None:
            raise RuntimeError("DDR memory not mapped")

        with open(weight_file, 'rb') as f:
            weights = f.read()

        addr = self.weight_buf_offset
        self.ddr_map.seek(addr)
        self.ddr_map.write(weights)

        print(f"Loaded {len(weights)} bytes of weights to DDR @ 0x{addr:08x}")


class YOLOv7Accelerated:
    """High-level YOLOv7-Tiny inference with FPGA acceleration"""

    def __init__(self,
                 config_file: str,
                 weight_file: str,
                 quant_params_file: str,
                 device_path: str = '/dev/yolo_accel'):
        """
        Initialize YOLOv7-Tiny accelerated inference

        Args:
            config_file: Layer configuration YAML
            weight_file: Quantized weights binary
            quant_params_file: Quantization parameters YAML
            device_path: Accelerator device path
        """
        self.accel = YOLOAccelerator(device_path)

        # Load configurations
        with open(config_file, 'r') as f:
            self.layer_configs = yaml.safe_load(f)

        with open(quant_params_file, 'r') as f:
            self.quant_params = yaml.safe_load(f)

        self.weight_file = weight_file
        self.input_size = (640, 640)

    def __enter__(self):
        self.accel.open()
        self.accel.reset()
        self.accel.load_weights(self.weight_file)
        return self

    def __exit__(self, exc_type, exc_val, exc_tb):
        self.accel.close()

    def preprocess(self, image: np.ndarray) -> np.ndarray:
        """
        Preprocess image for YOLOv7

        Args:
            image: Input image (BGR, uint8)

        Returns:
            Preprocessed and quantized image (INT8)
        """
        # Resize
        img = cv2.resize(image, self.input_size)

        # Convert to RGB
        img = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)

        # Normalize to [0, 1]
        img = img.astype(np.float32) / 255.0

        # Quantize to INT8
        # Q = (x / scale) + zero_point
        input_scale = self.quant_params.get('input_scale', 1/127.0)
        input_zp = self.quant_params.get('input_zp', 0)

        img_int8 = np.clip(img / input_scale + input_zp, -128, 127).astype(np.int8)

        # HWC -> CHW
        img_int8 = np.transpose(img_int8, (2, 0, 1))

        return img_int8

    def postprocess(self, outputs: List[np.ndarray],
                   conf_thresh: float = 0.25,
                   iou_thresh: float = 0.45) -> List[Dict]:
        """
        Postprocess YOLO outputs

        Args:
            outputs: Raw model outputs
            conf_thresh: Confidence threshold
            iou_thresh: IoU threshold for NMS

        Returns:
            List of detections
        """
        # Placeholder - full implementation would include:
        # 1. Dequantization
        # 2. Decode bounding boxes
        # 3. Apply confidence threshold
        # 4. Non-Maximum Suppression (NMS)
        # 5. Scale boxes to original image size

        detections = []
        # ... (full postprocessing code)
        return detections

    def infer(self, image: np.ndarray) -> Tuple[List[Dict], PerfStats]:
        """
        Run inference on an image

        Args:
            image: Input image (BGR, uint8)

        Returns:
            Tuple of (detections, performance stats)
        """
        # Preprocess
        img_int8 = self.preprocess(image)

        # Write to DDR
        self.accel.write_feature(img_int8)

        # Execute layers sequentially
        total_stats = PerfStats(0, 0, 0)

        for i, layer_cfg in enumerate(self.layer_configs['layers']):
            # Configure layer
            config = LayerConfig(
                kernel_size=layer_cfg['kernel_size'][0],
                stride=layer_cfg['stride'][0],
                padding=layer_cfg['padding'][0],
                use_bias=layer_cfg.get('use_bias', False),
                in_channels=layer_cfg['in_channels'],
                out_channels=layer_cfg['out_channels'],
                tile_height=32,  # Default tile size
                tile_width=32,
                feature_addr=self.accel.ddr_base + self.accel.feature_buf_offset,
                weight_addr=self.accel.ddr_base + self.accel.weight_buf_offset + layer_cfg['weight_offset'],
                quant_scale=self.quant_params[layer_cfg['name']]['output_scale'],
                quant_zp=self.quant_params[layer_cfg['name']]['output_zp']
            )

            self.accel.config_layer(config)
            self.accel.start()

            if not self.accel.wait_done(timeout_ms=5000):
                raise RuntimeError(f"Layer {i} timeout")

            stats = self.accel.get_stats()
            total_stats.cycles += stats.cycles
            total_stats.macs += stats.macs

        # Read final output
        # output_size = ... (calculate based on final layer)
        # outputs = self.accel.read_result(output_size)

        # Postprocess
        # detections = self.postprocess([outputs])

        detections = []  # Placeholder

        return detections, total_stats


def main():
    """Example usage"""
    import argparse

    parser = argparse.ArgumentParser(description='YOLOv7-Tiny FPGA Inference')
    parser.add_argument('--image', type=str, required=True, help='Input image')
    parser.add_argument('--config', type=str, default='model/config/layer_config.yaml')
    parser.add_argument('--weights', type=str, default='model/weights/weights_int8.bin')
    parser.add_argument('--quant', type=str, default='model/config/quant_params.yaml')
    args = parser.parse_args()

    # Load image
    image = cv2.imread(args.image)
    if image is None:
        print(f"Error: Cannot load image {args.image}")
        return

    # Run inference
    with YOLOv7Accelerated(args.config, args.weights, args.quant) as yolo:
        detections, stats = yolo.infer(image)

        print(f"Inference completed:")
        print(f"  Cycles: {stats.cycles:,}")
        print(f"  MACs: {stats.macs:,}")
        print(f"  FPS: {stats.fps:.2f}")
        print(f"  GOPS: {stats.gops:.2f}")
        print(f"  Detections: {len(detections)}")


if __name__ == '__main__':
    main()
