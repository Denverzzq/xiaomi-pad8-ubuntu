# SPDX-License-Identifier: MIT
# Oryon LLVM host-CPU-name shim for Ubuntu 26.04 ARM64 on Snapdragon 8s Gen 4 (yupei).
# Forces LLVM 21.x JIT / llvmpipe to target "generic" (ARMv8 NEON) instead of
# probing unsupported SVE/SVE2 features on Kryo/Oryon cores.

CROSS_COMPILE ?= aarch64-linux-gnu-
ifeq ($(origin CC),default)
CC := $(CROSS_COMPILE)gcc
endif
CFLAGS ?= -O2 -Wall -Wextra
override CFLAGS += -fPIC
override LDFLAGS += -shared -Wl,--version-script=llvm21.map -Wl,-soname,libyupei-llvm-generic.so
TARGET ?= libyupei-llvm-generic.so

.PHONY: all clean

all: $(TARGET)

$(TARGET): yupei_llvm_generic.c llvm21.map
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ yupei_llvm_generic.c

clean:
	rm -f $(TARGET)
