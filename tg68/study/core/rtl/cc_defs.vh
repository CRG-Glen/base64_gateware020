// Compact core study, phase 2: microcode and decode word fields.
// The microcode word is 72 bits (ARCH.md 4.1, as built), the decode word 36.

// microcode word
`define U_RA    2:0     // read port A register select
`define U_RB    5:3     // read port B register select
`define U_RW    8:6     // write register select
`define U_RT    12:9    // bank 1 register (other SP, VBR, SFC, DFC, CAAR, temporaries)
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
`define U_MEM   45:43
`define U_MSZ   47:46
`define U_Q     49:48   // extension words taken from the queue into ext
`define U_SEQ   52:50
`define U_COND  56:53
`define U_NEXT  66:57
`define U_MISC  71:67

// sequencer codes
`define SEQ_NEXT 3'd0
`define SEQ_JUMP 3'd1
`define SEQ_CALL 3'd2
`define SEQ_RET  3'd3
`define SEQ_END  3'd4
`define SEQ_DST  3'd5   // MOVE's destination dispatch
`define SEQ_JCC  3'd6
`define SEQ_REP  3'd7

// misc codes
`define M_NONE   5'd0
`define M_SR     5'd1
`define M_CCR    5'd2
`define M_SUPER  5'd3
`define M_IPL    5'd4
`define M_LC_B   5'd5
`define M_LC_K   5'd6
`define M_SHR    5'd7   // load the shifter, register form
`define M_SHM    5'd8   // load the shifter, memory form
`define M_MUL    5'd9
`define M_DQH    5'd10
`define M_DQL    5'd11
`define M_DIV    5'd12
`define M_MML    5'd13
`define M_MMS    5'd14
`define M_BF     5'd15
`define M_BFO    5'd16
`define M_BFW    5'd17
`define M_CACR   5'd18
`define M_VECK   5'd19
`define M_VECT   5'd20
`define M_VECI   5'd21
`define M_VECD   5'd22

// decode word
`define D_ENTRY  9:0
`define D_EA     12:10  // 0 none, 1 address, 2 read, 3 read for modify, 4 dispatch on IR[5:3]
`define D_FN     16:13
`define D_CC     19:17
`define D_SIZE   21:20  // 3: IR[7:6]
`define D_MODES  25:22
`define D_PRIV   26
`define D_SINGLE 27
`define D_LEN    29:28
`define D_MF     32:30
