# SPDX-License-Identifier: BSD-2-Clause-Views
# Share the board sources, constraints and packaging with the RGMII build.
include ../fpga/Makefile

FILTER_RTL = app/rx_filter/rtl
SYN_FILES += $(FILTER_RTL)/mqnic_app_block.v
SYN_FILES += $(FILTER_RTL)/rx_filter.v
SYN_FILES += $(FILTER_RTL)/rx_filter_regs.v
SYN_FILES += $(FILTER_RTL)/rx_filter_parser.v

# The included vivado.mk expands prerequisites before the app sources above.
create_project.tcl: ../fpga/Makefile
update_config.tcl: ../fpga/config.tcl $(SYN_FILES_REL)

.PHONY: synth sources
synth: $(PROJECT).runs/synth_1/$(PROJECT).dcp
	@test -s $<

sources:
	@printf '%s\n' $(SYN_FILES_REL)
