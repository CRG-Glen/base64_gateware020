/* Custom chip registers (offsets from 0xDFF000), as documented in the
   Amiga Hardware Reference Manual. Written for this project. */
#ifndef HW_H
#define HW_H
#include "types.h"
#define CUSTOM_BASE 0xDFF000
#define REGW(off) (*(volatile UWORD *)(CUSTOM_BASE + (off)))
#define REGL(off) (*(volatile ULONG *)(CUSTOM_BASE + (off)))
enum {
  DMACONR = 0x002, VPOSR = 0x004, VHPOSR = 0x006, INTENAR = 0x01C, INTREQR = 0x01E,
  BLTCON0 = 0x040, BLTCON1 = 0x042, BLTAFWM = 0x044, BLTALWM = 0x046,
  BLTCPT = 0x048, BLTBPT = 0x04C, BLTAPT = 0x050, BLTDPT = 0x054, BLTSIZE = 0x058,
  BLTCON0L = 0x05A, BLTSIZV = 0x05C, BLTSIZH = 0x05E,
  BLTCMOD = 0x060, BLTBMOD = 0x062, BLTAMOD = 0x064, BLTDMOD = 0x066,
  BLTCDAT = 0x070, BLTBDAT = 0x072, BLTADAT = 0x074,
  COP1LC = 0x080, COP2LC = 0x084, COPJMP1 = 0x088, COPJMP2 = 0x08A,
  DIWSTRT = 0x08E, DIWSTOP = 0x090, DDFSTRT = 0x092, DDFSTOP = 0x094,
  DMACON = 0x096, INTENA = 0x09A, INTREQ = 0x09C, ADKCON = 0x09E,
  BPL1PT = 0x0E0, BPLCON0 = 0x100, BPLCON1 = 0x102, BPLCON2 = 0x104,
  BPLCON3 = 0x106, BPL1MOD = 0x108, BPL2MOD = 0x10A, BPLCON4 = 0x10C,
  SPR0PT = 0x120, COLOR00 = 0x180, BEAMCON0 = 0x1DC, DIWHIGH = 0x1E4, FMODE = 0x1FC
};
/* DMACON / INTENA bits */
#define DMAF_SETCLR 0x8000
#define DMAF_BLTPRI 0x0400
#define DMAF_DMAEN  0x0200
#define DMAF_BPLEN  0x0100
#define DMAF_COPEN  0x0080
#define DMAF_BLTEN  0x0040
#define DMAF_SPREN  0x0020
#define DMAF_AUDIO  0x000F
#define DMAF_BLTBUSY 0x4000
/* copper instructions */
#define CMOVE(reg, val) (reg), (val)
#define CWAIT(v, h)     ((((v) & 0xFF) << 8) | (((h) & 0xFE)) | 1), 0xFFFE
#define CEND            0xFFFF, 0xFFFE
static inline void wait_blit(void) {
  (void)REGW(DMACONR);                       /* first read: Agnus bug on early chips */
  while (REGW(DMACONR) & DMAF_BLTBUSY) ;
}
static inline ULONG beam_line(void) {        /* current vertical beam position 0..312 */
  return (REGL(VPOSR) >> 8) & 0x1FF;
}
#endif
