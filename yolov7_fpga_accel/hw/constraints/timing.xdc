##==============================================================================
## File: timing.xdc
## Description: Timing constraints for YOLOv7-Tiny FPGA Accelerator
## Target: Xilinx Kria KV260 (XCZU5EV-SFVC784-2-I)
##==============================================================================

##==============================================================================
## Clock Constraints
##==============================================================================

# Primary Clock from PS (PL0) - 200 MHz
create_clock -period 5.000 -name clk_pl_0 [get_pins zynq_ultra_ps_e_0/pl_clk0]
set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets clk_pl_0]

# Optional: Secondary clock for different domains (if needed)
# create_clock -period 10.000 -name clk_pl_1 [get_pins zynq_ultra_ps_e_0/pl_clk1]

##==============================================================================
## Clock Groups (Asynchronous Clocks)
##==============================================================================

# Separate PS and PL clock domains
set_clock_groups -asynchronous \
    -group [get_clocks clk_pl_0] \
    -group [get_clocks -of_objects [get_pins zynq_ultra_ps_e_0/SAXIHP0_ACLK]]

##==============================================================================
## Input/Output Delays (AXI Interfaces)
##==============================================================================

# AXI4-Lite Interface (Control)
set_input_delay -clock clk_pl_0 -max 2.0 [get_ports s_axi_*]
set_input_delay -clock clk_pl_0 -min 0.5 [get_ports s_axi_*]
set_output_delay -clock clk_pl_0 -max 2.0 [get_ports s_axi_*]
set_output_delay -clock clk_pl_0 -min 0.5 [get_ports s_axi_*]

# AXI4-Stream Interface (Data)
set_input_delay -clock clk_pl_0 -max 2.0 [get_ports s_axis_*]
set_input_delay -clock clk_pl_0 -min 0.5 [get_ports s_axis_*]
set_output_delay -clock clk_pl_0 -max 2.0 [get_ports m_axis_*]
set_output_delay -clock clk_pl_0 -min 0.5 [get_ports m_axis_*]

##==============================================================================
## False Paths
##==============================================================================

# Reset paths (asynchronous reset, no timing needed)
set_false_path -from [get_ports aresetn]
set_false_path -to [get_pins */rst_n]

# Status/Control register paths (multi-cycle by nature)
set_false_path -from [get_cells -hierarchical *reg_ctrl*] -to [get_cells -hierarchical *state*]

# Interrupt signal (asynchronous to receiving logic)
set_false_path -from [get_pins */interrupt] -to [get_pins zynq_ultra_ps_e_0/pl_ps_irq0]

##==============================================================================
## Multi-Cycle Paths
##==============================================================================

# AXI register read can take 2 cycles
set_multicycle_path -setup 2 -from [get_cells -hierarchical *reg_*] -to [get_ports s_axi_rdata*]
set_multicycle_path -hold 1 -from [get_cells -hierarchical *reg_*] -to [get_ports s_axi_rdata*]

# PE accumulator has 2-cycle latency
set_multicycle_path -setup 2 -from [get_cells -hierarchical */pe_inst/acc_out*] -to [get_cells -hierarchical */results*]
set_multicycle_path -hold 1 -from [get_cells -hierarchical */pe_inst/acc_out*] -to [get_cells -hierarchical */results*]

##==============================================================================
## Physical Constraints
##==============================================================================

# Place systolic array PEs close together to minimize routing delay
set_property LOC SLICE_X50Y100 [get_cells systolic_inst/gen_row[0].gen_col[0].pe_inst]
set_property LOC SLICE_X50Y101 [get_cells systolic_inst/gen_row[0].gen_col[1].pe_inst]
# ... (would need to specify for all 64 PEs in practice)

# Use DSP48E2 for PE multipliers
set_property USE_DSP48 yes [get_cells -hierarchical *pe_inst*product*]

# Force URAM for ping-pong buffers
set_property RAM_STYLE ULTRA [get_cells -hierarchical *feature_buffer*]

# Force BRAM for weight buffer
set_property RAM_STYLE BLOCK [get_cells -hierarchical *weight_buffer*]

##==============================================================================
## Power Optimization
##==============================================================================

# Enable clock gating for idle PEs
set_property CLOCK_GATING yes [get_cells systolic_inst]

# Set power optimization strategy
set_property POWER_OPT_DESIGN high [current_design]

##==============================================================================
## Timing Exceptions for Performance Counters
##==============================================================================

# Performance counters don't need strict timing
set_false_path -from [get_cells -hierarchical *reg_perf_*] -to [get_ports s_axi_rdata*]

##==============================================================================
## CDC (Clock Domain Crossing) Constraints
##==============================================================================

# If VexRiscv runs on different clock, add CDC constraints
# set_max_delay -datapath_only -from [get_cells vexriscv_ctrl_0/*] -to [get_cells conv_accel_0/*] 10.0

##==============================================================================
## Report Generation Commands (for post-implementation)
##==============================================================================

# Uncomment during implementation
# report_timing_summary -file timing_summary.rpt
# report_utilization -file utilization.rpt
# report_power -file power.rpt
