# SPDX-License-Identifier: BSD-2-Clause-Views
ROOT := ../../../..
CFLAGS ?= -O2
CPPFLAGS += -I$(ROOT)/lib
CFLAGS += -Wall -Wextra
LIB := $(ROOT)/lib/mqnic/libmqnic.a

.PHONY: all clean test FORCE
all: rx-filter

rx-filter: rx-filter.o rule.o $(LIB)
	$(CC) $(LDFLAGS) $^ $(LDLIBS) -o $@

rx-filter.o rule.o test-rule.o: rule.h
rx-filter.o: $(ROOT)/lib/mqnic/mqnic.h

$(LIB): FORCE
	$(MAKE) -C $(ROOT)/lib/mqnic libmqnic.a

test-rule: test-rule.o rule.o
	$(CC) $(LDFLAGS) $^ $(LDLIBS) -o $@

test: test-rule
	./test-rule

clean:
	$(RM) rx-filter test-rule rx-filter.o rule.o test-rule.o
