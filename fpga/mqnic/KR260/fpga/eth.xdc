# 簡易的なピンアサインの確認方法
# 1. https://github.com/Xilinx/kria-vitis-platforms/blob/main/kr260/platforms/kr260_tsn_rs485pmod/xdc/pin_timing.xdc （公式サンプルのxdcファイル）にアクセスする
# 2. 使いたい機能がどのピンに割り当てられているかを確認する

# 確実なピンアサインの確認方法
# 1. 公式サイト(https://www.amd.com/ja/products/system-on-modules/kria/k26/kr260-robotics-starter-kit.html)から回路図をダウンロードする（https://account.amd.com/en/forms/downloads/license-form-tip.html?cid=bad0ada6-9a32-427e-a793-c68fed567427&filename=xtp743-kr260-schematic.zip&license=eula-design-license&_gl=1*eb1zzh*_gcl_au*MTA3MDEwNjg1Ni4xNzk1MjQxMTQ4LjIwOTMxODYzNjkuMTc5ODI2NTc3Mi4xNzk4MjY1Nzc3*_ga*MzMwODI4OTI5LjE3OTUyNDExNDg.*_ga_5KTY6V8M8J*czE3OTgyNjQzNTMkbzExJGcxJHQxNzk4MjY1NzQ5JGo1MCRsMCRoMA..）
# 2. ダウンロードした回路図から，使いたい機能がつながっているピンを確認する
# 3. Kria K26 SOM データシート [DS987] (https://docs.amd.com/r/ja-JP/ds987-k26-som) にアクセスする
# 4. 『SOM240_1 コネクタのピン配置』からXDCファイルをダウンロードする（https://japan.xilinx.com/member/forms/download/design-license.html?cid=29e0261a-9532-4a47-bb06-38c83bbbb8c0&filename=xtp685-kria-k26-som-xdc.zip）
# 5.  SOMのピンと，回路図のピンの対応関係を確認する

# KR260はTIのDP83867CSというEthernet PHYコントローラを使用している

# MDIO: MACからPHYのレジスタを読み書きするための制御線
# MDC: MDIOの同期用クロック

# board oscillator
set_property -dict {PACKAGE_PIN C3 IOSTANDARD LVCMOS18} [get_ports clk_25mhz]
create_clock -name clk_25mhz -period 40.000 [get_ports clk_25mhz]

# PHY management
set_property -dict {PACKAGE_PIN B1 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_reset_n]
set_property -dict {PACKAGE_PIN G3 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_mdc]
set_property -dict {PACKAGE_PIN F3 IOSTANDARD LVCMOS18 SLEW SLOW DRIVE 4} [get_ports rgmii_mdio]

# MDC = 125MHz / 50 = 2.5MHz
# reset_n, mdio, mdcはタイミング制約を設定しない
set_false_path -to [get_ports {rgmii_reset_n rgmii_mdio rgmii_mdc}]
set_output_delay 0 [get_ports {rgmii_reset_n rgmii_mdio rgmii_mdc}]
set_false_path -from [get_ports rgmii_mdio]
set_input_delay 0 [get_ports rgmii_mdio]

# メタステーブル対策
set_false_path -to [get_pins {core_inst/rx_link_sync_reg[0]/D}]

# RGMII
# PHY to MAC
set_property -dict {PACKAGE_PIN D4 IOSTANDARD LVCMOS18} [get_ports rgmii_rx_clk]
set_property -dict {PACKAGE_PIN A4 IOSTANDARD LVCMOS18} [get_ports rgmii_rx_ctl]
set_property -dict {PACKAGE_PIN A1 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[0]}]
set_property -dict {PACKAGE_PIN B3 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[1]}]
set_property -dict {PACKAGE_PIN A3 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[2]}]
set_property -dict {PACKAGE_PIN B4 IOSTANDARD LVCMOS18} [get_ports {rgmii_rxd[3]}]
create_clock -name rgmii_rx_clk -period 8.000 [get_ports rgmii_rx_clk]

# set_input_delay -clock rgmii_rx_clk -min 1.550 [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]
# set_input_delay -clock rgmii_rx_clk -max 3.550 [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]
# set_input_delay -clock rgmii_rx_clk -clock_fall -add_delay -min 1.550 [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]
# set_input_delay -clock rgmii_rx_clk -clock_fall -add_delay -max 3.550 [get_ports {rgmii_rxd[*] rgmii_rx_ctl}]

# MAC to PHY
set_property -dict {PACKAGE_PIN A2 IOSTANDARD LVCMOS18 SLEW FAST DRIVE 8} [get_ports rgmii_tx_clk]
set_property -dict {PACKAGE_PIN F1 IOSTANDARD LVCMOS18 SLEW MEDIUM DRIVE 4} [get_ports rgmii_tx_ctl]
set_property -dict {PACKAGE_PIN E1 IOSTANDARD LVCMOS18 SLEW FAST DRIVE 8} [get_ports {rgmii_txd[0]}]
set_property -dict {PACKAGE_PIN D1 IOSTANDARD LVCMOS18 SLEW MEDIUM DRIVE 8} [get_ports {rgmii_txd[1]}]
set_property -dict {PACKAGE_PIN F2 IOSTANDARD LVCMOS18 SLEW FAST DRIVE 4} [get_ports {rgmii_txd[2]}]
set_property -dict {PACKAGE_PIN E2 IOSTANDARD LVCMOS18 SLEW MEDIUM DRIVE 4} [get_ports {rgmii_txd[3]}]

# create_generated_clock -name rgmii_tx_sample -source [get_pins rj45_clock_inst/tx_bufg_inst/O] \
#     -edges {1 2 3} -edge_shift {2.000 2.000 2.000} [get_ports rgmii_tx_clk]

# set_output_delay -clock rgmii_tx_sample -max  1.300 [get_ports {rgmii_txd[*] rgmii_tx_ctl}]
# set_output_delay -clock rgmii_tx_sample -min -1.300 [get_ports {rgmii_txd[*] rgmii_tx_ctl}]
# set_output_delay -clock rgmii_tx_sample -clock_fall -add_delay -max  1.300 [get_ports {rgmii_txd[*] rgmii_tx_ctl}]
# set_output_delay -clock rgmii_tx_sample -clock_fall -add_delay -min -1.300 [get_ports {rgmii_txd[*] rgmii_tx_ctl}]