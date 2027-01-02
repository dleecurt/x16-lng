.PHONY : all clean

VPATH=../include

# list of applications
APPS=testapp ps lsmod sh wc sleep cat tee uuencode uudecode telnet kill rm \
     ls connd ftp buf cp tcpipstat meminfo strminfo uptime time uname more \
     loop tcpip help b-cs b-co env beep httpd clear popclient true false \
     echo touch expand pwd color vi mv mkdir rmdir grep head tail sort

# list of applications that must be linked against libstd
LAPPS=amalloc date hextype x16rtc

# These need a serial interface, there's no driver for the X16 yet:
# 232echo 232term microterm getty sliptst slip ppp

all : $(APPS) $(LAPPS)

# Rules

% : %.s ; luna -qWR $< -o $@ $(COMPFLAGS)
%.o : %.s ; luna -qWO $< -o $@ $(COMPFLAGS)

%.o65 : %.ca65.s
# These are allowed to fail because cc65 package may not be present
	-lupo -dUSING_CA65=1 $< -o $@.s
	-ca65 -t lunix $@.s
	-ld65 -t lunix -o $@ $@.o

$(LAPPS) : $(LAPPS:%=%.o)
	lld -qN $@.o -o $@

# additional dependencies
$(APPS) : system.h rs232.h jumptab.h stdio.h

$(LAPPS) : system.h rs232.h jumptab.h stdio.h ../lib/libstd.a

clean   : 
	-rm $(APPS) $(LAPPS) $(LAPPS:%=%.o) *.o65*

