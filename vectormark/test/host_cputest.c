#include <stdio.h>
#include <stdint.h>
typedef uint32_t ULONG; typedef int32_t LONG;
static ULONG checksum(void) {
  ULONG h = 2166136261u, i; long long acc = 0;
  for (i = 1; i < 2000; i++) {
    LONG a = (LONG)(i * 2654435761u) >> 8, b = (LONG)i * 37 - 4000;
    acc += (long long)a * b; h = (h ^ (ULONG)(acc >> 16)) * 16777619u; h ^= (ULONG)(a / (b | 1));
  }
  return h;
}
int main(void){ printf("cputest checksum %u\n", checksum()); return 0; }
