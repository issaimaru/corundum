// SPDX-License-Identifier: BSD-2-Clause-Views

`resetall
`timescale 1ns / 1ps
`default_nettype none

// KR260 J10B. Only the receive domain depends on the DP83867's RXC.
module kr260_rj45_clock (
    input  wire clk_25mhz,
    input  wire rst,
    input  wire rgmii_rx_clk,

    output wire clk_125mhz,
    output wire rst_125mhz,
    output wire ptp_clk,
    output wire ptp_rst,
    output wire rx_clk,
    output wire rx_rst,

    output wire rgmii_tx_clk,
    output wire rgmii_reset_n
);

wire ref_clk_ibuf;
wire ref_clk;
wire ref_rst;
wire mmcm_locked;
wire mmcm_clkfb;
wire tx_clk_mmcm;
wire ptp_clk_mmcm;

// Drive the MMCM directly from the clock-capable pin. Only the lock
// monitor and reset logic need the buffered 25 MHz clock.
IBUF ref_ibuf_inst (.I(clk_25mhz), .O(ref_clk_ibuf));
BUFG ref_bufg_inst (.I(ref_clk_ibuf), .O(ref_clk));
sync_reset #(.N(4)) ref_reset_inst (.clk(ref_clk), .rst(rst), .out(ref_rst));

// UG572 requires a reset after loss of lock. Detect the falling edge on
// the input clock so recovery also works when the MMCM outputs stop.
(* ASYNC_REG = "TRUE" *) reg [1:0] lock_sync = 2'b00;
reg locked_d = 1'b0;

always @(posedge ref_clk) begin
    lock_sync <= {lock_sync[0], mmcm_locked};
    locked_d <= lock_sync[1];
end

// Keep combinational logic off the MMCM's asynchronous reset input.
reg mmcm_rst = 1'b1;
always @(posedge ref_clk or posedge ref_rst) begin
    if (ref_rst)
        mmcm_rst <= 1'b1;
    else
        mmcm_rst <= locked_d && !lock_sync[1];
end

// 25 MHz x 50 = 1250 MHz VCO. Keep the existing PHC period of 32/5 ns.
MMCME4_BASE #(
    .CLKIN1_PERIOD(40.000),
    .DIVCLK_DIVIDE(1),
    .CLKFBOUT_MULT_F(50.0),
    .CLKOUT0_DIVIDE_F(10.0),
    .CLKOUT1_DIVIDE(8)
)
mmcm_inst (
    .CLKIN1(ref_clk_ibuf),
    .CLKFBIN(mmcm_clkfb),
    .CLKFBOUT(mmcm_clkfb),
    .CLKFBOUTB(),
    .CLKOUT0(tx_clk_mmcm),
    .CLKOUT0B(),
    .CLKOUT1(ptp_clk_mmcm),
    .CLKOUT1B(),
    .CLKOUT2(),
    .CLKOUT2B(),
    .CLKOUT3(),
    .CLKOUT3B(),
    .CLKOUT4(),
    .CLKOUT5(),
    .CLKOUT6(),
    .LOCKED(mmcm_locked),
    .PWRDWN(1'b0),
    .RST(mmcm_rst)
);

BUFG tx_bufg_inst (.I(tx_clk_mmcm), .O(clk_125mhz));
BUFG ptp_bufg_inst (.I(ptp_clk_mmcm), .O(ptp_clk));
BUFG rx_bufg_inst (.I(rgmii_rx_clk), .O(rx_clk));

// Resetting the MMCM also clears LOCKED. Use this one asynchronous source
// for both reset synchronizers, with independent synchronous release.
sync_reset #(.N(4)) tx_reset_inst (.clk(clk_125mhz), .rst(!mmcm_locked), .out(rst_125mhz));
sync_reset #(.N(4)) ptp_reset_inst (.clk(ptp_clk), .rst(!mmcm_locked), .out(ptp_rst));

// Hold RESET_N low for 1 ms after clock startup (DP83867 minimum 1 us).
// Reassert even if the TX clock has stopped. Never wait for RXC here.
localparam PHY_RESET_CYCLES = 125000;
reg [$clog2(PHY_RESET_CYCLES)-1:0] reset_count = 0;
reg phy_reset_n_reg = 1'b0;

always @(posedge clk_125mhz or posedge rst_125mhz) begin
    if (rst_125mhz) begin
        reset_count <= 0;
        phy_reset_n_reg <= 1'b0;
    end else if (reset_count == PHY_RESET_CYCLES-1) begin
        phy_reset_n_reg <= 1'b1;
    end else begin
        reset_count <= reset_count + 1'b1;
    end
end

assign rgmii_reset_n = phy_reset_n_reg;
sync_reset #(.N(4)) rx_reset_inst (.clk(rx_clk), .rst(!phy_reset_n_reg), .out(rx_rst));

// Forward an idle 125 MHz TXC until the RGMII MAC takes over this pin.
ODDRE1 #(.SIM_DEVICE("ULTRASCALE_PLUS")) txc_oddr_inst (
    .C(clk_125mhz),
    .D1(1'b1),
    .D2(1'b0),
    .SR(rst_125mhz),
    .Q(rgmii_tx_clk)
);

endmodule

`resetall
