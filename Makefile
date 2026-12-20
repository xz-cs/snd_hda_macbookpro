# debug build flags
#KBUILD_EXTRA_CFLAGS = "-DCONFIG_SND_DEBUG=1 -DMYSOUNDDEBUGFULL -DAPPLE_PINSENSE_FIXUP -DAPPLE_CODECS -DCONFIG_SND_HDA_RECONFIG=1 -Wno-unused-variable -Wno-unused-function"
# normal build flags
KBUILD_EXTRA_CFLAGS = -DAPPLE_PINSENSE_FIXUP -DAPPLE_CODECS -DCONFIG_SND_HDA_RECONFIG=1 -Wno-unused-variable -Wno-unused-function
# internal mike only build flags
#KBUILD_EXTRA_CFLAGS = "-DINTERNAL_MIKE_ONLY -DAPPLE_PINSENSE_FIXUP -DAPPLE_CODECS -DCONFIG_SND_HDA_RECONFIG=1 -Wno-unused-variable -Wno-unused-function"


ifdef KERNELRELEASE
	KERNELDIR := /lib/modules/$(KERNELRELEASE)
else
	KERNELDIR := /lib/modules/$(shell uname -r)
endif

ifdef KDIR
	KERNELBUILD := $(KDIR)
else
	KERNELBUILD := $(KERNELDIR)/build
endif

# Linux 7.3.9 replaced the snd_array jacktbl with a linked list; some stable
# kernels backported it. Detect the API from the target kernel headers.
JACKTBL_LINKED_LIST := $(shell grep -q 'jacktbl_last' $(KERNELBUILD)/include/sound/hda_codec.h 2>/dev/null && echo 1)
ifdef JACKTBL_LINKED_LIST
	KBUILD_EXTRA_CFLAGS += -DCS8409_JACKTBL_LINKED_LIST
endif

all:
	$(MAKE) -C $(KERNELBUILD) CFLAGS_MODULE="$(KBUILD_EXTRA_CFLAGS)" M=$(shell pwd)/build/hda modules

clean:
	$(MAKE) -C $(KERNELBUILD) M=$(shell pwd)/build/hda clean

install:
	$(MAKE) INSTALL_MOD_DIR=updates -C $(KERNELBUILD) M=$(shell pwd)/build/hda CONFIG_MODULE_SIG_ALL=n modules_install
	depmod -a
