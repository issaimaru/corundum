# SPDX-License-Identifier: BSD-2-Clause-Views
from struct import pack, unpack

FLOW = (0xc0000201, 0xc6336402, 17, 12345, 5353)


class Reg:
    """Byte offsets in the RX filter AXI-Lite window."""
    ID = 0x00
    COMMIT = 0x04
    FRAMES = 0x08
    DROPS = 0x0c
    SHADOW = 0x100
    ACTIVE = 0x200


def row(flow=FLOW, mask=31):
    """Encode a five-tuple and its comparison mask into four register words."""
    src, dst, proto, src_port, dst_port = flow
    return [src, dst, (src_port << 16) | dst_port, (mask << 8) | proto]


def checksum(data):
    data += bytes(len(data) & 1)
    total = sum(unpack(f'!{len(data) // 2}H', data))
    while total >> 16:
        total = (total & 0xffff) + (total >> 16)
    return (~total) & 0xffff


def packet(flow=FLOW, ihl=5, length=67, tag=0, frag=0):
    src, dst, proto, src_port, dst_port = flow
    eth = bytes.fromhex('0200000000010200000000020800')
    ip_len = length - len(eth)
    segment_len = ip_len - 4 * ihl

    if proto == 6:
        segment = pack('!HHIIBBHHH', src_port, dst_port, 1, 0, 0x50, 2, 512, 0, 0)
    else:
        segment = pack('!HHHH', src_port, dst_port, segment_len, 0)
    assert segment_len >= len(segment)
    segment += bytes([tag]) * (segment_len - len(segment))
    if proto == 6:
        pseudo_header = pack('!IIBBH', src, dst, 0, proto, segment_len)
        tcp_checksum = checksum(pseudo_header + segment)
        segment = segment[:16] + pack('!H', tcp_checksum) + segment[18:]
    ip = pack('!BBHHHBBHII', 0x40 | ihl, 0, ip_len, tag, frag, 64, proto, 0, src, dst)
    ip += bytes(4 * ihl - len(ip))
    return eth + ip[:10] + pack('!H', checksum(ip)) + ip[12:] + segment
