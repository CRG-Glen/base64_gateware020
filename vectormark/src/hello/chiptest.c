/* Step 1 smoke test: proves the toolchain, the hunk loader (code, data,
   chip data, chip BSS, relocations), Workbench/Shell startup, taking over
   and restoring the display, the copper and the blitter.

   Shows a copper gradient behind blitter-filled bars for about 5 seconds,
   measures blitter fills and a CPU loop per frame, writes vmresult.txt. */
#include "rt.h"
#include "hw.h"
#include "sys.h"

#define W 320
#define H 256
#define DEPTH 4
#define ROWBYTES (W / 8)
#define PLANE (ROWBYTES * H)

static UBYTE planes[DEPTH][PLANE] CHIPBSS;
static UBYTE scratch[PLANE] CHIPBSS;
static UWORD copper[1024] CHIPBSS;
static const UWORD palette[16] = {        /* chip-independent data hunk */
  0x000, 0xF40, 0xF80, 0xFC0, 0xCF0, 0x4F4, 0x0F8, 0x0FC,
  0x0CF, 0x08F, 0x44F, 0x80F, 0xC0F, 0xF0C, 0xF08, 0xFFF };
static const char banner[] = "VectorMark chipset smoke test\n";

static void build_copper(void) {
  UWORD *c = copper;
  ULONG i;
  *c++ = FMODE;   *c++ = 0;                  /* AGA: back to OCS fetch */
  *c++ = BPLCON3; *c++ = 0x0C00;
  *c++ = BPLCON4; *c++ = 0x0011;
  *c++ = DIWSTRT; *c++ = 0x2C81;
  *c++ = DIWSTOP; *c++ = 0x2CC1;
  *c++ = DDFSTRT; *c++ = 0x0038;
  *c++ = DDFSTOP; *c++ = 0x00D0;
  *c++ = BPLCON0; *c++ = (DEPTH << 12) | 0x0200;
  *c++ = BPLCON1; *c++ = 0;
  *c++ = BPLCON2; *c++ = 0;
  *c++ = BPL1MOD; *c++ = 0;
  *c++ = BPL2MOD; *c++ = 0;
  for (i = 0; i < DEPTH; i++) {
    ULONG a = (ULONG)planes[i];
    *c++ = BPL1PT + i * 4;     *c++ = a >> 16;
    *c++ = BPL1PT + i * 4 + 2; *c++ = a & 0xFFFF;
  }
  for (i = 1; i < 16; i++) { *c++ = COLOR00 + i * 2; *c++ = palette[i]; }
  for (i = 0; i < H; i++) {                  /* background gradient */
    ULONG v = 0x2C + i;
    if (v == 0x100) { *c++ = 0xFFDF; *c++ = 0xFFFE; }   /* past line 255 */
    *c++ = ((v & 0xFF) << 8) | 0x07; *c++ = 0xFFFE;
    *c++ = COLOR00; *c++ = (i >> 4) | ((i >> 5) << 4);
  }
  *c++ = 0xFFFF; *c++ = 0xFFFE;
}

/* fill a word-aligned rectangle in one plane with ones or zeros */
static void blit_rect(UBYTE *plane, ULONG x, ULONG y, ULONG w, ULONG h, int set) {
  ULONG words = w / 16;
  wait_blit();
  REGW(BLTCON0) = 0x0100 | (set ? 0xFF : 0x00);   /* D only, minterm all/none */
  REGW(BLTCON1) = 0;
  REGL(BLTDPT) = (ULONG)(plane + y * ROWBYTES + (x / 16) * 2);
  REGW(BLTDMOD) = ROWBYTES - words * 2;
  REGW(BLTSIZE) = (h << 6) | words;
}

static void draw(void) {
  ULONG i, p;
  for (i = 0; i < 15; i++) {
    ULONG colour = i + 1, x = 16 + (i % 5) * 64, y = 24 + (i / 5) * 72;
    for (p = 0; p < DEPTH; p++)
      blit_rect(planes[p], x, y, 48, 56, (colour >> p) & 1);
  }
  wait_blit();
}

int main(void) {
  static char out[512];
  char *p = out;
  ULONG frames, blits = 0, loops = 0, last, now;
  if (!rt_open()) return 20;
  put(banner);
  sys_takeover();
  build_copper();
  REGL(COP1LC) = (ULONG)copper;
  REGW(COPJMP1) = 0;
  draw();
  /* blitter: full-plane fills of the off-screen buffer for 50 frames */
  wait_frame();
  last = beam_line();
  for (frames = 0; frames < 50; ) {
    blit_rect(scratch, 0, 0, W, H, blits & 1);
    blits++;
    now = beam_line();
    if (now < last) frames++;                /* the beam wrapped: a new frame */
    last = now;
  }
  wait_blit();
  /* CPU: a simple integer loop for 50 frames */
  wait_frame();
  last = beam_line();
  for (frames = 0; frames < 50; ) {
    volatile ULONG x = loops * 3; (void)x;
    loops++;
    now = beam_line();
    if (now < last) frames++;
    last = now;
  }
  Permit();                       /* tell the test harness the picture is up */
  file_write("vmtest.ready", "1", 1);
  Forbid();
  for (frames = 0; frames < 250; frames++) wait_frame();
  sys_restore();
  p = fmt_s(p, "chiptest 1\nblit_fills_50_frames ");
  p = fmt_u(p, blits);
  p = fmt_s(p, "\ncpu_loops_50_frames ");
  p = fmt_u(p, loops);
  p = fmt_s(p, "\n");
  put(out);
  file_write("vmresult.txt", out, p - out);
  rt_close();
  return 0;
}
