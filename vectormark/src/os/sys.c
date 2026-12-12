#include "rt.h"
#include "hw.h"
#include "sys.h"
#define GFX_ACTIVIEW(g) (*(APTR *)((UBYTE *)(g) + 34))
#define GFX_COPINIT(g)  (*(ULONG *)((UBYTE *)(g) + 38))
static APTR old_view;
static UWORD old_dma;

void sys_takeover(void) {
  old_view = GFX_ACTIVIEW(GfxBase);
  LoadView(NULL);
  WaitTOF(); WaitTOF();
  OwnBlitter();
  WaitBlit();
  Forbid();
  old_dma = REGW(DMACONR);
  REGW(DMACON) = DMAF_SPREN | DMAF_AUDIO;            /* sprites and audio off */
  REGW(DMACON) = DMAF_SETCLR | DMAF_DMAEN | DMAF_BPLEN | DMAF_COPEN | DMAF_BLTEN;
}
void sys_restore(void) {
  wait_blit();
  REGL(COP1LC) = GFX_COPINIT(GfxBase);
  REGW(COPJMP1) = 0;
  REGW(DMACON) = DMAF_SETCLR | (old_dma & 0x07FF);
  LoadView(old_view);
  WaitTOF(); WaitTOF();
  Permit();
  DisownBlitter();
}
void wait_line(ULONG line) {
  while (beam_line() != line) ;
}
void wait_frame(void) {
  while (beam_line() == 300) ;
  wait_line(300);
}
