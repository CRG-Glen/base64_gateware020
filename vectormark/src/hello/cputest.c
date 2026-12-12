/* CPU-only test program for vamos (no custom chips): exercises 32x32->64
   multiplies, divides and fixed-point maths and prints a checksum, so the
   same code can be checked on the host, in vamos and on real hardware. */
#include "rt.h"

static ULONG checksum(void) {
  ULONG h = 2166136261u, i;
  long long acc = 0;
  for (i = 1; i < 2000; i++) {
    LONG a = (LONG)(i * 2654435761u) >> 8, b = (LONG)i * 37 - 4000;
    acc += (long long)a * b;                   /* muls.l 64-bit */
    h = (h ^ (ULONG)(acc >> 16)) * 16777619u;
    h ^= (ULONG)(a / (b | 1));                 /* divs.l */
  }
  return h;
}

int main(void) {
  char buf[64], *p;
  if (!rt_open()) return 20;
  p = fmt_s(buf, "cputest checksum ");
  p = fmt_u(p, checksum());
  p = fmt_s(p, "\n");
  put(buf);
  rt_close();
  return 0;
}
