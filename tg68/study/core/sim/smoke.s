| a first program for the soft core: a few instructions, then the end marker
        .org 0
        .long 0x00007F00, start
        .org 0x400
start:  moveq   #5,%d0
        move.l  %d0,%d1
        add.l   %d0,%d1
        lea     0x6000,%a0
        move.l  %d1,(%a0)
        move.l  (%a0),%d2
        addq.l  #1,(%a0)
        move.l  (%a0)+,%d3
        moveq   #3,%d4
1:      addq.l  #1,%d5
        dbra    %d4,1b
        bsr.s   sub
        cmp.l   #11,%d3
        bne.s   bad
        cmp.l   #4,%d5
        bne.s   bad
        cmp.l   #0x77,%d6
        bne.s   bad
        move.l  #0x600DC0DE,(0x3FFFF0).l
bad:    bra.s   bad
sub:    moveq   #0x77,%d6
        rts
