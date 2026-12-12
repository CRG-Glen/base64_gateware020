/* Basic AmigaOS types. Written for this project; sizes follow the AmigaOS ABI. */
#ifndef TYPES_H
#define TYPES_H
typedef unsigned char  UBYTE;  typedef signed char  BYTE;
typedef unsigned short UWORD;  typedef signed short WORD;
typedef unsigned long  ULONG;  typedef signed long  LONG;
typedef void *APTR;
typedef long BPTR;
struct Library; struct Task;
#define NULL ((void *)0)
#define MEMF_ANY    0
#define MEMF_PUBLIC (1UL << 0)
#define MEMF_CHIP   (1UL << 1)
#define MEMF_FAST   (1UL << 2)
#define MEMF_CLEAR  (1UL << 16)
#define MODE_OLDFILE 1005
#define MODE_NEWFILE 1006
/* Put a variable in chip RAM (the custom chips can only read chip RAM). */
#define CHIP    __attribute__((section(".datachip"), aligned(8)))
#define CHIPBSS __attribute__((section(".bsschip"), aligned(8)))
#endif
