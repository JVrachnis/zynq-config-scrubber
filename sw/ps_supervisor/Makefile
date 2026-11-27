# PS supervisor: bare metal, no BSP. `make` (nice'd; < 5 s). `make img BIT=...` -> PCAP image + crc.
CC = nice -n 19 arm-none-eabi-gcc
CFLAGS = -mcpu=cortex-a9 -marm -mfloat-abi=soft -mno-unaligned-access -O2 -g -Wall -Wextra -ffreestanding -nostdlib -fno-builtin
BIT ?= /home/jvra/Unipi/fpgaMaster-int/bitstream/r119d_test.bit
all: sup.elf
sup.elf: startup.S sup.c sup_regs.h lscript.ld
	$(CC) $(CFLAGS) -T lscript.ld startup.S sup.c -lgcc -o $@
	arm-none-eabi-size $@
img:
	python3 -I bit2pcap.py $(BIT) $(notdir $(basename $(BIT))).pcap.bin
clean:
	rm -f sup.elf *.pcap.bin *.pcap.bin.crc
