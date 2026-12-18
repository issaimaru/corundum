// SPDX-License-Identifier: BSD-2-Clause-Views
#include <arpa/inet.h>
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "rule.h"

/* The field order also defines the five mask bits in the control word. */
enum { SRC_IP, DST_IP, PROTOCOL, SRC_PORT, DST_PORT, FIELD_COUNT };

static int parse_field(const char *text, unsigned int index, uint32_t *out)
{
    if (index == SRC_IP || index == DST_IP) {
        struct in_addr addr;
        if (inet_pton(AF_INET, text, &addr) != 1)
            return -1;
        *out = ntohl(addr.s_addr);
    } else if (index == PROTOCOL && !strcmp(text, "tcp")) {
        *out = IPPROTO_TCP;
    } else if (index == PROTOCOL && !strcmp(text, "udp")) {
        *out = IPPROTO_UDP;
    } else {
        if (text[strspn(text, "0123456789")])
            return -1;
        errno = 0;
        unsigned long value = strtoul(text, NULL, 10);
        if (errno || value > (index == PROTOCOL ? UINT8_MAX : UINT16_MAX))
            return -1;
        *out = value;
    }
    return 0;
}

int parse_rule(const char *spec, struct rule *rule)
{
    char buf[96], *remaining = buf;
    uint32_t mask = 0, field[FIELD_COUNT] = {0};

    if (strlen(spec) >= sizeof(buf))
        return -1;
    strcpy(buf, spec);

    for (unsigned int i = 0; i < FIELD_COUNT; i++) {
        char *token = strsep(&remaining, ",");
        if (!token || !*token)
            return -1;
        if (!strcmp(token, "-"))
            continue;
        if (parse_field(token, i, &field[i]))
            return -1;
        mask |= 1u << i;
    }
    if (remaining || !mask)
        return -1;

    /* An explicit non-TCP/UDP protocol can never match a port rule. */
    const uint32_t port_mask = (1u << SRC_PORT) | (1u << DST_PORT);
    if ((mask & port_mask) && (mask & (1u << PROTOCOL)) &&
            field[PROTOCOL] != IPPROTO_TCP && field[PROTOCOL] != IPPROTO_UDP)
        return -1;

    rule->word[RULE_SRC_IP] = field[SRC_IP];
    rule->word[RULE_DST_IP] = field[DST_IP];
    rule->word[RULE_PORTS] = (field[SRC_PORT] << 16) | field[DST_PORT];
    rule->word[RULE_CONTROL] = (mask << 8) | field[PROTOCOL];
    return 0;
}

void print_rule(const struct rule *rule)
{
    const uint32_t *w = rule->word;
    uint32_t mask = (w[RULE_CONTROL] >> 8) & 0x1f;
    uint32_t field[] = {w[RULE_SRC_IP], w[RULE_DST_IP], w[RULE_CONTROL] & 0xff,
                        w[RULE_PORTS] >> 16, w[RULE_PORTS] & 0xffff};

    if (!mask)
        return;
    for (unsigned int i = 0; i < FIELD_COUNT; i++) {
        if (i)
            putchar(',');
        if (!(mask & (1u << i))) {
            putchar('-');
        } else if (i == SRC_IP || i == DST_IP) {
            struct in_addr ip = {.s_addr = htonl(field[i])};
            char buf[INET_ADDRSTRLEN];
            printf("%s", inet_ntop(AF_INET, &ip, buf, sizeof(buf)));
        } else if (i == PROTOCOL && field[i] == IPPROTO_TCP) {
            printf("tcp");
        } else if (i == PROTOCOL && field[i] == IPPROTO_UDP) {
            printf("udp");
        } else {
            printf("%" PRIu32, field[i]);
        }
    }
    putchar('\n');
}
