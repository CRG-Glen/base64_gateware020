#include "rt.h"
struct Library *DOSBase, *GfxBase;

int rt_open(void) {
  DOSBase = OpenLibrary("dos.library", 33);
  GfxBase = OpenLibrary("graphics.library", 33);
  return DOSBase && GfxBase;
}
void rt_close(void) {
  if (GfxBase) CloseLibrary(GfxBase);
  if (DOSBase) CloseLibrary(DOSBase);
}
ULONG str_len(const char *s) { const char *p = s; while (*p) p++; return p - s; }
void put(const char *s) {
  if (!DOSBase || WBenchMsg) return;
  BPTR o = Output();
  if (o) Write(o, s, str_len(s));
}
char *fmt_s(char *p, const char *s) { while (*s) *p++ = *s++; *p = 0; return p; }
char *fmt_u(char *p, ULONG v) {
  char t[12]; int n = 0;
  do { t[n++] = '0' + v % 10; v /= 10; } while (v);
  while (n) *p++ = t[--n];
  *p = 0; return p;
}
/* gcc may emit calls to these */
void *memset(void *d, int c, ULONG n) { UBYTE *p = d; while (n--) *p++ = c; return d; }
void *memcpy(void *d, const void *s, ULONG n) { UBYTE *p = d; const UBYTE *q = s; while (n--) *p++ = *q++; return d; }
void *mem_set(void *d, int c, ULONG n) { return memset(d, c, n); }
void *mem_cpy(void *d, const void *s, ULONG n) { return memcpy(d, s, n); }
int file_write(const char *name, const void *buf, ULONG len) {
  BPTR f = Open(name, MODE_NEWFILE);
  if (!f) return 0;
  LONG n = Write(f, buf, len);
  Close(f);
  return n == (LONG)len;
}
