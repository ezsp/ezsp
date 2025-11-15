/*******************************************************************************
 * File: yolo_accel_driver.c
 * Description: Linux kernel driver for YOLOv7 FPGA Accelerator
 * Target: Xilinx Kria KV260 (Linux 5.15+)
 * Author: YOLOv7-FPGA Project
 * Date: 2025-11-14
 ******************************************************************************/

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/fs.h>
#include <linux/cdev.h>
#include <linux/device.h>
#include <linux/platform_device.h>
#include <linux/of.h>
#include <linux/of_address.h>
#include <linux/io.h>
#include <linux/ioctl.h>
#include <linux/uaccess.h>
#include <linux/interrupt.h>
#include <linux/dma-mapping.h>
#include <linux/slab.h>
#include <linux/wait.h>

/*******************************************************************************
 * Constants and Macros
 ******************************************************************************/
#define DRIVER_NAME             "yolo_accel"
#define DEVICE_NAME             "yolo_accel"
#define CLASS_NAME              "yolo"

#define YOLO_ACCEL_BASE_SIZE    0x10000  // 64KB register space

/* Register offsets (same as hardware) */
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

/* Control bits */
#define CTRL_START              BIT(0)
#define CTRL_RESET              BIT(1)
#define CTRL_POWER_MODE         BIT(2)

/* IRQ bits */
#define IRQ_DONE                BIT(0)
#define IRQ_ERROR               BIT(1)

/*******************************************************************************
 * IOCTL Commands
 ******************************************************************************/
#define YOLO_IOCTL_MAGIC        'Y'

#define YOLO_IOCTL_RESET        _IO(YOLO_IOCTL_MAGIC, 0)
#define YOLO_IOCTL_START        _IO(YOLO_IOCTL_MAGIC, 1)
#define YOLO_IOCTL_CONFIG       _IOW(YOLO_IOCTL_MAGIC, 2, struct yolo_layer_config)
#define YOLO_IOCTL_GET_STATS    _IOR(YOLO_IOCTL_MAGIC, 3, struct yolo_perf_stats)
#define YOLO_IOCTL_WAIT_DONE    _IOW(YOLO_IOCTL_MAGIC, 4, unsigned int)

/*******************************************************************************
 * Data Structures
 ******************************************************************************/

struct yolo_layer_config {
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
};

struct yolo_perf_stats {
    uint32_t cycles;
    uint64_t macs;
    uint8_t  active_pes;
};

struct yolo_accel_device {
    void __iomem        *regs;          /* MMIO registers */
    struct device       *dev;           /* Device pointer */
    struct cdev         cdev;           /* Character device */
    dev_t               devt;           /* Device number */
    struct class        *class;         /* Device class */
    int                 irq;            /* IRQ number */
    wait_queue_head_t   wait_queue;     /* Wait queue for completion */
    bool                irq_done;       /* IRQ completion flag */
    bool                irq_error;      /* IRQ error flag */
    struct mutex        lock;           /* Device mutex */
    dma_addr_t          dma_handle;     /* DMA handle */
    void                *dma_virt;      /* DMA virtual address */
    size_t              dma_size;       /* DMA buffer size */
};

/*******************************************************************************
 * Global Variables
 ******************************************************************************/
static struct yolo_accel_device *yolo_dev = NULL;

/*******************************************************************************
 * Hardware Access Functions
 ******************************************************************************/

static inline void yolo_write_reg(struct yolo_accel_device *dev,
                                  u32 offset, u32 value)
{
    iowrite32(value, dev->regs + offset);
}

static inline u32 yolo_read_reg(struct yolo_accel_device *dev, u32 offset)
{
    return ioread32(dev->regs + offset);
}

static void yolo_reset(struct yolo_accel_device *dev)
{
    yolo_write_reg(dev, REG_CTRL, CTRL_RESET);
    usleep_range(10, 20);
    yolo_write_reg(dev, REG_CTRL, 0);
}

static void yolo_start(struct yolo_accel_device *dev)
{
    u32 ctrl = yolo_read_reg(dev, REG_CTRL);
    yolo_write_reg(dev, REG_CTRL, ctrl | CTRL_START);
}

static void yolo_config_layer(struct yolo_accel_device *dev,
                              const struct yolo_layer_config *config)
{
    u32 layer_cfg, channel_cfg, tile_size;

    layer_cfg = ((u32)config->kernel_size << 0) |
                ((u32)config->stride << 8) |
                ((u32)config->padding << 16) |
                (config->use_bias ? BIT(24) : 0);

    channel_cfg = ((u32)config->in_channels << 0) |
                  ((u32)config->out_channels << 16);

    tile_size = ((u32)config->tile_height << 0) |
                ((u32)config->tile_width << 16);

    yolo_write_reg(dev, REG_LAYER_CFG, layer_cfg);
    yolo_write_reg(dev, REG_CHANNEL_CFG, channel_cfg);
    yolo_write_reg(dev, REG_TILE_SIZE, tile_size);
    yolo_write_reg(dev, REG_FEATURE_ADDR, config->feature_addr);
    yolo_write_reg(dev, REG_WEIGHT_ADDR, config->weight_addr);
    yolo_write_reg(dev, REG_QUANT_SCALE, config->quant_scale);
    yolo_write_reg(dev, REG_QUANT_ZP, config->quant_zp);
}

static void yolo_get_stats(struct yolo_accel_device *dev,
                          struct yolo_perf_stats *stats)
{
    u32 macs_low, macs_high, power_status;

    stats->cycles = yolo_read_reg(dev, REG_PERF_CYCLES);
    macs_low = yolo_read_reg(dev, REG_PERF_MACS);
    macs_high = yolo_read_reg(dev, REG_PERF_MACS + 4);
    stats->macs = ((u64)macs_high << 32) | macs_low;

    power_status = yolo_read_reg(dev, REG_POWER_STATUS);
    stats->active_pes = power_status & 0xFF;
}

/*******************************************************************************
 * Interrupt Handler
 ******************************************************************************/

static irqreturn_t yolo_accel_irq_handler(int irq, void *dev_id)
{
    struct yolo_accel_device *dev = dev_id;
    u32 irq_status;

    irq_status = yolo_read_reg(dev, REG_IRQ_STATUS);

    if (irq_status & IRQ_DONE) {
        dev->irq_done = true;
        wake_up_interruptible(&dev->wait_queue);
    }

    if (irq_status & IRQ_ERROR) {
        dev->irq_error = true;
        dev_err(dev->dev, "Hardware error interrupt\n");
        wake_up_interruptible(&dev->wait_queue);
    }

    /* Clear interrupt */
    yolo_write_reg(dev, REG_IRQ_STATUS, 0);

    return IRQ_HANDLED;
}

/*******************************************************************************
 * File Operations
 ******************************************************************************/

static int yolo_accel_open(struct inode *inode, struct file *file)
{
    if (!yolo_dev)
        return -ENODEV;

    file->private_data = yolo_dev;

    /* Reset IRQ flags */
    yolo_dev->irq_done = false;
    yolo_dev->irq_error = false;

    return 0;
}

static int yolo_accel_release(struct inode *inode, struct file *file)
{
    return 0;
}

static long yolo_accel_ioctl(struct file *file, unsigned int cmd,
                             unsigned long arg)
{
    struct yolo_accel_device *dev = file->private_data;
    struct yolo_layer_config config;
    struct yolo_perf_stats stats;
    unsigned int timeout_ms;
    int ret = 0;

    if (!dev)
        return -ENODEV;

    mutex_lock(&dev->lock);

    switch (cmd) {
    case YOLO_IOCTL_RESET:
        yolo_reset(dev);
        dev->irq_done = false;
        dev->irq_error = false;
        break;

    case YOLO_IOCTL_START:
        dev->irq_done = false;
        dev->irq_error = false;
        yolo_start(dev);
        break;

    case YOLO_IOCTL_CONFIG:
        if (copy_from_user(&config, (void __user *)arg, sizeof(config))) {
            ret = -EFAULT;
            break;
        }
        yolo_config_layer(dev, &config);
        break;

    case YOLO_IOCTL_GET_STATS:
        yolo_get_stats(dev, &stats);
        if (copy_to_user((void __user *)arg, &stats, sizeof(stats))) {
            ret = -EFAULT;
        }
        break;

    case YOLO_IOCTL_WAIT_DONE:
        if (copy_from_user(&timeout_ms, (void __user *)arg, sizeof(timeout_ms))) {
            ret = -EFAULT;
            break;
        }

        /* Wait for completion with timeout */
        ret = wait_event_interruptible_timeout(dev->wait_queue,
                                               dev->irq_done || dev->irq_error,
                                               msecs_to_jiffies(timeout_ms));

        if (ret == 0) {
            ret = -ETIMEDOUT;
        } else if (ret > 0) {
            ret = dev->irq_error ? -EIO : 0;
        }
        break;

    default:
        ret = -EINVAL;
        break;
    }

    mutex_unlock(&dev->lock);

    return ret;
}

static ssize_t yolo_accel_read(struct file *file, char __user *buf,
                               size_t count, loff_t *ppos)
{
    struct yolo_accel_device *dev = file->private_data;
    struct yolo_perf_stats stats;
    size_t size = sizeof(stats);

    if (!dev)
        return -ENODEV;

    if (count < size)
        return -EINVAL;

    mutex_lock(&dev->lock);
    yolo_get_stats(dev, &stats);
    mutex_unlock(&dev->lock);

    if (copy_to_user(buf, &stats, size))
        return -EFAULT;

    return size;
}

static const struct file_operations yolo_accel_fops = {
    .owner          = THIS_MODULE,
    .open           = yolo_accel_open,
    .release        = yolo_accel_release,
    .unlocked_ioctl = yolo_accel_ioctl,
    .read           = yolo_accel_read,
};

/*******************************************************************************
 * Platform Driver Functions
 ******************************************************************************/

static int yolo_accel_probe(struct platform_device *pdev)
{
    struct resource *res;
    int ret;

    dev_info(&pdev->dev, "Probing YOLO accelerator\n");

    /* Allocate device structure */
    yolo_dev = devm_kzalloc(&pdev->dev, sizeof(*yolo_dev), GFP_KERNEL);
    if (!yolo_dev)
        return -ENOMEM;

    yolo_dev->dev = &pdev->dev;
    mutex_init(&yolo_dev->lock);
    init_waitqueue_head(&yolo_dev->wait_queue);

    /* Get register base */
    res = platform_get_resource(pdev, IORESOURCE_MEM, 0);
    if (!res) {
        dev_err(&pdev->dev, "Failed to get memory resource\n");
        return -ENODEV;
    }

    yolo_dev->regs = devm_ioremap_resource(&pdev->dev, res);
    if (IS_ERR(yolo_dev->regs)) {
        dev_err(&pdev->dev, "Failed to map registers\n");
        return PTR_ERR(yolo_dev->regs);
    }

    /* Get IRQ */
    yolo_dev->irq = platform_get_irq(pdev, 0);
    if (yolo_dev->irq < 0) {
        dev_warn(&pdev->dev, "No IRQ specified, using polling mode\n");
    } else {
        ret = devm_request_irq(&pdev->dev, yolo_dev->irq,
                              yolo_accel_irq_handler,
                              IRQF_SHARED, DRIVER_NAME, yolo_dev);
        if (ret) {
            dev_err(&pdev->dev, "Failed to request IRQ %d\n", yolo_dev->irq);
            return ret;
        }
    }

    /* Allocate character device number */
    ret = alloc_chrdev_region(&yolo_dev->devt, 0, 1, DRIVER_NAME);
    if (ret < 0) {
        dev_err(&pdev->dev, "Failed to allocate device number\n");
        return ret;
    }

    /* Initialize character device */
    cdev_init(&yolo_dev->cdev, &yolo_accel_fops);
    yolo_dev->cdev.owner = THIS_MODULE;

    ret = cdev_add(&yolo_dev->cdev, yolo_dev->devt, 1);
    if (ret < 0) {
        dev_err(&pdev->dev, "Failed to add character device\n");
        goto err_cdev_add;
    }

    /* Create device class */
    yolo_dev->class = class_create(THIS_MODULE, CLASS_NAME);
    if (IS_ERR(yolo_dev->class)) {
        dev_err(&pdev->dev, "Failed to create class\n");
        ret = PTR_ERR(yolo_dev->class);
        goto err_class_create;
    }

    /* Create device node */
    device_create(yolo_dev->class, NULL, yolo_dev->devt, NULL, DEVICE_NAME);

    /* Enable DMA */
    dma_set_mask_and_coherent(&pdev->dev, DMA_BIT_MASK(32));

    /* Reset hardware */
    yolo_reset(yolo_dev);

    /* Enable interrupts */
    yolo_write_reg(yolo_dev, REG_IRQ_ENABLE, IRQ_DONE | IRQ_ERROR);

    platform_set_drvdata(pdev, yolo_dev);

    dev_info(&pdev->dev, "YOLO accelerator probed successfully\n");
    dev_info(&pdev->dev, "Device node created: /dev/%s\n", DEVICE_NAME);

    return 0;

err_class_create:
    cdev_del(&yolo_dev->cdev);
err_cdev_add:
    unregister_chrdev_region(yolo_dev->devt, 1);
    return ret;
}

static int yolo_accel_remove(struct platform_device *pdev)
{
    struct yolo_accel_device *dev = platform_get_drvdata(pdev);

    if (!dev)
        return 0;

    /* Disable interrupts */
    yolo_write_reg(dev, REG_IRQ_ENABLE, 0);

    /* Reset hardware */
    yolo_reset(dev);

    /* Remove device */
    device_destroy(dev->class, dev->devt);
    class_destroy(dev->class);
    cdev_del(&dev->cdev);
    unregister_chrdev_region(dev->devt, 1);

    dev_info(&pdev->dev, "YOLO accelerator removed\n");

    return 0;
}

static const struct of_device_id yolo_accel_of_match[] = {
    { .compatible = "xlnx,yolo-accel-1.0", },
    { /* end of list */ },
};
MODULE_DEVICE_TABLE(of, yolo_accel_of_match);

static struct platform_driver yolo_accel_driver = {
    .probe  = yolo_accel_probe,
    .remove = yolo_accel_remove,
    .driver = {
        .name = DRIVER_NAME,
        .of_match_table = yolo_accel_of_match,
    },
};

module_platform_driver(yolo_accel_driver);

/*******************************************************************************
 * Module Information
 ******************************************************************************/
MODULE_LICENSE("GPL");
MODULE_AUTHOR("YOLOv7-FPGA Project");
MODULE_DESCRIPTION("YOLOv7 FPGA Accelerator Driver for Kria KV260");
MODULE_VERSION("1.0");
