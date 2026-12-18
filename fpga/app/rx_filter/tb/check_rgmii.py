# SPDX-License-Identifier: BSD-2-Clause-Views
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer, with_timeout
from cocotbext.axi import AddressSpace, AxiBus, AxiSlave, AxiLiteBus, AxiLiteMaster
from cocotbext.eth import GmiiFrame, RgmiiPhy
import mqnic
from packets import FLOW, Reg, packet, row


async def start_quadrature_clock(clock):
    clock.value = 0
    await Timer(2, 'ns')
    await Clock(clock, 8, units='ns').start()


async def setup_kr260(dut):
    clk, rst = dut.clk_250mhz, dut.rst_250mhz
    for name, period in [('clk_250mhz', 4), ('clk_125mhz', 8), ('ptp_clk', 6.4),
                         ('ptp_sample_clk', 8), ('sfp_drp_clk', 8)]:
        cocotb.start_soon(Clock(getattr(dut, name), period, units='ns').start())
    cocotb.start_soon(start_quadrature_clock(dut.clk90_125mhz))

    for name in ('sfp_rx_clk', 'sfp_tx_clk', 'sfp_rxd', 'sfp_rxc',
                 'sfp_tx_fault', 'sfp_mod_abs', 'sfp_rx_los', 'sfp_drp_rst',
                 'sfp_drp_do', 'sfp_drp_rdy', 'sfp_rx_error_count'):
        getattr(dut, name).value = 0
    dut.sfp_rx_status.value = dut.sfp_i2c_scl_i.value = dut.sfp_i2c_sda_i.value = 1
    phy = RgmiiPhy(dut.rgmii_txd, dut.rgmii_tx_ctl, dut.rgmii_tx_clk,
                   dut.rgmii_rxd, dut.rgmii_rx_ctl, dut.rgmii_rx_clk,
                   reset=dut.rst_125mhz, speed=1000e6)

    space = AddressSpace()
    pool = space.create_pool(0, 0x80000000)
    AxiSlave(AxiBus.from_prefix(dut, 'm_axi'), clk, rst, space)
    csr = AxiLiteMaster(AxiLiteBus.from_prefix(dut, 's_axil_ctrl'), clk, rst)
    app = AxiLiteMaster(AxiLiteBus.from_prefix(dut, 's_axil_app_ctrl'), clk, rst)
    for base, block in [(0xa0000000, csr), (0xa8000000, app)]:
        space.register_region(block, base)

    for level, ns in [(0, 16), (1, 1000), (0, 10000)]:
        for name in ('rst_250mhz', 'rst_125mhz', 'ptp_rst', 'sfp_rx_rst', 'sfp_tx_rst'):
            getattr(dut, name).value = level
        await Timer(ns, 'ns')

    driver = mqnic.Driver()
    await driver.init_axi_dev(pool, space.create_window(0xa0000000, csr.size),
                              app_hw_regs=space.create_window(0xa8000000, app.size), irq=dut.irq)
    assert driver.app_id == 0x4b523501
    await driver.interfaces[0].open()
    await driver.hw_regs.read_dword(0)
    return phy, driver, app


@cocotb.test(timeout_time=500, timeout_unit='us')
async def test_rx(dut):
    phy, driver, app = await setup_kr260(dut)
    interface = driver.interfaces[0]
    assert await app.read_dword(Reg.ID) == driver.app_id
    assert await app.read_dword(Reg.COMMIT) == 0
    rx = dut.core_inst.core_inst.app.app_block_inst.rx_filter_inst
    expected_rx, count = [], 0

    async def send(data, drop, mid_commit=False):
        nonlocal count
        await phy.rx.send(GmiiFrame.from_payload(data))
        if mid_commit:
            await RisingEdge(rx.s_axis_tvalid)
            await RisingEdge(dut.clk_250mhz)
            assert int(rx.s_axis_tready.value)
            await app.write_dword(Reg.COMMIT, 1)
            assert int(rx.s_axis_tvalid.value) and not int(rx.s_axis_tlast.value)
        count += 1
        if not drop:
            expected_rx.append(data)
        while await app.read_dword(Reg.FRAMES) != count:
            await Timer(100, 'ns')
        assert await app.read_dword(Reg.DROPS) == count - len(expected_rx), count

    await send(packet(tag=1), drop=False)

    # Staging a rule in slot 3 must not affect RX before COMMIT.
    shadow_slot = Reg.SHADOW + 3*16
    active_slot = Reg.ACTIVE + 3*16
    await app.write_dwords(shadow_slot, row())
    assert await app.read_dwords(shadow_slot, 4) == row()
    assert await app.read_dwords(active_slot, 4) == [0]*4
    await send(packet(tag=2), drop=False)
    await app.write_dword(Reg.COMMIT, 1)
    assert await app.read_dword(Reg.COMMIT) == 1
    assert await app.read_dwords(active_slot, 4) == row()

    # An RX rule must have no effect on the synchronous TX path.
    sched = interface.sched_blocks[0].schedulers[0]
    await sched.rb.write_dword(mqnic.MQNIC_RB_SCHED_RR_REG_CTRL, 1)
    await sched.hw_regs.write_dword(0, 3)
    await driver.hw_regs.read_dword(0)
    await interface.start_xmit(packet(tag=3), 0)
    tx = await with_timeout(phy.tx.recv(), 25, 'us')
    assert tx.check_fcs() and bytes(tx.get_payload()) == packet(tag=3)
    await send(packet(tag=3), drop=True)
    await send(packet((*FLOW[:4], 5354), tag=4), drop=False)
    await send(packet(ihl=6, tag=5), drop=True)
    await send(packet(frag=0x2000, length=66, tag=6), drop=False)

    # Replace all slots during a long frame. Its verdict must not change.
    await app.write_dwords(shadow_slot, [0]*4)
    await app.write_dwords(Reg.SHADOW, row((0, 0, 6, 0, 443), 0x14))
    await app.write_dwords(Reg.SHADOW + 16, row((0, 0, 0, 0, 5555), 0x10))
    await send(packet(length=1514, tag=7), drop=True, mid_commit=True)
    assert await app.read_dword(Reg.COMMIT) == 2
    await send(packet(tag=8), drop=False)
    await send(packet((*FLOW[:2], 6, 4444, 443), tag=9), drop=True)
    await send(packet((*FLOW[:4], 443), tag=10), drop=False)
    await send(packet((*FLOW[:4], 5555), tag=11), drop=True)

    await app.write_dwords(Reg.SHADOW, [0]*16)
    await app.write_dword(Reg.COMMIT, 1)
    await send(packet((*FLOW[:4], 5555), tag=12), drop=False)
    assert await app.read_dword(Reg.FRAMES) == count
    assert await app.read_dword(Reg.DROPS) == count - len(expected_rx)
    for data in expected_rx:
        pkt = await with_timeout(interface.recv(), 25, 'us')
        assert bytes(pkt.data) == data
    await Timer(15, 'us')
    assert not interface.pkt_rx_queue
    assert (count, len(expected_rx)) == (12, 7)
