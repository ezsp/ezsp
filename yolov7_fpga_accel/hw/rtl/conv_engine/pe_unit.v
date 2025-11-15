`timescale 1ns / 1ps
//==============================================================================
// File: pe_unit.v
// Description: Processing Element for INT8 MAC operation with DSP48E2
// Author: YOLOv7-FPGA Project
// Date: 2025-11-14
//==============================================================================

module pe_unit #(
    parameter DATA_WIDTH = 8,       // INT8 data
    parameter ACC_WIDTH  = 32,      // 32-bit accumulator
    parameter USE_DSP    = 1        // Force DSP48E2 inference
)(
    // Clock and Reset
    input  wire                     clk,
    input  wire                     rst_n,

    // Control
    input  wire                     enable,
    input  wire                     acc_clear,

    // Data inputs
    input  wire [DATA_WIDTH-1:0]    weight,     // INT8 weight (stationary)
    input  wire [DATA_WIDTH-1:0]    feature,    // INT8 feature (streaming)

    // Accumulator output
    output reg  [ACC_WIDTH-1:0]     acc_out
);

    //==========================================================================
    // Signed Multiplication (Inferred to DSP48E2)
    //==========================================================================
    wire signed [DATA_WIDTH-1:0]    weight_s  = $signed(weight);
    wire signed [DATA_WIDTH-1:0]    feature_s = $signed(feature);
    wire signed [2*DATA_WIDTH-1:0]  product;

    (* use_dsp = "yes" *)
    assign product = weight_s * feature_s;

    //==========================================================================
    // Accumulator with Saturation Protection
    //==========================================================================
    wire [ACC_WIDTH-1:0] acc_next;
    wire overflow;

    // Sign extension and addition
    assign {overflow, acc_next} = acc_out +
                                  {{(ACC_WIDTH-2*DATA_WIDTH){product[2*DATA_WIDTH-1]}},
                                   product};

    //==========================================================================
    // Register Stage with Saturation Logic
    //==========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_out <= {ACC_WIDTH{1'b0}};
        end else if (acc_clear) begin
            acc_out <= {ACC_WIDTH{1'b0}};
        end else if (enable) begin
            // Saturation handling
            if (overflow && !acc_out[ACC_WIDTH-1] && acc_next[ACC_WIDTH-1]) begin
                // Positive overflow -> saturate to max positive
                acc_out <= {1'b0, {(ACC_WIDTH-1){1'b1}}};
            end else if (overflow && acc_out[ACC_WIDTH-1] && !acc_next[ACC_WIDTH-1]) begin
                // Negative overflow -> saturate to max negative
                acc_out <= {1'b1, {(ACC_WIDTH-1){1'b0}}};
            end else begin
                acc_out <= acc_next;
            end
        end
        // else: hold current value
    end

    //==========================================================================
    // Synthesis Attributes
    //==========================================================================
    // synthesis attribute use_dsp of product is "yes"

endmodule
