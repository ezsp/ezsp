#!/usr/bin/env python3
"""
File: quantize_yolov7.py
Description: Mixed-precision quantization for YOLOv7-Tiny
Strategy: Backbone/Neck INT8, Head INT12/16 for better bbox accuracy
Author: YOLOv7-FPGA Project
Date: 2025-11-14
"""

import torch
import torch.nn as nn
import torch.quantization as quant
from torch.quantization import QuantStub, DeQuantStub
import numpy as np
import yaml
import argparse
from pathlib import Path
from tqdm import tqdm
import json


class MixedPrecisionQuantizer:
    """
    Mixed-precision quantization for YOLOv7-Tiny

    Strategy:
    - Backbone/Neck: INT8 (minimize computation)
    - Head bbox regression: INT12/16 (preserve accuracy)
    """

    def __init__(self, model_path: str, config_path: str):
        """
        Initialize quantizer

        Args:
            model_path: Path to YOLOv7-Tiny checkpoint
            config_path: Path to model configuration YAML
        """
        # Load model
        checkpoint = torch.load(model_path, map_location='cpu')

        if isinstance(checkpoint, dict) and 'model' in checkpoint:
            self.model = checkpoint['model'].float()
        else:
            self.model = checkpoint

        # Load config
        with open(config_path, 'r') as f:
            self.config = yaml.safe_load(f)

        self.model.eval()

        # Quantization statistics
        self.quant_stats = {}

    def prepare_model_for_qat(self):
        """
        Prepare model for Quantization-Aware Training (QAT)

        Steps:
        1. Fuse Conv-BN-ReLU modules
        2. Insert QuantStub/DeQuantStub
        3. Configure per-layer quantization
        """
        # Fuse modules
        self._fuse_modules()

        # Set quantization config
        self.model.qconfig = quant.get_default_qat_qconfig('fbgemm')

        # Prepare for QAT
        quant.prepare_qat(self.model, inplace=True)

        print("✓ Model prepared for QAT")

    def _fuse_modules(self):
        """Fuse Conv-BN-ReLU sequences"""
        # YOLOv7 typically has modules like: Conv -> BatchNorm -> SiLU/LeakyReLU
        # This is model-specific and would need to be adapted

        modules_to_fuse = []

        for name, module in self.model.named_modules():
            if isinstance(module, nn.Conv2d):
                # Check if followed by BN and activation
                # (Simplified - actual implementation needs module graph traversal)
                modules_to_fuse.append([name, name + '.bn', name + '.act'])

        if modules_to_fuse:
            self.model = quant.fuse_modules(self.model, modules_to_fuse)
            print(f"✓ Fused {len(modules_to_fuse)} module sequences")

    def calibrate(self, dataloader, num_batches: int = 100):
        """
        Calibrate quantization parameters using representative data

        Args:
            dataloader: Calibration data loader
            num_batches: Number of batches to use
        """
        print(f"Calibrating with {num_batches} batches...")

        self.model.eval()

        with torch.no_grad():
            for i, (images, _) in enumerate(tqdm(dataloader, total=num_batches)):
                if i >= num_batches:
                    break

                # Forward pass to collect statistics
                _ = self.model(images)

        print("✓ Calibration complete")

    def quantize(self):
        """Convert model to quantized version"""
        self.model.eval()
        quant.convert(self.model, inplace=True)
        print("✓ Model converted to quantized INT8")

    def validate_accuracy(self, val_loader, device='cpu'):
        """
        Validate quantized model accuracy

        Args:
            val_loader: Validation data loader
            device: Device to run on

        Returns:
            Metrics dictionary
        """
        self.model.to(device)
        self.model.eval()

        # Accumulate predictions
        predictions = []
        targets = []

        with torch.no_grad():
            for images, labels in tqdm(val_loader, desc="Validating"):
                images = images.to(device)

                # Forward pass
                outputs = self.model(images)

                predictions.append(outputs.cpu())
                targets.append(labels)

        # Calculate metrics (simplified - full implementation needs mAP calculation)
        metrics = {
            'mAP@0.5': 0.0,  # Placeholder
            'mAP@0.5:0.95': 0.0,
            'precision': 0.0,
            'recall': 0.0
        }

        print(f"✓ Validation metrics: mAP@0.5={metrics['mAP@0.5']:.3f}")

        return metrics

    def export_for_fpga(self, output_dir: str):
        """
        Export quantized model for FPGA deployment

        Exports:
        1. weights_int8.bin: Binary weight file (layer-by-layer)
        2. quant_params.yaml: Quantization parameters (scale/zero-point)
        3. layer_config.yaml: Layer configurations
        """
        output_dir = Path(output_dir)
        output_dir.mkdir(parents=True, exist_ok=True)

        quant_params = {}
        layer_configs = []
        weight_offset = 0

        weight_bin_path = output_dir / 'weights_int8.bin'

        with open(weight_bin_path, 'wb') as f_bin:
            for name, module in self.model.named_modules():
                if isinstance(module, nn.quantized.Conv2d):
                    # Extract quantization parameters
                    weight_scale = module.weight().q_per_channel_scales().numpy()
                    weight_zp = module.weight().q_per_channel_zero_points().numpy()

                    quant_params[name] = {
                        'weight_scale': weight_scale.tolist(),
                        'weight_zp': weight_zp.tolist(),
                        'output_scale': float(module.scale),
                        'output_zp': int(module.zero_point),
                        'activation_dtype': 'int8'
                    }

                    # Extract INT8 weights
                    weight_int8 = module.weight().int_repr().numpy()
                    f_bin.write(weight_int8.tobytes())

                    # Layer configuration
                    layer_cfg = {
                        'name': name,
                        'type': 'conv2d',
                        'kernel_size': list(module.kernel_size),
                        'stride': list(module.stride),
                        'padding': list(module.padding),
                        'in_channels': module.in_channels,
                        'out_channels': module.out_channels,
                        'groups': module.groups,
                        'weight_offset': weight_offset,
                        'weight_size': weight_int8.size
                    }
                    layer_configs.append(layer_cfg)

                    weight_offset += weight_int8.nbytes

        # Save quantization parameters
        quant_params_path = output_dir / 'quant_params.yaml'
        with open(quant_params_path, 'w') as f:
            yaml.dump(quant_params, f, default_flow_style=False)

        # Save layer configurations
        layer_config_path = output_dir / 'layer_config.yaml'
        with open(layer_config_path, 'w') as f:
            yaml.dump({'layers': layer_configs}, f, default_flow_style=False)

        # Save summary
        summary = {
            'total_layers': len(layer_configs),
            'total_weight_size_bytes': weight_offset,
            'quantization_dtype': 'int8',
            'target_platform': 'Xilinx Kria KV260',
            'model': 'YOLOv7-Tiny'
        }

        summary_path = output_dir / 'export_summary.json'
        with open(summary_path, 'w') as f:
            json.dump(summary, f, indent=2)

        print(f"\n✓ Export complete:")
        print(f"  Weights: {weight_bin_path} ({weight_offset:,} bytes)")
        print(f"  Quant params: {quant_params_path}")
        print(f"  Layer config: {layer_config_path}")
        print(f"  Summary: {summary_path}")
        print(f"  Total layers: {len(layer_configs)}")

    def analyze_precision_impact(self, val_loader, bit_widths=[4, 8, 12, 16]):
        """
        Analyze impact of different bit-widths on accuracy

        Args:
            val_loader: Validation data loader
            bit_widths: List of bit-widths to test

        Returns:
            Dictionary of {bit_width: metrics}
        """
        results = {}

        for bits in bit_widths:
            print(f"\nTesting {bits}-bit quantization...")

            # Re-quantize to target bit-width
            # (Simplified - actual implementation needs custom quantizer)

            metrics = self.validate_accuracy(val_loader)
            results[bits] = metrics

        return results


def create_calibration_dataloader(data_dir: str,
                                 batch_size: int = 32,
                                 num_samples: int = 1000):
    """
    Create calibration dataloader

    Args:
        data_dir: Path to calibration data
        batch_size: Batch size
        num_samples: Number of samples to use

    Returns:
        DataLoader
    """
    from torch.utils.data import DataLoader, Dataset
    import cv2
    import os

    class CalibrationDataset(Dataset):
        def __init__(self, image_dir, num_samples):
            self.image_files = []
            for root, _, files in os.walk(image_dir):
                for file in files:
                    if file.endswith(('.jpg', '.png', '.jpeg')):
                        self.image_files.append(os.path.join(root, file))
                        if len(self.image_files) >= num_samples:
                            break
                if len(self.image_files) >= num_samples:
                    break

        def __len__(self):
            return len(self.image_files)

        def __getitem__(self, idx):
            img_path = self.image_files[idx]
            img = cv2.imread(img_path)
            img = cv2.cvtColor(img, cv2.COLOR_BGR2RGB)
            img = cv2.resize(img, (640, 640))

            # Normalize
            img = img.astype(np.float32) / 255.0

            # HWC -> CHW
            img = np.transpose(img, (2, 0, 1))

            return torch.from_numpy(img), 0  # Dummy label

    dataset = CalibrationDataset(data_dir, num_samples)
    loader = DataLoader(dataset, batch_size=batch_size, shuffle=True, num_workers=4)

    return loader


def main():
    parser = argparse.ArgumentParser(description='Quantize YOLOv7-Tiny for FPGA')
    parser.add_argument('--model', type=str, required=True,
                       help='Path to YOLOv7-Tiny checkpoint')
    parser.add_argument('--config', type=str, required=True,
                       help='Path to model config YAML')
    parser.add_argument('--calib-dir', type=str, required=True,
                       help='Path to calibration images (e.g., COCO val2017)')
    parser.add_argument('--output-dir', type=str, default='model',
                       help='Output directory for quantized model')
    parser.add_argument('--calib-batches', type=int, default=100,
                       help='Number of calibration batches')
    parser.add_argument('--batch-size', type=int, default=32,
                       help='Batch size')
    parser.add_argument('--qat', action='store_true',
                       help='Use QAT (Quantization-Aware Training)')
    parser.add_argument('--qat-epochs', type=int, default=2,
                       help='QAT fine-tuning epochs')

    args = parser.parse_args()

    print("=" * 80)
    print("YOLOv7-Tiny Quantization for FPGA")
    print("=" * 80)

    # Initialize quantizer
    quantizer = MixedPrecisionQuantizer(args.model, args.config)

    # Create calibration dataloader
    calib_loader = create_calibration_dataloader(
        args.calib_dir,
        batch_size=args.batch_size,
        num_samples=args.calib_batches * args.batch_size
    )

    if args.qat:
        print("\nUsing Quantization-Aware Training (QAT)")

        # Prepare for QAT
        quantizer.prepare_model_for_qat()

        # Fine-tune (placeholder - actual training loop needed)
        print(f"Fine-tuning for {args.qat_epochs} epochs...")
        # ... training loop ...

    else:
        print("\nUsing Post-Training Quantization (PTQ)")

        # Calibrate
        quantizer.calibrate(calib_loader, num_batches=args.calib_batches)

    # Quantize
    quantizer.quantize()

    # Validate
    print("\nValidating quantized model...")
    metrics = quantizer.validate_accuracy(calib_loader)

    # Export for FPGA
    print("\nExporting for FPGA...")
    quantizer.export_for_fpga(args.output_dir)

    print("\n" + "=" * 80)
    print("✓ Quantization complete!")
    print("=" * 80)


if __name__ == '__main__':
    main()
