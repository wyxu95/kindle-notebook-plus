ZIG ?= zig
CFLAGS ?= -O2 -g0 -Wall -Wextra -Werror

.PHONY: all clean
all: build/continuous_notes.so build/native-toolbar-status.so

build/continuous_notes.so: continuous-notes/continuous_notes.c
	mkdir -p $(@D)
	$(ZIG) cc -target arm-linux-gnueabihf -mcpu=cortex_a7 $(CFLAGS) -fPIC -shared -Wl,-s $< -o $@ -lm

build/native-toolbar-status.so: recorder/native-toolbar.c
	mkdir -p $(@D)
	$(ZIG) cc -target arm-linux-gnueabihf -mcpu=cortex_a7 -mthumb -O2 -g0 \
		-ffreestanding -fno-stack-protector -fno-builtin \
		-fno-unwind-tables -fno-asynchronous-unwind-tables -fPIC -c $< -o $(@D)/native-toolbar.o
	$(ZIG) ld.lld -shared -s -soname kindle-recorder-native-status.so $(@D)/native-toolbar.o -o $@
	rm -f $(@D)/native-toolbar.o

clean:
	rm -rf build
