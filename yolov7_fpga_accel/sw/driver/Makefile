# Makefile for YOLOv7 FPGA Accelerator Kernel Driver

# Module name
obj-m := yolo_accel_driver.o

# Kernel source directory (adjust for your system)
KDIR := /lib/modules/$(shell uname -r)/build

# Cross-compile settings (for Kria KV260)
ARCH := arm64
CROSS_COMPILE := aarch64-linux-gnu-

# Build directory
PWD := $(shell pwd)

# Default target
all:
	$(MAKE) -C $(KDIR) M=$(PWD) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) modules

# Native build (on KV260)
native:
	$(MAKE) -C $(KDIR) M=$(PWD) modules

# Clean
clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean
	rm -f *.o *.ko *.mod.* .*.cmd Module.symvers modules.order

# Install module
install:
	$(MAKE) -C $(KDIR) M=$(PWD) modules_install
	depmod -a

# Load module
load:
	sudo insmod yolo_accel_driver.ko

# Unload module
unload:
	sudo rmmod yolo_accel_driver

# Show module info
info:
	modinfo yolo_accel_driver.ko

.PHONY: all native clean install load unload info
