/*******************************************************************************
 * File: yolo_accel_regs.h
 * Description: Register definitions for YOLOv7 Accelerator
 * Author: YOLOv7-FPGA Project
 * Date: 2025-11-14
 ******************************************************************************/

#ifndef YOLO_ACCEL_REGS_H
#define YOLO_ACCEL_REGS_H

#include <stdint.h>

/*******************************************************************************
 * Base Address
 ******************************************************************************/
#define YOLO_ACCEL_BASE         0xA0000000

/*******************************************************************************
 * Register Offsets
 ******************************************************************************/
#define REG_CTRL                0x000
#define REG_LAYER_CFG           0x004
#define REG_TILE_SIZE           0x008
#define REG_CHANNEL_CFG         0x00C
#define REG_QUANT_SCALE         0x010
#define REG_QUANT_ZP            0x014
#define REG_FEATURE_ADDR        0x018
#define REG_WEIGHT_ADDR         0x01C
#define REG_PERF_CYCLES         0x020
#define REG_PERF_MACS           0x024
#define REG_POWER_STATUS        0x028
#define REG_IRQ_STATUS          0x02C
#define REG_IRQ_ENABLE          0x030

/*******************************************************************************
 * Register Bit Definitions
 ******************************************************************************/

/* REG_CTRL bits */
#define CTRL_START              (1 << 0)
#define CTRL_RESET              (1 << 1)
#define CTRL_POWER_MODE         (1 << 2)
#define CTRL_CLOCK_DIV_SHIFT    4
#define CTRL_CLOCK_DIV_MASK     (0xF << CTRL_CLOCK_DIV_SHIFT)

/* REG_LAYER_CFG bits */
#define LAYER_KERNEL_SIZE_SHIFT 0
#define LAYER_KERNEL_SIZE_MASK  (0xFF << LAYER_KERNEL_SIZE_SHIFT)
#define LAYER_STRIDE_SHIFT      8
#define LAYER_STRIDE_MASK       (0xFF << LAYER_STRIDE_SHIFT)
#define LAYER_PADDING_SHIFT     16
#define LAYER_PADDING_MASK      (0xFF << LAYER_PADDING_SHIFT)
#define LAYER_USE_BIAS          (1 << 24)

/* REG_TILE_SIZE bits */
#define TILE_HEIGHT_SHIFT       0
#define TILE_HEIGHT_MASK        (0xFFFF << TILE_HEIGHT_SHIFT)
#define TILE_WIDTH_SHIFT        16
#define TILE_WIDTH_MASK         (0xFFFF << TILE_WIDTH_SHIFT)

/* REG_CHANNEL_CFG bits */
#define CHANNEL_IN_SHIFT        0
#define CHANNEL_IN_MASK         (0xFFFF << CHANNEL_IN_SHIFT)
#define CHANNEL_OUT_SHIFT       16
#define CHANNEL_OUT_MASK        (0xFFFF << CHANNEL_OUT_SHIFT)

/* REG_IRQ_STATUS bits */
#define IRQ_DONE                (1 << 0)
#define IRQ_ERROR               (1 << 1)

/*******************************************************************************
 * Helper Macros
 ******************************************************************************/
#define YOLO_REG(offset)        (*((volatile uint32_t*)(YOLO_ACCEL_BASE + (offset))))

#define YOLO_WRITE_REG(offset, val)     YOLO_REG(offset) = (val)
#define YOLO_READ_REG(offset)           YOLO_REG(offset)

#define YOLO_SET_BITS(offset, mask)     YOLO_REG(offset) |= (mask)
#define YOLO_CLEAR_BITS(offset, mask)   YOLO_REG(offset) &= ~(mask)

/*******************************************************************************
 * Structure Definitions
 ******************************************************************************/

typedef struct {
    uint8_t  kernel_size;
    uint8_t  stride;
    uint8_t  padding;
    uint8_t  use_bias;
    uint16_t in_channels;
    uint16_t out_channels;
    uint16_t tile_height;
    uint16_t tile_width;
    uint32_t feature_addr;
    uint32_t weight_addr;
    int32_t  quant_scale;
    int32_t  quant_zp;
} yolo_layer_config_t;

typedef struct {
    uint32_t cycles;
    uint64_t macs;
    uint8_t  active_pes;
} yolo_perf_stats_t;

/*******************************************************************************
 * Function Prototypes
 ******************************************************************************/

/**
 * @brief Initialize the YOLO accelerator
 */
void yolo_accel_init(void);

/**
 * @brief Configure a layer
 * @param config Pointer to layer configuration
 */
void yolo_accel_config_layer(const yolo_layer_config_t *config);

/**
 * @brief Start computation
 */
void yolo_accel_start(void);

/**
 * @brief Wait for computation to complete
 * @return 0 on success, -1 on timeout
 */
int yolo_accel_wait_done(uint32_t timeout_ms);

/**
 * @brief Get performance statistics
 * @param stats Pointer to statistics structure
 */
void yolo_accel_get_stats(yolo_perf_stats_t *stats);

/**
 * @brief Reset the accelerator
 */
void yolo_accel_reset(void);

#endif /* YOLO_ACCEL_REGS_H */
