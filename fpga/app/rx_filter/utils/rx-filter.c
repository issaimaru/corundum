// SPDX-License-Identifier: BSD-2-Clause-Views
// Read or replace the complete KR260 RX deny list through libmqnic.
#include <inttypes.h>
#include <stdio.h>
#include <string.h>
#include <sys/file.h>
#include <mqnic/mqnic.h>

#include "rule.h"

#define FILTER_ID 0x4b523501u
#define RULE_COUNT 4

enum {
    REG_ID = 0x00,
    REG_COMMIT = 0x04,
    REG_FRAMES = 0x08,
    REG_DROPS = 0x0c,
    SHADOW_BASE = 0x100,
    ACTIVE_BASE = 0x200
};

static unsigned int word_offset(unsigned int slot, unsigned int word)
{
    return (slot * RULE_WORDS + word) * sizeof(uint32_t);
}

static void read_table(volatile uint8_t *regs, unsigned int base, struct rule *table)
{
    for (int i = 0; i < RULE_COUNT; i++)
        for (int j = 0; j < RULE_WORDS; j++)
            table[i].word[j] = mqnic_reg_read32(regs, base + word_offset(i, j));
}

static int replace_table(volatile uint8_t *regs, const struct rule *table)
{
    struct rule readback[RULE_COUNT];
    uint32_t generation = mqnic_reg_read32(regs, REG_COMMIT);

    for (int i = 0; i < RULE_COUNT; i++)
        for (int j = 0; j < RULE_WORDS; j++)
            mqnic_reg_write32(regs, SHADOW_BASE + word_offset(i, j), table[i].word[j]);

    /* Do not publish a partially written table. Order MMIO on the ARM PS. */
    __sync_synchronize();
    read_table(regs, SHADOW_BASE, readback);
    if (memcmp(readback, table, sizeof(readback))) {
        fprintf(stderr, "Staging failed, no commit issued\n");
        return -1;
    }

    /* Publish once and verify both the generation and the active contents. */
    __sync_synchronize();
    mqnic_reg_write32(regs, REG_COMMIT, 1);
    __sync_synchronize();
    read_table(regs, ACTIVE_BASE, readback);
    if (mqnic_reg_read32(regs, REG_COMMIT) != generation + 1u ||
            memcmp(readback, table, sizeof(readback))) {
        fprintf(stderr, "Could not verify the committed rules\n");
        return -1;
    }
    return 0;
}

static void usage(FILE *stream, const char *name)
{
    fprintf(stream,
        "Usage  %s DEVICE show | clear | replace RULE [RULE ...]\n"
        "RULE   srcIPv4,dstIPv4,proto,srcPort,dstPort\n"
        "Use tcp, udp or a protocol number. Use - for any field.\n"
        "replace overwrites all slots with 1 to %d DROP rules.\n",
        name, RULE_COUNT);
}

int main(int argc, char **argv)
{
    struct rule table[RULE_COUNT] = {0};
    int show = argc == 3 && !strcmp(argv[2], "show");
    int clear = argc == 3 && !strcmp(argv[2], "clear");
    int replace = argc >= 4 && argc <= 3 + RULE_COUNT && !strcmp(argv[2], "replace");

    if (argc == 2 && (!strcmp(argv[1], "--help") || !strcmp(argv[1], "-h"))) {
        usage(stdout, argv[0]);
        return 0;
    }
    if (!show && !clear && !replace) {
        usage(stderr, argv[0]);
        return 2;
    }
    for (int i = 3; i < argc; i++) {
        if (parse_rule(argv[i], &table[i-3])) {
            fprintf(stderr, "Invalid rule %s\n", argv[i]);
            return 2;
        }
    }

    struct mqnic *dev = mqnic_open(argv[1]);
    if (!dev) {
        fprintf(stderr, "Cannot open %s\n", argv[1]);
        return 1;
    }

    int rc = 1;
    volatile uint8_t *regs = dev->app_regs;
    if (dev->app_id != FILTER_ID || !regs || dev->app_regs_size < ACTIVE_BASE + sizeof(table)
            || mqnic_reg_read32(regs, REG_ID) != FILTER_ID) {
        fprintf(stderr, "Expected the KR260 RX filter application\n");
        goto out;
    }
    if (flock(dev->fd, show ? LOCK_SH : LOCK_EX)) {
        perror("flock");
        goto out;
    }

    if (show)
        read_table(regs, ACTIVE_BASE, table);
    else if (replace_table(regs, table))
        goto out;

    printf("generation=%" PRIu32 " frames=%" PRIu32 " drops=%" PRIu32 "\n",
           mqnic_reg_read32(regs, REG_COMMIT), mqnic_reg_read32(regs, REG_FRAMES),
           mqnic_reg_read32(regs, REG_DROPS));
    for (int i = 0; i < RULE_COUNT; i++)
        print_rule(&table[i]);
    rc = 0;
out:
    mqnic_close(dev);
    return rc;
}
