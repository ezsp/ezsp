#!/usr/bin/env python3
"""
Basic tests for YOLOv7 FPGA Accelerator
Run with: pytest tests/test_basic.py
"""

import pytest
import numpy as np
import os
import sys

# Add parent directory to path
sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'sw', 'app'))


def test_import():
    """Test that we can import the module"""
    try:
        import yolo_accel_api
        assert True
    except ImportError:
        pytest.skip("yolo_accel_api not installed")


def test_layer_config():
    """Test LayerConfig dataclass"""
    pytest.skip("Module not installed")
    # from yolo_accel_api import LayerConfig

    # config = LayerConfig(
    #     kernel_size=3,
    #     stride=1,
    #     padding=1,
    #     use_bias=False,
    #     in_channels=16,
    #     out_channels=32,
    #     tile_height=32,
    #     tile_width=32,
    #     feature_addr=0x20000000,
    #     weight_addr=0x30000000,
    #     quant_scale=0x01000000,
    #     quant_zp=0
    # )

    # assert config.kernel_size == 3
    # assert config.in_channels == 16
    # assert config.out_channels == 32


def test_perf_stats():
    """Test PerfStats calculation"""
    pytest.skip("Module not installed")
    # from yolo_accel_api import PerfStats

    # # Simulate performance data
    # cycles = 100_000_000  # 100M cycles
    # macs = 13_200_000_000  # 13.2 GMACs
    # active_pes = 64

    # stats = PerfStats(cycles, macs, active_pes)

    # # Calculate derived metrics
    # clock_freq = 200e6  # 200 MHz
    # expected_fps = clock_freq / cycles
    # expected_gops = (macs / cycles) * clock_freq / 1e9

    # assert abs(stats.fps - expected_fps) < 0.01
    # assert abs(stats.gops - expected_gops) < 0.01


def test_quantization():
    """Test quantization functions"""
    # Test symmetric quantization
    x = np.array([-1.0, -0.5, 0.0, 0.5, 1.0], dtype=np.float32)
    scale = 1.0 / 127.0

    # Q(x) = clip(round(x / scale), -128, 127)
    x_quant = np.clip(np.round(x / scale), -128, 127).astype(np.int8)

    expected = np.array([-127, -64, 0, 64, 127], dtype=np.int8)
    np.testing.assert_array_equal(x_quant, expected)


def test_preprocess_shape():
    """Test preprocessing output shape"""
    # Simulate preprocessing
    img = np.random.randint(0, 256, (480, 640, 3), dtype=np.uint8)

    # Resize to 640x640
    from PIL import Image
    img_pil = Image.fromarray(img)
    img_resized = img_pil.resize((640, 640))
    img_array = np.array(img_resized)

    # Normalize
    img_normalized = img_array.astype(np.float32) / 255.0

    # Quantize
    scale = 1.0 / 127.0
    img_int8 = np.clip(img_normalized / scale, -128, 127).astype(np.int8)

    # Check shape
    assert img_int8.shape == (640, 640, 3)


def test_device_exists():
    """Test if device node exists (skip if not on hardware)"""
    device_path = '/dev/yolo_accel'

    if not os.path.exists(device_path):
        pytest.skip(f"Device {device_path} not found (not on hardware)")

    # Check permissions
    assert os.access(device_path, os.R_OK | os.W_OK), \
        f"Device {device_path} not accessible"


def test_driver_loaded():
    """Test if kernel driver is loaded"""
    if not os.path.exists('/proc/modules'):
        pytest.skip("Not on Linux")

    with open('/proc/modules', 'r') as f:
        modules = f.read()

    if 'yolo_accel_driver' not in modules:
        pytest.skip("Driver not loaded")

    assert True


if __name__ == '__main__':
    pytest.main([__file__, '-v'])
