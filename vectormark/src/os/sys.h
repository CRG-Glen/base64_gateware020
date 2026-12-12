/* Taking the display and blitter from the OS and giving them back. */
#ifndef SYS_H
#define SYS_H
#include "types.h"
void sys_takeover(void);   /* blank OS display, own blitter, Forbid */
void sys_restore(void);    /* the OS display back, Permit */
void wait_line(ULONG line);/* busy-wait until the beam reaches a line */
void wait_frame(void);     /* until the start of the next frame (line 300) */
#endif
