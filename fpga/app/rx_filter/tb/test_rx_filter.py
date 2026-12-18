# SPDX-License-Identifier: BSD-2-Clause-Views
"""Launch the standalone datapath and the KR260 RGMII integration test."""
from pathlib import Path
import subprocess

from cocotb_test.simulator import run

HERE = Path(__file__).resolve().parent
FPGA = HERE.parents[2]
BOARD = FPGA / "mqnic/KR260/fpga/fpga_app_rx_filter"


def test_masks():
    sources = [HERE.parent / "rtl" / name for name in (
        "rx_filter.v", "rx_filter_parser.v", "rx_filter_regs.v")]
    sources.append(FPGA / "lib/axis/rtl/axis_register.v")
    run(python_search=[str(HERE)], verilog_sources=list(map(str, sources)),
        toplevel="rx_filter", module="check_masks", parameters={"USER_WIDTH": 8},
        sim_build=str(HERE / "sim_build/masks"))


def test_kr260():
    # Use the actual synthesis source list, including the app wrapper.
    sources = subprocess.check_output(
        ["make", "-s", "--no-print-directory", "sources"], cwd=BOARD, text=True)
    params = dict(TARGET='"SIM"', EQN_WIDTH=2, TX_QUEUE_INDEX_WIDTH=5, RX_QUEUE_INDEX_WIDTH=5,
                  PTP_TS_ENABLE=0, PFC_ENABLE=0, LFC_ENABLE=0, RX_FIFO_DEPTH=65536,
                  AXI_ADDR_WIDTH=64, AXI_ID_WIDTH=4, AXI_DMA_MAX_BURST_LEN=16, IRQ_COUNT=4,
                  APP_ID=0x4b523501, APP_ENABLE=1, APP_AXIS_SYNC_ENABLE=1,
                  APP_AXIS_IF_ENABLE=0, APP_AXIS_DIRECT_ENABLE=0, APP_DMA_ENABLE=0,
                  APP_STAT_ENABLE=0, APP_CTRL_ENABLE=0)
    run(python_search=[str(HERE), str(FPGA / "common/tb")],
        verilog_sources=[str((BOARD / s).resolve()) for s in sources.splitlines()],
        toplevel="fpga_core", module="check_rgmii", parameters=params,
        sim_build=str(HERE / "sim_build/kr260"), extra_env={"COCOTB_LOG_LEVEL": "WARNING"})
