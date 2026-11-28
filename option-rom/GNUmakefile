# The option ROM: NASM, 8086 instructions only.
NASM ?= nasm

fujiisa.rom: fujiisa.asm
	$(NASM) -f bin -o $@ $<
	python3 tools/romsum.py $@

clean:
	rm -f fujiisa.rom fujiisa.lst

.PHONY: clean
.DELETE_ON_ERROR:
