// SPDX-License-Identifier: BSD-2-Clause-Views
// Application register file. Addresses are byte offsets in the app window.
`resetall
`timescale 1ns / 1ps
`default_nettype none

module rx_filter_regs #(
    parameter ADDR_WIDTH = 24,
    parameter APP_ID = 32'h4b523501,
    parameter RULE_COUNT = 4
) (
    input  wire                     clk,
    input  wire                     rst,

    input  wire [ADDR_WIDTH-1:0]    wr_addr,
    input  wire [31:0]              wr_data,
    input  wire [3:0]               wr_strb,
    input  wire                     wr_en,
    input  wire [ADDR_WIDTH-1:0]    rd_addr,
    output reg  [31:0]              rd_data,

    output reg  [RULE_COUNT*128-1:0] active_rules,
    input  wire                     frame_done,
    input  wire                     frame_drop
);

localparam [31:0] REG_ID       = 32'h000;
localparam [31:0] REG_COMMIT   = 32'h004;
localparam [31:0] REG_FRAMES   = 32'h008;
localparam [31:0] REG_DROPS    = 32'h00c;
localparam [31:0] SHADOW_BASE  = 32'h100;
localparam [31:0] ACTIVE_BASE  = 32'h200;
localparam TABLE_WORDS = RULE_COUNT * 4;

// Decode aligned byte offsets. AXI-Lite strobes select the bytes to write.
wire [31:0] wr_offset = {{(32-ADDR_WIDTH){1'b0}}, wr_addr[ADDR_WIDTH-1:2], 2'b00};
wire [31:0] rd_offset = {{(32-ADDR_WIDTH){1'b0}}, rd_addr[ADDR_WIDTH-1:2], 2'b00};
wire commit = wr_en && wr_offset == REG_COMMIT && wr_strb[0] && wr_data[0];

reg [RULE_COUNT*128-1:0] shadow_rules;
reg [31:0] generation_reg, frames_reg, drops_reg;

integer i, b;
always @(posedge clk) begin
    if (rst) begin
        shadow_rules <= 0;
        active_rules <= 0;
        generation_reg <= 0;
        frames_reg <= 0;
        drops_reg <= 0;
    end else begin
        if (wr_en) begin
            for (i = 0; i < TABLE_WORDS; i = i+1) begin
                if (wr_offset == SHADOW_BASE + i*4) begin
                    for (b = 0; b < 4; b = b+1) begin
                        if (wr_strb[b])
                            shadow_rules[i*32+b*8 +: 8] <= wr_data[b*8 +: 8];
                    end
                end
            end
        end

        // Publish all rows on the same edge, independently of RX traffic.
        if (commit) begin
            active_rules <= shadow_rules;
            generation_reg <= generation_reg + 1;
        end

        if (frame_done) begin
            frames_reg <= frames_reg + 1;
            if (frame_drop)
                drops_reg <= drops_reg + 1;
        end
    end
end

integer j;
always @* begin
    case (rd_offset)
        REG_ID:     rd_data = APP_ID;
        REG_COMMIT: rd_data = generation_reg;
        REG_FRAMES: rd_data = frames_reg;
        REG_DROPS:  rd_data = drops_reg;
        default:    rd_data = 0;
    endcase

    for (j = 0; j < TABLE_WORDS; j = j+1) begin
        if (rd_offset == SHADOW_BASE + j*4)
            rd_data = shadow_rules[j*32 +: 32];
        if (rd_offset == ACTIVE_BASE + j*4)
            rd_data = active_rules[j*32 +: 32];
    end
end

endmodule

`resetall
