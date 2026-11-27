#!/usr/bin/env python3
"""bit2pcap.py IN.bit OUT.bin - Xilinx .bit -> PCAP DMA image for Zynq-7000 (the layout of
`bootgen -process_bitstream bin`): header (fields a..e) stripped, payload byte-swapped per 32-bit word so
that the little-endian DMA reads 0xAA995566 for the sync word. Writes OUT and OUT.crc
("len=<bytes> crc32=0x<zlib crc of OUT> bit_sha256=<sha of IN> payload_sha256=<sha of raw payload>").
Checked 2026-11-26: output byte-identical to bootgen 2025.2 -process_bitstream bin for r119d_test.bit.
(payload_sha256 here = sha of the whole e-field; archive_build.sh hashes from 16 bytes before the sync word, so
it differs from MANIFEST bit_payload_sha256 by definition - use bit_sha256 for the bitstream-match check.)"""
import hashlib, struct, sys, zlib

def payload(raw):
    # .bit header: 2-byte len + 9-byte magic, 2-byte len + 'a', then fields 'a'..'d' (2-byte len + data), 'e' (4-byte len)
    i = 2 + struct.unpack(">H", raw[:2])[0]
    i += 2                                     # length of the 'a' key (always 1)
    while True:
        key = raw[i:i + 1]; i += 1
        if key == b"e":
            n = struct.unpack(">I", raw[i:i + 4])[0]; i += 4
            return raw[i:i + n]
        if key not in (b"a", b"b", b"c", b"d"):
            sys.exit("bit2pcap: unexpected header key %r at %d" % (key, i - 1))
        n = struct.unpack(">H", raw[i:i + 2])[0]; i += 2 + n

def main():
    src, dst = sys.argv[1], sys.argv[2]
    raw = open(src, "rb").read()
    p = payload(raw)
    if len(p) % 4:
        p += b"\xff" * (4 - len(p) % 4)
    if p.find(b"\xaa\x99\x55\x66") < 0:
        sys.exit("bit2pcap: no sync word in the payload")
    out = b"".join(p[k:k + 4][::-1] for k in range(0, len(p), 4))
    out += struct.pack("<I", 0x20000000)      # bootgen -process_bitstream bin appends one NOOP: byte-identical
    open(dst, "wb").write(out)
    info = "len=%d crc32=0x%08X bit_sha256=%s payload_sha256=%s" % (
        len(out), zlib.crc32(out) & 0xFFFFFFFF, hashlib.sha256(raw).hexdigest(), hashlib.sha256(p).hexdigest())
    open(dst + ".crc", "w").write(info + "\n")
    print(info)

if __name__ == "__main__":
    main()
