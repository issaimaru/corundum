// SPDX-License-Identifier: BSD-2-Clause-Views
#ifndef RX_FILTER_RULE_H
#define RX_FILTER_RULE_H

#include <stdint.h>

/* Register order used by rx_filter.v. */
enum { RULE_SRC_IP, RULE_DST_IP, RULE_PORTS, RULE_CONTROL, RULE_WORDS };
struct rule {
    uint32_t word[RULE_WORDS];
};

int parse_rule(const char *spec, struct rule *rule);
void print_rule(const struct rule *rule);

#endif
