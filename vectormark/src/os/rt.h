/* Small runtime for the suite: library setup, text output, strings. */
#ifndef RT_H
#define RT_H
#include "types.h"
#include "osstubs.h"
extern APTR WBenchMsg;
int  rt_open(void);                 /* open dos + graphics, 0 on failure */
void rt_close(void);
void put(const char *s);            /* to the Shell, or nowhere from Workbench */
char *fmt_u(char *p, ULONG v);      /* append decimal, return new end */
char *fmt_s(char *p, const char *s);
ULONG str_len(const char *s);
void *mem_set(void *d, int c, ULONG n);
void *mem_cpy(void *d, const void *s, ULONG n);
int  file_write(const char *name, const void *buf, ULONG len);
void exit(int code) __attribute__((noreturn));
#endif
