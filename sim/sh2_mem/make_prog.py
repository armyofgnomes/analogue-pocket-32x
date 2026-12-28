#!/usr/bin/env python3
"""Boot image for sim/sh2_mem (no Sega code): sets the SH-2 bus controller to the values the 32X
boot ROM uses, turns the cache on, and runs the memory loops of the 32xspd benchmark, each bracketed
by writes to a COMM register that the bench times. Output: one 16-bit hex word per line."""
import os, struct, sys

img = bytearray(0xC00)
code, lits = [], []          # code: ints or ('lit', reg, value); addresses from ORG
ORG = 0x140

def w(*ops): code.extend(ops)
def lit(reg, val): code.append(('lit', reg, val & 0xFFFFFFFF))
def align(mod):              # pad with nops until the next address is mod (mod 16)
    while (ORG + 2 * len(code)) % 16 != mod: w(0x0009)
def flush():                 # literal pool, jumped over
    global lits
    here = len(code)
    if (ORG + 2 * (here + 2)) % 4: w(0x0009); here += 1
    vals = sorted({c[2] for c in code if isinstance(c, tuple)})
    w(0xA000 | (len(vals) * 2), 0x0009)
    pool = {v: ORG + 2 * (len(code) + 2 * i) for i, v in enumerate(vals)}
    for v in vals: w(v >> 16, v & 0xFFFF)
    for i, c in enumerate(code):
        if isinstance(c, tuple):
            pc = ORG + 2 * i
            d = (pool[c[2]] - ((pc + 4) & ~3)) // 4
            assert 0 <= d < 256, d
            code[i] = 0xD000 | c[1] << 8 | d

# Bus controller, as the 32X boot ROM leaves it: BCR1, BCR2, WCR, MCR (bank active), RTCSR/RTCNT/RTCOR
for a, v in ((0xE0, 0x0001), (0xE4, 0x00A8), (0xE8, 0x0055), (0xEC, 0x0AB8), (0xF0, 0x0008),
             (0xF4, 0x0000), (0xF8, 0x0059)):
    lit(9, 0xFFFFFF00 | a); lit(0, 0xA55A0000 | v); w(0x2902)       # mov.l r0,@r9
lit(9, 0xFFFF8446); w(0xE000, 0x2901)                               # SDRAM mode register
lit(9, 0xFFFFFE92); w(0xE011, 0x2900)                               # cache on, purged
lit(8, 0x20004028)                                                  # COMM8: time marks
flush()

seq    = [0x6212, 0x5211, 0x5212, 0x5213, 0x7110, 0x8801, 0x8FF8, 0x70FF]
cached = seq[:4] + [0x7100] + seq[5:]
sparse = [0x6212, 0x5214, 0x5218, 0x521C, 0x7140, 0x8801, 0x8FF8, 0x70FF]
write  = [0x2122, 0x1121, 0x1122, 0x1123, 0x7110, 0x8801, 0x8FF8, 0x70FF]
copy   = [0x6216, 0x2322, 0x6216, 0x1321, 0x6216, 0x1322, 0x6216, 0x1323, 0x7310, 0x8801, 0x8FF4, 0x70FF]
# loop, its alignment in 32xspd, source/destination
tests = [(cached, 4, 0x06010000, 0), (seq, 4, 0x06014000, 0), (seq, 4, 0x02004000, 0),
         (sparse, 4, 0x06020000, 0), (sparse, 4, 0x02020000, 0),
         (sparse, 12, 0x26010000, 0), (sparse, 12, 0x22000000, 0),
         (write, 12, 0x06010000, 0), (write, 12, 0x04010000, 0),
         (copy, 14, 0x06018000, 0x04010000), (copy, 8, 0x02008000, 0x04010000)]
N = 256
for i, (loop, mod, src, dst) in enumerate(tests):
    for n, off in ((3, 0x8000), (N, 0)):       # a short pass first, to get the code cached
        # both passes must run the same copy of the loop: subroutine at the end of the test
        code.append(('call', i, n, src + off, dst))
# lay out calls: literals r1,r3,r0, then bsr
seqs, code2 = [], []
calls = [c for c in code if isinstance(c, tuple) and c[0] == 'call']
code = [c for c in code if not (isinstance(c, tuple) and c[0] == 'call')]
bsrs = []
for _, i, n, src, dst in calls:
    lit(1, src); lit(3, dst); lit(0, n)
    w(0xE500 | (i + 1 if n == N else 0x40))    # r5 = mark
    bsrs.append((len(code), i)); w(0xB000, 0x0009)
w(0xE57F, 0x2851)                              # mark 7F: end
w(0xAFFE, 0x0009)
flush()
subs = {}
for i, (loop, mod, *_r) in enumerate(tests):
    while (ORG + 2 * (len(code) + 3)) % 16 != mod: w(0x0009)
    subs[i] = len(code)
    w(0x2851, 0x6781, 0x0009)                  # mark start; read it back (drains the write)
    w(*loop)
    w(0x6781, 0x7540, 0x2851, 0x6781)          # drain writes; mark | 0x40 = end
    w(0x000B, 0x0009)
for at, i in bsrs:
    d = subs[i] - (at + 2)
    code[at] = 0xB000 | (d & 0xFFF)

# Reset vectors: power-on (0/4) and manual reset (8/C), the one the 32X uses
struct.pack_into('>IIII', img, 0, *[ORG, 0x0603F000] * 2)
end = ORG + 2 * len(code)
assert end <= 0x800, hex(end)
struct.pack_into('>%dH' % len(code), img, ORG, *code)
# Slave: the same bus controller setup (its boot ROM does this too: without it the slave runs SDRAM
# as ordinary memory, 8 slow cycles per 32 bits), cache on, then an endless loop out of its cache
# (as in 32xspd). SH2_SLAVE=read|write|mix: it keeps the SDRAM busy instead, as when both SH-2s draw.
struct.pack_into('>IIII', img, 0x800, *[0x140, 0x0603F800] * 2)
POOL = 0x1A0
pool = [POOL + 0x20, 0xFFFFFFE0, 0xFFFFFE92, 0x06030000, 0x06034000]
bsc = [0xA55A0000 | v for v in (0x0001, 0x00A8, 0x0055, 0x0AB8, 0x0008, 0x0000, 0x0059)]
s = []
def pl(reg, k): s.append(0xD000 | reg << 8 | (POOL + 4 * k - ((0x140 + 2 * len(s) + 4) & ~3)) // 4)
pl(8, 0); pl(9, 1)
for k in range(7): s += [0x6086, 0x1900 | k]                       # mov.l @r8+,r0; mov.l r0,@(k*4,r9)
pl(9, 2); s += [0xE011, 0x2900]
body = {'read': [0x6212, 0x5214, 0x5218, 0x521C], 'write': [0x2322, 0x1321, 0x1322, 0x1323],
        'mix': [0x6212, 0x5214, 0x2322, 0x1321]}.get(os.environ.get('SH2_SLAVE', 'idle'))
if body:                     # r1/r3 = read/write pointers; 127 loops of 64/16 bytes, then start over
    outer = len(s)
    pl(1, 3); pl(3, 4); s.append(0xE07F)
    inner = len(s)
    s += body + [0x7140, 0x4010]
    s += [0x8F00 | ((inner - (len(s) + 2)) & 0xFF), 0x7310]
    s += [0xA000 | ((outer - (len(s) + 2)) & 0xFFF), 0x0009]
else:
    s += [0xAFFE, 0x0009]
assert 0x140 + 2 * len(s) <= POOL
struct.pack_into('>%dH' % len(s), img, 0x940, *s)
struct.pack_into('>5I', img, 0x800 + POOL, *pool)
struct.pack_into('>7I', img, 0x800 + POOL + 0x20, *bsc)
open(sys.argv[1], 'w').write('\n'.join('%04x' % x for x in struct.unpack('>%dH' % (len(img) // 2), img)) + '\n')
