// Compact core study: microcode and decode word fields.
// Stage A1: the microcode ROM is 2,048 words of 90 bits (10 block RAMs),
// the decode ROM 1,024 words of 54 (3). 88 and 39 bits are used; the rest
// is room for stages A2 to A4. The assembler (ucode/uasm.py) has the same
// tables: change both together.
`define UW 90
`define DW 54
`define AW 11

// microcode word
`define U_RA    2:0     // read port A register select
`define U_RB    5:3     // read port B register select
`define U_RW    8:6     // write register select
`define U_RT    12:9    // bank 1 register (temporaries, other SP, VBR, ...)
`define U_WE    13      // write the register file
`define U_RWS   14      // write data: 0 result bus, 1 address unit
`define U_WSZ   16:15   // 0 byte, 1 word, 2 long, 3 the instruction's
`define U_ASEL  19:17
`define U_BSEL  23:20
`define U_FN    27:24   // 15: the instruction's (decode ROM)
`define U_MF    30:28   // miscellaneous-group function
`define U_CC    33:31   // 5: the instruction's
`define U_AUB   35:34
`define U_AUO   39:36
`define U_AUD   41:40   // 0 none, 1 AR, 2 fetch redirect
`define U_CRED  42      // redirect only if the condition holds
`define U_MEM   45:43   // 0 none, 1 read, 2 write
`define U_MSZ   47:46   // 0 byte, 1 word, 2 long, 3 the instruction's
`define U_Q     49:48   // extension words taken from the queue into ext (3: the EA's)
`define U_SEQ   52:50
`define U_COND  57:53
`define U_NEXT  68:58
`define U_MISC  74:69
`define U_RTW   87:84   // as U_RT, for the write port
`define U_K     83:75   // a constant: the vector number and frame format (VECK), a loop count (LC_K)

// sequencer codes
`define SEQ_NEXT 3'd0
`define SEQ_JUMP 3'd1
`define SEQ_DSP3 3'd2   // next + 2 * IR[2:0]
`define SEQ_RET  3'd3   // to the execute routine (after a two-word EA routine)
`define SEQ_END  3'd4   // dispatch the next instruction (in the last micro-op but one)
`define SEQ_EA   3'd5   // EA routine of IR[5:0], kind cond[1:0], then next
`define SEQ_JCC  3'd6
`define SEQ_REP  3'd7   // repeat this micro-op until the condition holds

// misc codes
`define M_NONE   6'd0
`define M_SR     6'd1
`define M_CCR    6'd2
`define M_SUPER  6'd3
`define M_IPL    6'd4
`define M_LC_B   6'd5
`define M_LC_K   6'd6
`define M_SHR    6'd7   // load the shifter, register form (and the loop counter)
`define M_SHM    6'd8   // load the shifter, memory form
`define M_MUL    6'd9
`define M_DQH    6'd10
`define M_DQL    6'd11
`define M_DIV    6'd12
`define M_MML    6'd13
`define M_MMS    6'd14
`define M_BF     6'd15
`define M_BFO    6'd16
`define M_BFW    6'd17
`define M_CREGW  6'd18  // MOVEC to SFC, DFC or CACR, by the control register's number in ext
`define M_VECK   6'd19
`define M_VECT   6'd20
`define M_VECI   6'd21
`define M_VECD   6'd22
`define M_SHS    6'd23  // shifter: one more bit (ROXL/ROXR), stop at loop counter 0
`define M_DBW    6'd24  // DBcc: no register write if the condition is true
`define M_ZST    6'd25  // logic flags with Z kept if it was clear (the high half of a 64-bit result)
`define M_PRIV   6'd26  // privileged: in user mode this micro-op writes nothing and the privilege violation follows
`define M_SRI    6'd27  // the result to CCR (byte size) or to SR (word size, privileged)
`define M_NOTRC  6'd28  // this instruction is not traced (illegal, privilege, line A and F: as TG68K)
`define M_MCCHK  6'd29  // MOVEC: illegal instruction if ext names no control register

// decode word
`define D_ENTRY  10:0
`define D_EA     14:11  // see cc_seq.v
`define D_FN     18:15
`define D_CC     21:19
`define D_SIZE   23:22  // 3: IR[7:6]
`define D_MODES  28:24
`define D_PRIV   29     // privileged: the privilege violation exception in user mode
`define D_SINGLE 30     // the Dn / An variant (or the only routine) is one micro-op
`define D_LEN    32:31  // extension words taken at dispatch (3: by the branch displacement; with EA 4: dispatch on IR[5:0])
`define D_MF     35:33
`define D_XSINGLE 36    // the execute routine after the EA routine is one micro-op
`define D_FDN    37     // IR[2:0] is a data register whatever IR[5:3] says
`define D_ISINGLE 38    // the immediate variant is one micro-op
