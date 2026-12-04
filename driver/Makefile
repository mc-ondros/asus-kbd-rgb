obj-m += hid-asus-lamparray.o

KVER  ?= $(shell uname -r)
KDIR  ?= /lib/modules/$(KVER)/build
# Use the same compiler the running kernel was built with (clang on CachyOS)
LLVM_FLAG := $(if $(shell grep -s CONFIG_CC_IS_CLANG=y $(KDIR)/.config),LLVM=1)

all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) $(LLVM_FLAG) modules

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) $(LLVM_FLAG) clean

install:
	$(MAKE) -C $(KDIR) M=$(CURDIR) $(LLVM_FLAG) modules_install
	depmod -a $(KVER)

.PHONY: all clean install
