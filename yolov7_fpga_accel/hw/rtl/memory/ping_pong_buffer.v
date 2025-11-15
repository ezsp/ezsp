`timescale 1ns / 1ps
//==============================================================================
// File: ping_pong_buffer.v
// Description: Dual-bank Ping-Pong Buffer for Zero-Copy Transfer
// Architecture: While Bank A computes, Bank B loads next data
//==============================================================================

module ping_pong_buffer #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 524288,      // 512KB
    parameter ADDR_WIDTH = $clog2(DEPTH)
)(
    // Clock and Reset
    input  wire                     clk,
    input  wire                     rst_n,

    // Control
    input  wire                     swap_banks,     // Trigger bank swap
    output reg                      bank_active,    // 0: A active, 1: B active

    // Write Port (from DMA)
    input  wire                     wr_en,
    input  wire [ADDR_WIDTH-1:0]    wr_addr,
    input  wire [DATA_WIDTH-1:0]    wr_data,

    // Read Port (to Processing Engine)
    input  wire                     rd_en,
    input  wire [ADDR_WIDTH-1:0]    rd_addr,
    output reg  [DATA_WIDTH-1:0]    rd_data
);

    //==========================================================================
    // Dual Bank URAM Storage
    //==========================================================================
    (* ram_style = "ultra" *)
    reg [DATA_WIDTH-1:0] bank_A [0:DEPTH-1];

    (* ram_style = "ultra" *)
    reg [DATA_WIDTH-1:0] bank_B [0:DEPTH-1];

    //==========================================================================
    // Bank Swapping Logic
    //==========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            bank_active <= 1'b0;
        else if (swap_banks)
            bank_active <= ~bank_active;
    end

    //==========================================================================
    // Write Logic (to inactive bank)
    //==========================================================================
    always @(posedge clk) begin
        if (wr_en) begin
            if (!bank_active)
                bank_B[wr_addr] <= wr_data;  // Write to B while A is active
            else
                bank_A[wr_addr] <= wr_data;  // Write to A while B is active
        end
    end

    //==========================================================================
    // Read Logic (from active bank)
    //==========================================================================
    always @(posedge clk) begin
        if (rd_en) begin
            if (!bank_active)
                rd_data <= bank_A[rd_addr];
            else
                rd_data <= bank_B[rd_addr];
        end
    end

endmodule
