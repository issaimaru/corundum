# KR260 J10B, PL Ethernet 2 (HPA), DP83867.
# AMD's TSN design calls this first PL port PHY0.
# https://github.com/Xilinx/kria-vitis-platforms/blob/main/kr260/platforms/kr260_tsn_rs485pmod/xdc/pin_timing.xdc

# Free-running board oscillator (CLK_IN_gem)
set_property -dict {PACKAGE_PIN C3 IOSTANDARD LVCMOS18} [get_ports clk_25mhz]
create_clock -name clk_25mhz -period 40.000 [get_ports clk_25mhz]

# PHY management
set_property -dict {PACKAGE_PIN B1 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_reset_n]
set_property -dict {PACKAGE_PIN G3 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_mdc]
set_property -dict {PACKAGE_PIN F3 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_mdio]
# RESET_N is asynchronous. Its minimum pulse width is set by the PHY counter.
set_false_path -to [get_ports rgmii_reset_n]

# PHY to MAC, 125 MHz RXC at 1 Gb/s
set_property -dict {PACKAGE_PIN D4 IOSTANDARD LVCMOS18} [get_ports rgmii_rx_clk]
set_property -dict {PACKAGE_PIN A4 IOSTANDARD LVCMOS18} [get_ports rgmii_rx_ctl]
set_property -dict {PACKAGE_PIN A1 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[0]}]
set_property -dict {PACKAGE_PIN B3 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[1]}]
set_property -dict {PACKAGE_PIN A3 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[2]}]
set_property -dict {PACKAGE_PIN B4 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[3]}]
create_clock -name rgmii_rx_clk -period 8.000 [get_ports rgmii_rx_clk]

# MAC to PHY
set_property -dict {PACKAGE_PIN A2 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_tx_clk]
set_property -dict {PACKAGE_PIN F1 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_tx_ctl]
set_property -dict {PACKAGE_PIN E1 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports {rgmii_txd[0]}]
set_property -dict {PACKAGE_PIN D1 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports {rgmii_txd[1]}]
set_property -dict {PACKAGE_PIN F2 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports {rgmii_txd[2]}]
set_property -dict {PACKAGE_PIN E2 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports {rgmii_txd[3]}]

# Idle forwarded TXC. Add DDR data/control delays with the MAC and PHY skew.
create_generated_clock -name rgmii_tx_clk -divide_by 1 \
    -source [get_pins rj45_clock_inst/tx_bufg_inst/O] [get_ports rgmii_tx_clk]
