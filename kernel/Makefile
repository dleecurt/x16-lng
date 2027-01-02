# -*- make -*-

.PHONY : all clean distclean

export LUPO_INCLUDEPATH=../include
VPATH=$(LUPO_INCLUDEPATH)

KINCLUDES=config.h $(MACHINE).h system.h kerrors.h \
	ikernel.h keyboard.h debug.h zp.h

BINCLUDES=ksym.h $(KINCLUDES)

KERNEL=lunix.$(MACHINE)
BOOT=boot.$(MACHINE)

# List of objects (for "lunix.*")
OBJ=init.o delay.o hook.o keyboard.o lock.o panic.o \
    schedule.o sleep.o suspend.o tasksw.o nmi.o console.o error.o \
    imemory.o bank.o job.o addtask.o taskctrl.o signal.o smb.o environment.o \
    fs.o fs_pipe.o fs_iec.o fs_cons.o fs_user.o fs_sys.o \
    reloc.o kfunc_tab.o o65.o execute.o module.o misc.o

# Boot-loader objects (for "boot.*")
BOOTOBJ=bootstrap.o calib.o

all : $(KERNEL) $(BOOT) ../include/jumptab.h

# Rules
%.o : %.s ; luna -qOo $@ $< $(COMPFLAGS)
%   : %.s ; luna -qRo $@ $< $(COMPFLAGS)

# Additional dependencies
$(OBJ)	    : $(KINCLUDES) Makefile
$(BOOTOBJ)  : $(BINCLUDES) Makefile
console.o   : opt/*_console*.s
keyboard.o  : $(MACHINE)/keyboard.s
bootstrap.o : $(MACHINE)/reset.s $(MACHINE)/irqinit.s $(MACHINE)/reboot.s \
	      $(MACHINE)/initmemmap.s $(MACHINE)/keyboard_init.s \
	      opt/*_console*_init.s

# Copy configuration file.
../include/config.h : $(MACHINE)/config.h
	cp $< $@

# Jump-table header file
../include/jumptab.h : kfunc_tab.s
	mkjumptab_h

# zp.h : $(OBJ:o=s) ../include/config.h
# The above would be correct, but would trigger a total rebuild,
# on every small code-change.
../include/zp.h : ../include/config.h
	mkzp_h $(OBJ:o=s)

# Final step of creating the kernel (linking all objects)
$(KERNEL) : $(OBJ)
	lld -d globals.txt -o $@ -s 8192 $^

# Collect kernel symbols (needed by boot loader).
../include/ksym.h : $(KERNEL) globals.txt
	mksym

# Final step of creating the boot loader (linking all objects)

START_ADDRESS=4096

$(BOOT) : $(BOOTOBJ)
	lld -o $@ -s $(START_ADDRESS) $^

lng_kfunc.txt : *.s
	relate $+ > $@

clean :
	$(RM) *.o

distclean : clean
	$(RM) ../include/config.h ../include/zp.h ../include/jumptab.h \
	  ../include/ksym.h lunix.x16 boot.x16 \
	  globals.txt lng_kfunc.txt
