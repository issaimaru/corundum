# SPDX-License-Identifier: BSD-2-Clause-Views
"""Exercise the stream with back-to-back frames, stalls and concurrent rule changes."""
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer

from packets import FLOW, Reg, packet, row

COMMIT = (Reg.COMMIT, 1, 0xf)  # address, data, byte enables


@cocotb.test(timeout_time=200, timeout_unit="us")
async def masks(dut):
    clk = dut.clk
    cocotb.start_soon(Clock(clk, 4, units="ns").start())
    for name in ("wr_en", "wr_addr", "wr_data", "wr_strb", "rd_addr", "s_axis_tvalid",
                 "s_axis_tdata", "s_axis_tkeep", "s_axis_tlast", "s_axis_tuser", "m_axis_tready"):
        getattr(dut, name).value = 0
    dut.rst.value = 1
    await Timer(10, "ns")
    dut.rst.value = 0

    expected = deque()
    cycle = count = hits = 0
    stalled = None

    async def step(beat=None, write=None, drop=False, commit=False, stall=False):
        nonlocal cycle, stalled
        await FallingEdge(clk)
        cycle += 1
        ready = not stall and cycle % 11 >= 4
        dut.m_axis_tready.value = ready
        dut.s_axis_tvalid.value = beat is not None
        if beat is not None:
            data, keep, last, user = beat
            dut.s_axis_tdata.value = data
            dut.s_axis_tkeep.value = keep
            dut.s_axis_tlast.value = last
            dut.s_axis_tuser.value = user

        # Couple a simultaneous COMMIT to the accepted beat, even after stalls.
        accepted = beat is not None and int(dut.s_axis_tready.value)
        if commit and accepted:
            write = COMMIT
        dut.wr_en.value = write is not None
        if write is not None:
            dut.wr_addr.value, dut.wr_data.value, dut.wr_strb.value = write

        await Timer(1, "ns")
        valid = int(dut.m_axis_tvalid.value)
        if stalled is not None:
            assert valid
        if valid:
            out = tuple(int(getattr(dut, "m_axis_t" + s).value)
                        for s in ("data", "keep", "last", "user"))
            assert stalled is None or out == stalled
            assert expected and out == expected[0], (cycle, out, list(expected))
            stalled = None if ready else out
            if ready:
                expected.popleft()
        if accepted:
            expected.append((data, keep, last, user | int(last and drop)))
        await RisingEdge(clk)
        return accepted

    async def read(addr):
        dut.rd_addr.value = addr
        await Timer(1, "ns")
        return int(dut.rd_data.value)

    async def stage(mask, slot=0, flow=FLOW):
        for i, word in enumerate(row(flow, mask)):
            await step(write=(Reg.SHADOW + 16*slot + 4*i, word, 15))

    async def send(pkt, drop, commit_at=None, error=False):
        nonlocal count, hits
        for offset in range(0, len(pkt), 8):
            part = pkt[offset:offset+8]
            last = offset + 8 >= len(pkt)
            # Check upper user bits on every beat and an existing MAC error on EOF.
            user = ((count + offset) & 0xfe) | int(error and last)
            beat = (int.from_bytes(part, "little"), (1 << len(part))-1, int(last), user)
            while not await step(beat, drop=drop, commit=offset == commit_at):
                pass
            if offset == 16 and count % 2:
                await step()
        count += 1
        hits += int(drop)

    # Partial writes, unrelated offsets and a masked commit.
    await step(write=(Reg.SHADOW, 0x12345678, 15))
    await step(write=(Reg.SHADOW, 0xabcdef00, 6))
    await step(write=(0x10100, 0x55555555, 15))
    await step(write=(Reg.COMMIT, 1, 0xe))
    assert await read(Reg.SHADOW) == 0x12cdef78
    assert await read(Reg.ACTIVE) == 0
    assert await read(Reg.COMMIT) == 0

    # For each mask change one field at a time, including ignored fields.
    for mask in range(32):
        await stage(mask)
        await step(write=COMMIT)
        await send(packet(), bool(mask))
        for index in range(5):
            changed = list(FLOW)
            changed[index] = 6 if index == 2 else changed[index] ^ 1
            await send(packet(changed), bool(mask and not (mask & (1 << index))))

    for ihl in range(5, 16):
        await send(packet(ihl=ihl, length=128), True)
        await send(packet((*FLOW[:4], 555), ihl=ihl, length=128), False)
    for size in range(60, 68):
        await send(packet(length=size), True)
    await send(packet(length=1514), True)
    await send(packet(frag=1), False)
    await send(packet(frag=0x2000), False)
    await send(packet()[:12] + bytes.fromhex("81000001") + packet()[12:], False)
    await send(packet()[:12] + bytes.fromhex("86dd") + packet()[14:], False)
    await send(packet()[:14] + bytes([0x44]) + packet()[15:], False)
    await send(packet()[:16] + bytes([0, 20]) + packet()[18:], False)
    await send(packet()[:37], False)
    await send(packet()[:38], True)
    await send(b"x", False, error=True)
    await send(packet()[:14], False)

    # Commit after the first beat and exactly on the first transfer.
    for offset in (8, 0):
        await stage(0)
        await send(packet(), True, commit_at=offset)
        await send(packet(), False)
        await stage(31)
        await send(packet(), False, commit_at=offset)
        await send(packet(), True)

    # Hold the first beat at the input while committing. No transfer has
    # taken place, so this packet must already use the newly disabled rule.
    await stage(0)
    for _ in range(12):
        await step()
    await Timer(1, "ns")
    while int(dut.s_axis_tready.value):
        assert await step((0, 1, 1, 0), stall=True)
        count += 1
        await Timer(1, "ns")
    first = (int.from_bytes(packet()[:8], "little"), 0xff, 0, count & 0xfe)
    assert not await step(first, write=COMMIT, stall=True)
    await send(packet(), False)

    # The source matching one row and the destination matching a different
    # row must not be enough to discard a packet.
    await stage(3, slot=0, flow=(FLOW[0], 1, 0, 0, 0))
    await stage(3, slot=1, flow=(2, FLOW[1], 0, 0, 0))
    await step(write=COMMIT)
    await send(packet(), False)
    await send(packet((FLOW[0], 1, 6, 0, 65535)), True)
    await send(packet((2, FLOW[1], 17, 0, 0)), True)

    # A zero-valued port is an exact match when the mask selects it.
    await stage(0x10, slot=0, flow=(0, 0, 0, 0, 0))
    await stage(0, slot=1)
    await step(write=COMMIT)
    await send(packet((1, 2, 17, 0, 0)), True)
    await send(packet((1, 2, 6, 0, 0)), True)
    await send(packet((1, 2, 1, 0, 0)), False)
    await send(packet((1, 2, 17, 0, 1)), False)

    # Multiple matching rows count once. IP-only rules include fragments.
    await stage(31)
    await stage(1, slot=1)
    await stage(2, slot=2)
    await stage(4, slot=3)
    await step(write=COMMIT)
    await send(packet(), True)
    await send(packet(frag=1), True)
    await send(packet((1, 2, 6, 12345, 5353)), False, error=True)
    await send(packet((1, 2, 17, 0, 0)), True)

    for _ in range(12):
        await step()
    assert not expected and stalled is None
    assert await read(Reg.FRAMES) == count
    assert await read(Reg.DROPS) == hits
    dut._log.info("Checked %d frames including %d filter matches", count, hits)

    # Reset in the middle of a frame, with a beat still in the pipeline.
    while not await step((0, 0xff, 0, 0)):
        pass
    dut.rst.value = 1
    dut.s_axis_tvalid.value = 0
    await RisingEdge(clk)
    await RisingEdge(clk)
    assert not int(dut.m_axis_tvalid.value)
    assert await read(Reg.COMMIT) == await read(Reg.FRAMES) == await read(Reg.DROPS) == 0
    for i in range(16):
        assert await read(Reg.SHADOW + 4*i) == await read(Reg.ACTIVE + 4*i) == 0
