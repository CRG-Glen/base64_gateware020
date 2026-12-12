# VectorMark build (Linux). Needs gcc-m68k-linux-gnu and python3;
# tools/setup_env.sh installs everything.
CROSS   ?= m68k-linux-gnu-
CC      := $(CROSS)gcc
AS      := $(CROSS)as
LD      := $(CROSS)ld
CPU     ?= 68030
CFLAGS  := -m$(CPU) -O2 -fomit-frame-pointer -ffreestanding -nostdlib -fno-pic \
           -fno-common -fno-asynchronous-unwind-tables -fno-exceptions \
           -Wall -Wextra -Wno-unused-parameter -std=gnu11 \
           -Isrc/os -Ibuild/gen
ASFLAGS := -m$(CPU) --register-prefix-optional
LIBGCC  := $(shell $(CC) -m$(CPU) -print-libgcc-file-name)
B       := build

OS_OBJS := $(B)/os/crt0.o $(B)/gen/osstubs.o $(B)/os/rt.o $(B)/os/sys.o

PROGS   := chiptest cputest

all: $(addprefix $(B)/,$(PROGS))

$(B)/gen/osstubs.s $(B)/gen/osstubs.h: src/os/lvo.txt tools/genstubs.py
	@mkdir -p $(B)/gen
	python3 tools/genstubs.py $< $(B)/gen/osstubs.s $(B)/gen/osstubs.h

$(B)/os/%.o: src/os/%.c $(B)/gen/osstubs.h src/os/*.h
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c -o $@ $<
$(B)/os/%.o: src/os/%.s
	@mkdir -p $(dir $@)
	$(AS) $(ASFLAGS) -o $@ $<
$(B)/gen/%.o: $(B)/gen/%.s
	$(AS) $(ASFLAGS) -o $@ $<
$(B)/%.o: src/%.c $(B)/gen/osstubs.h src/os/*.h
	@mkdir -p $(dir $@)
	$(CC) $(CFLAGS) -c -o $@ $<

# every program links the OS layer and the objects of its own folder entry
$(B)/chiptest: $(B)/hello/chiptest.o
$(B)/cputest:  $(B)/hello/cputest.o
$(addprefix $(B)/,$(PROGS)): $(OS_OBJS) tools/link.ld tools/elf2hunk.py
	$(LD) -T tools/link.ld --emit-relocs -z noexecstack -o $@.elf $(OS_OBJS) $(filter %.o,$(filter-out $(OS_OBJS),$^)) $(LIBGCC)
	python3 tools/elf2hunk.py $@.elf $@

clean:
	rm -rf $(B)
.PHONY: all clean
