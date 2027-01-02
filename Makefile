# compile switches:
# =================
#  look into kernel/x16/config.h for details on compile switches.

COMPFLAGS=

# This is the version for the Commander X16. The versions for C64, C128 and
# Atari are available at https://github.com/ytmytm/c64-lng

MACHINE=x16

# Applications to include in package

APPS=lsmod ps sh sleep testapp wc cat tee uuencode uudecode kill rm ls buf \
     cp uptime time meminfo strminfo uname more beep help env date \
     hextype clear true false echo touch expand b-co b-cs pwd \
     x16rtc color vi mv mkdir rmdir grep head tail sort

# Scripts

SAPPS=dir man hello.sh sysinfo sysinfo.sh

# Internet Applications
# will be put in the same package als APPS now, but may go into a
# seperate one, in case the APP-package grows to big

IAPPS=connd ftp tcpipstat tcpip loop httpd telnet popclient

#============== end of configurable section ============================

.PHONY : all binaries apps kernel libstd help samples package disc clean distclean devel

export PATH:=$(PWD)/devel_utils:$(PWD)/devel_utils/x16:$(PATH):.
export LUPO_INCLUDEPATH=:$(PWD)/kernel:$(PWD)/include
export LNG_LIBRARIES=$(PWD)/lib/libstd.a
export COMPFLAGS
export MACHINE

BINDIR=binx16

all : kernel libstd apps help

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
	$(MAKE) -C devel_utils/x16

binaries: all
	-mkdir -p $(BINDIR)
	-cp kernel/boot.$(MACHINE) kernel/lunix.$(MACHINE) $(BINDIR)

# everything that belongs on the disc, for the emulator (x16emu -fsroot
# pkg/x16disc) or to be copied to a SD card
package disc: binaries
	-mkdir -p pkg
	mkx16prg $(BINDIR)/boot.x16 $(BINDIR)/lunix.x16 pkg/lunix-x16.prg

	rm -rf pkg/x16disc
	mkdir -p pkg/x16disc
	cp pkg/lunix-x16.prg pkg/x16disc/AUTOBOOT.X16
	cp kernel/x16/lunixrc pkg/x16disc/.lunixrc
	cd apps ; cp $(APPS) $(IAPPS) ../pkg/x16disc
	cd help ; cp *.html ../pkg/x16disc
	cd scripts ; cp $(SAPPS) ../pkg/x16disc

clean :
	$(MAKE) -C kernel clean
	$(MAKE) -C apps clean
	$(MAKE) -C lib clean
	$(MAKE) -C help clean
	$(MAKE) -C samples clean

distclean : clean
	$(MAKE) -C kernel distclean
	$(MAKE) -C devel_utils clean
	$(MAKE) -C devel_utils/x16 clean
	-cd include ; rm -f jumptab.h jumptab.ca65.h ksym.h zp.h
	-rm -rf pkg binx16
	find . -name "*~" -exec rm -v \{\} \;
	find . -name "#*" -exec rm -v \{\} \;
