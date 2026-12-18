// SPDX-License-Identifier: BSD-2-Clause-Views
// One synchronous RX port, before Corundum's per-interface frame FIFO.
`resetall
`timescale 1ns / 1ps
`default_nettype none

module rx_filter #(
    parameter ADDR_WIDTH = 24,
    parameter APP_ID = 32'h4b523501,
    parameter USER_WIDTH = 1
) (
    input  wire                   clk,
    input  wire                   rst,

    input  wire [ADDR_WIDTH-1:0]  wr_addr,
    input  wire [31:0]            wr_data,
    input  wire [3:0]             wr_strb,
    input  wire                   wr_en,
    input  wire [ADDR_WIDTH-1:0]  rd_addr,
    output wire [31:0]            rd_data,

    input  wire [63:0]            s_axis_tdata,
    input  wire [7:0]             s_axis_tkeep,
    input  wire                   s_axis_tvalid,
    output wire                   s_axis_tready,
    input  wire                   s_axis_tlast,
    input  wire [USER_WIDTH-1:0]  s_axis_tuser,

    output wire [63:0]            m_axis_tdata,
    output wire [7:0]             m_axis_tkeep,
    output wire                   m_axis_tvalid,
    input  wire                   m_axis_tready,
    output wire                   m_axis_tlast,
    output wire [USER_WIDTH-1:0]  m_axis_tuser
);

localparam RULE_COUNT = 4;
localparam RULE_WIDTH = 128;  // Four AXI-Lite words per rule
localparam MATCH_WIDTH = 32 + 32 + 16 + 16 + 8 + 5;

wire [RULE_COUNT*RULE_WIDTH-1:0] active_rules;
wire frame_done, frame_drop;

rx_filter_regs #(
    .ADDR_WIDTH(ADDR_WIDTH),
    .APP_ID(APP_ID),
    .RULE_COUNT(RULE_COUNT)
)
regs_inst (
    .clk(clk),
    .rst(rst),
    .wr_addr(wr_addr),
    .wr_data(wr_data),
    .wr_strb(wr_strb),
    .wr_en(wr_en),
    .rd_addr(rd_addr),
    .rd_data(rd_data),
    .active_rules(active_rules),
    .frame_done(frame_done),
    .frame_drop(frame_drop)
);

wire first, ip_valid, ports_valid;
wire [31:0] src_ip, dst_ip;
wire [7:0] protocol;
wire [15:0] src_port, dst_port;
wire accept = s_axis_tvalid && s_axis_tready;
wire start_of_frame = accept && first;

rx_filter_parser parser_inst (
    .clk(clk),
    .rst(rst),
    .accept(accept),
    .tdata(s_axis_tdata),
    .tkeep(s_axis_tkeep),
    .tlast(s_axis_tlast),
    .first(first),
    .ip_valid(ip_valid),
    .src_ip(src_ip),
    .dst_ip(dst_ip),
    .protocol(protocol),
    .ports_valid(ports_valid),
    .src_port(src_port),
    .dst_port(dst_port)
);

// Stage 1. Keep data aligned with the parser, even if the last beat
// supplies the final field.
reg [63:0] data_reg;
reg [7:0] keep_reg;
reg valid_reg, last_reg;
reg [USER_WIDTH-1:0] user_reg;
wire output_ready;

assign s_axis_tready = !valid_reg || output_ready;

always @(posedge clk) begin
    if (rst) begin
        valid_reg <= 1'b0;
    end else if (s_axis_tready) begin
        valid_reg <= s_axis_tvalid;
        if (s_axis_tvalid) begin
            data_reg <= s_axis_tdata;
            keep_reg <= s_axis_tkeep;
            last_reg <= s_axis_tlast;
            user_reg <= s_axis_tuser;
        end
    end
end

// Stage 2. A zero mask disables a row. Within a row all selected fields
// must match. Keep a per-row result for future payload conditions.
wire [RULE_COUNT-1:0] tuple_match;

genvar n;
generate
    for (n = 0; n < RULE_COUNT; n = n+1) begin : rule
        // A COMMIT on this same edge applies to the next frame.
        reg [MATCH_WIDTH-1:0] row;
        always @(posedge clk) begin
            if (start_of_frame)
                row <= active_rules[n*RULE_WIDTH +: MATCH_WIDTH];
        end

        // Decode the register layout once, in AXI-Lite word order.
        wire [31:0] rule_src_ip   = row[31:0];
        wire [31:0] rule_dst_ip   = row[63:32];
        wire [15:0] rule_src_port = row[95:80];
        wire [15:0] rule_dst_port = row[79:64];
        wire [7:0]  rule_protocol = row[103:96];
        wire [4:0]  mask          = row[108:104];

        assign tuple_match[n] = ip_valid && (|mask) &&
            (!mask[0] || src_ip == rule_src_ip) &&
            (!mask[1] || dst_ip == rule_dst_ip) &&
            (!mask[2] || protocol == rule_protocol) &&
            (!mask[3] || (ports_valid && src_port == rule_src_port)) &&
            (!mask[4] || (ports_valid && dst_port == rule_dst_port));
    end
endgenerate

assign frame_done = valid_reg && output_ready && last_reg;
assign frame_drop = |tuple_match;

// Mark the final beat and preserve every original sideband bit.
// rx_fifo discards the complete frame before the NIC's DMA path.
reg [USER_WIDTH-1:0] filtered_user;
always @* begin
    filtered_user = user_reg;
    if (last_reg && frame_drop)
        filtered_user[0] = 1'b1;
end

axis_register #(
    .DATA_WIDTH(64),
    .USER_WIDTH(USER_WIDTH),
    .REG_TYPE(2)
)
output_reg_inst (
    .clk(clk),
    .rst(rst),
    .s_axis_tdata(data_reg),
    .s_axis_tkeep(keep_reg),
    .s_axis_tvalid(valid_reg),
    .s_axis_tready(output_ready),
    .s_axis_tlast(last_reg),
    .s_axis_tid(8'd0),
    .s_axis_tdest(8'd0),
    .s_axis_tuser(filtered_user),
    .m_axis_tdata(m_axis_tdata),
    .m_axis_tkeep(m_axis_tkeep),
    .m_axis_tvalid(m_axis_tvalid),
    .m_axis_tready(m_axis_tready),
    .m_axis_tlast(m_axis_tlast),
    .m_axis_tid(),
    .m_axis_tdest(),
    .m_axis_tuser(m_axis_tuser)
);

endmodule

`resetall
