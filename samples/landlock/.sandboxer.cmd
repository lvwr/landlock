savedcmd_samples/landlock/sandboxer := gcc-14 -Wp,-MMD,samples/landlock/.sandboxer.d -Wall -Wmissing-prototypes -Wstrict-prototypes -O2 -fomit-frame-pointer -std=gnu11  -m64 -I usr/include   -m64   -o samples/landlock/sandboxer samples/landlock/sandboxer.c  

source_samples/landlock/sandboxer := samples/landlock/sandboxer.c

deps_samples/landlock/sandboxer := \
    $(wildcard include/config/SECURITY_LANDLOCK) \
    $(wildcard include/config/LSM) \
  usr/include/linux/landlock.h \
  usr/include/linux/types.h \
  usr/include/asm/types.h \
  usr/include/asm-generic/types.h \
  usr/include/asm-generic/int-ll64.h \
  usr/include/linux/prctl.h \
  usr/include/linux/socket.h \

samples/landlock/sandboxer: $(deps_samples/landlock/sandboxer)

$(deps_samples/landlock/sandboxer):
