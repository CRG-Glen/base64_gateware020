#!/usr/bin/env python3
"""Run Amiga programs in FS-UAE, headless, and collect their results.

    tools/uae_run.py [--model ecs|ocs|aga] [--rom FILE] [--shot out.png]
                     [--timeout S] [--cycle-exact] PROGRAM [ARGS...]

Boots the emulator from a folder on the host (build/uae/<model>/hd) whose
S:Startup-Sequence runs PROGRAM. The program writes its results to
vmresult.txt in that folder; this script waits for the file, prints it,
stops the emulator and exits 0. With --shot, the screen is captured once
the program writes vmtest.ready (the picture is up).

Kickstart: --rom, else $VM_KICKSTART, else /home/user/amiga-roms/kick323_a500.rom
if present, else FS-UAE's built-in AROS ROM. Kickstart ROMs are
copyrighted: they are never copied into the repository.

The emulator is for correctness (pictures, results files, no crashes), not
for speed: its timings are not the real chipset's even with --cycle-exact.
Benchmark numbers come from real hardware.
"""
import argparse
import os
import shutil
import signal
import subprocess
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_ROM = '/home/user/amiga-roms/kick323_a500.rom'

MODELS = {
    # model: (FS-UAE amiga_model, chip RAM KB)
    'ocs': ('A500', 512),
    'ecs': ('A500+', 1024),
    'aga': ('A1200', 2048),
}


def free_display():
    for n in range(90, 200):
        if not os.path.exists('/tmp/.X11-unix/X%d' % n) and not os.path.exists('/tmp/.X%d-lock' % n):
            return n
    sys.exit('uae_run: no free X display')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--model', default='ecs', choices=sorted(MODELS))
    ap.add_argument('--rom')
    ap.add_argument('--aros', action='store_true', help="use FS-UAE's built-in AROS ROM")
    ap.add_argument('--shot')
    ap.add_argument('--timeout', type=float, default=60)
    ap.add_argument('--cycle-exact', action='store_true')
    ap.add_argument('--keep', action='store_true', help='leave the emulator folder as it is')
    ap.add_argument('program')
    ap.add_argument('args', nargs='*')
    a = ap.parse_args()

    rom = '' if a.aros else a.rom or os.environ.get('VM_KICKSTART') or (DEFAULT_ROM if os.path.exists(DEFAULT_ROM) else '')
    model, chip = MODELS[a.model]
    work = os.path.join(ROOT, 'build', 'uae', a.model)
    hd = os.path.join(work, 'hd')
    shutil.rmtree(hd, ignore_errors=True)
    os.makedirs(os.path.join(hd, 'S'))
    os.makedirs(os.path.join(work, 'base'), exist_ok=True)
    prog = os.path.basename(a.program)
    shutil.copy(a.program, os.path.join(hd, prog))
    with open(os.path.join(hd, 'S', 'Startup-Sequence'), 'w') as f:
        f.write(' '.join([prog] + a.args) + '\n')

    cfg = ['[fs-uae]',
           'base_dir = %s' % os.path.join(work, 'base'),
           'amiga_model = %s' % model,
           'cpu = 68030',
           'uae_cpu_24bit_addressing = false',
           'chip_memory = %d' % chip,
           'zorro_iii_memory = 16384',
           'hard_drive_0 = %s' % hd,
           'floppy_drive_0 =',
           'window_width = 768', 'window_height = 576',
           'automatic_input_grab = 0',
           'audio_driver = null']
    if rom:
        cfg.append('kickstart_file = %s' % rom)
    if a.cycle_exact:
        cfg += ['uae_cycle_exact = true', 'uae_cpu_speed = real']
    conf = os.path.join(work, 'run.fs-uae')
    open(conf, 'w').write('\n'.join(cfg) + '\n')

    disp = free_display()
    env = dict(os.environ, DISPLAY=':%d' % disp)
    log = open(os.path.join(work, 'log.txt'), 'w')
    xvfb = subprocess.Popen(['Xvfb', ':%d' % disp, '-screen', '0', '800x600x24', '-nolisten', 'tcp'],
                            stdout=log, stderr=log)
    uae = None
    try:
        time.sleep(1)
        uae = subprocess.Popen(['fs-uae', conf], env=env, stdout=log, stderr=log)
        result = os.path.join(hd, 'vmresult.txt')
        ready = os.path.join(hd, 'vmtest.ready')
        shot_done = not a.shot
        t0 = time.time()
        while time.time() - t0 < a.timeout:
            if uae.poll() is not None:
                sys.exit('uae_run: emulator exited (log: %s)' % log.name)
            if not shot_done and os.path.exists(ready):
                time.sleep(1.0)
                subprocess.run(['import', '-display', ':%d' % disp, '-window', 'root', a.shot],
                               check=True, env=env)
                shot_done = True
                print('screenshot: %s' % a.shot)
            if os.path.exists(result) and shot_done:
                time.sleep(0.5)                     # let the write finish
                sys.stdout.write(open(result).read())
                return 0
            time.sleep(0.2)
        if a.shot and not shot_done:
            subprocess.run(['import', '-display', ':%d' % disp, '-window', 'root', a.shot], env=env)
            print('timeout screenshot: %s' % a.shot)
        sys.exit('uae_run: no vmresult.txt after %.0f s (ROM: %s)' % (a.timeout, rom or 'AROS'))
    finally:
        for p in (uae, xvfb):
            if p and p.poll() is None:
                p.send_signal(signal.SIGTERM)
                try:
                    p.wait(5)
                except subprocess.TimeoutExpired:
                    p.kill()


if __name__ == '__main__':
    sys.exit(main())
