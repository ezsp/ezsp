`timescale 1ns / 1ps
//==============================================================================
// File: conv_engine_top.v
// Description: Top-level Convolution Engine with AXI Interfaces
// Features:
//   - 8x8 Systolic Array (64 PEs)
//   - AXI4-Stream for data (input/output)
//   - AXI4-Lite for control registers
//   - Ping-Pong URAM buffering
//   - Performance counters
//==============================================================================

module conv_engine_top #(
    // Architecture Parameters
    parameter PE_ROWS       = 8,
    parameter PE_COLS       = 8,
    parameter DATA_WIDTH    = 8,
    parameter ACC_WIDTH     = 32,
    parameter ADDR_WIDTH    = 32,

    // Memory Parameters
    parameter WEIGHT_DEPTH  = 262144,   // 2MB for weights
    parameter FEATURE_DEPTH = 524288,   // 512KB per ping-pong bank

    // AXI Parameters
    parameter AXI_DATA_WIDTH = 128,
    parameter AXI_ADDR_WIDTH = 32
)(
    //==========================================================================
    // Clock and Reset
    //==========================================================================
    input  wire         aclk,
    input  wire         aresetn,

    //==========================================================================
    // AXI4-Stream Input (Feature Map from DMA)
    //==========================================================================
    input  wire [DATA_WIDTH-1:0]    s_axis_tdata,
    input  wire                     s_axis_tvalid,
    output wire                     s_axis_tready,
    input  wire                     s_axis_tlast,

    //==========================================================================
    // AXI4-Stream Output (Results to DMA)
    //==========================================================================
    output reg  [ACC_WIDTH-1:0]     m_axis_tdata,
    output reg                      m_axis_tvalid,
    input  wire                     m_axis_tready,
    output reg                      m_axis_tlast,

    //==========================================================================
    // AXI4-Lite Control Interface
    //==========================================================================
    // Write Address Channel
    input  wire [AXI_ADDR_WIDTH-1:0]    s_axi_awaddr,
    input  wire                         s_axi_awvalid,
    output reg                          s_axi_awready,

    // Write Data Channel
    input  wire [31:0]                  s_axi_wdata,
    input  wire [3:0]                   s_axi_wstrb,
    input  wire                         s_axi_wvalid,
    output reg                          s_axi_wready,

    // Write Response Channel
    output reg  [1:0]                   s_axi_bresp,
    output reg                          s_axi_bvalid,
    input  wire                         s_axi_bready,

    // Read Address Channel
    input  wire [AXI_ADDR_WIDTH-1:0]    s_axi_araddr,
    input  wire                         s_axi_arvalid,
    output reg                          s_axi_arready,

    // Read Data Channel
    output reg  [31:0]                  s_axi_rdata,
    output reg  [1:0]                   s_axi_rresp,
    output reg                          s_axi_rvalid,
    input  wire                         s_axi_rready,

    //==========================================================================
    // Interrupt Output
    //==========================================================================
    output reg                          interrupt
);

    //==========================================================================
    // Register Map Addresses
    //==========================================================================
    localparam ADDR_CTRL         = 12'h000;  // [0]: start, [1]: reset, [2]: power_mode
    localparam ADDR_LAYER_CFG    = 12'h004;  // [7:0]: kernel_size, [15:8]: stride, [23:16]: padding
    localparam ADDR_TILE_SIZE    = 12'h008;  // [15:0]: height, [31:16]: width
    localparam ADDR_CHANNEL_CFG  = 12'h00C;  // [15:0]: in_channels, [31:16]: out_channels
    localparam ADDR_QUANT_SCALE  = 12'h010;  // INT8 quantization scale
    localparam ADDR_QUANT_ZP     = 12'h014;  // Zero point
    localparam ADDR_FEATURE_ADDR = 12'h018;  // DDR address for input features
    localparam ADDR_WEIGHT_ADDR  = 12'h01C;  // DDR address for weights
    localparam ADDR_PERF_CYCLES  = 12'h020;  // Performance counter: cycles
    localparam ADDR_PERF_MACS    = 12'h024;  // Performance counter: MACs
    localparam ADDR_POWER_STATUS = 12'h028;  // Power status
    localparam ADDR_IRQ_STATUS   = 12'h02C;  // Interrupt status
    localparam ADDR_IRQ_ENABLE   = 12'h030;  // Interrupt enable

    //==========================================================================
    // Control Registers
    //==========================================================================
    reg [31:0] reg_ctrl;
    reg [31:0] reg_layer_cfg;
    reg [31:0] reg_tile_size;
    reg [31:0] reg_channel_cfg;
    reg [31:0] reg_quant_scale;
    reg [31:0] reg_quant_zp;
    reg [31:0] reg_feature_addr;
    reg [31:0] reg_weight_addr;
    reg [31:0] reg_perf_cycles;
    reg [63:0] reg_perf_macs;
    reg [31:0] reg_power_status;
    reg [31:0] reg_irq_status;
    reg [31:0] reg_irq_enable;

    // Control signals extraction
    wire start       = reg_ctrl[0];
    wire soft_reset  = reg_ctrl[1];
    wire power_mode  = reg_ctrl[2];

    wire [7:0]  kernel_size = reg_layer_cfg[7:0];
    wire [7:0]  stride      = reg_layer_cfg[15:8];
    wire [7:0]  padding     = reg_layer_cfg[23:16];

    wire [15:0] tile_height = reg_tile_size[15:0];
    wire [15:0] tile_width  = reg_tile_size[31:16];

    wire [15:0] in_channels  = reg_channel_cfg[15:0];
    wire [15:0] out_channels = reg_channel_cfg[31:16];

    //==========================================================================
    // Weight Buffer (BRAM)
    //==========================================================================
    reg [DATA_WIDTH-1:0] weight_buffer [0:WEIGHT_DEPTH-1];
    reg [PE_ROWS*PE_COLS*DATA_WIDTH-1:0] current_weights;

    //==========================================================================
    // Feature Ping-Pong Buffers (URAM)
    //==========================================================================
    (* ram_style = "ultra" *)
    reg [DATA_WIDTH-1:0] feature_buffer_A [0:FEATURE_DEPTH-1];
    (* ram_style = "ultra" *)
    reg [DATA_WIDTH-1:0] feature_buffer_B [0:FEATURE_DEPTH-1];

    reg buffer_select;  // 0: A active, 1: B active

    //==========================================================================
    // Systolic Array Instance
    //==========================================================================
    wire [PE_ROWS*PE_COLS*ACC_WIDTH-1:0] pe_results;
    wire pe_ready;
    reg  pe_enable;
    reg  pe_acc_clear;

    systolic_array #(
        .PE_ROWS(PE_ROWS),
        .PE_COLS(PE_COLS),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH(ACC_WIDTH)
    ) systolic_inst (
        .clk(aclk),
        .rst_n(aresetn && !soft_reset),
        .enable(pe_enable),
        .acc_clear(pe_acc_clear),
        .weights(current_weights),
        .feature_stream(s_axis_tdata),
        .feature_valid(s_axis_tvalid && s_axis_tready),
        .ready(pe_ready),
        .results(pe_results)
    );

    //==========================================================================
    // FSM: Main Control State Machine
    //==========================================================================
    localparam STATE_IDLE       = 4'd0;
    localparam STATE_LOAD_W     = 4'd1;
    localparam STATE_LOAD_F     = 4'd2;
    localparam STATE_COMPUTE    = 4'd3;
    localparam STATE_POST_PROC  = 4'd4;
    localparam STATE_OUTPUT     = 4'd5;
    localparam STATE_DONE       = 4'd6;
    localparam STATE_ERROR      = 4'd7;

    reg [3:0] state, next_state;
    reg [31:0] compute_cnt;
    reg [7:0]  output_idx;

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn)
            state <= STATE_IDLE;
        else
            state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            STATE_IDLE: begin
                if (start) next_state = STATE_LOAD_W;
            end

            STATE_LOAD_W: begin
                // Load weights from weight_buffer to current_weights
                // Transition when loading complete
                next_state = STATE_LOAD_F;
            end

            STATE_LOAD_F: begin
                // Wait for feature data via AXI-Stream
                if (s_axis_tvalid)
                    next_state = STATE_COMPUTE;
            end

            STATE_COMPUTE: begin
                // Processing
                if (s_axis_tlast && s_axis_tvalid)
                    next_state = STATE_POST_PROC;
            end

            STATE_POST_PROC: begin
                // Batch normalization, activation, requantization
                next_state = STATE_OUTPUT;
            end

            STATE_OUTPUT: begin
                if (output_idx == PE_ROWS * PE_COLS - 1)
                    next_state = STATE_DONE;
            end

            STATE_DONE: begin
                next_state = STATE_IDLE;
            end

            STATE_ERROR: begin
                next_state = STATE_IDLE;
            end

            default: next_state = STATE_IDLE;
        endcase
    end

    //==========================================================================
    // AXI4-Lite Register Interface
    //==========================================================================
    wire [11:0] awaddr_reg = s_axi_awaddr[11:0];
    wire [11:0] araddr_reg = s_axi_araddr[11:0];

    // Write Channel
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            s_axi_awready <= 1'b0;
            s_axi_wready  <= 1'b0;
            s_axi_bvalid  <= 1'b0;
            s_axi_bresp   <= 2'b00;

            // Initialize registers
            reg_ctrl       <= 32'h0;
            reg_layer_cfg  <= 32'h0;
            reg_tile_size  <= 32'h00200020;  // Default 32x32
            reg_channel_cfg<= 32'h0;
            reg_quant_scale<= 32'h0;
            reg_quant_zp   <= 32'h0;
            reg_feature_addr<= 32'h0;
            reg_weight_addr<= 32'h0;
            reg_irq_enable <= 32'h0;

        end else begin
            // Handshake
            if (s_axi_awvalid && s_axi_wvalid && !s_axi_bvalid) begin
                s_axi_awready <= 1'b1;
                s_axi_wready  <= 1'b1;

                // Register write
                case (awaddr_reg)
                    ADDR_CTRL:        reg_ctrl       <= s_axi_wdata;
                    ADDR_LAYER_CFG:   reg_layer_cfg  <= s_axi_wdata;
                    ADDR_TILE_SIZE:   reg_tile_size  <= s_axi_wdata;
                    ADDR_CHANNEL_CFG: reg_channel_cfg<= s_axi_wdata;
                    ADDR_QUANT_SCALE: reg_quant_scale<= s_axi_wdata;
                    ADDR_QUANT_ZP:    reg_quant_zp   <= s_axi_wdata;
                    ADDR_FEATURE_ADDR:reg_feature_addr<= s_axi_wdata;
                    ADDR_WEIGHT_ADDR: reg_weight_addr<= s_axi_wdata;
                    ADDR_IRQ_ENABLE:  reg_irq_enable <= s_axi_wdata;
                    default: ;  // Ignore invalid addresses
                endcase

                s_axi_bresp  <= 2'b00;  // OKAY
                s_axi_bvalid <= 1'b1;

            end else if (s_axi_bready && s_axi_bvalid) begin
                s_axi_bvalid  <= 1'b0;
                s_axi_awready <= 1'b0;
                s_axi_wready  <= 1'b0;
            end
        end
    end

    // Read Channel
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            s_axi_arready <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= 32'h0;
            s_axi_rresp   <= 2'b00;

        end else begin
            if (s_axi_arvalid && !s_axi_rvalid) begin
                s_axi_arready <= 1'b1;

                // Register read
                case (araddr_reg)
                    ADDR_CTRL:         s_axi_rdata <= reg_ctrl;
                    ADDR_LAYER_CFG:    s_axi_rdata <= reg_layer_cfg;
                    ADDR_TILE_SIZE:    s_axi_rdata <= reg_tile_size;
                    ADDR_CHANNEL_CFG:  s_axi_rdata <= reg_channel_cfg;
                    ADDR_QUANT_SCALE:  s_axi_rdata <= reg_quant_scale;
                    ADDR_QUANT_ZP:     s_axi_rdata <= reg_quant_zp;
                    ADDR_FEATURE_ADDR: s_axi_rdata <= reg_feature_addr;
                    ADDR_WEIGHT_ADDR:  s_axi_rdata <= reg_weight_addr;
                    ADDR_PERF_CYCLES:  s_axi_rdata <= reg_perf_cycles;
                    ADDR_PERF_MACS:    s_axi_rdata <= reg_perf_macs[31:0];
                    ADDR_POWER_STATUS: s_axi_rdata <= reg_power_status;
                    ADDR_IRQ_STATUS:   s_axi_rdata <= reg_irq_status;
                    ADDR_IRQ_ENABLE:   s_axi_rdata <= reg_irq_enable;
                    default:           s_axi_rdata <= 32'hDEADBEEF;
                endcase

                s_axi_rresp  <= 2'b00;  // OKAY
                s_axi_rvalid <= 1'b1;

            end else if (s_axi_rready && s_axi_rvalid) begin
                s_axi_rvalid  <= 1'b0;
                s_axi_arready <= 1'b0;
            end
        end
    end

    //==========================================================================
    // Performance Counters
    //==========================================================================
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            reg_perf_cycles <= 32'h0;
            reg_perf_macs   <= 64'h0;
        end else if (state == STATE_IDLE) begin
            reg_perf_cycles <= 32'h0;
            reg_perf_macs   <= 64'h0;
        end else if (state == STATE_COMPUTE) begin
            reg_perf_cycles <= reg_perf_cycles + 1;
            if (pe_enable && s_axis_tvalid)
                reg_perf_macs <= reg_perf_macs + (PE_ROWS * PE_COLS);
        end
    end

    //==========================================================================
    // Power Status Monitoring
    //==========================================================================
    reg [7:0] active_pe_count;

    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            active_pe_count <= 8'h0;
            reg_power_status <= 32'h0;
        end else begin
            // Count active PEs (simplified - would need more logic in practice)
            active_pe_count <= (state == STATE_COMPUTE) ? (PE_ROWS * PE_COLS) : 8'h0;
            reg_power_status <= {24'h0, active_pe_count};
        end
    end

    //==========================================================================
    // Interrupt Generation
    //==========================================================================
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            reg_irq_status <= 32'h0;
            interrupt <= 1'b0;
        end else begin
            // Set interrupt flags
            if (state == STATE_DONE)
                reg_irq_status[0] <= 1'b1;  // Computation done
            if (state == STATE_ERROR)
                reg_irq_status[1] <= 1'b1;  // Error occurred

            // Generate interrupt signal
            interrupt <= |(reg_irq_status & reg_irq_enable);

            // Clear on read
            if (s_axi_arvalid && araddr_reg == ADDR_IRQ_STATUS)
                reg_irq_status <= 32'h0;
        end
    end

    //==========================================================================
    // AXI-Stream Handshake
    //==========================================================================
    assign s_axis_tready = (state == STATE_COMPUTE || state == STATE_LOAD_F) && pe_ready;

    // Output handling (simplified - real implementation needs requantization)
    always @(posedge aclk or negedge aresetn) begin
        if (!aresetn) begin
            m_axis_tvalid <= 1'b0;
            m_axis_tdata  <= {ACC_WIDTH{1'b0}};
            m_axis_tlast  <= 1'b0;
            output_idx    <= 8'h0;

        end else if (state == STATE_OUTPUT && m_axis_tready) begin
            m_axis_tdata  <= pe_results[output_idx*ACC_WIDTH +: ACC_WIDTH];
            m_axis_tvalid <= 1'b1;
            m_axis_tlast  <= (output_idx == PE_ROWS*PE_COLS - 1);
            output_idx    <= output_idx + 1;

        end else if (state != STATE_OUTPUT) begin
            m_axis_tvalid <= 1'b0;
            output_idx    <= 8'h0;
        end
    end

endmodule
