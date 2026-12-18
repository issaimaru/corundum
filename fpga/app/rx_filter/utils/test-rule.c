// SPDX-License-Identifier: BSD-2-Clause-Views
// Exercise the register encoding without opening a NIC.
#include <assert.h>
#include <stdio.h>
#include "rule.h"

int main(void)
{
    struct rule rule;
    char spec[96];
    const char *invalid[] = {
        "-,-,-,-,-", "bad,-,udp,1,2", "1.2.3.256,-,tcp,-,-", "-,-,256,-,-",
        "-,-,udp,-,65536", "-,-,6,1,-1", "-,-,tcp,,2", "-,-,tcp,1",
        "-,-,tcp,1,2,3", "-,-,1,2,-", "-,-,udp,0x1234,53"
    };

    for (unsigned int mask = 1; mask <= 31; mask++) {
        snprintf(spec, sizeof(spec), "%s,%s,%s,%s,%s",
                mask & 1 ? "192.0.2.1" : "-", mask & 2 ? "198.51.100.2" : "-",
                mask & 4 ? "udp" : "-", mask & 8 ? "12345" : "-", mask & 16 ? "5353" : "-");
        assert(parse_rule(spec, &rule) == 0);
        assert(rule.word[0] == (mask & 1 ? 0xc0000201u : 0));
        assert(rule.word[1] == (mask & 2 ? 0xc6336402u : 0));
        assert(rule.word[2] == ((mask & 8 ? 12345u << 16 : 0) | (mask & 16 ? 5353u : 0)));
        assert(rule.word[3] == (mask << 8 | (mask & 4 ? 17u : 0)));
    }

    assert(parse_rule("-,-,tcp,-,443", &rule) == 0);
    assert(rule.word[2] == 443 && rule.word[3] == 0x1406);
    assert(parse_rule("0.0.0.0,-,6,0,65535", &rule) == 0);
    assert(rule.word[2] == 65535 && rule.word[3] == 0x1d06);
    for (unsigned int i = 0; i < sizeof(invalid)/sizeof(invalid[0]); i++)
        assert(parse_rule(invalid[i], &rule) != 0);
    puts("Rule encoding passed");
    return 0;
}
