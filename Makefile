# compile switches:
# =================
#  look into the machine specific config.h for details on compile switches.
#  (eg. kernel/c64/config.h)

COMPFLAGS=

# selection of target machine
# ===========================
#
# MACHINE=c64 to create Commodore64 version (binaries in bin64)
# MACHINE=c128 for Commodore128 version (binaries in bin128)
# MACHINE=x16 for Commander X16 version (work in progress)
# MACHINE=atari for Atari 65XE/800/130 version (no binaries right now)

MACHINE ?=c64

# Modules to include in package (created with "make package")

ifneq ($(filter $(MACHINE),atari x16),)
MODULES=
else
MODULES=sswiftlink sfifo64 rs232std swiftlink fifo64
endif

# Applications to include in package
# the applications (in binary form) do not depend on the machine selection

APPS=getty lsmod microterm ps sh sleep testapp wc cat tee uuencode \
     uudecode 232echo 232term kill rm ls buf cp uptime time meminfo \
     strminfo uname more beep help env date ciartc dcf77 smwrtc \
     hextype clear true false echo touch expand \
     b-co b-cs ide64rtc cd pwd
	         
# Test Applications

TAPPS=amalloc

# Scripts

SAPPS=dir man hello.sh sysinfo sysinfo.sh

# Internet Applications
# will be put in the same package als APPS now, but may go into a
# seperate one, in case the APP-package grows to big

IAPPS=connd ftp tcpipstat tcpip ppp loop slip httpd telnet popclient

#============== end of configurable section ============================

.PHONY : x16package x16disc all apps kernel libstd help package clean distclean devel

export PATH:=$(PWD)/devel_utils:$(PWD)/devel_utils/atari:$(PWD)/devel_utils/x16:$(PATH):.
export LUPO_INCLUDEPATH=:$(PWD)/kernel:$(PWD)/include
export LNG_LIBRARIES=$(PWD)/lib/libstd.a
export COMPFLAGS
export MACHINE

ifeq "$(MACHINE)" "atari"
    BINDIR=binatari
else ifeq "$(MACHINE)" "x16"
    BINDIR=binx16
else
    BINDIR=$(patsubst c%,bin%,$(MACHINE))
endif

ifeq "$(MACHINE)" "x16"
# (see apps/Makefile for the reasons)
X16_SKIP=232echo 232term microterm getty slip ppp \
     ciartc smwrtc dcf77 ide64rtc
X16_APPS=$(filter-out $(X16_SKIP),$(APPS) $(IAPPS)) x16rtc color vi
endif

ifeq "$(MACHINE)" "atari"
all : kernel
else
all : kernel libstd apps help
endif

apps : devel kernel libstd
	$(MAKE) -C apps

samples : devel libstd
	-$(MAKE) -C samples

kernel : devel
	-rm -f include/config.h
	$(MAKE) -C kernel

libstd : devel
	$(MAKE) -C lib

help :
	$(MAKE) -C help

devel :
	$(MAKE) -C devel_utils
	$(MAKE) -C devel_utils/atari
	$(MAKE) -C devel_utils/apple
	$(MAKE) -C devel_utils/x16

binaries: all
	-mkdir -p $(BINDIR)
	-cp kernel/boot.$(MACHINE) kernel/lunix.$(MACHINE) $(MODULES:%=kernel/modules/%) $(BINDIR)

cbmpackage : binaries
	-mkdir -p pkg
	cd $(BINDIR) ; mksfxpkg $(MACHINE) ../pkg/core.$(MACHINE) \
           "*loader" boot.$(MACHINE) lunix.$(MACHINE) $(MODULES)
	cd apps ; mksfxpkg $(MACHINE) ../pkg/apps.$(MACHINE) $(APPS) $(IAPPS)
	cd help ; mksfxpkg $(MACHINE) ../pkg/help.$(MACHINE) *.html
	cd scripts ; mksfxpkg $(MACHINE) ../pkg/scripts.$(MACHINE) $(SAPPS)
	@echo "The following may fail"
	-cd samples ; \
	 cp luna/skeleton ca65/skeleton.o65 cc65/hello . ; \
	 mksfxpkg $(MACHINE) ../pkg/samples.$(MACHINE) skeleton skeleton.o65 hello ; \
	 rm skeleton skeleton.o65 hello

ataripackage: binaries
	makeimage $(BINDIR)/boot.$(MACHINE) $(BINDIR)/lunix.$(MACHINE) $(BINDIR)/atari.xex
	cp $(BINDIR)/atari.xex pkg

ataridisc: binaries
	makeatr lng-$(MACHINE).atr $(BINDIR)/atari.bin

x16package: binaries
	-mkdir -p pkg
	mkx16prg $(BINDIR)/boot.x16 $(BINDIR)/lunix.x16 pkg/lunix-x16.prg

# directory for the emulator (x16emu -fsroot pkg/x16disc), can also be copied
# to a SD card
x16disc: x16package
	rm -rf pkg/x16disc
	mkdir -p pkg/x16disc
	cp pkg/lunix-x16.prg pkg/x16disc/AUTOBOOT.X16
	cp kernel/x16/lunixrc pkg/x16disc/.lunixrc
	cd apps ; cp $(X16_APPS) ../pkg/x16disc
	cd help ; cp *.html ../pkg/x16disc
	cd scripts ; cp $(SAPPS) ../pkg/x16disc

cbmdisc: binaries
	echo creating LUnix disc image for $(MACHINE)
	c1541 -format lunix,00 d64 lunix-$(MACHINE).d64 > /dev/null

	cd $(BINDIR); for i in \
		loader fasthead fastloader \
		boot.$(MACHINE) lunix.$(MACHINE) $(MODULES) \
		; do c1541 -attach ../lunix-$(MACHINE).d64 -write $$i > /dev/null \
		; done

	cd kernel; for i in \
		lunixrc \
		; do c1541 -attach ../lunix-$(MACHINE).d64 -write $$i .$$i > /dev/null \
		; done

	cd apps; for i in \
		$(APPS) $(IAPPS) $(TAPPS) \
		; do c1541 -attach ../lunix-$(MACHINE).d64 -write $$i > /dev/null \
		; done

	cd help; for i in \
		*.html \
		; do c1541 -attach ../lunix-$(MACHINE).d64 -write $$i > /dev/null \
		; done

	cd scripts; for i in \
		$(SAPPS) \
		; do c1541 -attach ../lunix-$(MACHINE).d64 -write $$i > /dev/null \
		; done

ifeq "$(MACHINE)" "atari"
disc:	ataridisc
package: ataripackage
else ifeq "$(MACHINE)" "x16"
disc:	x16disc
package: x16package x16disc
else
disc:	cbmdisc
package: cbmpackage
endif

clean :
	$(MAKE) -C kernel clean
	$(MAKE) -C apps clean
	$(MAKE) -C lib clean
	$(MAKE) -C help clean
	$(MAKE) -C samples clean

distclean : clean
	$(MAKE) -C kernel distclean
	$(MAKE) -C devel_utils clean
	$(MAKE) -C devel_utils/atari clean
	$(MAKE) -C devel_utils/apple clean
	$(MAKE) -C devel_utils/x16 clean
	-cd kernel ; rm -f boot.c* lunix.c* boot.x16 lunix.x16 globals.txt
	-cd bin64 ; rm -f $(MODULES) boot.* lunix.* lng.c64
	-cd bin128 ;  rm -f $(MODULES) boot.* lunix.* lng.c128
	-cd include ; rm -f jumptab.h jumptab.ca65.h ksym.h zp.h
	-rm -rf pkg binatari binx16
	find . -name "*~" -exec rm -v \{\} \;
	find . -name "#*" -exec rm -v \{\} \;
