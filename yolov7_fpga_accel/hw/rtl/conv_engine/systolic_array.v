`timescale 1ns / 1ps
//==============================================================================
// File: systolic_array.v
// Description: 8x8 Systolic Array for Weight-Stationary Dataflow
// Architecture: Weight stays in PE, features stream through
// Throughput: 64 MACs/cycle @ 200MHz = 12.8 GOPS
//==============================================================================

module systolic_array #(
    parameter PE_ROWS    = 8,
    parameter PE_COLS    = 8,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 32
)(
    // Clock and Reset
    input  wire                                 clk,
    input  wire                                 rst_n,

    // Control
    input  wire                                 enable,
    input  wire                                 acc_clear,

    // Weight input (parallel load, stationary)
    input  wire [PE_ROWS*PE_COLS*DATA_WIDTH-1:0] weights,

    // Feature input (streaming)
    input  wire [DATA_WIDTH-1:0]                 feature_stream,
    input  wire                                  feature_valid,

    // Status
    output wire                                  ready,

    // Results output (parallel)
    output wire [PE_ROWS*PE_COLS*ACC_WIDTH-1:0]  results
);

    //==========================================================================
    // PE Array Instantiation
    //==========================================================================
    genvar row, col;
    generate
        for (row = 0; row < PE_ROWS; row = row + 1) begin : gen_row
            for (col = 0; col < PE_COLS; col = col + 1) begin : gen_col

                // Weight extraction
                localparam WGT_START = (row * PE_COLS + col) * DATA_WIDTH;
                wire [DATA_WIDTH-1:0] pe_weight;
                assign pe_weight = weights[WGT_START +: DATA_WIDTH];

                // Result wire
                wire [ACC_WIDTH-1:0] pe_result;

                // PE instance
                pe_unit #(
                    .DATA_WIDTH(DATA_WIDTH),
                    .ACC_WIDTH(ACC_WIDTH),
                    .USE_DSP(1)
                ) pe_inst (
                    .clk(clk),
                    .rst_n(rst_n),
                    .enable(enable && feature_valid),
                    .acc_clear(acc_clear),
                    .weight(pe_weight),
                    .feature(feature_stream),
                    .acc_out(pe_result)
                );

                // Result assignment
                localparam RES_START = (row * PE_COLS + col) * ACC_WIDTH;
                assign results[RES_START +: ACC_WIDTH] = pe_result;

            end
        end
    endgenerate

    //==========================================================================
    // Ready Signal
    //==========================================================================
    assign ready = !enable || (enable && feature_valid);

endmodule
