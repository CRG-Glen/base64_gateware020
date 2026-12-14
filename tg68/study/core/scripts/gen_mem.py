#!/usr/bin/env python3
"""Placeholder contents for the microcode ROM (1,024 x 72) and the decode
ROM (1,024 x 36): pseudo-random with a fixed seed, so that synthesis cannot
remove any logic the ROMs drive and the build is reproducible. These are
NOT microcode. Phase 3 replaces them with assembled microcode."""
import os, random
here = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'mem')
r = random.Random(68020)
with open(os.path.join(here, 'ucode.mem'), 'w') as f:
    for _ in range(1024):
        f.write('%018x\n' % r.getrandbits(72))
with open(os.path.join(here, 'decode.mem'), 'w') as f:
    for _ in range(1024):
        f.write('%09x\n' % r.getrandbits(36))
