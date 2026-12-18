// SPDX-License-Identifier: BSD-2-Clause-Views
// Untagged Ethernet II / IPv4 on the KR260 64-bit RX stream.
// Registered fields describe the most recently accepted beat and its frame.
`resetall
`timescale 1ns / 1ps
`default_nettype none

module rx_filter_parser (
    input  wire        clk,
    input  wire        rst,
    input  wire        accept,
    input  wire [63:0] tdata,
    input  wire [7:0]  tkeep,
    input  wire        tlast,

    output wire        first,
    output reg         ip_valid,
    output reg  [31:0] src_ip,
    output reg  [31:0] dst_ip,
    output reg  [7:0]  protocol,
    output reg         ports_valid,
    output reg  [15:0] src_port,
    output reg  [15:0] dst_port
);

// Put byte 0 in the MSB so slices of the word are in network order.
wire [63:0] word = {tdata[7:0], tdata[15:8], tdata[23:16], tdata[31:24],
                    tdata[39:32], tdata[47:40], tdata[55:48], tdata[63:56]};

reg [3:0] beat_reg, ihl_reg;
reg ipv4_reg, transport_reg;
reg [15:0] prev_tail_reg;

// Beat 1 covers Ethernet bytes 8..15, including the start of the IP header.
wire [15:0] ether_type = word[31:16];
wire [3:0] ip_version = word[15:12];
wire [3:0] ip_ihl = word[11:8];

// Beat 2 covers bytes 16..23. Either MF or a nonzero offset means a fragment.
wire [15:0] ip_total_bytes = word[63:48];
wire fragmented = |word[29:16];
wire [7:0] ip_protocol = word[7:0];
wire [15:0] ip_header_bytes = {10'b0, ihl_reg, 2'b00};
wire has_tcp_header = ip_protocol == 8'd6  && ip_total_bytes >= ip_header_bytes + 16'd20;
wire has_udp_header = ip_protocol == 8'd17 && ip_total_bytes >= ip_header_bytes + 16'd8;

// Destination port starts at byte 16 + 4*IHL. For even IHL the source
// port is the last two bytes of the previous beat. IHL=15 ends on beat 9.
wire [3:0] dst_port_beat = 4'd2 + {1'b0, ihl_reg[3:1]};
wire odd_ihl = ihl_reg[0];
assign first = beat_reg == 0;

always @(posedge clk) begin
    if (rst) begin
        beat_reg <= 0;
        ip_valid <= 0;
        ports_valid <= 0;
        ipv4_reg <= 0;
        transport_reg <= 0;
        ihl_reg <= 0;
    end else if (accept) begin
        if (tlast)
            beat_reg <= 0;
        else if (beat_reg < 10)
            beat_reg <= beat_reg + 1'b1;

        // Keep validity through the last beat, including under backpressure.
        // This MAC sends contiguous bytes and full non-final beats.
        case (beat_reg)
            0: begin
                ip_valid <= 0;
                ports_valid <= 0;
            end
            1: begin
                ipv4_reg <= (&tkeep) && ether_type == 16'h0800 && ip_version == 4 && ip_ihl >= 5;
                ihl_reg <= ip_ihl;
            end
            2: begin
                protocol <= ip_protocol;
                ipv4_reg <= ipv4_reg && ip_total_bytes >= ip_header_bytes;
                transport_reg <= !fragmented && (has_tcp_header || has_udp_header);
            end
            3: begin
                src_ip <= word[47:16];
                dst_ip[31:16] <= word[15:0];
            end
            4: begin
                dst_ip[15:0] <= word[63:48];
                ip_valid <= ipv4_reg && (&tkeep[1:0]);
            end
            default: begin end
        endcase

        prev_tail_reg <= word[15:0];
        if (beat_reg == dst_port_beat) begin
            src_port <= odd_ihl ? word[47:32] : prev_tail_reg;
            dst_port <= odd_ihl ? word[31:16] : word[63:48];
            ports_valid <= transport_reg && (odd_ihl ? (&tkeep[5:2]) : (&tkeep[1:0]));
        end
    end
end

endmodule

`resetall
