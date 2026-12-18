# SPDX-License-Identifier: BSD-2-Clause-Views
source ../fpga/config.tcl

dict set params APP_ID "32'h4b523501"
dict set params APP_ENABLE 1
dict set params APP_AXIS_SYNC_ENABLE 1
dict set params APP_AXIS_DIRECT_ENABLE 0
dict set params APP_AXIS_IF_ENABLE 0
dict set params APP_DMA_ENABLE 0
dict set params APP_STAT_ENABLE 0
# No app-initiated requests to NIC CSRs. PS -> app AXI-Lite is independent.
dict set params APP_CTRL_ENABLE 0

set param_list {}
dict for {name value} $params {
    lappend param_list $name=$value
}
set_property generic $param_list [get_filesets sources_1]
