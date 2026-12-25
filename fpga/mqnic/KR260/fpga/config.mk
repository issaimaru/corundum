# SPDX-License-Identifier: BSD-2-Clause-Views

# KR260 Ethernet port (also selectable with make ETH_PORT=rj45)
# sfp  = SFP+ 10GBASE-R
# rj45 = J10B / PHY2, clock and reset bring-up only (no 1G MAC yet)
ETH_PORT ?= sfp

# The FIFO and PTP constraint scripts query these clocks when sourced.
ifeq ($(ETH_PORT),rj45)
override DEFS += KR260_RJ45
SYN_FILES += rtl/kr260_rj45_clock.v
XDC_FILES := phy2.xdc $(XDC_FILES)
else ifeq ($(ETH_PORT),sfp)
SYN_FILES += rtl/sync_signal.v
SYN_FILES += rtl/common/mqnic_port_map_phy_xgmii.v
SYN_FILES += rtl/common/rb_drp.v
SYN_FILES += rtl/common/eth_xcvr_phy_10g_gty_wrapper.v
SYN_FILES += rtl/common/eth_xcvr_phy_10g_gty_quad_wrapper.v
SYN_FILES += rtl/common/tdma_ber.v
SYN_FILES += rtl/common/tdma_ber_ch.v
SYN_FILES += lib/eth/rtl/eth_mac_10g.v
SYN_FILES += lib/eth/rtl/axis_xgmii_rx_64.v
SYN_FILES += lib/eth/rtl/axis_xgmii_tx_64.v
SYN_FILES += lib/eth/rtl/eth_phy_10g.v
SYN_FILES += lib/eth/rtl/eth_phy_10g_rx.v
SYN_FILES += lib/eth/rtl/eth_phy_10g_rx_if.v
SYN_FILES += lib/eth/rtl/eth_phy_10g_rx_frame_sync.v
SYN_FILES += lib/eth/rtl/eth_phy_10g_rx_ber_mon.v
SYN_FILES += lib/eth/rtl/eth_phy_10g_rx_watchdog.v
SYN_FILES += lib/eth/rtl/eth_phy_10g_tx.v
SYN_FILES += lib/eth/rtl/eth_phy_10g_tx_if.v
SYN_FILES += lib/eth/rtl/xgmii_baser_dec_64.v
SYN_FILES += lib/eth/rtl/xgmii_baser_enc_64.v

XDC_FILES := sfp.xdc $(XDC_FILES)
XDC_FILES += ../../../common/syn/vivado/rb_drp.tcl
XDC_FILES += ../../../common/syn/vivado/eth_xcvr_phy_10g_gty_wrapper.tcl
XDC_FILES += ../../../common/syn/vivado/tdma_ber_ch.tcl

IP_TCL_FILES += ip/eth_xcvr_gth.tcl
else
$(error Invalid ETH_PORT '$(ETH_PORT)'. Choose sfp or rj45)
endif
