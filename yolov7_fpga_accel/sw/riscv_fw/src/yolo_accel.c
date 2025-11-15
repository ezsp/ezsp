/*******************************************************************************
 * File: yolo_accel.c
 * Description: VexRiscv firmware for YOLOv7 Accelerator control
 * Author: YOLOv7-FPGA Project
 * Date: 2025-11-14
 ******************************************************************************/

#include "yolo_accel_regs.h"
#include <stddef.h>

/*******************************************************************************
 * Private Functions
 ******************************************************************************/

static inline void delay_us(uint32_t us) {
    // Assuming 200MHz clock: 200 cycles per us
    volatile uint32_t count = us * 200;
    while (count--);
}

/*******************************************************************************
 * Public Functions
 ******************************************************************************/

void yolo_accel_init(void) {
    // Reset the accelerator
    YOLO_WRITE_REG(REG_CTRL, CTRL_RESET);
    delay_us(10);
    YOLO_WRITE_REG(REG_CTRL, 0);

    // Clear interrupts
    YOLO_WRITE_REG(REG_IRQ_STATUS, 0);

    // Enable completion interrupt
    YOLO_WRITE_REG(REG_IRQ_ENABLE, IRQ_DONE | IRQ_ERROR);

    // Set default tile size (32x32)
    YOLO_WRITE_REG(REG_TILE_SIZE, (32 << TILE_WIDTH_SHIFT) | (32 << TILE_HEIGHT_SHIFT));
}

void yolo_accel_config_layer(const yolo_layer_config_t *config) {
    if (!config) return;

    // Configure layer parameters
    uint32_t layer_cfg = ((uint32_t)config->kernel_size << LAYER_KERNEL_SIZE_SHIFT) |
                         ((uint32_t)config->stride << LAYER_STRIDE_SHIFT) |
                         ((uint32_t)config->padding << LAYER_PADDING_SHIFT) |
                         (config->use_bias ? LAYER_USE_BIAS : 0);
    YOLO_WRITE_REG(REG_LAYER_CFG, layer_cfg);

    // Configure channels
    uint32_t channel_cfg = ((uint32_t)config->in_channels << CHANNEL_IN_SHIFT) |
                           ((uint32_t)config->out_channels << CHANNEL_OUT_SHIFT);
    YOLO_WRITE_REG(REG_CHANNEL_CFG, channel_cfg);

    // Configure tile size
    uint32_t tile_size = ((uint32_t)config->tile_width << TILE_WIDTH_SHIFT) |
                         ((uint32_t)config->tile_height << TILE_HEIGHT_SHIFT);
    YOLO_WRITE_REG(REG_TILE_SIZE, tile_size);

    // Configure addresses
    YOLO_WRITE_REG(REG_FEATURE_ADDR, config->feature_addr);
    YOLO_WRITE_REG(REG_WEIGHT_ADDR, config->weight_addr);

    // Configure quantization parameters
    YOLO_WRITE_REG(REG_QUANT_SCALE, config->quant_scale);
    YOLO_WRITE_REG(REG_QUANT_ZP, config->quant_zp);
}

void yolo_accel_start(void) {
    // Clear any pending interrupts
    YOLO_WRITE_REG(REG_IRQ_STATUS, 0);

    // Start computation
    YOLO_SET_BITS(REG_CTRL, CTRL_START);
}

int yolo_accel_wait_done(uint32_t timeout_ms) {
    uint32_t timeout_count = timeout_ms * 1000;  // Convert to microseconds

    while (timeout_count--) {
        uint32_t irq_status = YOLO_READ_REG(REG_IRQ_STATUS);

        if (irq_status & IRQ_ERROR) {
            // Error occurred
            YOLO_WRITE_REG(REG_IRQ_STATUS, 0);  // Clear interrupt
            return -2;
        }

        if (irq_status & IRQ_DONE) {
            // Computation complete
            YOLO_WRITE_REG(REG_IRQ_STATUS, 0);  // Clear interrupt
            YOLO_CLEAR_BITS(REG_CTRL, CTRL_START);  // Clear start bit
            return 0;
        }

        delay_us(1);
    }

    // Timeout
    return -1;
}

void yolo_accel_get_stats(yolo_perf_stats_t *stats) {
    if (!stats) return;

    stats->cycles = YOLO_READ_REG(REG_PERF_CYCLES);
    stats->macs = YOLO_READ_REG(REG_PERF_MACS);
    stats->macs |= ((uint64_t)YOLO_READ_REG(REG_PERF_MACS + 4)) << 32;

    uint32_t power_status = YOLO_READ_REG(REG_POWER_STATUS);
    stats->active_pes = power_status & 0xFF;
}

void yolo_accel_reset(void) {
    YOLO_SET_BITS(REG_CTRL, CTRL_RESET);
    delay_us(10);
    YOLO_CLEAR_BITS(REG_CTRL, CTRL_RESET);
}

/*******************************************************************************
 * Layer Scheduling Functions
 ******************************************************************************/

typedef enum {
    YOLO_LAYER_CONV,
    YOLO_LAYER_MAXPOOL,
    YOLO_LAYER_CONCAT,
    YOLO_LAYER_UPSAMPLE
} yolo_layer_type_t;

typedef struct {
    yolo_layer_type_t type;
    yolo_layer_config_t config;
} yolo_layer_desc_t;

/**
 * @brief Calculate optimal tile size based on layer parameters
 */
void calculate_optimal_tile(const yolo_layer_config_t *layer,
                           uint16_t *tile_h, uint16_t *tile_w) {
    // Simplified tile calculation
    // In practice, this would consider:
    // - URAM capacity (512KB per bank)
    // - Input/output channel counts
    // - Kernel size
    // - Feature map dimensions

    uint32_t feature_size = layer->in_channels * sizeof(int8_t);
    uint32_t uram_capacity = 512 * 1024;  // 512KB

    // Conservative estimate: tile should fit with room for weights
    uint16_t max_tile_area = uram_capacity / (2 * feature_size);  // 2x for ping-pong

    // Start with 32x32 and adjust
    *tile_h = 32;
    *tile_w = 32;

    while ((*tile_h * *tile_w) > max_tile_area) {
        if (*tile_h > *tile_w)
            *tile_h /= 2;
        else
            *tile_w /= 2;

        if (*tile_h < 8 || *tile_w < 8) {
            *tile_h = 8;
            *tile_w = 8;
            break;
        }
    }
}

/**
 * @brief Execute a single layer
 */
int execute_layer(const yolo_layer_desc_t *layer_desc) {
    yolo_layer_config_t config = layer_desc->config;

    // Calculate optimal tile size
    calculate_optimal_tile(&config, &config.tile_height, &config.tile_width);

    // Configure the layer
    yolo_accel_config_layer(&config);

    // Start computation
    yolo_accel_start();

    // Wait for completion (10 second timeout)
    int result = yolo_accel_wait_done(10000);

    return result;
}

/**
 * @brief Execute entire YOLOv7-Tiny network
 * @return 0 on success, negative on error
 */
int execute_yolov7_tiny(uint32_t input_addr, uint32_t weight_base_addr) {
    // YOLOv7-Tiny has approximately 50 layers
    // This is a simplified example showing the pattern

    yolo_layer_desc_t layers[5];  // Simplified: only first 5 layers
    int i;

    // Layer 0: Conv 3->16, 3x3, stride=1
    layers[0].type = YOLO_LAYER_CONV;
    layers[0].config.kernel_size = 3;
    layers[0].config.stride = 1;
    layers[0].config.padding = 1;
    layers[0].config.in_channels = 3;
    layers[0].config.out_channels = 16;
    layers[0].config.feature_addr = input_addr;
    layers[0].config.weight_addr = weight_base_addr;
    layers[0].config.quant_scale = 0x01000000;  // Example scale
    layers[0].config.quant_zp = 0;

    // Layer 1: Conv 16->32, 3x3, stride=2
    layers[1].type = YOLO_LAYER_CONV;
    layers[1].config.kernel_size = 3;
    layers[1].config.stride = 2;
    layers[1].config.padding = 1;
    layers[1].config.in_channels = 16;
    layers[1].config.out_channels = 32;
    layers[1].config.feature_addr = input_addr + 0x100000;  // Offset from layer 0 output
    layers[1].config.weight_addr = weight_base_addr + 0x1000;
    layers[1].config.quant_scale = 0x01000000;
    layers[1].config.quant_zp = 0;

    // ... (Continue for all 50+ layers)

    // Execute layers sequentially
    for (i = 0; i < 5; i++) {
        int result = execute_layer(&layers[i]);
        if (result != 0) {
            return result;  // Propagate error
        }
    }

    return 0;
}
