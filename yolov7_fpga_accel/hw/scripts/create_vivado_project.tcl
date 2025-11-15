################################################################################
# File: create_vivado_project.tcl
# Description: Automated Vivado project creation for YOLOv7 FPGA Accelerator
# Target: Xilinx Kria KV260 (xck26-sfvc784-2LV-c)
# Author: YOLOv7-FPGA Project
# Date: 2025-11-14
################################################################################

# Configuration
set proj_name "yolov7_accel"
set proj_dir "./vivado_project"
set part_name "xck26-sfvc784-2LV-c"
set board_part "xilinx.com:kv260_som:part0:1.3"

# Paths
set rtl_dir "../rtl"
set constraints_dir "../constraints"
set ip_dir "../ip"

puts "========================================================================"
puts "  YOLOv7 FPGA Accelerator - Vivado Project Creation"
puts "  Target: Kria KV260"
puts "========================================================================"

################################################################################
# 1. Create Project
################################################################################
puts "\n\[INFO\] Creating Vivado project..."

create_project $proj_name $proj_dir -part $part_name -force
set_property board_part $board_part [current_project]

# Set IP repository paths
set_property ip_repo_paths [list $rtl_dir $ip_dir] [current_project]
update_ip_catalog -rebuild

puts "✓ Project created: $proj_name"

################################################################################
# 2. Create Block Design
################################################################################
puts "\n\[INFO\] Creating Block Design..."

create_bd_design "system"

################################################################################
# 3. Add Zynq UltraScale+ MPSoC
################################################################################
puts "\n\[INFO\] Adding Zynq UltraScale+ MPSoC..."

create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.4 zynq_ultra_ps_e_0

# Apply KV260 preset
apply_bd_automation -rule xilinx.com:bd_rule:zynq_ultra_ps_e -config {apply_board_preset "1" } [get_bd_cells zynq_ultra_ps_e_0]

# Additional PS configuration
set_property -dict [list \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__USE__M_AXI_GP1 {1} \
    CONFIG.PSU__USE__S_AXI_GP2 {1} \
    CONFIG.PSU__USE__S_AXI_GP3 {1} \
    CONFIG.PSU__SAXIGP2__DATA_WIDTH {128} \
    CONFIG.PSU__SAXIGP3__DATA_WIDTH {128} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {200} \
    CONFIG.PSU__CRL_APB__PL1_REF_CTRL__FREQMHZ {100} \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__FPGA_PL1_ENABLE {1} \
    CONFIG.PSU__USE__IRQ0 {1} \
] [get_bd_cells zynq_ultra_ps_e_0]

puts "✓ Zynq MPSoC configured"

################################################################################
# 4. Package Custom RTL as IP
################################################################################
puts "\n\[INFO\] Packaging custom RTL..."

# Import RTL sources
add_files -norecurse [glob -directory "$rtl_dir/conv_engine" *.v]
add_files -norecurse [glob -directory "$rtl_dir/memory" *.v]
add_files -norecurse [glob -directory "$rtl_dir/utils" *.v] -quiet

# Set top module
set_property top conv_engine_top [current_fileset]

# Package IP
ipx::package_project -root_dir $proj_dir/ip_repo/conv_accel_1.0 \
    -vendor xilinx.com -library user -taxonomy /UserIP -import_files -force

# Configure IP
ipx::create_xgui_files [ipx::current_core]
ipx::update_checksums [ipx::current_core]
ipx::save_core [ipx::current_core]

# Add to repository
set_property ip_repo_paths "$proj_dir/ip_repo $rtl_dir $ip_dir" [current_project]
update_ip_catalog -rebuild

puts "✓ Custom RTL packaged as IP"

################################################################################
# 5. Add Custom IP to Block Design
################################################################################
puts "\n\[INFO\] Adding custom accelerator IP..."

create_bd_cell -type ip -vlnv xilinx.com:user:conv_engine_top:1.0 conv_accel_0

puts "✓ Accelerator IP added"

################################################################################
# 6. Add AXI DMA
################################################################################
puts "\n\[INFO\] Adding AXI DMA..."

create_bd_cell -type ip -vlnv xilinx.com:ip:axi_dma:7.1 axi_dma_0

set_property -dict [list \
    CONFIG.c_include_sg {1} \
    CONFIG.c_sg_length_width {23} \
    CONFIG.c_m_axi_mm2s_data_width {128} \
    CONFIG.c_m_axi_s2mm_data_width {128} \
    CONFIG.c_m_axis_mm2s_tdata_width {8} \
    CONFIG.c_s_axis_s2mm_tdata_width {32} \
    CONFIG.c_mm2s_burst_size {256} \
    CONFIG.c_s2mm_burst_size {256} \
] [get_bd_cells axi_dma_0]

puts "✓ AXI DMA configured"

################################################################################
# 7. Add AXI SmartConnect
################################################################################
puts "\n\[INFO\] Adding AXI interconnects..."

# SmartConnect for PS master to PL slaves
create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc_ctrl
set_property -dict [list \
    CONFIG.NUM_SI {2} \
    CONFIG.NUM_MI {2} \
] [get_bd_cells axi_smc_ctrl]

# SmartConnect for PL masters to DDR
create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 axi_smc_ddr
set_property -dict [list \
    CONFIG.NUM_SI {3} \
    CONFIG.NUM_MI {1} \
    CONFIG.NUM_CLKS {1} \
] [get_bd_cells axi_smc_ddr]

puts "✓ AXI interconnects added"

################################################################################
# 8. Add Processor System Reset
################################################################################
puts "\n\[INFO\] Adding reset controllers..."

create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps_200M
create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 rst_ps_100M

puts "✓ Reset controllers added"

################################################################################
# 9. Add Interrupt Concatenation
################################################################################
puts "\n\[INFO\] Adding interrupt logic..."

create_bd_cell -type ip -vlnv xilinx.com:ip:xlconcat:2.1 xlconcat_irq
set_property -dict [list CONFIG.NUM_PORTS {3}] [get_bd_cells xlconcat_irq]

puts "✓ Interrupt concatenation added"

################################################################################
# 10. Make Connections
################################################################################
puts "\n\[INFO\] Connecting blocks..."

# Clock connections
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] \
    [get_bd_pins rst_ps_200M/slowest_sync_clk] \
    [get_bd_pins axi_smc_ctrl/aclk] \
    [get_bd_pins axi_smc_ddr/aclk] \
    [get_bd_pins conv_accel_0/aclk] \
    [get_bd_pins axi_dma_0/s_axi_lite_aclk] \
    [get_bd_pins axi_dma_0/m_axi_sg_aclk] \
    [get_bd_pins axi_dma_0/m_axi_mm2s_aclk] \
    [get_bd_pins axi_dma_0/m_axi_s2mm_aclk]

# Reset connections
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] \
    [get_bd_pins rst_ps_200M/ext_reset_in]

connect_bd_net [get_bd_pins rst_ps_200M/peripheral_aresetn] \
    [get_bd_pins conv_accel_0/aresetn] \
    [get_bd_pins axi_dma_0/axi_resetn] \
    [get_bd_pins axi_smc_ctrl/aresetn] \
    [get_bd_pins axi_smc_ddr/aresetn]

# AXI Control connections
# PS M_AXI_HPM0 -> SmartConnect -> {DMA ctrl, Accel ctrl}
connect_bd_intf_net [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_FPD] \
    [get_bd_intf_pins axi_smc_ctrl/S00_AXI]

connect_bd_intf_net [get_bd_intf_pins axi_smc_ctrl/M00_AXI] \
    [get_bd_intf_pins axi_dma_0/S_AXI_LITE]

connect_bd_intf_net [get_bd_intf_pins axi_smc_ctrl/M01_AXI] \
    [get_bd_intf_pins conv_accel_0/s_axi]

# AXI Data connections
# DMA masters -> SmartConnect -> PS S_AXI_HP0 (DDR)
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_SG] \
    [get_bd_intf_pins axi_smc_ddr/S00_AXI]

connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_MM2S] \
    [get_bd_intf_pins axi_smc_ddr/S01_AXI]

connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXI_S2MM] \
    [get_bd_intf_pins axi_smc_ddr/S02_AXI]

connect_bd_intf_net [get_bd_intf_pins axi_smc_ddr/M00_AXI] \
    [get_bd_intf_pins zynq_ultra_ps_e_0/S_AXI_HP0_FPD]

# AXI-Stream connections
# DMA -> Accelerator -> DMA
connect_bd_intf_net [get_bd_intf_pins axi_dma_0/M_AXIS_MM2S] \
    [get_bd_intf_pins conv_accel_0/s_axis]

connect_bd_intf_net [get_bd_intf_pins conv_accel_0/m_axis] \
    [get_bd_intf_pins axi_dma_0/S_AXIS_S2MM]

# Interrupt connections
connect_bd_net [get_bd_pins axi_dma_0/mm2s_introut] \
    [get_bd_pins xlconcat_irq/In0]

connect_bd_net [get_bd_pins axi_dma_0/s2mm_introut] \
    [get_bd_pins xlconcat_irq/In1]

connect_bd_net [get_bd_pins conv_accel_0/interrupt] \
    [get_bd_pins xlconcat_irq/In2]

connect_bd_net [get_bd_pins xlconcat_irq/dout] \
    [get_bd_pins zynq_ultra_ps_e_0/pl_ps_irq0]

puts "✓ All connections made"

################################################################################
# 11. Address Assignment
################################################################################
puts "\n\[INFO\] Assigning addresses..."

assign_bd_address

# Customize address ranges
set_property offset 0xA0000000 [get_bd_addr_segs {zynq_ultra_ps_e_0/Data/SEG_conv_accel_0_s_axi}]
set_property range 64K [get_bd_addr_segs {zynq_ultra_ps_e_0/Data/SEG_conv_accel_0_s_axi}]

set_property offset 0xA0010000 [get_bd_addr_segs {zynq_ultra_ps_e_0/Data/SEG_axi_dma_0_Reg}]
set_property range 64K [get_bd_addr_segs {zynq_ultra_ps_e_0/Data/SEG_axi_dma_0_Reg}]

puts "✓ Address assignment complete"

################################################################################
# 12. Validate Design
################################################################################
puts "\n\[INFO\] Validating block design..."

validate_bd_design

if {[get_property VALIDATE_STATUS [current_bd_design]] != "OK"} {
    puts "\[ERROR\] Block design validation failed!"
    exit 1
}

save_bd_design

puts "✓ Block design validated"

################################################################################
# 13. Generate HDL Wrapper
################################################################################
puts "\n\[INFO\] Generating HDL wrapper..."

make_wrapper -files [get_files $proj_dir/$proj_name.srcs/sources_1/bd/system/system.bd] -top
add_files -norecurse $proj_dir/$proj_name.gen/sources_1/bd/system/hdl/system_wrapper.v
set_property top system_wrapper [current_fileset]

puts "✓ HDL wrapper generated"

################################################################################
# 14. Add Constraints
################################################################################
puts "\n\[INFO\] Adding constraints..."

add_files -fileset constrs_1 -norecurse $constraints_dir/timing.xdc

puts "✓ Constraints added"

################################################################################
# 15. Run Synthesis
################################################################################
puts "\n\[INFO\] Running synthesis..."

reset_run synth_1
launch_runs synth_1 -jobs 8
wait_on_run synth_1

if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    puts "\[ERROR\] Synthesis failed!"
    exit 1
}

# Open synthesized design
open_run synth_1

# Report resource utilization
report_utilization -file $proj_dir/reports/synth_utilization.rpt

puts "✓ Synthesis complete"

################################################################################
# 16. Run Implementation
################################################################################
puts "\n\[INFO\] Running implementation..."

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1

if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    puts "\[ERROR\] Implementation failed!"
    exit 1
}

# Open implemented design
open_run impl_1

puts "✓ Implementation complete"

################################################################################
# 17. Generate Reports
################################################################################
puts "\n\[INFO\] Generating reports..."

file mkdir $proj_dir/reports

report_timing_summary -file $proj_dir/reports/timing_summary.rpt
report_utilization -file $proj_dir/reports/utilization.rpt
report_power -file $proj_dir/reports/power.rpt
report_drc -file $proj_dir/reports/drc.rpt

puts "✓ Reports generated"

################################################################################
# 18. Export Hardware
################################################################################
puts "\n\[INFO\] Exporting hardware..."

write_hw_platform -fixed -force -file $proj_dir/$proj_name.xsa

puts "✓ Hardware exported: $proj_name.xsa"

################################################################################
# Summary
################################################################################
puts "\n========================================================================"
puts "  Build Summary"
puts "========================================================================"
puts "  Bitstream: $proj_dir/$proj_name.runs/impl_1/system_wrapper.bit"
puts "  XSA: $proj_dir/$proj_name.xsa"
puts "  Reports: $proj_dir/reports/"
puts ""
puts "  Next steps:"
puts "    1. Boot KV260 with generated bitstream"
puts "    2. Load kernel driver: insmod yolo_accel_driver.ko"
puts "    3. Run inference: python3 yolo_accel_api.py"
puts "========================================================================"
puts "✓ Project creation complete!"
puts "========================================================================"
