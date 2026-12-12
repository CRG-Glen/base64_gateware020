| Startup code: works from the Shell and from Workbench.
| Saves SysBase, picks up the Workbench startup message, calls
| int main(void), replies to Workbench and returns main's result.
	.section .text.start,"ax"
	.globl	_start
_start:
	movem.l	%d2-%d7/%a2-%a6,-(%sp)
	move.l	%sp,__entry_sp
	move.l	%a0,__cmdline
	move.l	%d0,__cmdlen
	move.l	4.w,%a6
	move.l	%a6,SysBase
	sub.l	%a1,%a1
	jsr	-294(%a6)		| FindTask(NULL)
	move.l	%d0,%a4
	tst.l	172(%a4)		| pr_CLI
	bne.s	1f
	lea	92(%a4),%a0		| pr_MsgPort
	jsr	-384(%a6)		| WaitPort
	lea	92(%a4),%a0
	jsr	-372(%a6)		| GetMsg
	move.l	%d0,WBenchMsg
1:	jsr	main
.Lafter_main:
	move.l	%d0,%d7
	move.l	WBenchMsg,%d0
	beq.s	2f
	move.l	SysBase,%a6
	jsr	-132(%a6)		| Forbid: Workbench may unload us after the reply
	move.l	WBenchMsg,%a1
	jsr	-378(%a6)		| ReplyMsg
2:	move.l	%d7,%d0
	movem.l	(%sp)+,%d2-%d7/%a2-%a6
	rts

| void exit(int code): unwind to _start's caller from anywhere
	.globl	exit
exit:
	move.l	4(%sp),%d0
	move.l	__entry_sp,%sp
	bra.s	.Lafter_main

	.section .bss
	.globl	SysBase, WBenchMsg, __cmdline, __cmdlen
SysBase:	.long	0
WBenchMsg:	.long	0
__cmdline:	.long	0
__cmdlen:	.long	0
__entry_sp:	.long	0
