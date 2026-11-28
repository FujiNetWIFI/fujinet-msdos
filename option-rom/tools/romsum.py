#!/usr/bin/env python3
"""Set (or with --check, verify) an option ROM's checksum byte: the last byte
makes the whole image sum to zero, as the BIOS ROM scan requires."""
import sys


def main():
    args = sys.argv[1:]
    check = '--check' in args
    path = [arg for arg in args if arg != '--check'][0]
    image = bytearray(open(path, 'rb').read())
    if image[0:2] != b'\x55\xaa' or image[2] * 512 != len(image):
        sys.exit(f'{path}: not a {len(image)}-byte option ROM')
    if image[0x10:0x15] != b'FNISA':
        sys.exit(f'{path}: no FNISA patch table at 10h')
    if image[6] != 0:
        sys.exit(f'{path}: byte 6 must be 0 for the PCjr')
    if check:
        if sum(image) & 0xFF:
            sys.exit(f'{path}: checksum is off')
        return
    image[-1] = -sum(image[:-1]) & 0xFF
    open(path, 'wb').write(image)


if __name__ == '__main__':
    main()
